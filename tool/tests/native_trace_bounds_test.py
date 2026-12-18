"""Production queue: blocked/overflow/shutdown/FIFO controls, no Windows or games."""
from pathlib import Path
import argparse
import subprocess
import tempfile

parser = argparse.ArgumentParser()
parser.add_argument('--negative', choices=['unbounded', 'no-cancel'])
args = parser.parse_args()
root = Path(__file__).resolve().parents[2]
cpp = r'''
#include "async_trace_writer.h"
#include <atomic>
#include <cassert>
#include <future>
#include <iostream>
#include <memory>
#include <vector>
int main() {
 using namespace std::chrono_literals;
 for(int iteration=0; iteration<50; ++iteration) {
  std::vector<std::string> result;
  {
   AsyncTraceWriter writer([&](uint64_t sequence,const std::string& line) {
    assert(sequence==result.size()+1); result.push_back(line); return true;
   }, [](std::thread::native_handle_type) {});
   for(int i=0;i<100;++i) assert(writer.Append(std::to_string(i)));
  }
  assert(result.size()==100);
  for(int i=0;i<100;++i) assert(result[i]==std::to_string(i));
 }
 std::mutex gate; std::condition_variable cv;
 bool entered=false, release=false, cancelled=false;
 std::atomic<int> active{0};
 auto writer=std::make_unique<AsyncTraceWriter>([&](uint64_t,const std::string&) {
  ++active;
  std::unique_lock<std::mutex> lock(gate); entered=true;cv.notify_all();
  cv.wait(lock,[&]{return release;}); --active; return false;
 }, [&](std::thread::native_handle_type) {
  std::lock_guard<std::mutex> lock(gate); cancelled=true;release=true;cv.notify_all();
 });
 assert(writer->Append("blocked"));
 {std::unique_lock<std::mutex> lock(gate);assert(cv.wait_for(lock,2s,[&]{return entered;}));}
 for(int i=0;i<8192;++i) writer->Append(std::string(4096,'x'));
 const auto status=writer->GetStatus();
 bool bound=status.resident_bytes<=1024*1024 && status.resident_lines<=1024 &&
   status.dropped>0 && status.accepted+status.dropped==8193;
 assert(status.completed==0);
 std::cout<<"resident bytes="<<status.resident_bytes<<" lines="<<status.resident_lines
          <<" dropped="<<status.dropped<<"\n";
 auto shutdown=std::async(std::launch::async,[&]{writer.reset();});
 const bool bounded_shutdown=shutdown.wait_for(1s)==std::future_status::ready;
 // Negative controls must still clean up their deliberately held fake sink.
 if(!bounded_shutdown) {std::lock_guard<std::mutex> lock(gate);release=true;cv.notify_all();}
 shutdown.get();
 assert(active==0);
 if(!bound || !bounded_shutdown || !cancelled) {
  std::cerr<<"FAIL: memory bound or cancellable shutdown violated\n"; return 1;
 }
 {
  AsyncTraceWriter recovery([](uint64_t seq,const std::string&) {return seq!=1;},
    [](std::thread::native_handle_type) {});
  recovery.Append("failed"); recovery.Append("ok");
  const auto deadline=std::chrono::steady_clock::now()+2s;
  while(recovery.GetStatus().resident_lines && std::chrono::steady_clock::now()<deadline)
   std::this_thread::sleep_for(1ms);
  const auto s=recovery.GetStatus();
  assert(s.completed==1 && s.failed==1 && s.dropped==0 && s.resident_lines==0);
 }
 std::cout<<"PASS bounded overflow, cancellable stuck sink, joined lifetime, FIFO and failure evidence\n";
}
'''
header = (root / 'windows/runner/async_trace_writer.h').read_text()
if args.negative == 'unbounded':
    header = header.replace('if (stopping_ || line.size() > 65536 ||\n        line.size() > max_bytes_ - resident_bytes_ || resident_lines_ >= max_lines_)', 'if (stopping_ || max_bytes_ == 0 || max_lines_ == 0)')
if args.negative == 'no-cancel':
    header = header.replace('cancel_(worker_.native_handle());', '// negative control: omit cancellation')
with tempfile.TemporaryDirectory(prefix='hd_trace_bounds_') as temp:
    path = Path(temp)
    (path / 'async_trace_writer.h').write_text(header)
    (path / 'test.cpp').write_text(cpp)
    subprocess.run(['clang++', '-std=c++17', '-pthread', '-Wall', '-Wextra', '-Werror',
                    str(path / 'test.cpp'), '-o', str(path / 'test')], check=True)
    subprocess.run([str(path / 'test')], check=True, timeout=15)
