"""Actual terminal ledger + queue: admission, completion, loss, retained lifetime."""
from pathlib import Path
import subprocess
import tempfile
import argparse
parser=argparse.ArgumentParser();parser.add_argument('--omit-observer',action='store_true');args=parser.parse_args()
root=Path(__file__).resolve().parents[2]
header=(root/'windows/runner/native_trace_sink.h').read_text()
ledger=header[header.index('struct TerminalState {'):header.index('struct Mailbox {')]
cpp=r'''
#include "async_trace_writer.h"
#include <shared_mutex>
#include <memory>
#include <cstddef>
#include <cassert>
#include <iostream>
using LONG=int32_t;using DWORD=uint32_t;using HANDLE=void*;
struct SRWLOCK {std::shared_mutex lock;};
#define SRWLOCK_INIT {}
#define INVALID_HANDLE_VALUE nullptr
constexpr DWORD PAGE_READWRITE=4,FILE_MAP_ALL_ACCESS=1;
struct Mapping {alignas(8) unsigned char bytes[48]{};};
std::shared_ptr<Mapping> owner,client;
HANDLE CreateFileMappingW(HANDLE,void*,DWORD,DWORD,DWORD size,const wchar_t*) {
 assert(size==48);owner=std::make_shared<Mapping>();client=owner;return owner.get();
}
void* MapViewOfFile(HANDLE h,DWORD,DWORD,DWORD,size_t){return static_cast<Mapping*>(h)->bytes;}
void UnmapViewOfFile(void*){}
void CloseHandle(HANDLE){owner.reset();}
void AcquireSRWLockExclusive(SRWLOCK* g){g->lock.lock();}
void ReleaseSRWLockExclusive(SRWLOCK* g){g->lock.unlock();}
void AcquireSRWLockShared(SRWLOCK* g){g->lock.lock_shared();}
void ReleaseSRWLockShared(SRWLOCK* g){g->lock.unlock_shared();}
LONG InterlockedIncrement(volatile LONG* v){return ++*v;}
__LEDGER__
int main(){
 {
  TerminalLedger ledger("10-20");
  auto* state=reinterpret_cast<TerminalState*>(client->bytes);
  assert(state->magic==0x48445431 && state->accepted==0);
  ledger.Dispatch();assert(state->dispatches==1 && ledger.Dispatches()==1);
  bool entered=false,release=false;std::mutex mutex;std::condition_variable cv;
  {
   AsyncTraceWriter writer([&](uint64_t,const std::string&){
    std::unique_lock<std::mutex> lock(mutex);entered=true;cv.notify_all();
    cv.wait(lock,[&]{return release;});return true;
   },[&](std::thread::native_handle_type){},1024,2,
   [&](const AsyncTraceWriter::Status& s){ledger.Publish(s);});
   assert(writer.Append("synthetic"));
   {std::unique_lock<std::mutex> lock(mutex);cv.wait(lock,[&]{return entered;});}
   assert(state->accepted==1 && state->completed==0 && !(state->version&1));
   {std::lock_guard<std::mutex> lock(mutex);release=true;cv.notify_all();}
  }
  assert(state->accepted==1 && state->completed==1 && state->dispatches==1);
  ledger.Publish({2,1,1,3,0,0});
 }
 auto* retained=reinterpret_cast<TerminalState*>(client->bytes);
 assert(!owner && retained->accepted==2 && retained->failed==1 && retained->dropped==3);
 assert(retained->dispatches==1 && !(retained->version&1));
 std::cout<<"PASS actual ledger admission/completion/loss and independent dispatch retained after owner closes (fake mapping transport)\n";
}
'''.replace('__LEDGER__',ledger)
if args.omit_observer:
 cpp=cpp.replace('ledger.Publish(s);','(void)s;')
with tempfile.TemporaryDirectory(prefix='hd-terminal-ledger-') as temp:
 path=Path(temp);(path/'test.cpp').write_text(cpp)
 subprocess.run(['clang++','-std=c++17','-pthread','-Wall','-Wextra','-Werror','-I',str(root/'windows/runner'),str(path/'test.cpp'),'-o',str(path/'test')],check=True)
 subprocess.run([str(path/'test')],check=True,timeout=10)
