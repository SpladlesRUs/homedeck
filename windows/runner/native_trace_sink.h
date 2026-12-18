#ifndef RUNNER_NATIVE_TRACE_SINK_H_
#define RUNNER_NATIVE_TRACE_SINK_H_
#include <windows.h>
#include <shellapi.h>
#include <atomic>
#include <cstdint>
#include <cstddef>
#include <cstring>
#include <initializer_list>
#include <memory>
#include <chrono>
#include <thread>
#include "async_trace_writer.h"
#include <string>

namespace native_trace {
// POD process-lifetime synchronization remains safe for late native callbacks
// after orderly shutdown has stopped accepting diagnostics. No heap singleton
// or detached worker is retained to extend a destroyed writer's lifetime.
inline SRWLOCK& LifetimeGate() { static SRWLOCK gate = SRWLOCK_INIT; return gate; }
inline volatile LONG& ClosedFlag() { static volatile LONG closed = 0; return closed; }
class ProducerGuard {
 public:
  ProducerGuard() { AcquireSRWLockShared(&LifetimeGate()); }
  ~ProducerGuard() { ReleaseSRWLockShared(&LifetimeGate()); }
  bool open() const { return InterlockedCompareExchange(&ClosedFlag(), 0, 0) == 0; }
};
inline void StopAccepting() {
  AcquireSRWLockExclusive(&LifetimeGate());
  InterlockedExchange(&ClosedFlag(), 1);
  ReleaseSRWLockExclusive(&LifetimeGate());
}
struct ShutdownGuard { ~ShutdownGuard() { StopAccepting(); } };
// Retained independently by the acceptance client before it stops the app.
// A killed update leaves an odd version and fails closed; no live reader or
// parent-owned pointer is needed after exit. The fixed ABI is 48 bytes.
struct TerminalState {
  volatile LONG version;
  DWORD magic;
  uint64_t accepted, completed, failed, dropped, dispatches;
};
static_assert(sizeof(TerminalState) == 48 && offsetof(TerminalState, accepted) == 8,
              "Terminal trace ABI");
class TerminalLedger {
 public:
  explicit TerminalLedger(const std::string& session) {
    const auto name = L"Local\\HomeDeckTraceState." + std::wstring(session.begin(), session.end());
    mapping_ = CreateFileMappingW(INVALID_HANDLE_VALUE, nullptr, PAGE_READWRITE,
                                 0, sizeof(TerminalState), name.c_str());
    if (mapping_ != nullptr) state_ = static_cast<TerminalState*>(
        MapViewOfFile(mapping_, FILE_MAP_ALL_ACCESS, 0, 0, sizeof(TerminalState)));
    if (state_ != nullptr) state_->magic = 0x48445431;
  }
  ~TerminalLedger() {
    if (state_ != nullptr) UnmapViewOfFile(state_);
    if (mapping_ != nullptr) CloseHandle(mapping_);
  }
  void Publish(const AsyncTraceWriter::Status& status) {
    AcquireSRWLockExclusive(&gate_);
    if (state_ != nullptr) {
      InterlockedIncrement(&state_->version);
      state_->accepted = status.accepted; state_->completed = status.completed;
      state_->failed = status.failed; state_->dropped = status.dropped;
      InterlockedIncrement(&state_->version);
    }
    ReleaseSRWLockExclusive(&gate_);
  }
  void Dispatch() {
    AcquireSRWLockExclusive(&gate_);
    // Even if mapping creation failed, the live independent count remains
    // reliable; terminal acceptance refuses a missing mapping.
    ++dispatches_;
    if (state_ != nullptr) {
      InterlockedIncrement(&state_->version);
      state_->dispatches = dispatches_;
      InterlockedIncrement(&state_->version);
    }
    ReleaseSRWLockExclusive(&gate_);
  }
  uint64_t Dispatches() {
    AcquireSRWLockShared(&gate_);
    const auto count = dispatches_;
    ReleaseSRWLockShared(&gate_);
    return count;
  }
  TerminalLedger(const TerminalLedger&) = delete;
  TerminalLedger& operator=(const TerminalLedger&) = delete;
 private:
  SRWLOCK gate_ = SRWLOCK_INIT;
  uint64_t dispatches_ = 0;
  HANDLE mapping_ = nullptr;
  TerminalState* state_ = nullptr;
};
struct Mailbox { DWORD length, result; volatile LONG entered; char data[66048]; };
inline uint32_t Hash(const std::string& text) {
  uint32_t result = 2166136261u;
  for (char c : text) result = (result ^ static_cast<unsigned char>(c)) * 16777619u;
  return result;
}
inline std::wstring Destination() {
  wchar_t path[32768] = {};
  DWORD n = GetEnvironmentVariableW(L"TEMP", path, 32768);
  if (n == 0 || n >= 32768) n = GetTempPathW(32768, path);
  if (n == 0 || n >= 32768) return {};
  std::wstring result(path, n);
  if (result.back() != L'\\') result += L'\\';
  return result + L"homedeck-m63-scan-trace.txt";
}
// Runs only in the helper process. File failures are explicitly acknowledged.
inline bool WriteFileLine(const std::wstring& path, const std::string& line) {
  HANDLE file = CreateFileW(path.c_str(), FILE_APPEND_DATA,
      FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, nullptr,
      OPEN_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
  if (file == INVALID_HANDLE_VALUE) return false;
  DWORD written = 0;
  const bool ok = ::WriteFile(file, line.data(), static_cast<DWORD>(line.size()),
                              &written, nullptr) != FALSE && written == line.size();
  CloseHandle(file);
  return ok;
}
inline int HelperMain() {
  int count = 0;
  wchar_t** args = CommandLineToArgvW(GetCommandLineW(), &count);
  if (args == nullptr) return -1;
  if (count != 4 || std::wstring(args[1]) != L"--homedeck-trace-writer") {
    LocalFree(args); return -1;
  }
  const std::wstring prefix(args[2]), path(args[3]);
  LocalFree(args);
  HANDLE mapping = OpenFileMappingW(FILE_MAP_ALL_ACCESS, FALSE, prefix.c_str());
  HANDLE request = OpenEventW(SYNCHRONIZE, FALSE, (prefix + L".request").c_str());
  HANDLE reply = OpenEventW(EVENT_MODIFY_STATE, FALSE, (prefix + L".reply").c_str());
  auto* box = mapping == nullptr ? nullptr : static_cast<Mailbox*>(
      MapViewOfFile(mapping, FILE_MAP_ALL_ACCESS, 0, 0, sizeof(Mailbox)));
  if (box == nullptr || request == nullptr || reply == nullptr) return 2;
  box->result = 1;
  SetEvent(reply);  // Startup handshake, before any diagnostic request.
  for (;;) {
    if (WaitForSingleObject(request, INFINITE) != WAIT_OBJECT_0) return 3;
    if (box->length > sizeof(box->data)) return 4;
    InterlockedExchange(&box->entered, 1);
    wchar_t stuck[2] = {};
    if (GetEnvironmentVariableW(L"HOMEDECK_TEST_TRACE_SINK_STUCK", stuck, 2) == 1 && stuck[0] == L'1') {
      // Synthetic Windows acceptance fixture: cancellation must kill the
      // owned helper without leaving a parent thread blocked on file I/O.
      Sleep(INFINITE);
    }
    box->result = WriteFileLine(path, std::string(box->data, box->length)) ? 1 : 0;
    SetEvent(reply);
  }
}

// Construct before creating the Flutter window. The worker only copies bounded
// shared memory and waits on events: no filesystem or process startup on input.
// A stuck disk belongs to the kill-on-close child, not to a parent thread.
class Sink {
 public:
  Sink() {
    const std::wstring prefix = L"Local\\HomeDeckTrace." +
        std::to_wstring(GetCurrentProcessId()) + L"." + std::to_wstring(GetTickCount64());
    session_ = std::to_string(GetCurrentProcessId()) + "-" + std::to_string(GetTickCount64());
    terminal_ = std::make_unique<TerminalLedger>(session_);
    mapping_ = CreateFileMappingW(INVALID_HANDLE_VALUE, nullptr, PAGE_READWRITE,
                                  0, static_cast<DWORD>(sizeof(Mailbox)), prefix.c_str());
    request_ = CreateEventW(nullptr, FALSE, FALSE, (prefix + L".request").c_str());
    reply_ = CreateEventW(nullptr, FALSE, FALSE, (prefix + L".reply").c_str());
    if (mapping_ == nullptr || request_ == nullptr || reply_ == nullptr) return;
    box_ = static_cast<Mailbox*>(MapViewOfFile(mapping_, FILE_MAP_ALL_ACCESS, 0, 0, sizeof(Mailbox)));
    job_ = CreateJobObjectW(nullptr, nullptr);
    JOBOBJECT_EXTENDED_LIMIT_INFORMATION limits{};
    limits.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
    if (box_ == nullptr || job_ == nullptr ||
        !SetInformationJobObject(job_, JobObjectExtendedLimitInformation, &limits,
                                 static_cast<DWORD>(sizeof(limits)))) return;
    wchar_t exe[32768] = {};
    const DWORD n = GetModuleFileNameW(nullptr, exe, 32768);
    const auto path = Destination();
    if (n == 0 || n >= 32768 || path.empty()) return;
    std::wstring command = L"\"" + std::wstring(exe, n) +
        L"\" --homedeck-trace-writer \"" + prefix + L"\" \"" + path + L"\"";
    STARTUPINFOW startup{}; startup.cb = static_cast<DWORD>(sizeof(startup));
    PROCESS_INFORMATION process{};
    if (!CreateProcessW(exe, command.data(), nullptr, nullptr, FALSE,
                        CREATE_SUSPENDED | CREATE_NO_WINDOW, nullptr, nullptr, &startup, &process)) return;
    process_ = process.hProcess;
    if (!AssignProcessToJobObject(job_, process_)) {
      TerminateProcess(process_, 5); CloseHandle(process.hThread); return;
    }
    valid_ = ResumeThread(process.hThread) != static_cast<DWORD>(-1);
    CloseHandle(process.hThread);
    if (valid_) valid_ = WaitForSingleObject(reply_, 10000) == WAIT_OBJECT_0 && box_->result == 1;
    if (!valid_) Cancel();
  }
  ~Sink() {
    Cancel();
    if (box_ != nullptr) UnmapViewOfFile(box_);
    for (HANDLE h : {process_, job_, reply_, request_, mapping_}) if (h != nullptr) CloseHandle(h);
  }
  Sink(const Sink&) = delete;
  Sink& operator=(const Sink&) = delete;
  void Cancel() {
    cancelled_.store(true);
    if (job_ != nullptr) TerminateJobObject(job_, 6);
    if (process_ != nullptr) TerminateProcess(process_, 6);
  }
  const std::string& session() const { return session_; }
  void Publish(const AsyncTraceWriter::Status& status) { terminal_->Publish(status); }
  void Dispatch() { terminal_->Dispatch(); }
  uint64_t Dispatches() { return terminal_->Dispatches(); }
  HANDLE process() const { return process_; }
  bool entered() const { return box_ != nullptr && InterlockedCompareExchange(&box_->entered, 0, 0) != 0; }
  bool Write(uint64_t sequence, const std::string& line) {
    if (!valid_ || cancelled_.load()) return false;
    const auto stamp = line.substr(0, line.find(' '));
    const std::string payload = line + stamp + " native_trace_commit session=" + session_ +
        " seq=" + std::to_string(sequence) + " hash=" + std::to_string(Hash(line)) + "\n";
    if (payload.size() > sizeof(box_->data)) return false;
    box_->length = static_cast<DWORD>(payload.size());
    InterlockedExchange(&box_->entered, 0);
    memcpy(box_->data, payload.data(), payload.size());
    ResetEvent(reply_);
    if (!SetEvent(request_)) return false;
    const ULONGLONG deadline = GetTickCount64() + 2000;
    while (!cancelled_.load() && GetTickCount64() < deadline) {
      const DWORD result = WaitForSingleObject(reply_, 20);
      if (result == WAIT_OBJECT_0) return box_->result == 1;
      if (result != WAIT_TIMEOUT) break;
    }
    // Never reuse a mailbox whose old write might still acknowledge later.
    Cancel();
    return false;
  }
 private:
  std::atomic<bool> cancelled_{false};
  bool valid_ = false;
  std::string session_;
  std::unique_ptr<TerminalLedger> terminal_;
  HANDLE mapping_ = nullptr, request_ = nullptr, reply_ = nullptr;
  HANDLE job_ = nullptr, process_ = nullptr;
  Mailbox* box_ = nullptr;
};
inline Sink& FileSink() { static Sink sink; return sink; }
inline bool LedgerSelfTest() {
  HANDLE retained = nullptr;
  TerminalState* view = nullptr;
  {
    const auto session = std::to_string(GetCurrentProcessId()) + "-ledger-test";
    TerminalLedger ledger(session);
    const auto name = L"Local\\HomeDeckTraceState." + std::wstring(session.begin(), session.end());
    retained = OpenFileMappingW(FILE_MAP_ALL_ACCESS, FALSE, name.c_str());
    if (retained != nullptr) view = static_cast<TerminalState*>(
        MapViewOfFile(retained, FILE_MAP_ALL_ACCESS, 0, 0, sizeof(TerminalState)));
    ledger.Publish({1, 1, 0, 0, 0, 0});
    ledger.Dispatch();
  }
  const bool ok = view != nullptr && view->magic == 0x48445431 &&
      view->version % 2 == 0 && view->accepted == 1 && view->completed == 1 &&
      view->dispatches == 1 && view->failed == 0 && view->dropped == 0;
  if (view != nullptr) UnmapViewOfFile(view);
  if (retained != nullptr) CloseHandle(retained);
  return ok;
}
inline int SelfTest() {
  if (!LedgerSelfTest()) return 16;
  wchar_t value[2] = {};
  const bool stuck = GetEnvironmentVariableW(L"HOMEDECK_TEST_TRACE_SINK_STUCK", value, 2) == 1 && value[0] == L'1';
  Sink sink;
  if (sink.process() == nullptr) return 10;
  auto writer = std::make_unique<AsyncTraceWriter>(
      [&](uint64_t seq, const std::string& line) { return sink.Write(seq, line); },
      [&](std::thread::native_handle_type) { sink.Cancel(); }, 1024 * 1024, 1024,
      [&](const AsyncTraceWriter::Status& status) { sink.Publish(status); });
  writer->Append("123 synthetic trace\n");
  const ULONGLONG deadline = GetTickCount64() + 10000;
  while ((stuck ? !sink.entered() : writer->GetStatus().completed != 1) && GetTickCount64() < deadline)
    std::this_thread::sleep_for(std::chrono::milliseconds(10));
  if (stuck) {
    if (!sink.entered()) return 11;
    for (int i = 0; i < 8192; ++i) writer->Append(std::string(4096, 'x'));
    const auto status = writer->GetStatus();
    if (status.resident_bytes > 1024 * 1024 || status.resident_lines > 1024 || status.dropped == 0) return 12;
  } else if (writer->GetStatus().completed != 1 || writer->GetStatus().failed != 0) {
    return 13;
  }
  const ULONGLONG before = GetTickCount64();
  writer.reset();
  if (GetTickCount64() - before > 1000) return 14;
  sink.Cancel();
  if (WaitForSingleObject(sink.process(), 1000) != WAIT_OBJECT_0) return 15;
  return 0;
}
}  // namespace native_trace
#endif
