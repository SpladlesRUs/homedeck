"""Actual native trace functions with a blocked fake WriteFile; no OS/game I/O.

Run: python3 tool/tests/native_trace_writer_test.py
Negative control (must fail): append --synchronous
--source-root can replay the original synchronous implementation from a saved tree.
"""
import argparse
from pathlib import Path
import subprocess
import tempfile

parser = argparse.ArgumentParser()
parser.add_argument('--source-root', type=Path, default=Path(__file__).resolve().parents[2])
parser.add_argument('--synchronous', action='store_true')
args = parser.parse_args()
root = Path(__file__).resolve().parents[2]
source = (args.source_root / 'windows/runner/homedeck_win32.cpp').read_text()


def function(marker):
    start = source.index(marker)
    opening = source.index('{', start)
    depth, end = 1, opening + 1
    while depth:
        depth += (source[end] == '{') - (source[end] == '}')
        end += 1
    return source[start:end]


methods = ''
if 'void WriteScanTraceLine(' in source:
    methods += function('void WriteScanTraceLine(') + '\n'
methods += function('void AppendScanTrace(')
if args.synchronous:
    methods = methods.replace('writer.Append(', 'WriteScanTraceLine(')

fixture = r'''
#include "async_trace_writer.h"
#include <atomic>
#include <cassert>
#include <chrono>
#include <cstdint>
#include <cwchar>
#include <future>
#include <iostream>
#include <stdexcept>
#include <vector>
using DWORD = uint32_t;
using ULONGLONG = uint64_t;
using HANDLE = void*;
struct FILETIME { DWORD dwLowDateTime, dwHighDateTime; };
constexpr DWORD MAX_PATH=260, FILE_APPEND_DATA=4, FILE_SHARE_READ=1,
  FILE_SHARE_WRITE=2, FILE_SHARE_DELETE=4, OPEN_ALWAYS=4, FILE_ATTRIBUTE_NORMAL=128;
const HANDLE INVALID_HANDLE_VALUE = reinterpret_cast<HANDLE>(-1);
std::mutex io_mutex;
std::condition_variable io_ready;
bool entered=false, blocked=true;
std::vector<std::string> lines;
std::vector<std::thread::id> sink_threads;
std::atomic<uint64_t> next_time{116444736000000000ULL + 1230000ULL};
DWORD GetEnvironmentVariableW(const wchar_t*, wchar_t* out, DWORD) {
  std::wcscpy(out, L"FakeTemp"); return 8;
}
DWORD GetTempPathW(DWORD, wchar_t*) { assert(false); return 0; }
void GetSystemTimeAsFileTime(FILETIME* out) {
  const auto time = next_time.fetch_add(10000);
  out->dwLowDateTime=static_cast<DWORD>(time);
  out->dwHighDateTime=static_cast<DWORD>(time >> 32);
}
HANDLE CreateFileW(const wchar_t* path, DWORD access, DWORD share, void*, DWORD mode, DWORD, void*) {
  assert(std::wstring(path)==L"FakeTemp\\homedeck-m63-scan-trace.txt");
  assert(access==FILE_APPEND_DATA);
  assert(share==(FILE_SHARE_READ|FILE_SHARE_WRITE|FILE_SHARE_DELETE));
  assert(mode==OPEN_ALWAYS);
  return reinterpret_cast<HANDLE>(1);
}
bool WriteFile(HANDLE, const void* data, DWORD size, DWORD* written, void*) {
  std::unique_lock<std::mutex> lock(io_mutex);
  entered=true; io_ready.notify_all();
  io_ready.wait(lock, [] { return !blocked; });
  lines.emplace_back(static_cast<const char*>(data), size);
  sink_threads.push_back(std::this_thread::get_id());
  *written=size;
  io_ready.notify_all();
  return true;
}
void CloseHandle(HANDLE) {}
'''
main = r'''
int main() {
  using namespace std::chrono_literals;
  std::thread::id first_producer, second_producer;
  auto first=std::async(std::launch::async, [&] {
    first_producer=std::this_thread::get_id(); AppendScanTrace("navigation first");
  });
  {
    std::unique_lock<std::mutex> lock(io_mutex);
    assert(io_ready.wait_for(lock, 2s, [] { return entered; }));
  }
  // The fake sink remains blocked until after both caller-return assertions.
  const bool first_returned=first.wait_for(100ms)==std::future_status::ready;
  auto second=std::async(std::launch::async, [&] {
    second_producer=std::this_thread::get_id(); AppendScanTrace("navigation second");
  });
  const bool second_returned=second.wait_for(100ms)==std::future_status::ready;
  {
    std::lock_guard<std::mutex> lock(io_mutex); blocked=false;
  }
  io_ready.notify_all(); first.get(); second.get();
  {
    std::unique_lock<std::mutex> lock(io_mutex);
    assert(io_ready.wait_for(lock, 2s, [] { return lines.size()==2; }));
    if (!first_returned || !second_returned) {
      std::cerr << "FAIL: blocked trace file blocked input caller\n"; return 1;
    }
    assert(lines[0]=="123 navigation first\n");
    assert(lines[1]=="124 navigation second\n");
    assert(sink_threads[0]==sink_threads[1]);
    assert(sink_threads[0]!=first_producer && sink_threads[0]!=second_producer);
  }
  // Shutdown drains accepted lines in FIFO order, including after a sink error.
  std::vector<std::string> drained;
  {
    AsyncTraceWriter writer([&](const std::string& line) {
      if (line=="bad") throw std::runtime_error("fake file error");
      drained.push_back(line);
    });
    writer.Append("first"); writer.Append("bad"); writer.Append("last");
  }
  assert((drained==std::vector<std::string>{"first", "last"}));
  std::cout << "PASS: blocked sink cannot block callers; timestamps, FIFO, sharing, drain and error recovery preserved\n";
}
'''
with tempfile.TemporaryDirectory(prefix='homedeck_trace_test_') as temp:
    path = Path(temp)
    (path / 'test.cpp').write_text(fixture + methods + main)
    subprocess.run(['clang++', '-std=c++17', '-pthread', '-I', str(root / 'windows/runner'),
                    str(path / 'test.cpp'), '-o', str(path / 'test')], check=True)
    subprocess.run([str(path / 'test')], check=True, timeout=10)
