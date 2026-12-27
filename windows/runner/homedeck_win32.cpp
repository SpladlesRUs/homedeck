#include "homedeck_win32.h"

#include <flutter/standard_method_codec.h>
#include <flutter/method_result_functions.h>
#include <commdlg.h>
#include <objidl.h>
#include <shellapi.h>
#include <shlobj.h>
#include <shobjidl.h>
#include <mmsystem.h>
#include <wincodec.h>
#include <wrl/client.h>

#include <share.h>

#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <cwchar>
#include <memory>
#include <optional>
#include <thread>
#include <vector>

#include "utils.h"
#include "async_trace_writer.h"
#include "native_trace_sink.h"
#include "recents_fixture_diagnostic.h"

#pragma comment(lib, "windowscodecs.lib")
#pragma comment(lib, "ole32.lib")
#pragma comment(lib, "comdlg32.lib")
#pragma comment(lib, "winmm.lib")

namespace {

constexpr char kChannel[] = "homedeck/win32";

bool LayoutTimingEnabled() {
  static const bool enabled = []() {
    wchar_t value[2] = {};
    return GetEnvironmentVariableW(L"HOMEDECK_LAYOUT_TIMING", value, 2) == 1 &&
           value[0] == L'1';
  }();
  return enabled;
}
constexpr int kDefaultIconSize = 256;

constexpr wchar_t kRunKey[] =
    L"Software\\Microsoft\\Windows\\CurrentVersion\\Run";
constexpr wchar_t kRunValueName[] = L"HomeDeck";
constexpr char kAutostartFlag[] = "--autostart";
constexpr UINT_PTR kAutostartForegroundTimerId = 0x4D62;
constexpr UINT kAutostartForegroundRetryMs = 3000;
// Outgoing Settings peers stay visible this long after the incoming ones
// show, so a UIA walk racing the swap always finds one of them.
constexpr UINT kSettingsPeerSwapMs = 250;
// Upper bound on the `settings-open` Invoke → Dart gap; Dart clearing the
// launch mirror for the open Settings normally ends it much sooner.
constexpr DWORD kSettingsOpeningMs = 2000;
// Launch(): same path again within this long of dispatch is a duplicate.
constexpr ULONGLONG kLaunchDedupMs = 1500;

// All diagnostic disk I/O lives in an owned, kill-on-close helper process.
AsyncTraceWriter& NativeTraceWriter() {
  static AsyncTraceWriter writer(
      [](uint64_t sequence, const std::string& line) {
        return native_trace::FileSink().Write(sequence, line);
      },
      [](std::thread::native_handle_type) { native_trace::FileSink().Cancel(); },
      1024 * 1024, 1024,
      [](const AsyncTraceWriter::Status& status) { native_trace::FileSink().Publish(status); });
  return writer;
}
std::wstring NativeTraceStatus() {
  native_trace::ProducerGuard guard;
  if (!guard.open()) return L"closed";
  const auto s = NativeTraceWriter().GetStatus();
  const auto& token = native_trace::FileSink().session();
  return L"session=" + std::wstring(token.begin(), token.end()) +
      L" accepted=" + std::to_wstring(s.accepted) +
      L" completed=" + std::to_wstring(s.completed) +
      L" failed=" + std::to_wstring(s.failed) +
      L" dropped=" + std::to_wstring(s.dropped) +
      L" dispatches=" + std::to_wstring(native_trace::FileSink().Dispatches());
}
void AppendScanTrace(const std::string& event) {
  native_trace::ProducerGuard guard;
  if (!guard.open()) return;
  FILETIME ft{};
  GetSystemTimeAsFileTime(&ft);
  const ULONGLONG ticks =
      (static_cast<ULONGLONG>(ft.dwHighDateTime) << 32) | ft.dwLowDateTime;
  const ULONGLONG epoch_ms = (ticks - 116444736000000000ULL) / 10000ULL;
  NativeTraceWriter().Append(std::to_string(epoch_ms) + " " + event + "\n");
}
recents_diagnostic::Snapshot& RecentsDiagnostic() {
  static auto env = [](const char* key) {
    const DWORD required = GetEnvironmentVariableA(key, nullptr, 0);
    if (required == 0 || required > 32768) return std::string();
    std::string value(required, char{});
    const DWORD written = GetEnvironmentVariableA(key, value.data(), required);
    // Fail closed if the environment changed between the two reads.
    if (written == 0 || written >= required) return std::string();
    value.resize(written);
    return value;
  };
  static recents_diagnostic::Snapshot snapshot(recents_diagnostic::Allowed(
      true, env("GITHUB_ACTIONS"), env("CI"), env("HOMEDECK_STORES_FIXTURE_ONLY"),
      env("HOMEDECK_EPIC_ROOT"), env("HOMEDECK_START_MENU_ROOT")));
  return snapshot;
}
void RecordRecentsDiagnostic(recents_diagnostic::Event event, HWND parent, unsigned pending) {
  if (!RecentsDiagnostic().active()) return;
  const HWND fg = GetForegroundWindow();
  const auto line = RecentsDiagnostic().Record(event,
      parent != nullptr && (fg == parent || IsChild(parent, fg)), pending);
  if (!line.empty()) AppendScanTrace(line);
}


// M66 empty-rescan request: timer id shared with FlutterWindow WM_TIMER.
constexpr UINT_PTR kEmptyRescanRetimerId = 0x4552;  // 'ER'
constexpr UINT kEmptyRescanRetimerMs = 100;
constexpr DWORD kEmptyRescanWatchdogMs = 150;
// Kicks closer together than this are coalesced (except the first).
constexpr DWORD kEmptyRescanMinKickGapMs = 40;
// Populate gate is 90s; stop kicking well before.
constexpr DWORD kEmptyRescanGiveUpMs = 60000;

constexpr unsigned kSkipNoRequest = 1u << 0;
constexpr unsigned kSkipAcked = 1u << 1;
constexpr unsigned kSkipNoChannel = 1u << 2;
constexpr unsigned kSkipReentrant = 1u << 3;
constexpr unsigned kSkipStaleSeq = 1u << 4;
constexpr unsigned kSkipPickingFile = 1u << 5;

const char* EmptyRescanKickSourceName(WPARAM source) {
  switch (source) {
    case kEmptyRescanKickGetObject:
      return "getobject";
    case kEmptyRescanKickRequest:
      return "request";
    case kEmptyRescanKickWatchdog:
      return "watchdog";
    case kEmptyRescanKickNotify:
      return "notify";
    case kEmptyRescanKickRetimer:
      return "retimer";
    case kEmptyRescanKickPump:
      return "pump";
    default:
      return "kick";
  }
}

std::wstring CurrentExePath() {
  std::wstring path(MAX_PATH, L'\0');
  while (true) {
    const DWORD len = GetModuleFileNameW(nullptr, path.data(),
                                         static_cast<DWORD>(path.size()));
    if (len == 0) {
      return std::wstring();
    }
    if (len < path.size()) {
      path.resize(len);
      return path;
    }
    if (path.size() >= 32768) {
      return std::wstring();
    }
    path.resize(path.size() * 2);
  }
}

std::wstring DefaultAutostartCommand() {
  const std::wstring exe = CurrentExePath();
  if (exe.empty()) {
    return std::wstring();
  }
  return L"\"" + exe + L"\" --autostart";
}

std::optional<std::wstring> ReadRunValue() {
  DWORD bytes = 0;
  if (RegGetValueW(HKEY_CURRENT_USER, kRunKey, kRunValueName, RRF_RT_REG_SZ,
                   nullptr, nullptr, &bytes) != ERROR_SUCCESS ||
      bytes == 0) {
    return std::nullopt;
  }
  std::wstring value(bytes / sizeof(wchar_t), L'\0');
  if (RegGetValueW(HKEY_CURRENT_USER, kRunKey, kRunValueName, RRF_RT_REG_SZ,
                   nullptr, value.data(), &bytes) != ERROR_SUCCESS) {
    return std::nullopt;
  }
  value.resize(wcsnlen(value.c_str(), value.size()));
  return value;
}

bool WriteRunValue(const std::wstring& command) {
  if (command.empty()) {
    return false;
  }
  const auto existing = ReadRunValue();
  if (existing.has_value() && *existing == command) {
    return true;
  }
  HKEY key = nullptr;
  if (RegCreateKeyExW(HKEY_CURRENT_USER, kRunKey, 0, nullptr, 0,
                      KEY_SET_VALUE, nullptr, &key,
                      nullptr) != ERROR_SUCCESS) {
    return false;
  }
  const LSTATUS status = RegSetValueExW(
      key, kRunValueName, 0, REG_SZ,
      reinterpret_cast<const BYTE*>(command.c_str()),
      static_cast<DWORD>((command.size() + 1) * sizeof(wchar_t)));
  RegCloseKey(key);
  return status == ERROR_SUCCESS;
}

bool DeleteRunValue() {
  const LSTATUS status =
      RegDeleteKeyValueW(HKEY_CURRENT_USER, kRunKey, kRunValueName);
  return status == ERROR_SUCCESS || status == ERROR_FILE_NOT_FOUND;
}

bool IsShellWindow(HWND hwnd) {
  if (hwnd == nullptr || hwnd == GetShellWindow() ||
      hwnd == GetDesktopWindow()) {
    return true;
  }
  wchar_t class_name[64] = {};
  GetClassNameW(hwnd, class_name, 64);
  return wcscmp(class_name, L"Progman") == 0 ||
         wcscmp(class_name, L"WorkerW") == 0 ||
         wcscmp(class_name, L"Shell_TrayWnd") == 0 ||
         wcscmp(class_name, L"Shell_SecondaryTrayWnd") == 0;
}

// M74: power-setting GUIDs (winnt.h declares them, but defining them needs
// initguid.h or powrprof.lib; local copies avoid both).
// GUID_CONSOLE_DISPLAY_STATE {6FE69556-704A-47A0-8F24-C28D936FDA47}
constexpr GUID kConsoleDisplayState = {
    0x6fe69556, 0x704a, 0x47a0, {0x8f, 0x24, 0xc2, 0x8d, 0x93, 0x6f, 0xda, 0x47}};
// GUID_MONITOR_POWER_ON {02731015-4510-4526-99E6-E5A17EBD1AEA}
constexpr GUID kMonitorPowerOn = {
    0x02731015, 0x4510, 0x4526, {0x99, 0xe6, 0xe5, 0xa1, 0x7e, 0xbd, 0x1a, 0xea}};
constexpr UINT_PTR kPowerReclaimTimerId = 0x4D74;
constexpr UINT kPowerReclaimTickMs = 1000;
// Ticks after a resume that still reclaim from the shell (the lock screen
// can sit in front for a while before the user unlocks).
constexpr int kPowerReclaimMaxTicks = 30;
// RESUMEAUTOMATIC, RESUMESUSPEND and display-on of one wake arrive within
// this long; the later ones only retry the reclaim.
constexpr ULONGLONG kPowerResumeWindowMs = 15000;

// Exe file name (e.g. `steamwebhelper.exe`) of the process that owns
// |hwnd|; empty when unknown.
std::wstring ProcessImageName(HWND hwnd) {
  if (hwnd == nullptr) {
    return std::wstring();
  }
  DWORD pid = 0;
  GetWindowThreadProcessId(hwnd, &pid);
  if (pid == 0) {
    return std::wstring();
  }
  HANDLE process = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid);
  if (process == nullptr) {
    return std::wstring();
  }
  wchar_t image[MAX_PATH] = {};
  DWORD size = MAX_PATH;
  const bool ok = QueryFullProcessImageNameW(process, 0, image, &size) != 0;
  CloseHandle(process);
  if (!ok) {
    return std::wstring();
  }
  const wchar_t* name = wcsrchr(image, L'\\');
  return std::wstring(name != nullptr ? name + 1 : image);
}

// LockApp.exe (the lock screen) can be in front right after a wake. It is
// not a game, and HomeDeck never takes the foreground from it.
bool IsLockScreenWindow(HWND hwnd) {
  const std::wstring name = ProcessImageName(hwnd);
  return !name.empty() && _wcsicmp(name.c_str(), L"LockApp.exe") == 0;
}

bool PowerTestEnabled() {
  wchar_t value[8] = {};
  const DWORD len =
      GetEnvironmentVariableW(L"HOMEDECK_POWER_TEST", value, ARRAYSIZE(value));
  return len > 0 && len < ARRAYSIZE(value) && wcscmp(value, L"1") == 0;
}

struct IconDonePayload {
  std::shared_ptr<flutter::MethodResult<flutter::EncodableValue>> result;
  std::optional<std::vector<uint8_t>> png;
};

// CDN_INITDONE hook: rename OK so Ally/SendKeys can target "Add to HomeDeck"
// while the window title stays the classic FindWindow-able "Open".
struct PickHookState {
  const wchar_t* ok_label = nullptr;
};

UINT_PTR CALLBACK PickOpenHook(HWND hwnd, UINT msg, WPARAM, LPARAM lparam) {
  // Ally Phase2: Wait-WindowTitle exact equality (Get-WindowTitle) -eq 'Open'
  // (8s, visible only; no class filter). Title must be exactly Open — never
  // the OK label "Add to HomeDeck".
  if (msg == WM_INITDIALOG) {
    HWND parent = GetParent(hwnd);
    if (parent != nullptr) {
      SetWindowTextW(parent, L"Open");
    }
    return FALSE;
  }
  if (msg == WM_NOTIFY) {
    const auto* notify = reinterpret_cast<LPOFNOTIFY>(lparam);
    if (notify != nullptr && notify->hdr.code == CDN_INITDONE &&
        notify->lpOFN != nullptr) {
      HWND parent = GetParent(hwnd);
      if (parent != nullptr) {
        SetWindowTextW(parent, L"Open");
      }
      const auto* state =
          reinterpret_cast<PickHookState*>(notify->lpOFN->lCustData);
      if (state != nullptr && state->ok_label != nullptr &&
          state->ok_label[0] != L'\0' && parent != nullptr) {
        CommDlg_OpenSave_SetControlText(parent, IDOK, state->ok_label);
      }
    }
  }
  return FALSE;
}

// Build OPENFILENAME filter: "Label\0*.exe;*.lnk\0All files\0*.*\0\0"
std::wstring BuildFilter(const std::wstring& label,
                         const std::wstring& extensions) {
  std::wstring filter;
  filter.append(label.empty() ? L"Files" : label);
  filter.push_back(L'\0');
  if (extensions.empty()) {
    filter.append(L"*.*");
  } else {
    bool first = true;
    size_t start = 0;
    while (start <= extensions.size()) {
      size_t comma = extensions.find(L',', start);
      if (comma == std::wstring::npos) {
        comma = extensions.size();
      }
      std::wstring ext = extensions.substr(start, comma - start);
      while (!ext.empty() && ext.front() == L'.') {
        ext.erase(ext.begin());
      }
      if (!ext.empty()) {
        if (!first) {
          filter.push_back(L';');
        }
        first = false;
        filter.append(L"*.");
        filter.append(ext);
      }
      if (comma >= extensions.size()) {
        break;
      }
      start = comma + 1;
    }
    if (first) {
      filter.append(L"*.*");
    }
  }
  filter.push_back(L'\0');
  filter.append(L"All files");
  filter.push_back(L'\0');
  filter.append(L"*.*");
  filter.push_back(L'\0');
  filter.push_back(L'\0');
  return filter;
}

std::wstring Utf8ToWide(const std::string& utf8) {
  if (utf8.empty()) {
    return std::wstring();
  }
  const int count = MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(),
                                        static_cast<int>(utf8.size()),
                                        nullptr, 0);
  if (count <= 0) {
    return std::wstring();
  }
  std::wstring wide(static_cast<size_t>(count), L'\0');
  MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(), static_cast<int>(utf8.size()),
                      wide.data(), count);
  return wide;
}

std::string JoinArgs(const flutter::EncodableList& args) {
  std::string joined;
  for (const auto& entry : args) {
    if (const auto* value = std::get_if<std::string>(&entry)) {
      if (!joined.empty()) {
        joined.push_back(' ');
      }
      const bool quote = value->find(' ') != std::string::npos ||
                         value->find('"') != std::string::npos;
      if (quote) {
        joined.push_back('"');
        for (char ch : *value) {
          if (ch == '"') {
            joined.append("\\\"");
          } else {
            joined.push_back(ch);
          }
        }
        joined.push_back('"');
      } else {
        joined.append(*value);
      }
    }
  }
  return joined;
}

bool EndsWithIgnoreCase(const std::wstring& value, const wchar_t* suffix) {
  const size_t len = wcslen(suffix);
  if (value.size() < len) {
    return false;
  }
  return _wcsicmp(value.c_str() + (value.size() - len), suffix) == 0;
}

// Store / protocol URIs (steam://, epic, …). Drive-letter paths are not URIs.
bool LooksLikeLaunchUri(const std::wstring& path) {
  if (path.empty()) {
    return false;
  }
  // C:\… or \\server\share — filesystem, not a protocol launch.
  if (path.size() >= 2 && path[1] == L':' &&
      ((path[0] >= L'A' && path[0] <= L'Z') ||
       (path[0] >= L'a' && path[0] <= L'z'))) {
    return false;
  }
  if (path.size() >= 2 && path[0] == L'\\' && path[1] == L'\\') {
    return false;
  }
  if (path.find(L"://") != std::wstring::npos) {
    return true;
  }
  const size_t colon = path.find(L':');
  return colon != std::wstring::npos && colon > 1;
}

// A launch older than this never reported back (a handler hung inside
// ShellExecuteExW); the next confirm may launch again.
constexpr ULONGLONG kLaunchStaleMs = 15000;

struct LaunchDonePayload {
  uint64_t seq = 0;
  bool ok = false;
  HANDLE process = nullptr;
  ULONGLONG ms = 0;
};

// HOMEDECK_LAUNCH_SYNC=1 runs ShellExecuteExW on the UI thread as before
// M72. CI only: the launch smoke's control run shows the stall it removes.
bool LaunchSyncForTest() {
  wchar_t value[8] = {};
  const DWORD len =
      GetEnvironmentVariableW(L"HOMEDECK_LAUNCH_SYNC", value, ARRAYSIZE(value));
  return len == 1 && value[0] == L'1';
}

// CI-only: make a local process exit on the launch worker before its
// completion reaches the UI thread. Exercises an already-signaled handle.
bool LaunchWaitForExitForTest() {
  wchar_t value[8] = {};
  const DWORD len = GetEnvironmentVariableW(
      L"HOMEDECK_LAUNCH_WAIT_FOR_EXIT_TEST", value, ARRAYSIZE(value));
  return len == 1 && value[0] == L'1';
}

// HOMEDECK_LAUNCH_DELAY_MS=<n> (harness only, capped at 5 s) sleeps before
// ShellExecuteExW on whichever thread runs it: a protocol handler as slow
// as Steam's IPC on the Ally, which a plain HKCU command handler cannot
// reproduce (ShellExecuteExW returns once CreateProcess does).
DWORD LaunchDelayMs() {
  wchar_t value[16] = {};
  const DWORD len = GetEnvironmentVariableW(L"HOMEDECK_LAUNCH_DELAY_MS", value,
                                            ARRAYSIZE(value));
  if (len == 0 || len >= ARRAYSIZE(value)) {
    return 0;
  }
  const unsigned long ms = wcstoul(value, nullptr, 10);
  return ms > 5000 ? 0 : static_cast<DWORD>(ms);
}

// ShellExecuteExW on the calling thread (the launch worker), in its own STA.
// Protocol handlers (steam://) resolve and run Steam's IPC before this
// returns, about 1 s on the Ally — which is why it is off the UI thread.
LaunchDonePayload RunShellExecute(const std::wstring& path,
                                  const std::wstring& args,
                                  const std::wstring& cwd = std::wstring(),
                                  bool maximized = false,
                                  bool cwd_optional = false) {
  LaunchDonePayload out;
  const ULONGLONG start = GetTickCount64();
  if (const DWORD delay = LaunchDelayMs()) {
    Sleep(delay);
  }
  // M82: ShellExecuteExW starts a game even when lpDirectory does not
  // exist (CI saw the fixture run from the default folder). A missing
  // per-game working folder is a failed launch: ok=false, and Dart shows
  // the error. Checked here, on the launch worker, never on the UI thread.
  std::wstring dir = cwd;
  if (!dir.empty()) {
    const DWORD attrs = GetFileAttributesW(dir.c_str());
    if (attrs == INVALID_FILE_ATTRIBUTES ||
        (attrs & FILE_ATTRIBUTE_DIRECTORY) == 0) {
      if (!cwd_optional) {
        out.ok = false;
        out.ms = GetTickCount64() - start;
        return out;
      }
      dir.clear();
    }
  }
  // M82 Ally fix: an .exe with no (usable) folder starts in its own folder.
  // Before, lpDirectory was null and the game inherited HomeDeck's current
  // directory. A .lnk keeps null so the shell applies its "Start in"; a
  // URI has no folder.
  if (dir.empty() && !LooksLikeLaunchUri(path) && path.size() > 4 &&
      _wcsicmp(path.c_str() + path.size() - 4, L".exe") == 0) {
    const size_t slash = path.find_last_of(L"\\/");
    if (slash != std::wstring::npos && slash > 0) {
      dir = path.substr(0, slash);
      if (dir.size() == 2 && dir[1] == L':') {
        dir.push_back(L'\\');
      }
    }
  }
  const HRESULT init = CoInitializeEx(
      nullptr, COINIT_APARTMENTTHREADED | COINIT_DISABLE_OLE1DDE);
  SHELLEXECUTEINFOW info{};
  info.cbSize = sizeof(info);
  // SEE_MASK_NOCLOSEPROCESS yields hProcess for local .exe/.lnk when the
  // shell started a process we can wait on. Protocol handlers (steam://)
  // usually return null — and even when they do not, waiting on Steam's
  // helper is not a game session, so URIs never start a watch.
  // SEE_MASK_NOASYNC: this thread ends right after, so the shell must not
  // finish the activation asynchronously on it.
  info.fMask = SEE_MASK_NOCLOSEPROCESS | SEE_MASK_FLAG_NO_UI | SEE_MASK_NOASYNC;
  info.lpVerb = L"open";
  info.lpFile = path.c_str();
  info.lpParameters = args.empty() ? nullptr : args.c_str();
  // M82 Game settings: working folder (checked above) and "start
  // maximized" hint.
  info.lpDirectory = dir.empty() ? nullptr : dir.c_str();
  info.nShow = maximized ? SW_SHOWMAXIMIZED : SW_SHOWNORMAL;
  out.ok = ShellExecuteExW(&info) != FALSE;
  out.process = out.ok ? info.hProcess : nullptr;
  if (out.process != nullptr && !LooksLikeLaunchUri(path) &&
      LaunchWaitForExitForTest()) {
    const bool exited = WaitForSingleObject(out.process, 5000) == WAIT_OBJECT_0;
    AppendScanTrace(std::string("launch_test_wait_for_exit signaled=") +
                    (exited ? "true" : "false"));
  }
  if (SUCCEEDED(init)) {
    CoUninitialize();
  }
  out.ms = GetTickCount64() - start;
  return out;
}

HICON LoadFileIcon(const std::wstring& path, int size) {
  HICON large = nullptr;
  UINT extracted = PrivateExtractIconsW(path.c_str(), 0, size, size, &large,
                                        nullptr, 1, 0);
  if (extracted > 0 && large != nullptr) {
    return large;
  }

  HICON small_icon = nullptr;
  const UINT count =
      ExtractIconExW(path.c_str(), 0, &large, &small_icon, 1);
  if (small_icon != nullptr) {
    DestroyIcon(small_icon);
  }
  if (count > 0 && large != nullptr) {
    return large;
  }

  SHFILEINFOW info{};
  const DWORD_PTR result = SHGetFileInfoW(
      path.c_str(), 0, &info, sizeof(info), SHGFI_ICON | SHGFI_LARGEICON);
  if (result != 0 && info.hIcon != nullptr) {
    return info.hIcon;
  }
  return nullptr;
}

std::wstring ResolveShortcutTarget(const std::wstring& lnk_path) {
  Microsoft::WRL::ComPtr<IShellLinkW> link;
  HRESULT hr =
      CoCreateInstance(CLSID_ShellLink, nullptr, CLSCTX_INPROC_SERVER,
                       IID_PPV_ARGS(&link));
  if (FAILED(hr) || link == nullptr) {
    return std::wstring();
  }
  Microsoft::WRL::ComPtr<IPersistFile> persist;
  hr = link.As(&persist);
  if (FAILED(hr) || persist == nullptr) {
    return std::wstring();
  }
  hr = persist->Load(lnk_path.c_str(), STGM_READ);
  if (FAILED(hr)) {
    return std::wstring();
  }

  wchar_t icon_path[MAX_PATH] = {};
  int icon_index = 0;
  if (SUCCEEDED(link->GetIconLocation(icon_path, MAX_PATH, &icon_index)) &&
      icon_path[0] != L'\0') {
    return std::wstring(icon_path);
  }

  wchar_t target[MAX_PATH] = {};
  if (SUCCEEDED(link->GetPath(target, MAX_PATH, nullptr, SLGP_RAWPATH)) &&
      target[0] != L'\0') {
    return std::wstring(target);
  }
  return std::wstring();
}

// Launch-oriented resolve: GetPath first (not icon location), plus arguments.
bool ResolveShortcutLaunch(const std::wstring& lnk_path, std::wstring* target,
                           std::wstring* arguments,
                           std::wstring* working_dir = nullptr) {
  if (target == nullptr || arguments == nullptr) {
    return false;
  }
  target->clear();
  arguments->clear();
  Microsoft::WRL::ComPtr<IShellLinkW> link;
  HRESULT hr =
      CoCreateInstance(CLSID_ShellLink, nullptr, CLSCTX_INPROC_SERVER,
                       IID_PPV_ARGS(&link));
  if (FAILED(hr) || link == nullptr) {
    return false;
  }
  Microsoft::WRL::ComPtr<IPersistFile> persist;
  hr = link.As(&persist);
  if (FAILED(hr) || persist == nullptr) {
    return false;
  }
  hr = persist->Load(lnk_path.c_str(), STGM_READ);
  if (FAILED(hr)) {
    return false;
  }

  wchar_t path_buf[32768] = {};
  if (SUCCEEDED(link->GetPath(path_buf, ARRAYSIZE(path_buf), nullptr,
                              SLGP_RAWPATH)) &&
      path_buf[0] != L'\0') {
    *target = path_buf;
  }

  wchar_t args_buf[32768] = {};
  if (SUCCEEDED(link->GetArguments(args_buf, ARRAYSIZE(args_buf))) &&
      args_buf[0] != L'\0') {
    *arguments = args_buf;
  }
  if (working_dir != nullptr) {
    // M82 Ally fix: the shortcut's "Start in" folder (env vars expanded).
    working_dir->clear();
    wchar_t dir_buf[MAX_PATH * 4] = {};
    if (SUCCEEDED(link->GetWorkingDirectory(dir_buf, ARRAYSIZE(dir_buf))) &&
        dir_buf[0] != L'\0') {
      wchar_t expanded[MAX_PATH * 4] = {};
      const DWORD n =
          ExpandEnvironmentStringsW(dir_buf, expanded, ARRAYSIZE(expanded));
      *working_dir = (n > 0 && n <= ARRAYSIZE(expanded)) ? expanded : dir_buf;
    }
  }
  return !target->empty() || !arguments->empty();
}

bool HiconToBgra(HICON icon, int size, std::vector<uint8_t>* out_bgra) {
  BITMAPINFO bmi{};
  bmi.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
  bmi.bmiHeader.biWidth = size;
  bmi.bmiHeader.biHeight = -size;  // top-down
  bmi.bmiHeader.biPlanes = 1;
  bmi.bmiHeader.biBitCount = 32;
  bmi.bmiHeader.biCompression = BI_RGB;

  HDC screen = GetDC(nullptr);
  if (screen == nullptr) {
    return false;
  }
  void* bits = nullptr;
  HDC mem = CreateCompatibleDC(screen);
  HBITMAP dib =
      CreateDIBSection(mem, &bmi, DIB_RGB_COLORS, &bits, nullptr, 0);
  if (dib == nullptr || bits == nullptr) {
    if (mem != nullptr) {
      DeleteDC(mem);
    }
    ReleaseDC(nullptr, screen);
    return false;
  }

  HGDIOBJ old = SelectObject(mem, dib);
  const size_t byte_count = static_cast<size_t>(size) * size * 4;
  std::memset(bits, 0, byte_count);
  const BOOL drawn =
      DrawIconEx(mem, 0, 0, icon, size, size, 0, nullptr, DI_NORMAL);
  SelectObject(mem, old);

  bool ok = false;
  if (drawn) {
    out_bgra->assign(static_cast<uint8_t*>(bits),
                     static_cast<uint8_t*>(bits) + byte_count);
    ok = true;
  }

  DeleteObject(dib);
  DeleteDC(mem);
  ReleaseDC(nullptr, screen);
  return ok;
}

bool EncodePngWic(const std::vector<uint8_t>& bgra, int size,
                  std::vector<uint8_t>* out_png) {
  Microsoft::WRL::ComPtr<IWICImagingFactory> factory;
  HRESULT hr = CoCreateInstance(CLSID_WICImagingFactory, nullptr,
                                CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&factory));
  if (FAILED(hr) || factory == nullptr) {
    return false;
  }

  Microsoft::WRL::ComPtr<IWICBitmap> bitmap;
  hr = factory->CreateBitmapFromMemory(
      size, size, GUID_WICPixelFormat32bppBGRA,
      static_cast<UINT>(size * 4), static_cast<UINT>(bgra.size()),
      const_cast<BYTE*>(bgra.data()), &bitmap);
  if (FAILED(hr) || bitmap == nullptr) {
    return false;
  }

  Microsoft::WRL::ComPtr<IStream> stream;
  hr = CreateStreamOnHGlobal(nullptr, TRUE, &stream);
  if (FAILED(hr) || stream == nullptr) {
    return false;
  }

  Microsoft::WRL::ComPtr<IWICBitmapEncoder> encoder;
  hr = factory->CreateEncoder(GUID_ContainerFormatPng, nullptr, &encoder);
  if (FAILED(hr) || encoder == nullptr) {
    return false;
  }
  hr = encoder->Initialize(stream.Get(), WICBitmapEncoderNoCache);
  if (FAILED(hr)) {
    return false;
  }

  Microsoft::WRL::ComPtr<IWICBitmapFrameEncode> frame;
  Microsoft::WRL::ComPtr<IPropertyBag2> props;
  hr = encoder->CreateNewFrame(&frame, &props);
  if (FAILED(hr) || frame == nullptr) {
    return false;
  }
  hr = frame->Initialize(props.Get());
  if (FAILED(hr)) {
    return false;
  }
  hr = frame->SetSize(size, size);
  if (FAILED(hr)) {
    return false;
  }
  WICPixelFormatGUID format = GUID_WICPixelFormat32bppBGRA;
  hr = frame->SetPixelFormat(&format);
  if (FAILED(hr)) {
    return false;
  }
  hr = frame->WriteSource(bitmap.Get(), nullptr);
  if (FAILED(hr)) {
    return false;
  }
  hr = frame->Commit();
  if (FAILED(hr)) {
    return false;
  }
  hr = encoder->Commit();
  if (FAILED(hr)) {
    return false;
  }

  STATSTG stat{};
  hr = stream->Stat(&stat, STATFLAG_NONAME);
  if (FAILED(hr) || stat.cbSize.QuadPart <= 0 ||
      stat.cbSize.QuadPart > 16 * 1024 * 1024) {
    return false;
  }
  const size_t png_size = static_cast<size_t>(stat.cbSize.QuadPart);
  LARGE_INTEGER zero{};
  hr = stream->Seek(zero, STREAM_SEEK_SET, nullptr);
  if (FAILED(hr)) {
    return false;
  }
  out_png->resize(png_size);
  ULONG read = 0;
  hr = stream->Read(out_png->data(), static_cast<ULONG>(png_size), &read);
  return SUCCEEDED(hr) && read == png_size && !out_png->empty();
}

}  // namespace

HomedeckWin32* HomedeckWin32::instance_ = nullptr;

HomedeckWin32::~HomedeckWin32() {
  RemoveHook();
  PlaySoundW(nullptr, nullptr, 0);
  // Invalidate any in-flight WaitForSingleObject → PostMessage restore.
  watch_generation_.fetch_add(1);
  empty_rescan_watch_->stop.store(true);
  if (display_notify_ != nullptr) {
    UnregisterPowerSettingNotification(display_notify_);
    display_notify_ = nullptr;
  }
  if (instance_ == this) {
    instance_ = nullptr;
  }
}

void HomedeckWin32::Register(flutter::BinaryMessenger* messenger,
                             Win32Window* window) {
  window_ = window;
  instance_ = this;
  for (const auto& arg : GetCommandLineArguments()) {
    if (arg == kAutostartFlag) {
      autostart_launch_ = true;
    }
  }
  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger, kChannel, &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        const std::string& method = call.method_name();
        if (method == "setFullscreen") {
          bool fullscreen = false;
          if (const auto* args =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            auto it = args->find(flutter::EncodableValue("fullscreen"));
            if (it != args->end()) {
              if (const auto* flag = std::get_if<bool>(&it->second)) {
                fullscreen = *flag;
              }
            }
          }
          const bool ok = SetFullscreen(fullscreen);
          result->Success(flutter::EncodableValue(ok));
          return;
        }
        if (method == "launch") {
          std::string path;
          std::string args;
          if (const auto* map =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            auto path_it = map->find(flutter::EncodableValue("path"));
            if (path_it != map->end()) {
              if (const auto* value =
                      std::get_if<std::string>(&path_it->second)) {
                path = *value;
              }
            }
            auto args_it = map->find(flutter::EncodableValue("arguments"));
            if (args_it != map->end()) {
              if (const auto* list =
                      std::get_if<flutter::EncodableList>(&args_it->second)) {
                args = JoinArgs(*list);
              } else if (const auto* value =
                             std::get_if<std::string>(&args_it->second)) {
                args = *value;
              }
            }
          }
          std::string cwd;
          bool maximized = false;
          bool cwd_optional = false;
          if (const auto* map =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            auto cwd_it = map->find(flutter::EncodableValue("workingDirectory"));
            if (cwd_it != map->end()) {
              if (const auto* value =
                      std::get_if<std::string>(&cwd_it->second)) {
                cwd = *value;
              }
            }
            auto max_it = map->find(flutter::EncodableValue("maximized"));
            if (max_it != map->end()) {
              if (const auto* flag = std::get_if<bool>(&max_it->second)) {
                maximized = *flag;
              }
            }
            auto opt_it =
                map->find(flutter::EncodableValue("workingDirectoryOptional"));
            if (opt_it != map->end()) {
              if (const auto* flag = std::get_if<bool>(&opt_it->second)) {
                cwd_optional = *flag;
              }
            }
          }
          if (path.empty()) {
            result->Error("invalid_args", "launch requires path");
            return;
          }
          // One launch result per call, sent when the worker reports back.
          std::shared_ptr<flutter::MethodResult<flutter::EncodableValue>>
              shared_result(std::move(result));
          if (!Launch(
                  Utf8ToWide(path), Utf8ToWide(args),
                  [shared_result](bool ok) {
                    shared_result->Success(flutter::EncodableValue(ok));
                  },
                  "channel", Utf8ToWide(cwd), maximized, cwd_optional)) {
            shared_result->Error("launch_in_flight",
                                 "another launch has not returned yet");
          }
          return;
        }
        if (method == "resolveShortcut") {
          std::string path;
          if (const auto* map =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            auto path_it = map->find(flutter::EncodableValue("path"));
            if (path_it != map->end()) {
              if (const auto* value =
                      std::get_if<std::string>(&path_it->second)) {
                path = *value;
              }
            }
          }
          if (path.empty()) {
            result->Error("invalid_args", "resolveShortcut requires path");
            return;
          }
          std::wstring target;
          std::wstring arguments;
          std::wstring working_dir;
          if (!ResolveShortcutLaunch(Utf8ToWide(path), &target, &arguments,
                                     &working_dir)) {
            result->Success(flutter::EncodableValue());
            return;
          }
          flutter::EncodableMap out;
          if (!target.empty()) {
            out[flutter::EncodableValue("target")] =
                flutter::EncodableValue(Utf8FromUtf16(target.c_str()));
          }
          if (!arguments.empty()) {
            out[flutter::EncodableValue("arguments")] =
                flutter::EncodableValue(Utf8FromUtf16(arguments.c_str()));
          }
          if (!working_dir.empty()) {
            out[flutter::EncodableValue("workingDirectory")] =
                flutter::EncodableValue(Utf8FromUtf16(working_dir.c_str()));
          }
          result->Success(flutter::EncodableValue(out));
          return;
        }
        if (method == "playClick") {
          bool ok = false;
          if (const auto* map =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            auto hz_it = map->find(flutter::EncodableValue("hz"));
            auto wav_it = map->find(flutter::EncodableValue("wav"));
            const auto* hz = hz_it != map->end()
                                 ? std::get_if<int32_t>(&hz_it->second)
                                 : nullptr;
            const auto* wav =
                wav_it != map->end()
                    ? std::get_if<std::vector<uint8_t>>(&wav_it->second)
                    : nullptr;
            if (hz != nullptr && wav != nullptr && !wav->empty()) {
              // SND_ASYNC reads the buffer while playing, so it stays alive
              // in click_wavs_; a new click just replaces the current one.
              auto& buffer = click_wavs_[*hz];
              if (buffer.empty()) {
                buffer = *wav;
              }
              // A failure (no audio device) still reports true: the tick is
              // best-effort and must never fall back to the plugin path.
              PlaySoundW(reinterpret_cast<LPCWSTR>(buffer.data()), nullptr,
                         SND_MEMORY | SND_ASYNC | SND_NODEFAULT);
              ok = true;
            }
          }
          result->Success(flutter::EncodableValue(ok));
          return;
        }
        if (method == "setFocusedLaunch") {
          std::string path;
          std::string args;
          if (const auto* map =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            auto path_it = map->find(flutter::EncodableValue("path"));
            if (path_it != map->end()) {
              if (const auto* value =
                      std::get_if<std::string>(&path_it->second)) {
                path = *value;
              }
            }
            auto args_it = map->find(flutter::EncodableValue("arguments"));
            if (args_it != map->end()) {
              if (const auto* list =
                      std::get_if<flutter::EncodableList>(&args_it->second)) {
                args = JoinArgs(*list);
              } else if (const auto* value =
                             std::get_if<std::string>(&args_it->second)) {
                args = *value;
              }
            }
          }
          std::string cwd;
          bool maximized = false;
          bool cwd_optional = false;
          if (const auto* map =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            auto cwd_it = map->find(flutter::EncodableValue("workingDirectory"));
            if (cwd_it != map->end()) {
              if (const auto* value =
                      std::get_if<std::string>(&cwd_it->second)) {
                cwd = *value;
              }
            }
            auto max_it = map->find(flutter::EncodableValue("maximized"));
            if (max_it != map->end()) {
              if (const auto* flag = std::get_if<bool>(&max_it->second)) {
                maximized = *flag;
              }
            }
            auto opt_it =
                map->find(flutter::EncodableValue("workingDirectoryOptional"));
            if (opt_it != map->end()) {
              if (const auto* flag = std::get_if<bool>(&opt_it->second)) {
                cwd_optional = *flag;
              }
            }
          }
          SetFocusedLaunch(Utf8ToWide(path), Utf8ToWide(args),
                           Utf8ToWide(cwd), maximized, cwd_optional);
          result->Success(flutter::EncodableValue(true));
          return;
        }
        if (method == "setRemoveArmed") {
          bool armed = false;
          if (const auto* map =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            auto it = map->find(flutter::EncodableValue("armed"));
            if (it != map->end()) {
              if (const auto* flag = std::get_if<bool>(&it->second)) {
                armed = *flag;
              }
            }
          }
          SetRemoveArmed(armed);
          result->Success(flutter::EncodableValue(true));
          return;
        }
        if (method == "setFullscreenOnLaunch") {
          bool enabled = true;
          if (const auto* map =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            auto it = map->find(flutter::EncodableValue("enabled"));
            if (it != map->end()) {
              if (const auto* flag = std::get_if<bool>(&it->second)) {
                enabled = *flag;
              }
            }
          }
          SetFullscreenOnLaunch(enabled);
          result->Success(flutter::EncodableValue(true));
          return;
        }
        if (method == "setRestoreOnExit") {
          bool enabled = true;
          if (const auto* map =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            auto it = map->find(flutter::EncodableValue("enabled"));
            if (it != map->end()) {
              if (const auto* flag = std::get_if<bool>(&it->second)) {
                enabled = *flag;
              }
            }
          }
          SetRestoreOnExit(enabled);
          result->Success(flutter::EncodableValue(true));
          return;
        }
        if (method == "writeFile") {
          std::string path;
          std::vector<uint8_t> bytes;
          if (const auto* map =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            auto path_it = map->find(flutter::EncodableValue("path"));
            if (path_it != map->end()) {
              if (const auto* value =
                      std::get_if<std::string>(&path_it->second)) {
                path = *value;
              }
            }
            auto bytes_it = map->find(flutter::EncodableValue("bytes"));
            if (bytes_it != map->end()) {
              if (const auto* value =
                      std::get_if<std::vector<uint8_t>>(&bytes_it->second)) {
                bytes = *value;
              }
            }
          }
          if (path.empty() || bytes.empty()) {
            result->Error("invalid_args", "writeFile requires path and bytes");
            return;
          }
          const bool ok = WriteFileBytes(Utf8ToWide(path), bytes);
          result->Success(flutter::EncodableValue(ok));
          return;
        }
        if (method == "extractIcon") {
          std::string path;
          int size = kDefaultIconSize;
          if (const auto* map =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            auto path_it = map->find(flutter::EncodableValue("path"));
            if (path_it != map->end()) {
              if (const auto* value =
                      std::get_if<std::string>(&path_it->second)) {
                path = *value;
              }
            }
            auto size_it = map->find(flutter::EncodableValue("size"));
            if (size_it != map->end()) {
              if (const auto* size32 =
                      std::get_if<int32_t>(&size_it->second)) {
                size = *size32;
              } else if (const auto* size64 =
                             std::get_if<int64_t>(&size_it->second)) {
                size = static_cast<int>(*size64);
              }
            }
          }
          if (path.empty()) {
            result->Error("invalid_args", "extractIcon requires path");
            return;
          }
          if (size < 16) {
            size = 16;
          }
          if (size > 512) {
            size = 512;
          }
          HWND hwnd = window_ != nullptr ? window_->GetHandle() : nullptr;
          if (hwnd == nullptr) {
            // No HWND to marshal back — fail closed rather than block the pump.
            result->Success(flutter::EncodableValue());
            return;
          }
          // Run extract off the platform thread. Sync WIC/COM here deadlocked
          // Ally at f9b1d14 (message pump starved → writePng never ran).
          auto* payload = new IconDonePayload{
              std::shared_ptr<flutter::MethodResult<flutter::EncodableValue>>(
                  std::move(result)),
              std::nullopt};
          std::wstring wide = Utf8ToWide(path);
          std::thread([payload, wide = std::move(wide), size, hwnd]() mutable {
            payload->png = HomedeckWin32::ExtractIconPng(wide, size);
            if (!PostMessage(hwnd, WM_HOMEDECK_ICON_DONE, 0,
                             reinterpret_cast<LPARAM>(payload))) {
              // Window gone — drop the result so we do not leak forever.
              delete payload;
            }
          }).detach();
          return;
        }
        if (method == "isFullscreen") {
          result->Success(flutter::EncodableValue(fullscreen_));
          return;
        }
        // Dart menu-open / pin paths reclaim our HWND after brief non-elevated
        // FG steals (ToddlerDesk). Elevated AsHotplugCtrl typically ignores
        // SetForegroundWindow — owner-side, not a product kill target.
        // M78: who is in front, for the launch-return tracker: HomeDeck
        // itself, the shell / desktop / lock screen, or another process
        // (exe file name; Dart treats Steam's own windows as neutral).
        if (method == "foregroundProcess") {
          HWND foreground = GetForegroundWindow();
          flutter::EncodableMap map;
          map[flutter::EncodableValue("self")] =
              flutter::EncodableValue(IsOurForeground());
          map[flutter::EncodableValue("shell")] = flutter::EncodableValue(
              IsShellWindow(foreground) || IsLockScreenWindow(foreground));
          map[flutter::EncodableValue("exe")] =
              flutter::EncodableValue(Utf8FromUtf16(ProcessImageName(foreground).c_str()));
          result->Success(flutter::EncodableValue(map));
          return;
        }
        if (method == "isForeground") {
          result->Success(flutter::EncodableValue(IsOurForeground()));
          return;
        }
        if (method == "bringToForeground") {
          BringHomeDeckToForeground();
          result->Success(flutter::EncodableValue(IsOurForeground()));
          return;
        }
        if (method == "setEmptyRescanPeer") {
          bool visible = false;
          if (const auto* args =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            auto it = args->find(flutter::EncodableValue("visible"));
            if (it != args->end()) {
              if (const auto* flag = std::get_if<bool>(&it->second)) {
                visible = *flag;
              }
            }
          }
          SetEmptyRescanPeer(visible);
          result->Success(flutter::EncodableValue(true));
          return;
        }
        if (method == "emptyRescanAck") {
          int64_t seq = 0;
          if (const auto* v32 = std::get_if<int32_t>(call.arguments())) {
            seq = *v32;
          } else if (const auto* v64 =
                         std::get_if<int64_t>(call.arguments())) {
            seq = *v64;
          }
          HandleEmptyRescanAck(seq, "channel");
          result->Success(flutter::EncodableValue(true));
          return;
        }
        if (method == "setLibraryRescanningPeer") {
          bool visible = false;
          if (const auto* args =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            auto it = args->find(flutter::EncodableValue("visible"));
            if (it != args->end()) {
              if (const auto* flag = std::get_if<bool>(&it->second)) {
                visible = *flag;
              }
            }
          }
          SetLibraryRescanningPeer(visible);
          result->Success(flutter::EncodableValue(true));
          return;
        }
        if (method == "setModalDialog") {
          // M81: a Dart-opened modal dialog (file_selector folder picker).
          // Same gate as M61 classic Open: the keyboard hook passes every
          // key through and the force-wake drain pauses until it closes.
          bool open = false;
          if (const auto* flag = std::get_if<bool>(call.arguments())) {
            open = *flag;
          }
          picking_file_ = open;
          result->Success(flutter::EncodableValue(true));
          return;
        }
        if (method == "setSetupPeers" || method == "setRunSetupPeer") {
          std::string status;
          bool back = false;
          bool skip = false;
          bool next = false;
          bool look = false;
          bool rom = false;
          bool visible = false;
          std::string browse;
          if (const auto* args =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            auto read_flag = [args](const char* key, bool* out) {
              auto it = args->find(flutter::EncodableValue(key));
              if (it != args->end()) {
                if (const auto* flag = std::get_if<bool>(&it->second)) {
                  *out = *flag;
                }
              }
            };
            read_flag("back", &back);
            read_flag("skip", &skip);
            read_flag("next", &next);
            read_flag("visible", &visible);
            read_flag("look", &look);
            read_flag("rom", &rom);
            auto it = args->find(flutter::EncodableValue("status"));
            if (it != args->end()) {
              if (const auto* value = std::get_if<std::string>(&it->second)) {
                status = *value;
              }
            }
            auto browse_it = args->find(flutter::EncodableValue("browse"));
            if (browse_it != args->end()) {
              if (const auto* value =
                      std::get_if<std::string>(&browse_it->second)) {
                browse = *value;
              }
            }
          }
          if (method == "setSetupPeers") {
            SetSetupPeers(Utf8ToWide(status), back, skip, next, look, rom,
                          Utf8ToWide(browse));
          } else {
            SetRunSetupPeer(visible);
          }
          result->Success(flutter::EncodableValue(true));
          return;
        }
        if (method == "setAutostart") {
          bool enabled = false;
          std::string command;
          if (const auto* args =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            auto it = args->find(flutter::EncodableValue("enabled"));
            if (it != args->end()) {
              if (const auto* flag = std::get_if<bool>(&it->second)) {
                enabled = *flag;
              }
            }
            auto cmd_it = args->find(flutter::EncodableValue("command"));
            if (cmd_it != args->end()) {
              if (const auto* value =
                      std::get_if<std::string>(&cmd_it->second)) {
                command = *value;
              }
            }
          }
          const bool ok = SetAutostart(enabled, Utf8ToWide(command));
          result->Success(flutter::EncodableValue(ok));
          return;
        }
        if (method == "setSettingsPeers") {
          bool settings_open = false;
          bool autostart = false;
          if (const auto* args =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            auto open_it = args->find(flutter::EncodableValue("settingsOpen"));
            if (open_it != args->end()) {
              if (const auto* flag = std::get_if<bool>(&open_it->second)) {
                settings_open = *flag;
              }
            }
            auto auto_it = args->find(flutter::EncodableValue("autostart"));
            if (auto_it != args->end()) {
              if (const auto* flag = std::get_if<bool>(&auto_it->second)) {
                autostart = *flag;
              }
            }
          }
          SetSettingsPeers(settings_open, autostart);
          result->Success(flutter::EncodableValue(true));
          return;
        }
        if (method == "setLibraryPeers") {
          bool library_tab = false;
          std::string open_folder;
          std::string folder_status;
          if (const auto* args =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            auto tab_it = args->find(flutter::EncodableValue("libraryTab"));
            if (tab_it != args->end()) {
              if (const auto* flag = std::get_if<bool>(&tab_it->second)) {
                library_tab = *flag;
              }
            }
            auto open_it = args->find(flutter::EncodableValue("openFolder"));
            if (open_it != args->end()) {
              if (const auto* value =
                      std::get_if<std::string>(&open_it->second)) {
                open_folder = *value;
              }
            }
            auto status_it =
                args->find(flutter::EncodableValue("folderStatus"));
            if (status_it != args->end()) {
              if (const auto* value =
                      std::get_if<std::string>(&status_it->second)) {
                folder_status = *value;
              }
            }
          }
          SetLibraryPeers(library_tab, Utf8ToWide(open_folder),
                          Utf8ToWide(folder_status));
          result->Success(flutter::EncodableValue(true));
          return;
        }
        if (method == "setGameSettingsPeers") {
          std::string status;
          bool open_visible = false;
          bool typing = false;
          bool show_hidden_visible = false;
          bool show_hidden = false;
          int64_t seq = 0;
          if (const auto* args =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            auto it = args->find(flutter::EncodableValue("status"));
            if (it != args->end()) {
              if (const auto* value = std::get_if<std::string>(&it->second)) {
                status = *value;
              }
            }
            const auto flag = [args](const char* key) {
              auto found = args->find(flutter::EncodableValue(key));
              if (found == args->end()) {
                return false;
              }
              const auto* value = std::get_if<bool>(&found->second);
              return value != nullptr && *value;
            };
            open_visible = flag("openVisible");
            typing = flag("typing");
            show_hidden_visible = flag("showHiddenVisible");
            show_hidden = flag("showHidden");
            auto seq_it = args->find(flutter::EncodableValue("seq"));
            if (seq_it != args->end()) {
              if (const auto* v32 = std::get_if<int32_t>(&seq_it->second)) {
                seq = *v32;
              } else if (const auto* v64 =
                             std::get_if<int64_t>(&seq_it->second)) {
                seq = *v64;
              }
            }
          }
          SetGameSettingsPeers(seq, Utf8ToWide(status), open_visible, typing,
                               show_hidden_visible, show_hidden);
          result->Success(flutter::EncodableValue(true));
          return;
        }
        if (method == "setAchievementNotifyPeer") {
          std::string status;
          int64_t seq = 0;
          if (const auto* args =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            auto it = args->find(flutter::EncodableValue("status"));
            if (it != args->end()) {
              if (const auto* value = std::get_if<std::string>(&it->second)) {
                status = *value;
              }
            }
            auto seq_it = args->find(flutter::EncodableValue("seq"));
            if (seq_it != args->end()) {
              if (const auto* v32 = std::get_if<int32_t>(&seq_it->second)) {
                seq = *v32;
              } else if (const auto* v64 =
                             std::get_if<int64_t>(&seq_it->second)) {
                seq = *v64;
              }
            }
          }
          SetAchievementNotifyPeer(seq, Utf8ToWide(status));
          result->Success(flutter::EncodableValue(true));
          return;
        }
        if (method == "setDockRevealPeer") {
          bool visible = false;
          int64_t seq = 0;
          if (const auto* args =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            auto it = args->find(flutter::EncodableValue("visible"));
            if (it != args->end()) {
              if (const auto* flag = std::get_if<bool>(&it->second)) {
                visible = *flag;
              }
            }
            auto seq_it = args->find(flutter::EncodableValue("seq"));
            if (seq_it != args->end()) {
              if (const auto* v32 = std::get_if<int32_t>(&seq_it->second)) {
                seq = *v32;
              } else if (const auto* v64 =
                             std::get_if<int64_t>(&seq_it->second)) {
                seq = *v64;
              }
            }
          }
          SetDockRevealPeer(seq, visible);
          result->Success(flutter::EncodableValue(true));
          return;
        }
        if (method == "setStartPagePeers") {
          bool row_visible = false;
          std::string row_name;
          std::string status;
          int64_t seq = 0;
          if (const auto* args =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            const auto text = [args](const char* key) {
              auto found = args->find(flutter::EncodableValue(key));
              if (found == args->end()) {
                return std::string();
              }
              const auto* value = std::get_if<std::string>(&found->second);
              return value == nullptr ? std::string() : *value;
            };
            row_name = text("rowName");
            status = text("status");
            auto it = args->find(flutter::EncodableValue("rowVisible"));
            if (it != args->end()) {
              if (const auto* flag = std::get_if<bool>(&it->second)) {
                row_visible = *flag;
              }
            }
            auto seq_it = args->find(flutter::EncodableValue("seq"));
            if (seq_it != args->end()) {
              if (const auto* v32 = std::get_if<int32_t>(&seq_it->second)) {
                seq = *v32;
              } else if (const auto* v64 =
                             std::get_if<int64_t>(&seq_it->second)) {
                seq = *v64;
              }
            }
          }
          SetStartPagePeers(seq, row_visible, Utf8ToWide(row_name),
                            Utf8ToWide(status));
          result->Success(flutter::EncodableValue(true));
          return;
        }
        if (method == "setHomeMusicPeers") {
          bool row_visible = false;
          std::string row_name;
          std::string status;
          int64_t seq = 0;
          if (const auto* args =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            const auto text = [args](const char* key) {
              auto found = args->find(flutter::EncodableValue(key));
              if (found == args->end()) {
                return std::string();
              }
              const auto* value = std::get_if<std::string>(&found->second);
              return value == nullptr ? std::string() : *value;
            };
            row_name = text("rowName");
            status = text("status");
            auto it = args->find(flutter::EncodableValue("rowVisible"));
            if (it != args->end()) {
              if (const auto* flag = std::get_if<bool>(&it->second)) {
                row_visible = *flag;
              }
            }
            auto seq_it = args->find(flutter::EncodableValue("seq"));
            if (seq_it != args->end()) {
              if (const auto* v32 = std::get_if<int32_t>(&seq_it->second)) {
                seq = *v32;
              } else if (const auto* v64 =
                             std::get_if<int64_t>(&seq_it->second)) {
                seq = *v64;
              }
            }
          }
          SetHomeMusicPeers(seq, row_visible, Utf8ToWide(row_name),
                            Utf8ToWide(status));
          result->Success(flutter::EncodableValue(true));
          return;
        }
        if (method == "setSwapButtonsPeers") {
          bool row_visible = false;
          std::string row_name;
          std::string status;
          int64_t seq = 0;
          if (const auto* args =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            const auto text = [args](const char* key) {
              auto found = args->find(flutter::EncodableValue(key));
              if (found == args->end()) {
                return std::string();
              }
              const auto* value = std::get_if<std::string>(&found->second);
              return value == nullptr ? std::string() : *value;
            };
            row_name = text("rowName");
            status = text("status");
            auto it = args->find(flutter::EncodableValue("rowVisible"));
            if (it != args->end()) {
              if (const auto* flag = std::get_if<bool>(&it->second)) {
                row_visible = *flag;
              }
            }
            auto seq_it = args->find(flutter::EncodableValue("seq"));
            if (seq_it != args->end()) {
              if (const auto* v32 = std::get_if<int32_t>(&seq_it->second)) {
                seq = *v32;
              } else if (const auto* v64 =
                             std::get_if<int64_t>(&seq_it->second)) {
                seq = *v64;
              }
            }
          }
          SetSwapButtonsPeers(seq, row_visible, Utf8ToWide(row_name),
                              Utf8ToWide(status));
          result->Success(flutter::EncodableValue(true));
          return;
        }
        if (method == "setRightStickPeers") {
          bool row_visible = false;
          std::string row_name;
          std::string status;
          int64_t seq = 0;
          if (const auto* args =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            const auto text = [args](const char* key) {
              auto found = args->find(flutter::EncodableValue(key));
              if (found == args->end()) {
                return std::string();
              }
              const auto* value = std::get_if<std::string>(&found->second);
              return value == nullptr ? std::string() : *value;
            };
            row_name = text("rowName");
            status = text("status");
            auto it = args->find(flutter::EncodableValue("rowVisible"));
            if (it != args->end()) {
              if (const auto* flag = std::get_if<bool>(&it->second)) {
                row_visible = *flag;
              }
            }
            auto seq_it = args->find(flutter::EncodableValue("seq"));
            if (seq_it != args->end()) {
              if (const auto* v32 = std::get_if<int32_t>(&seq_it->second)) {
                seq = *v32;
              } else if (const auto* v64 =
                             std::get_if<int64_t>(&seq_it->second)) {
                seq = *v64;
              }
            }
          }
          SetRightStickPeers(seq, row_visible, Utf8ToWide(row_name),
                             Utf8ToWide(status));
          result->Success(flutter::EncodableValue(true));
          return;
        }
        if (method == "setMotionPeers") {
          bool row_visible = false;
          std::string transition_name;
          std::string heroes_name;
          std::string settle_name;
          std::string status;
          int64_t seq = 0;
          if (const auto* args =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            const auto text = [args](const char* key) {
              auto found = args->find(flutter::EncodableValue(key));
              if (found == args->end()) {
                return std::string();
              }
              const auto* value = std::get_if<std::string>(&found->second);
              return value == nullptr ? std::string() : *value;
            };
            transition_name = text("transitionName");
            heroes_name = text("heroesName");
            settle_name = text("settleName");
            status = text("status");
            auto it = args->find(flutter::EncodableValue("rowVisible"));
            if (it != args->end()) {
              if (const auto* flag = std::get_if<bool>(&it->second)) {
                row_visible = *flag;
              }
            }
            auto seq_it = args->find(flutter::EncodableValue("seq"));
            if (seq_it != args->end()) {
              if (const auto* v32 = std::get_if<int32_t>(&seq_it->second)) {
                seq = *v32;
              } else if (const auto* v64 =
                             std::get_if<int64_t>(&seq_it->second)) {
                seq = *v64;
              }
            }
          }
          SetMotionPeers(seq, row_visible, Utf8ToWide(transition_name),
                         Utf8ToWide(heroes_name), Utf8ToWide(settle_name),
                         Utf8ToWide(status));
          result->Success(flutter::EncodableValue(true));
          return;
        }
        if (method == "setRetroPeers") {
          bool row_visible = false;
          bool typing = false;
          std::string sign_in_name;
          std::string sign_out_name;
          std::string status;
          int64_t seq = 0;
          if (const auto* args =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            const auto text = [args](const char* key) {
              auto found = args->find(flutter::EncodableValue(key));
              if (found == args->end()) {
                return std::string();
              }
              const auto* value = std::get_if<std::string>(&found->second);
              return value == nullptr ? std::string() : *value;
            };
            const auto flag = [args](const char* key) {
              auto found = args->find(flutter::EncodableValue(key));
              if (found == args->end()) {
                return false;
              }
              const auto* value = std::get_if<bool>(&found->second);
              return value != nullptr && *value;
            };
            sign_in_name = text("signInName");
            sign_out_name = text("signOutName");
            status = text("status");
            row_visible = flag("rowVisible");
            typing = flag("typing");
            auto seq_it = args->find(flutter::EncodableValue("seq"));
            if (seq_it != args->end()) {
              if (const auto* v32 = std::get_if<int32_t>(&seq_it->second)) {
                seq = *v32;
              } else if (const auto* v64 =
                             std::get_if<int64_t>(&seq_it->second)) {
                seq = *v64;
              }
            }
          }
          SetRetroPeers(seq, row_visible, Utf8ToWide(sign_in_name),
                        Utf8ToWide(sign_out_name), Utf8ToWide(status), typing);
          result->Success(flutter::EncodableValue(true));
          return;
        }
        if (method == "setDisplayPeers") {
          bool row_visible = false;
          std::string hints_name;
          std::string status_name;
          std::string status;
          std::string geometry;
          int64_t seq = 0;
          if (const auto* args =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            const auto text = [args](const char* key) {
              auto found = args->find(flutter::EncodableValue(key));
              if (found == args->end()) {
                return std::string();
              }
              const auto* value = std::get_if<std::string>(&found->second);
              return value == nullptr ? std::string() : *value;
            };
            hints_name = text("hintsName");
            status_name = text("statusName");
            status = text("status");
            geometry = text("geometry");
            auto it = args->find(flutter::EncodableValue("rowVisible"));
            if (it != args->end()) {
              if (const auto* flag = std::get_if<bool>(&it->second)) {
                row_visible = *flag;
              }
            }
            auto seq_it = args->find(flutter::EncodableValue("seq"));
            if (seq_it != args->end()) {
              if (const auto* v32 = std::get_if<int32_t>(&seq_it->second)) {
                seq = *v32;
              } else if (const auto* v64 =
                             std::get_if<int64_t>(&seq_it->second)) {
                seq = *v64;
              }
            }
          }
          SetDisplayPeers(seq, row_visible, Utf8ToWide(hints_name),
                          Utf8ToWide(status_name), Utf8ToWide(status),
                          Utf8ToWide(geometry));
          result->Success(flutter::EncodableValue(true));
          return;
        }
        if (method == "setAutoArtPeers") {
          bool row_visible = false;
          std::string toggle_name;
          std::string run_name;
          std::string status;
          int64_t seq = 0;
          if (const auto* args =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            const auto text = [args](const char* key) {
              auto found = args->find(flutter::EncodableValue(key));
              if (found == args->end()) {
                return std::string();
              }
              const auto* value = std::get_if<std::string>(&found->second);
              return value == nullptr ? std::string() : *value;
            };
            toggle_name = text("toggleName");
            run_name = text("runName");
            status = text("status");
            auto it = args->find(flutter::EncodableValue("rowVisible"));
            if (it != args->end()) {
              if (const auto* flag = std::get_if<bool>(&it->second)) {
                row_visible = *flag;
              }
            }
            auto seq_it = args->find(flutter::EncodableValue("seq"));
            if (seq_it != args->end()) {
              if (const auto* v32 = std::get_if<int32_t>(&seq_it->second)) {
                seq = *v32;
              } else if (const auto* v64 =
                             std::get_if<int64_t>(&seq_it->second)) {
                seq = *v64;
              }
            }
          }
          SetAutoArtPeers(seq, row_visible, Utf8ToWide(toggle_name),
                          Utf8ToWide(run_name), Utf8ToWide(status));
          result->Success(flutter::EncodableValue(true));
          return;
        }
        if (method == "setCustomMusicPeers") {
          bool row_visible = false;
          bool picker_open = false;
          std::string row_name;
          std::string status;
          int64_t seq = 0;
          if (const auto* args =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            const auto text = [args](const char* key) {
              auto found = args->find(flutter::EncodableValue(key));
              if (found == args->end()) {
                return std::string();
              }
              const auto* value = std::get_if<std::string>(&found->second);
              return value == nullptr ? std::string() : *value;
            };
            const auto flag = [args](const char* key) {
              auto found = args->find(flutter::EncodableValue(key));
              if (found == args->end()) {
                return false;
              }
              const auto* value = std::get_if<bool>(&found->second);
              return value != nullptr && *value;
            };
            row_name = text("rowName");
            status = text("status");
            row_visible = flag("rowVisible");
            picker_open = flag("pickerOpen");
            auto seq_it = args->find(flutter::EncodableValue("seq"));
            if (seq_it != args->end()) {
              if (const auto* v32 = std::get_if<int32_t>(&seq_it->second)) {
                seq = *v32;
              } else if (const auto* v64 =
                             std::get_if<int64_t>(&seq_it->second)) {
                seq = *v64;
              }
            }
          }
          SetCustomMusicPeers(seq, row_visible, Utf8ToWide(row_name),
                              Utf8ToWide(status), picker_open);
          result->Success(flutter::EncodableValue(true));
          return;
        }
        if (method == "setRomFolderPeers") {
          bool add_visible = false;
          bool browse_open = false;
          std::string remove_name;
          std::string status;
          int64_t seq = 0;
          if (const auto* args =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            const auto text = [args](const char* key) {
              auto found = args->find(flutter::EncodableValue(key));
              if (found == args->end()) {
                return std::string();
              }
              const auto* value = std::get_if<std::string>(&found->second);
              return value == nullptr ? std::string() : *value;
            };
            const auto flag = [args](const char* key) {
              auto found = args->find(flutter::EncodableValue(key));
              if (found == args->end()) {
                return false;
              }
              const auto* value = std::get_if<bool>(&found->second);
              return value != nullptr && *value;
            };
            remove_name = text("removeName");
            status = text("status");
            add_visible = flag("addVisible");
            browse_open = flag("browseOpen");
            auto seq_it = args->find(flutter::EncodableValue("seq"));
            if (seq_it != args->end()) {
              if (const auto* v32 = std::get_if<int32_t>(&seq_it->second)) {
                seq = *v32;
              } else if (const auto* v64 =
                             std::get_if<int64_t>(&seq_it->second)) {
                seq = *v64;
              }
            }
          }
          SetRomFolderPeers(seq, add_visible, Utf8ToWide(remove_name),
                            Utf8ToWide(status), browse_open);
          result->Success(flutter::EncodableValue(true));
          return;
        }
        if (method == "setCollectionHomePeers") {
          std::string status;
          int64_t seq = 0;
          bool pin = false;
          bool unpin = false;
          bool open = false;
          bool reorder = false;
          bool reordering = false;
          if (const auto* args =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            auto it = args->find(flutter::EncodableValue("status"));
            if (it != args->end()) {
              if (const auto* value = std::get_if<std::string>(&it->second)) {
                status = *value;
              }
            }
            const auto flag = [args](const char* key) {
              auto found = args->find(flutter::EncodableValue(key));
              if (found == args->end()) {
                return false;
              }
              const auto* value = std::get_if<bool>(&found->second);
              return value != nullptr && *value;
            };
            pin = flag("pin");
            unpin = flag("unpin");
            open = flag("open");
            reorder = flag("reorder");
            reordering = flag("reordering");
            auto seq_it = args->find(flutter::EncodableValue("seq"));
            if (seq_it != args->end()) {
              if (const auto* v32 = std::get_if<int32_t>(&seq_it->second)) {
                seq = *v32;
              } else if (const auto* v64 =
                             std::get_if<int64_t>(&seq_it->second)) {
                seq = *v64;
              }
            }
          }
          SetCollectionHomePeers(seq, Utf8ToWide(status), pin, unpin, open,
                                 reorder, reordering);
          result->Success(flutter::EncodableValue(true));
          return;
        }
        if (method == "setNotificationsPeers") {
          std::string status;
          bool open_visible = false;
          bool panel_open = false;
          bool row_focused = false;
          int64_t seq = 0;
          if (const auto* args =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            auto it = args->find(flutter::EncodableValue("status"));
            if (it != args->end()) {
              if (const auto* value = std::get_if<std::string>(&it->second)) {
                status = *value;
              }
            }
            const auto flag = [args](const char* key) {
              auto found = args->find(flutter::EncodableValue(key));
              if (found == args->end()) {
                return false;
              }
              const auto* value = std::get_if<bool>(&found->second);
              return value != nullptr && *value;
            };
            open_visible = flag("openVisible");
            panel_open = flag("panelOpen");
            row_focused = flag("rowFocused");
            auto seq_it = args->find(flutter::EncodableValue("seq"));
            if (seq_it != args->end()) {
              if (const auto* v32 = std::get_if<int32_t>(&seq_it->second)) {
                seq = *v32;
              } else if (const auto* v64 =
                             std::get_if<int64_t>(&seq_it->second)) {
                seq = *v64;
              }
            }
          }
          SetNotificationsPeers(seq, Utf8ToWide(status), open_visible,
                                panel_open, row_focused);
          result->Success(flutter::EncodableValue(true));
          return;
        }
        if (method == "setGameDetailPeers") {
          std::string status;
          bool open_visible = false;
          int64_t seq = 0;
          if (const auto* args =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            auto it = args->find(flutter::EncodableValue("status"));
            if (it != args->end()) {
              if (const auto* value = std::get_if<std::string>(&it->second)) {
                status = *value;
              }
            }
            auto open_it = args->find(flutter::EncodableValue("openVisible"));
            if (open_it != args->end()) {
              if (const auto* flag = std::get_if<bool>(&open_it->second)) {
                open_visible = *flag;
              }
            }
            auto seq_it = args->find(flutter::EncodableValue("seq"));
            if (seq_it != args->end()) {
              if (const auto* v32 = std::get_if<int32_t>(&seq_it->second)) {
                seq = *v32;
              } else if (const auto* v64 =
                             std::get_if<int64_t>(&seq_it->second)) {
                seq = *v64;
              }
            }
          }
          SetGameDetailPeers(seq, open_visible, Utf8ToWide(status));
          result->Success(flutter::EncodableValue(true));
          return;
        }
        if (method == "setSearchPeers") {
          std::string status;
          bool open_visible = false;
          int64_t seq = 0;
          if (const auto* args =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            auto it = args->find(flutter::EncodableValue("status"));
            if (it != args->end()) {
              if (const auto* value = std::get_if<std::string>(&it->second)) {
                status = *value;
              }
            }
            auto open_it = args->find(flutter::EncodableValue("openVisible"));
            if (open_it != args->end()) {
              if (const auto* flag = std::get_if<bool>(&open_it->second)) {
                open_visible = *flag;
              }
            }
            auto seq_it = args->find(flutter::EncodableValue("seq"));
            if (seq_it != args->end()) {
              if (const auto* v32 = std::get_if<int32_t>(&seq_it->second)) {
                seq = *v32;
              } else if (const auto* v64 =
                             std::get_if<int64_t>(&seq_it->second)) {
                seq = *v64;
              }
            }
          }
          bool recent_visible = false;
          if (const auto* args =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            auto recent_it =
                args->find(flutter::EncodableValue("recentVisible"));
            if (recent_it != args->end()) {
              if (const auto* flag = std::get_if<bool>(&recent_it->second)) {
                recent_visible = *flag;
              }
            }
          }
          bool filters_visible = false;
          bool filter_clear_visible = false;
          if (const auto* args =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            auto filters_it =
                args->find(flutter::EncodableValue("filtersVisible"));
            if (filters_it != args->end()) {
              if (const auto* flag = std::get_if<bool>(&filters_it->second)) {
                filters_visible = *flag;
              }
            }
            auto clear_it =
                args->find(flutter::EncodableValue("filterClearVisible"));
            if (clear_it != args->end()) {
              if (const auto* flag = std::get_if<bool>(&clear_it->second)) {
                filter_clear_visible = *flag;
              }
            }
          }
          SetSearchPeers(seq, open_visible, Utf8ToWide(status),
                         recent_visible, filters_visible,
                         filter_clear_visible);
          result->Success(flutter::EncodableValue(true));
          return;
        }
        if (method == "setCollectionPeers") {
          std::string status;
          bool add = false;
          bool create = false;
          bool overlay = false;
          bool manage = false;
          bool remove = false;
          bool typing = false;
          int64_t seq = 0;
          if (const auto* args =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            auto it = args->find(flutter::EncodableValue("status"));
            if (it != args->end()) {
              if (const auto* value = std::get_if<std::string>(&it->second)) {
                status = *value;
              }
            }
            const auto flag = [args](const char* key) {
              auto found = args->find(flutter::EncodableValue(key));
              if (found == args->end()) {
                return false;
              }
              const auto* value = std::get_if<bool>(&found->second);
              return value != nullptr && *value;
            };
            add = flag("add");
            create = flag("create");
            overlay = flag("overlay");
            manage = flag("manage");
            remove = flag("remove");
            typing = flag("typing");
            auto seq_it = args->find(flutter::EncodableValue("seq"));
            if (seq_it != args->end()) {
              if (const auto* v32 = std::get_if<int32_t>(&seq_it->second)) {
                seq = *v32;
              } else if (const auto* v64 =
                             std::get_if<int64_t>(&seq_it->second)) {
                seq = *v64;
              }
            }
          }
          SetCollectionPeers(seq, Utf8ToWide(status), add, create, overlay,
                             manage, remove, typing);
          result->Success(flutter::EncodableValue(true));
          return;
        }
        if (method == "setTileMenuPeer") {
          std::string status;
          int64_t seq = 0;
          if (const auto* args =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            auto it = args->find(flutter::EncodableValue("status"));
            if (it != args->end()) {
              if (const auto* value = std::get_if<std::string>(&it->second)) {
                status = *value;
              }
            }
            auto seq_it = args->find(flutter::EncodableValue("seq"));
            if (seq_it != args->end()) {
              if (const auto* v32 = std::get_if<int32_t>(&seq_it->second)) {
                seq = *v32;
              } else if (const auto* v64 =
                             std::get_if<int64_t>(&seq_it->second)) {
                seq = *v64;
              }
            }
          }
          SetTileMenuPeer(seq, Utf8ToWide(status));
          result->Success(flutter::EncodableValue(true));
          return;
        }
        if (method == "setHomeLayoutPeer") {
          std::string status;
          int64_t seq = 0;
          if (const auto* args =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            auto it = args->find(flutter::EncodableValue("status"));
            if (it != args->end()) {
              if (const auto* value = std::get_if<std::string>(&it->second)) {
                status = *value;
              }
            }
            auto seq_it = args->find(flutter::EncodableValue("seq"));
            if (seq_it != args->end()) {
              if (const auto* v32 = std::get_if<int32_t>(&seq_it->second)) {
                seq = *v32;
              } else if (const auto* v64 =
                             std::get_if<int64_t>(&seq_it->second)) {
                seq = *v64;
              }
            }
          }
          SetHomeLayoutPeer(seq, Utf8ToWide(status));
          result->Success(flutter::EncodableValue(true));
          return;
        }
        if (method == "setAppearancePeers") {
          std::string status;
          int64_t seq = 0;
          if (const auto* args =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            auto it = args->find(flutter::EncodableValue("status"));
            if (it != args->end()) {
              if (const auto* value = std::get_if<std::string>(&it->second)) {
                status = *value;
              }
            }
            auto seq_it = args->find(flutter::EncodableValue("seq"));
            if (seq_it != args->end()) {
              if (const auto* v32 = std::get_if<int32_t>(&seq_it->second)) {
                seq = *v32;
              } else if (const auto* v64 =
                             std::get_if<int64_t>(&seq_it->second)) {
                seq = *v64;
              }
            }
          }
          SetAppearancePeers(seq, Utf8ToWide(status));
          result->Success(flutter::EncodableValue(true));
          return;
        }
        if (method == "setGameArtPeer") {
          std::string status;
          int64_t seq = 0;
          if (const auto* args =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            auto it = args->find(flutter::EncodableValue("status"));
            if (it != args->end()) {
              if (const auto* value = std::get_if<std::string>(&it->second)) {
                status = *value;
              }
            }
            auto seq_it = args->find(flutter::EncodableValue("seq"));
            if (seq_it != args->end()) {
              if (const auto* v32 = std::get_if<int32_t>(&seq_it->second)) {
                seq = *v32;
              } else if (const auto* v64 =
                             std::get_if<int64_t>(&seq_it->second)) {
                seq = *v64;
              }
            }
          }
          SetGameArtPeer(seq, Utf8ToWide(status));
          result->Success(flutter::EncodableValue(true));
          return;
        }
        if (method == "setMusicStatePeer") {
          std::string status;
          int64_t seq = 0;
          if (const auto* args =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            auto it = args->find(flutter::EncodableValue("status"));
            if (it != args->end()) {
              if (const auto* value = std::get_if<std::string>(&it->second)) {
                status = *value;
              }
            }
            auto seq_it = args->find(flutter::EncodableValue("seq"));
            if (seq_it != args->end()) {
              if (const auto* v32 = std::get_if<int32_t>(&seq_it->second)) {
                seq = *v32;
              } else if (const auto* v64 =
                             std::get_if<int64_t>(&seq_it->second)) {
                seq = *v64;
              }
            }
          }
          SetMusicStatePeer(seq, Utf8ToWide(status));
          result->Success(flutter::EncodableValue(true));
          return;
        }
        if (method == "setMediaPeers") {
          std::string status;
          int64_t seq = 0;
          bool open_visible = false;
          bool typing = false;
          bool online = false;
          if (const auto* args = std::get_if<flutter::EncodableMap>(call.arguments())) {
            auto it = args->find(flutter::EncodableValue("status"));
            if (it != args->end()) if (const auto* v = std::get_if<std::string>(&it->second)) status = *v;
            it = args->find(flutter::EncodableValue("seq"));
            if (it != args->end()) {
              if (const auto* v32 = std::get_if<int32_t>(&it->second)) seq = *v32;
              else if (const auto* v64 = std::get_if<int64_t>(&it->second)) seq = *v64;
            }
            it = args->find(flutter::EncodableValue("openVisible"));
            if (it != args->end()) if (const auto* v = std::get_if<bool>(&it->second)) open_visible = *v;
            it = args->find(flutter::EncodableValue("typing"));
            if (it != args->end()) if (const auto* v = std::get_if<bool>(&it->second)) typing = *v;
            it = args->find(flutter::EncodableValue("online"));
            if (it != args->end()) if (const auto* v = std::get_if<bool>(&it->second)) online = *v;
          }
          SetMediaPeers(seq, open_visible, Utf8ToWide(status), typing, online);
          result->Success(flutter::EncodableValue(true));
          return;
        }
        if (method == "setHomeEditPeers") {
          std::string status;
          int64_t seq = 0;
          bool button_visible = false;
          bool editing = false;
          bool pages = false;
          if (const auto* args = std::get_if<flutter::EncodableMap>(call.arguments())) {
            auto it = args->find(flutter::EncodableValue("status"));
            if (it != args->end()) if (const auto* v = std::get_if<std::string>(&it->second)) status = *v;
            it = args->find(flutter::EncodableValue("seq"));
            if (it != args->end()) {
              if (const auto* v32 = std::get_if<int32_t>(&it->second)) seq = *v32;
              else if (const auto* v64 = std::get_if<int64_t>(&it->second)) seq = *v64;
            }
            it = args->find(flutter::EncodableValue("buttonVisible"));
            if (it != args->end()) if (const auto* v = std::get_if<bool>(&it->second)) button_visible = *v;
            it = args->find(flutter::EncodableValue("editing"));
            if (it != args->end()) if (const auto* v = std::get_if<bool>(&it->second)) editing = *v;
            it = args->find(flutter::EncodableValue("pages"));
            if (it != args->end()) if (const auto* v = std::get_if<bool>(&it->second)) pages = *v;
          }
          SetHomeEditPeers(seq, Utf8ToWide(status), button_visible, editing, pages);
          result->Success(flutter::EncodableValue(true));
          return;
        }
        if (method == "setAchievementsPeers") {
          std::string tab;
          std::string game;
          int64_t seq = 0;
          if (const auto* args =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            auto it = args->find(flutter::EncodableValue("tab"));
            if (it != args->end()) {
              if (const auto* v = std::get_if<std::string>(&it->second)) {
                tab = *v;
              }
            }
            it = args->find(flutter::EncodableValue("game"));
            if (it != args->end()) {
              if (const auto* v = std::get_if<std::string>(&it->second)) {
                game = *v;
              }
            }
            it = args->find(flutter::EncodableValue("seq"));
            if (it != args->end()) {
              if (const auto* v32 = std::get_if<int32_t>(&it->second)) {
                seq = *v32;
              } else if (const auto* v64 =
                             std::get_if<int64_t>(&it->second)) {
                seq = *v64;
              }
            }
          }
          SetAchievementsPeers(seq, Utf8ToWide(tab), Utf8ToWide(game));
          result->Success(flutter::EncodableValue(true));
          return;
        }
        if (method == "setJumpBackPeers") {
          std::string status;
          int64_t count = 0;
          int64_t seq = 0;
          if (const auto* args =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            auto it = args->find(flutter::EncodableValue("status"));
            if (it != args->end()) {
              if (const auto* value = std::get_if<std::string>(&it->second)) {
                status = *value;
              }
            }
            auto count_it = args->find(flutter::EncodableValue("count"));
            if (count_it != args->end()) {
              if (const auto* v32 = std::get_if<int32_t>(&count_it->second)) {
                count = *v32;
              } else if (const auto* v64 =
                             std::get_if<int64_t>(&count_it->second)) {
                count = *v64;
              }
            }
            auto seq_it = args->find(flutter::EncodableValue("seq"));
            if (seq_it != args->end()) {
              if (const auto* v32 = std::get_if<int32_t>(&seq_it->second)) {
                seq = *v32;
              } else if (const auto* v64 =
                             std::get_if<int64_t>(&seq_it->second)) {
                seq = *v64;
              }
            }
          }
          SetJumpBackPeers(seq, Utf8ToWide(status), static_cast<int>(count));
          result->Success(flutter::EncodableValue(true));
          return;
        }
        if (method == "setRecentsPeers") {
          std::string status;
          bool open_visible = false;
          bool drawer_open = false;
          int64_t seq = 0;
          if (const auto* args =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            auto it = args->find(flutter::EncodableValue("status"));
            if (it != args->end()) {
              if (const auto* value = std::get_if<std::string>(&it->second)) {
                status = *value;
              }
            }
            auto open_it = args->find(flutter::EncodableValue("openVisible"));
            if (open_it != args->end()) {
              if (const auto* flag = std::get_if<bool>(&open_it->second)) {
                open_visible = *flag;
              }
            }
            auto drawer_it = args->find(flutter::EncodableValue("drawerOpen"));
            if (drawer_it != args->end()) {
              if (const auto* flag = std::get_if<bool>(&drawer_it->second)) {
                drawer_open = *flag;
              }
            }
            auto seq_it = args->find(flutter::EncodableValue("seq"));
            if (seq_it != args->end()) {
              if (const auto* v32 = std::get_if<int32_t>(&seq_it->second)) {
                seq = *v32;
              } else if (const auto* v64 =
                             std::get_if<int64_t>(&seq_it->second)) {
                seq = *v64;
              }
            }
          }
          SetRecentsPeers(seq, open_visible, Utf8ToWide(status), drawer_open);
          result->Success(flutter::EncodableValue(true));
          return;
        }
        if (method == "pickOpenFile") {
          // Ally Phase2: file_selector IFileDialog never produced a
          // FindWindow-able "Open" after SendKeys a → apps=[] / no tile PNG.
          // Classic GetOpenFileName is #32770 titled "Open".
          std::string label = "Windows apps";
          std::string extensions = "exe,lnk";
          std::string ok_label = "Add to HomeDeck";
          if (const auto* map =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            auto label_it = map->find(flutter::EncodableValue("label"));
            if (label_it != map->end()) {
              if (const auto* label_val =
                      std::get_if<std::string>(&label_it->second)) {
                label = *label_val;
              }
            }
            auto ext_it = map->find(flutter::EncodableValue("extensions"));
            if (ext_it != map->end()) {
              if (const auto* ext_str =
                      std::get_if<std::string>(&ext_it->second)) {
                extensions = *ext_str;
              } else if (const auto* list = std::get_if<flutter::EncodableList>(
                             &ext_it->second)) {
                extensions.clear();
                for (const auto& entry : *list) {
                  if (const auto* ext_item = std::get_if<std::string>(&entry)) {
                    if (!extensions.empty()) {
                      extensions.push_back(',');
                    }
                    extensions.append(*ext_item);
                  }
                }
              }
            }
            auto ok_it =
                map->find(flutter::EncodableValue("confirmButtonText"));
            if (ok_it != map->end()) {
              if (const auto* ok_val =
                      std::get_if<std::string>(&ok_it->second)) {
                ok_label = *ok_val;
              }
            }
          }
          const std::wstring path =
              PickOpenFile(Utf8ToWide(label), Utf8ToWide(extensions),
                           Utf8ToWide(ok_label));
          if (path.empty()) {
            result->Success(flutter::EncodableValue());
          } else {
            result->Success(
                flutter::EncodableValue(Utf8FromUtf16(path.c_str())));
          }
          return;
        }
        if (method == "setPowerStatePeer") {
          std::string status;
          int64_t seq = 0;
          if (const auto* args =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            auto it = args->find(flutter::EncodableValue("status"));
            if (it != args->end()) {
              if (const auto* value = std::get_if<std::string>(&it->second)) {
                status = *value;
              }
            }
            auto seq_it = args->find(flutter::EncodableValue("seq"));
            if (seq_it != args->end()) {
              if (const auto* v32 = std::get_if<int32_t>(&seq_it->second)) {
                seq = *v32;
              } else if (const auto* v64 =
                             std::get_if<int64_t>(&seq_it->second)) {
                seq = *v64;
              }
            }
          }
          SetPowerStatePeer(seq, Utf8ToWide(status));
          result->Success(flutter::EncodableValue(true));
          return;
        }
        result->NotImplemented();
      });
  InstallHook();
  RegisterPowerNotifications();
  // Creating a native child may pump Flutter's task runner. Install the
  // channel handler first so initial Settings/empty-Home peer updates survive.
  trace_state_peer_.SetNameReader(NativeTraceStatus);
  trace_state_peer_.SetVisible(window_->GetHandle(), true, nullptr);
}

void HomedeckWin32::InstallHook() {
  if (keyboard_hook_ != nullptr) {
    return;
  }
  keyboard_hook_ = SetWindowsHookExW(WH_KEYBOARD_LL, LowLevelKeyboardProc,
                                     GetModuleHandle(nullptr), 0);
}

void HomedeckWin32::RemoveHook() {
  if (keyboard_hook_ != nullptr) {
    UnhookWindowsHookEx(keyboard_hook_);
    keyboard_hook_ = nullptr;
  }
}

bool HomedeckWin32::IsOurForeground() const {
  if (window_ == nullptr) {
    return false;
  }
  HWND hwnd = window_->GetHandle();
  if (hwnd == nullptr) {
    return false;
  }
  HWND foreground = GetForegroundWindow();
  if (foreground == nullptr) {
    return false;
  }
  if (foreground == hwnd || IsChild(hwnd, foreground)) {
    return true;
  }
  DWORD our_pid = 0;
  DWORD fg_pid = 0;
  GetWindowThreadProcessId(hwnd, &our_pid);
  GetWindowThreadProcessId(foreground, &fg_pid);
  return our_pid != 0 && our_pid == fg_pid;
}

bool HomedeckWin32::IsBareActionKey(DWORD vk) {
  return (vk >= 'A' && vk <= 'Z') || (vk >= '0' && vk <= '9') ||
         (vk >= VK_NUMPAD0 && vk <= VK_DIVIDE) || vk == VK_DELETE ||
         vk == VK_BACK || vk == VK_SPACE ||
         (vk >= VK_OEM_1 && vk <= VK_OEM_3) ||
         (vk >= VK_OEM_4 && vk <= VK_OEM_8) || vk == VK_OEM_102;
}

bool HomedeckWin32::ModifierHeld() {
  return (GetAsyncKeyState(VK_CONTROL) & 0x8000) != 0 ||
         (GetAsyncKeyState(VK_MENU) & 0x8000) != 0 ||
         (GetAsyncKeyState(VK_LWIN) & 0x8000) != 0 ||
         (GetAsyncKeyState(VK_RWIN) & 0x8000) != 0;
}

// MSVC is case-sensitive; workers keep typing modifierHeld. Keep both.
bool modifierHeld() { return HomedeckWin32::ModifierHeld(); }

LRESULT CALLBACK HomedeckWin32::LowLevelKeyboardProc(int n_code,
                                                     WPARAM w_param,
                                                     LPARAM l_param) {
  if (n_code == HC_ACTION && instance_ != nullptr &&
      (w_param == WM_KEYDOWN || w_param == WM_SYSKEYDOWN)) {
    const auto* info = reinterpret_cast<KBDLLHOOKSTRUCT*>(l_param);
    // While classic Open is up, let OFN own keys (Enter confirms the file);
    // do not ShellExecute a mirrored path (same PID looks "foreground").
    if (info != nullptr && !instance_->picking_file_) {
      // Ally M53: brief ToddlerDesk / non-elevated FG steals drop OEM_PLUS →
      // Customize Home / Manage Library and bare H pin. Soft-reclaim our HWND
      // only; elevated AsHotplugCtrl typically ignores SetForegroundWindow
      // (owner-side BLOCKED, not product FAIL). Do not touch ModifierHeld.
      if (!instance_->IsOurForeground() && !modifierHeld() &&
          (info->vkCode == VK_OEM_PLUS || info->vkCode == VK_ADD ||
           info->vkCode == 'H')) {
        instance_->BringHomeDeckToForeground();
      }
      if (!instance_->IsOurForeground()) {
        return CallNextHookEx(nullptr, n_code, w_param, l_param);
      }
      if (info->vkCode == VK_F11) {
        instance_->SetFullscreen(!instance_->IsFullscreen());
        return 1;
      }
      if (info->vkCode == VK_RETURN) {
        // Library remove confirm: Enter must confirm, not ShellExecute.
        // Post CONFIRM after any prior REMOVE so Dart sets pending first.
        if (instance_->RemoveArmed()) {
          HWND hwnd = instance_->window_ != nullptr
                          ? instance_->window_->GetHandle()
                          : nullptr;
          if (hwnd != nullptr) {
            PostMessageW(hwnd, WM_HOMEDECK_CONFIRM, 0, 0);
            return 1;
          }
        }
        if (instance_->HandleEnter(/*from_hook=*/true)) {
          return 1;
        }
        instance_->hook_enter_tick_ = GetTickCount();
        instance_->hook_enter_pending_ = true;
      }
      // M70: while Global Search is open, letters / digits / space /
      // Backspace type into it instead of the bare-key actions below
      // (s scans Steam, a opens Add, Backspace removes, …). Consumed so
      // Flutter does not see a second copy.
      // M80: any letter / digit of the active layout (OEM keys such as
      // Spanish ñ, Shift / Caps Lock / AltGr, dead keys) via
      // TranslateSearchKey; plain Ctrl / Alt chords fall through.
      if (instance_->TextEntryOpen() &&
          instance_->PostSearchKey(TranslateSearchKey(
              info->vkCode, info->scanCode,
              instance_->game_settings_typing_))) {
        return 1;
      }
      // M82 Ally: with the Game settings panel up (no text field), bare
      // action keys (`=` tile menu, `-` details, `s` / `p` scans, `a` Add,
      // Delete / Backspace remove, …) must not act on the screen behind
      // it. Arrows, Enter, Esc, F11 and Page keys still reach the panel.
      if (instance_->game_settings_open_ && !instance_->game_settings_typing_ &&
          !ModifierHeld() && IsBareActionKey(info->vkCode)) {
        AppendScanTrace("game_settings_key_blocked vk=" +
                        std::to_string(info->vkCode));
        return 1;
      }
      // Ally M9: Menu/Details Remove is not UIA-reachable. Bare Delete /
      // Backspace → unpin (Home) or Library remove confirm (same as
      // RemoveFocusedIntent). Arm + clear mirror before PostMessage so a
      // following Enter cannot ShellExecute before Dart handles REMOVE.
      if ((info->vkCode == VK_DELETE || info->vkCode == VK_BACK) &&
          !ModifierHeld()) {
        HWND hwnd = instance_->window_ != nullptr
                        ? instance_->window_->GetHandle()
                        : nullptr;
        if (hwnd != nullptr) {
          instance_->SetRemoveArmed(true);
          instance_->SetFocusedLaunch(L"", L"");
          PostMessageW(hwnd, WM_HOMEDECK_REMOVE, 0, 0);
          return 1;
        }
      }
      // Ally @1676362: SendKeys `a` never reached Flutter Shortcuts /
      // MethodChannel pickOpenFile → "Open dialog not found" / apps=[].
      // Post to the UI thread and consume so Shortcuts cannot double-open.
      if (info->vkCode == 'A' && !ModifierHeld()) {
        HWND hwnd = instance_->window_ != nullptr
                        ? instance_->window_->GetHandle()
                        : nullptr;
        if (hwnd != nullptr) {
          PostMessageW(hwnd, WM_HOMEDECK_ADD, 0, 0);
          return 1;
        }
      }
      // Ally M3: Settings overlay is not UIA-reachable. Bare SendKeys `s`
      // posts scanSteam (same discover → import as Settings → Scan Steam).
      if (info->vkCode == 'S' && !ModifierHeld()) {
        HWND hwnd = instance_->window_ != nullptr
                        ? instance_->window_->GetHandle()
                        : nullptr;
        if (hwnd != nullptr) {
          PostMessageW(hwnd, WM_HOMEDECK_SCAN_STEAM, 0, 0);
          return 1;
        }
      }
      // Ally M4: bare SendKeys `p` -> Start Menu Programs scan (Settings ->
      // Scan Start Menu) without Settings UIA. M stays move-mode in Dart.
      if (info->vkCode == 'P' && !ModifierHeld()) {
        HWND hwnd = instance_->window_ != nullptr
                        ? instance_->window_->GetHandle()
                        : nullptr;
        if (hwnd != nullptr) {
          PostMessageW(hwnd, WM_HOMEDECK_SCAN_START_MENU, 0, 0);
          return 1;
        }
      }
      // Ally M6: bare SendKeys `r` -> ROM-folder scan (Settings -> Scan ROM
      // folder) without Settings UIA.
      if (info->vkCode == 'R' && !ModifierHeld()) {
        HWND hwnd = instance_->window_ != nullptr
                        ? instance_->window_->GetHandle()
                        : nullptr;
        if (hwnd != nullptr) {
          PostMessageW(hwnd, WM_HOMEDECK_SCAN_ROMS, 0, 0);
          return 1;
        }
      }
      // Ally M10: bare SendKeys `e` -> Epic Games scan (Settings -> Scan Epic
      // Games) without Settings UIA.
      if (info->vkCode == 'E' && !ModifierHeld()) {
        HWND hwnd = instance_->window_ != nullptr
                        ? instance_->window_->GetHandle()
                        : nullptr;
        if (hwnd != nullptr) {
          PostMessageW(hwnd, WM_HOMEDECK_SCAN_EPIC, 0, 0);
          return 1;
        }
      }
      // Ally M11: bare SendKeys `g` -> GOG Galaxy scan (Settings -> Scan GOG)
      // without Settings UIA. Message id is WM_HOMEDECK_SCAN_GOG (0x67), not
      // WM_HOMEDECK_GAME_EXIT (0x47).
      if (info->vkCode == 'G' && !ModifierHeld()) {
        HWND hwnd = instance_->window_ != nullptr
                        ? instance_->window_->GetHandle()
                        : nullptr;
        if (hwnd != nullptr) {
          PostMessageW(hwnd, WM_HOMEDECK_SCAN_GOG, 0, 0);
          return 1;
        }
      }
      // Ally M12: bare SendKeys `u` -> Ubisoft Connect scan (Settings -> Scan
      // Ubisoft Connect) without Settings UIA.
      if (info->vkCode == 'U' && !ModifierHeld()) {
        HWND hwnd = instance_->window_ != nullptr
                        ? instance_->window_->GetHandle()
                        : nullptr;
        if (hwnd != nullptr) {
          PostMessageW(hwnd, WM_HOMEDECK_SCAN_UBISOFT, 0, 0);
          return 1;
        }
      }
      // Ally M13: bare SendKeys `o` -> EA App / Origin scan (Settings -> Scan
      // EA App) without Settings UIA.
      if (info->vkCode == 'O' && !ModifierHeld()) {
        HWND hwnd = instance_->window_ != nullptr
                        ? instance_->window_->GetHandle()
                        : nullptr;
        if (hwnd != nullptr) {
          PostMessageW(hwnd, WM_HOMEDECK_SCAN_EA, 0, 0);
          return 1;
        }
      }
      // Ally M14: bare SendKeys `n` -> Battle.net scan (Settings -> Scan
      // Battle.net) without Settings UIA.
      if (info->vkCode == 'N' && !ModifierHeld()) {
        HWND hwnd = instance_->window_ != nullptr
                        ? instance_->window_->GetHandle()
                        : nullptr;
        if (hwnd != nullptr) {
          PostMessageW(hwnd, WM_HOMEDECK_SCAN_BATTLENET, 0, 0);
          return 1;
        }
      }
      // Ally M15: bare SendKeys `w` -> Xbox / Microsoft Store scan
      // (Settings -> Scan Xbox) without Settings UIA.
      if (info->vkCode == 'W' && !ModifierHeld()) {
        HWND hwnd = instance_->window_ != nullptr
                        ? instance_->window_->GetHandle()
                        : nullptr;
        if (hwnd != nullptr) {
          PostMessageW(hwnd, WM_HOMEDECK_SCAN_XBOX, 0, 0);
          return 1;
        }
      }
      // Ally M5: UI Add to Home is not UIA-reachable. Bare SendKeys `h`
      // pins the focused Library record onto Home (same as the menu action).
      if (info->vkCode == 'H' && !ModifierHeld()) {
        HWND hwnd = instance_->window_ != nullptr
                        ? instance_->window_->GetHandle()
                        : nullptr;
        if (hwnd != nullptr) {
          PostMessageW(hwnd, WM_HOMEDECK_PIN_HOME, 0, 0);
          return 1;
        }
      }
      // Ally M19: OpenMenuIntent is Shortcuts-only; idle-hide drops focus so
      // SendKeys `=` / `{+}` never open TileMenu. Bare VK_OEM_PLUS (0xBB) /
      // VK_ADD (numpad +) → openMenu (same as OpenMenuIntent). Consume so
      // Shortcuts cannot double-open when focus is still alive.
      if ((info->vkCode == VK_OEM_PLUS || info->vkCode == VK_ADD) &&
          !ModifierHeld()) {
        HWND hwnd = instance_->window_ != nullptr
                        ? instance_->window_->GetHandle()
                        : nullptr;
        if (hwnd != nullptr) {
          PostMessageW(hwnd, WM_HOMEDECK_OPEN_MENU, 0, 0);
          return 1;
        }
      }
      // Ally M21: OpenDetailsIntent is Shortcuts-only; idle-hide drops focus
      // so SendKeys `-` never open Details. Bare VK_OEM_MINUS (0xBD) →
      // openDetails (same as OpenDetailsIntent / `_openDetails`). Consume so
      // Shortcuts cannot double-open when focus is still alive.
      if (info->vkCode == VK_OEM_MINUS && !ModifierHeld()) {
        HWND hwnd = instance_->window_ != nullptr
                        ? instance_->window_->GetHandle()
                        : nullptr;
        if (hwnd != nullptr) {
          PostMessageW(hwnd, WM_HOMEDECK_OPEN_DETAILS, 0, 0);
          return 1;
        }
      }
      // Ally M22: OpenSearchIntent is Shortcuts-only; idle-hide drops focus
      // so SendKeys `y` never open Global Search. Bare 'Y' (0x59) →
      // openSearch (same as OpenSearchIntent / `_openSearch`). Consume so
      // Shortcuts cannot double-open when focus is still alive.
      if (info->vkCode == 'Y' && !ModifierHeld()) {
        HWND hwnd = instance_->window_ != nullptr
                        ? instance_->window_->GetHandle()
                        : nullptr;
        if (hwnd != nullptr) {
          PostMessageW(hwnd, WM_HOMEDECK_OPEN_SEARCH, 0, 0);
          return 1;
        }
      }
      // Ally M23: OpenNotificationsIntent is Shortcuts-only; idle-hide drops
      // focus so SendKeys `t` never open Notifications. Bare 'T' (0x54) →
      // openNotifications (same as OpenNotificationsIntent /
      // `_openNotifications`). Consume so Shortcuts cannot double-open when
      // focus is still alive. Free of Y/OEM_PLUS/OEM_MINUS/s/p/r/e/g/u/o/n/
      // w/h/a/Delete/F.
      if (info->vkCode == 'T' && !ModifierHeld()) {
        HWND hwnd = instance_->window_ != nullptr
                        ? instance_->window_->GetHandle()
                        : nullptr;
        if (hwnd != nullptr) {
          PostMessageW(hwnd, WM_HOMEDECK_OPEN_NOTIFICATIONS, 0, 0);
          return 1;
        }
      }
      // Ally M24: OpenFriendsIntent is Shortcuts-only; idle-hide drops focus
      // so SendKeys `f` never open Friends. Bare 'F' (0x46) → openFriends
      // (same as OpenFriendsIntent / `_openFriends`). Consume so Shortcuts
      // cannot double-open when focus is still alive. Free of
      // T/Y/OEM_PLUS/OEM_MINUS/s/p/r/e/g/u/o/n/w/h/a/Delete.
      if (info->vkCode == 'F' && !ModifierHeld()) {
        HWND hwnd = instance_->window_ != nullptr
                        ? instance_->window_->GetHandle()
                        : nullptr;
        if (hwnd != nullptr) {
          PostMessageW(hwnd, WM_HOMEDECK_OPEN_FRIENDS, 0, 0);
          return 1;
        }
      }
      // Ally M29: OpenRecentsIntent is Shortcuts-only; idle-hide drops focus
      // so SendKeys `d` never open Recents. Bare 'D' (0x44) → openRecents
      // (same as OpenRecentsIntent / `_openRecents`). Consume so Shortcuts
      // cannot double-open when focus is still alive. Free of
      // F/T/Y/C/OEM_PLUS/OEM_MINUS/s/p/r/e/g/u/o/n/w/h/a/Delete/Esc.
      // Do not bind B to open the drawer.
      if (info->vkCode == 'D' && !ModifierHeld()) {
        HWND hwnd = instance_->window_ != nullptr
                        ? instance_->window_->GetHandle()
                        : nullptr;
        if (hwnd != nullptr) {
          PostMessageW(hwnd, WM_HOMEDECK_OPEN_RECENTS, 0, 0);
          return 1;
        }
      }
      // Ally M25: GotoAchievementsIntent is Shortcuts-only; idle-hide drops
      // focus so SendKeys `c` never select Achievements. Bare 'C' (0x43) →
      // gotoAchievements (same as GotoAchievementsIntent /
      // `_gotoAchievements`). Consume so Shortcuts cannot double-fire when
      // focus is still alive. Free of
      // F/T/Y/D/OEM_PLUS/OEM_MINUS/s/p/r/e/g/u/o/n/w/h/a/Delete.
      if (info->vkCode == 'C' && !ModifierHeld()) {
        HWND hwnd = instance_->window_ != nullptr
                        ? instance_->window_->GetHandle()
                        : nullptr;
        if (hwnd != nullptr) {
          PostMessageW(hwnd, WM_HOMEDECK_GOTO_ACHIEVEMENTS, 0, 0);
          return 1;
        }
      }
      // Ally M28: DismissOverlayIntent is Shortcuts-only; idle-hide drops
      // focus so SendKeys Escape never closes Friends / Notifications /
      // Recents / Search / Menu / Details. Bare VK_ESCAPE (0x1B) →
      // dismissOverlay (same as DismissOverlayIntent / `_dismiss`). Always
      // post and consume; Dart no-ops when nothing is open. Free of
      // F/T/Y/C/D/OEM_PLUS/OEM_MINUS/s/p/r/e/g/u/o/n/w/h/a/Delete.
      if (info->vkCode == VK_ESCAPE && !ModifierHeld()) {
        HWND hwnd = instance_->window_ != nullptr
                        ? instance_->window_->GetHandle()
                        : nullptr;
        if (hwnd != nullptr) {
          ++instance_->dismiss_pending_;
          instance_->SetFocusedLaunch(L"", L"");
          AppendScanTrace("focus_dismiss queued");
          if (!PostMessageW(hwnd, WM_HOMEDECK_DISMISS, 0, 0)) {
            --instance_->dismiss_pending_;
            AppendScanTrace("focus_dismiss post_failed");
          }
          return 1;
        }
      }
      // Ally M38 fix2 @1c87412: HardwareKeyboard-only arrows still left
      // storeFolderOrder / consoleFolderOrder empty after Reorder consoles.
      // Ally SendKeys {LEFT}/{RIGHT}/… land on the Flutter view child and
      // never reach Dart — same class of failure as Esc / OEM_PLUS. Bare
      // VK_LEFT/UP/RIGHT/DOWN → nudge (same as `_onDirection` / move mode).
      // Consume so Flutter cannot double-nudge when focus is still alive.
      // Do not touch ModifierHeld.
      if ((info->vkCode == VK_LEFT || info->vkCode == VK_UP ||
           info->vkCode == VK_RIGHT || info->vkCode == VK_DOWN ||
           (instance_->media_open_ && (info->vkCode == VK_PRIOR || info->vkCode == VK_NEXT))) &&
          !ModifierHeld()) {
        HWND hwnd = instance_->window_ != nullptr
                        ? instance_->window_->GetHandle()
                        : nullptr;
        if (hwnd != nullptr) {
          instance_->BeginPeerNavigation();
          if (!PostMessageW(hwnd, WM_HOMEDECK_NUDGE, info->vkCode, 0)) {
            instance_->EndPeerNavigation();
          }
          return 1;
        }
      }
    }
  }
  return CallNextHookEx(nullptr, n_code, w_param, l_param);
}

bool HomedeckWin32::HandleWindowEnter() {
  // The hook already handled this press without consuming it (it asked
  // Dart). By the time WM_KEYDOWN arrives Dart may have closed the overlay
  // and restored the mirror, so a second HandleEnter would ShellExecute the
  // focused game (Recents drawer launched the row, then the Library game).
  if (hook_enter_pending_ && GetTickCount() - hook_enter_tick_ < 1000) {
    hook_enter_pending_ = false;
    return false;
  }
  hook_enter_pending_ = false;
  return HandleEnter();
}

bool HomedeckWin32::HandleEnter(bool from_hook) {
  // Preserve order while queued Escape, UIA navigation or arrows reach Dart.
  // Confirm stays behind that action, never a cached launch.
  // This ends on the actual Dart acknowledgement, not a timing heuristic.
  if (dismiss_pending_ != 0 || peer_navigation_pending_ != 0) {
    HWND hwnd = window_ != nullptr ? window_->GetHandle() : nullptr;
    if (hwnd != nullptr) {
      AppendScanTrace("focus_enter route=confirm dismiss_pending=" +
                      std::to_string(dismiss_pending_) +
                      " peer_pending=" + std::to_string(peer_navigation_pending_));
      PostMessageW(hwnd, WM_HOMEDECK_CONFIRM, 0, 0);
      return true;
    }
  }
  // Library remove confirm arms Enter → WM_HOMEDECK_CONFIRM (not launch).
  // `settings-open` was just Invoked: Enter belongs to Settings even before
  // Dart has opened it and cleared the mirror (Ally FAIL @ a6ab566 launched
  // the focused Library game on an immediate Enter). Once Settings is open,
  // one consumed confirm per press: the unconsumed key depended on Flutter
  // keyboard focus, which is missing after a game exits, so {DOWN}{ENTER}
  // moved to Clear Recents and the Enter was dropped.
  const bool settings_opening =
      settings_opening_ &&
      GetTickCount() - settings_opening_tick_ < kSettingsOpeningMs;
  if (remove_armed_ || settings_opening || settings_open_) {
    HWND hwnd = window_ != nullptr ? window_->GetHandle() : nullptr;
    if (hwnd != nullptr) {
      PostMessageW(hwnd, WM_HOMEDECK_CONFIRM, 0, 0);
      return true;
    }
  }
  // M68 game detail page: one confirm runs the selected action. Consumed so
  // Flutter's Enter cannot deliver a second, late copy (it toggled Pin back).
  const bool media_opening = media_opening_ &&
      GetTickCount() - media_opening_tick_ < kSettingsOpeningMs;
  // M82 Game settings panel (and its keyboard): same one consumed confirm.
  if (game_detail_open_ || media_open_ || media_opening ||
      game_settings_open_) {
    HWND hwnd = window_ != nullptr ? window_->GetHandle() : nullptr;
    if (hwnd != nullptr) {
      PostMessageW(hwnd, WM_HOMEDECK_CONFIRM, 0, 0);
      return true;
    }
  }
  // M79 Home edit mode: A picks up / drops / runs the edit bar row and can
  // never launch. Consumed so a late Flutter copy cannot act twice.
  const bool home_edit_opening = home_edit_opening_ &&
      GetTickCount() - home_edit_opening_tick_ < kSettingsOpeningMs;
  if (home_edit_open_ || home_edit_opening) {
    HWND hwnd = window_ != nullptr ? window_->GetHandle() : nullptr;
    if (hwnd != nullptr) {
      AppendScanTrace(std::string("enter_confirm target=home_edit src=") +
                      (from_hook ? "hook" : "key"));
      PostMessageW(hwnd, WM_HOMEDECK_CONFIRM, 0, 0);
      return true;
    }
  }
  // M70 Global Search: one confirm presses the keyboard key or opens the
  // focused result. Consumed: the mirror is empty under Search, and a late
  // Flutter copy would reach the tile focus returns to.
  if (search_open_) {
    HWND hwnd = window_ != nullptr ? window_->GetHandle() : nullptr;
    if (hwnd != nullptr) {
      PostMessageW(hwnd, WM_HOMEDECK_CONFIRM, 0, 0);
      return true;
    }
  }
  // M73 collection sheet (picker / options / name keyboard / delete
  // confirm): one confirm per press. Consumed: the mirror is empty under
  // the sheet, and a late Flutter copy would act on the next sheet.
  const bool collection_opening =
      collection_opening_ &&
      GetTickCount() - collection_opening_tick_ < kSettingsOpeningMs;
  if (collection_overlay_ || collection_opening) {
    HWND hwnd = window_ != nullptr ? window_->GetHandle() : nullptr;
    if (hwnd != nullptr) {
      PostMessageW(hwnd, WM_HOMEDECK_CONFIRM, 0, 0);
      return true;
    }
  }
  // M86 a Home collection tile (A opens its folder) or reorder mode inside
  // a collection (A drops): one confirm, never a launch. Consumed so a late
  // Flutter copy cannot launch the game focus lands on.
  if (collection_home_focus_ || collection_reordering_) {
    HWND hwnd = window_ != nullptr ? window_->GetHandle() : nullptr;
    if (hwnd != nullptr) {
      AppendScanTrace(std::string("enter_confirm target=") +
                      (collection_reordering_ ? "collection_reorder"
                                              : "collection_home") +
                      " src=" + (from_hook ? "hook" : "key"));
      PostMessageW(hwnd, WM_HOMEDECK_CONFIRM, 0, 0);
      return true;
    }
  }
  // M67 Recents drawer: one confirm launches the selected row. Consumed:
  // the mirror is empty under the drawer, so the unconsumed key also
  // reached Flutter and a late copy launched again.
  if (recents_open_) {
    HWND hwnd = window_ != nullptr ? window_->GetHandle() : nullptr;
    if (hwnd != nullptr) {
      PostMessageW(hwnd, WM_HOMEDECK_CONFIRM, 0, 0);
      return true;
    }
  }
  // M78 Achievements tab: one confirm opens the focused row's game. The
  // mirror is empty on the tab; consumed so a Flutter copy cannot confirm
  // the detail page that opens.
  if (achievements_open_) {
    HWND hwnd = window_ != nullptr ? window_->GetHandle() : nullptr;
    if (hwnd != nullptr) {
      AppendScanTrace(std::string("enter_confirm target=achievements src=") +
                      (from_hook ? "hook" : "key"));
      PostMessageW(hwnd, WM_HOMEDECK_CONFIRM, 0, 0);
      return true;
    }
  }
  // M73 Start / `+` tile menu: one confirm runs the D-pad row (none: Dart
  // ignores it). Consumed: Ally FAIL @ 8285bcb, the unconsumed key only
  // reached the menu through Flutter Shortcuts, which had no focused node
  // on the Ally, so the row never ran.
  if (tile_menu_open_) {
    HWND hwnd = window_ != nullptr ? window_->GetHandle() : nullptr;
    if (hwnd != nullptr) {
      AppendScanTrace(std::string("enter_confirm target=tile_menu src=") +
                      (from_hook ? "hook" : "key"));
      PostMessageW(hwnd, WM_HOMEDECK_CONFIRM, 0, 0);
      return true;
    }
  }
  // Prefer the mirrored path (no Dart round-trip). When a path is mirrored,
  // always ShellExecute and consume Enter. When empty, ask Dart (focus may
  // exist but mirror raced) and do *not* consume so Add-sheet Confirm / OFN
  // Enter still receive the key.
  if (from_hook && !focused_path_.empty()) {
    HWND hwnd = window_ != nullptr ? window_->GetHandle() : nullptr;
    if (hwnd != nullptr) {
      AppendScanTrace("focus_enter route=mirror target=" + Utf8FromUtf16(focused_path_.c_str()));
      posted_launch_path_ = focused_path_;
      posted_launch_args_ = focused_args_;
      posted_launch_cwd_ = focused_cwd_;
      posted_launch_maximized_ = focused_maximized_;
      posted_launch_cwd_optional_ = focused_cwd_optional_;
      PostMessageW(hwnd, WM_HOMEDECK_LAUNCH_FOCUSED, 0, 0);
      return true;
    }
  }
  if (LaunchFocused()) {
    return true;
  }
  RequestDartLaunch();
  return false;
}

void HomedeckWin32::SetRemoveArmed(bool armed) { remove_armed_ = armed; }

void HomedeckWin32::HandleLaunchFocusedKey() {
  const std::wstring path = std::move(posted_launch_path_);
  const std::wstring args = std::move(posted_launch_args_);
  const std::wstring cwd = std::move(posted_launch_cwd_);
  const bool maximized = posted_launch_maximized_;
  const bool cwd_optional = posted_launch_cwd_optional_;
  posted_launch_path_.clear();
  posted_launch_args_.clear();
  posted_launch_cwd_.clear();
  posted_launch_maximized_ = false;
  posted_launch_cwd_optional_ = false;
  LaunchMirrored(path, args, cwd, maximized, cwd_optional);
}

bool HomedeckWin32::LaunchFocused() {
  if (focused_path_.empty()) {
    return false;
  }
  // A hook timeout redelivers the same Enter here, after the hook's posted
  // launch already dispatched. A fast launch may have reported by then, and
  // the mirror may name another tile (Recents reorder), so neither the
  // in-flight drop nor the same-path dedupe sees it: swallow a mirrored
  // Enter within kLaunchDedupMs of any dispatch.
  if (last_any_launch_tick_ != 0 &&
      GetTickCount64() - last_any_launch_tick_ < kLaunchDedupMs) {
    AllowSetForegroundWindow(ASFW_ANY);
    AppendScanTrace("launch_focused_guard_dropped");
    return true;
  }
  LaunchMirrored(focused_path_, focused_args_, focused_cwd_,
                 focused_maximized_, focused_cwd_optional_);
  return true;
}

void HomedeckWin32::LaunchMirrored(const std::wstring& path,
                                   const std::wstring& args,
                                   const std::wstring& cwd, bool maximized,
                                   bool cwd_optional) {
  if (path.empty()) {
    return;
  }
  // Dropped (in flight / duplicate) when Launch returns false: the key was
  // consumed and nothing else runs.
  Launch(
      path, args,
      [this, path](bool ok) {
        if (!ok) {
          // The hook consumed the key: let Dart confirm (and report the
          // failure).
          RequestDartLaunch();
          return;
        }
        NotifyLaunchedFocused(path);
        // Ally Enter launches here without Dart — enter F11 chrome when
        // Settings “Fullscreen on launch” is ON (default). Esc/F11 still
        // exit as today.
        if (fullscreen_on_launch_ && !fullscreen_) {
          SetFullscreen(true);
        }
      },
      "native", cwd, maximized, cwd_optional);
}

void HomedeckWin32::SetFocusedLaunch(const std::wstring& path,
                                     const std::wstring& args,
                                     const std::wstring& cwd,
                                     bool maximized, bool cwd_optional) {
  if (path != focused_path_) {
    AppendScanTrace("focus_mirror target=" + Utf8FromUtf16(path.c_str()));
  }
  focused_path_ = path;
  focused_args_ = args;
  focused_cwd_ = path.empty() ? std::wstring() : cwd;
  focused_maximized_ = !path.empty() && maximized;
  focused_cwd_optional_ = !path.empty() && cwd_optional;
  // An empty mirror no longer ends settings_opening_: Dart may clear the
  // mirror before setSettingsPeers(settingsOpen: true) arrives, and an Enter
  // in that gap fell through to the Flutter key path and was lost.
}

void HomedeckWin32::SetFullscreenOnLaunch(bool enabled) {
  fullscreen_on_launch_ = enabled;
}

void HomedeckWin32::SetRestoreOnExit(bool enabled) {
  restore_on_exit_ = enabled;
}

void HomedeckWin32::StartWatchingProcess(HANDLE process,
                                         std::function<void()> on_started) {
  if (process == nullptr || process == INVALID_HANDLE_VALUE) {
    on_started();
    return;
  }
  const uint64_t generation = watch_generation_.fetch_add(1) + 1;
  watching_active_ = true;
  entered_fullscreen_for_launch_ = false;
  HWND hwnd = window_ != nullptr ? window_->GetHandle() : nullptr;
  if (hwnd == nullptr) {
    watching_active_ = false;
    CloseHandle(process);
    on_started();
    return;
  }
  // Queue the launch result / launchedFocused before the waiter can post
  // an exit. Otherwise an already-exited process can end the old Recents
  // session, then its launch clears endedAt with no future exit to fix it.
  // Watch state is initialized first so fullscreen-on-launch still marks
  // chrome for restore-on-exit inside this callback.
  on_started();
  AppendScanTrace("launch_session_notified generation=" +
                  std::to_string(generation));
  // Detached waiter: notepad / short-lived Ally pins exit quickly; games may
  // run for hours. Generation invalidates stale posts after a re-launch.
  std::thread([hwnd, process, generation]() {
    WaitForSingleObject(process, INFINITE);
    CloseHandle(process);
    const WPARAM wparam = static_cast<WPARAM>(generation & 0xffffffffu);
    const LPARAM lparam = static_cast<LPARAM>(generation >> 32);
    PostMessageW(hwnd, WM_HOMEDECK_GAME_EXIT, wparam, lparam);
  }).detach();
}

void HomedeckWin32::BringHomeDeckToForeground() {
  if (window_ == nullptr) {
    return;
  }
  HWND hwnd = window_->GetHandle();
  if (hwnd == nullptr) {
    return;
  }
  if (IsIconic(hwnd)) {
    ShowWindow(hwnd, SW_RESTORE);
  } else {
    ShowWindow(hwnd, SW_SHOW);
  }
  HWND foreground = GetForegroundWindow();
  DWORD fg_tid = 0;
  if (foreground != nullptr) {
    fg_tid = GetWindowThreadProcessId(foreground, nullptr);
  }
  const DWORD our_tid = GetCurrentThreadId();
  const bool attached = fg_tid != 0 && fg_tid != our_tid &&
                        AttachThreadInput(our_tid, fg_tid, TRUE);
  BringWindowToTop(hwnd);
  SetForegroundWindow(hwnd);
  SetActiveWindow(hwnd);
  if (attached) {
    AttachThreadInput(our_tid, fg_tid, FALSE);
  }
}

void HomedeckWin32::HandleGameExit(uint64_t generation) {
  if (generation != watch_generation_.load()) {
    return;
  }
  watching_active_ = false;
  AppendScanTrace("launch_session_end generation=" +
                  std::to_string(generation) + " fullscreen=" +
                  (fullscreen_ ? "true" : "false") + " entered=" +
                  (entered_fullscreen_for_launch_ ? "true" : "false") +
                  " restore=" + (restore_on_exit_ ? "true" : "false"));
  RecentsDiagnostic().NoteReturn();
  RecordRecentsDiagnostic(recents_diagnostic::Event::returned, window_ ? window_->GetHandle() : nullptr, peer_navigation_pending_);
  NotifyGameSessionEnded();
  if (!restore_on_exit_) {
    entered_fullscreen_for_launch_ = false;
    return;
  }
  // Only leave chrome we entered for this launch — prior F11 stays.
  if (entered_fullscreen_for_launch_ && fullscreen_) {
    SetFullscreen(false);
  }
  entered_fullscreen_for_launch_ = false;
  BringHomeDeckToForeground();
  NotifyGameExited();
}

void HomedeckWin32::RequestDartLaunch() {
  if (channel_ == nullptr) {
    return;
  }
  channel_->InvokeMethod("launchFocused", nullptr);
}

void HomedeckWin32::SetEmptyRescanPeer(bool visible) {
  HWND parent = window_ != nullptr ? window_->GetHandle() : nullptr;
  empty_rescan_peer_.SetVisible(parent, visible, [this]() {
    NotifyEmptyRescan();
  });
  // FIX9: do NOT EnsureCreated busy on Empty mount. Cold WS_VISIBLE
  // dormant peers were TrueCondition/ClassName-findable at empty rest
  // (@ 12e90cf) even with IsControlElement=false. FIX7 GetPatternProvider
  // Reveal creates the ControlView-born HWND for sawBusy; suppress still
  // blocks remount Reveal after hold clear. Do NOT ClearSuppress on hide.
  if (!visible) {
    library_rescanning_peer_.DestroyIfDormant();
  }
}

void HomedeckWin32::SetLibraryRescanningPeer(bool visible) {
  HWND parent = window_ != nullptr ? window_->GetHandle() : nullptr;
  library_rescanning_peer_.SetVisible(parent, visible);
}

bool HomedeckWin32::SetAutostart(bool enabled, const std::wstring& command) {
  if (!command.empty()) {
    autostart_command_ = command;
  }
  bool ok = false;
  if (enabled) {
    ok = WriteRunValue(autostart_command_.empty() ? DefaultAutostartCommand()
                                                  : autostart_command_);
  } else {
    ok = DeleteRunValue();
  }
  autostart_peer_.SetToggleState(enabled);
  return ok;
}

void HomedeckWin32::NoteSettingsOpen(bool settings_open) {
  // Hand the Invoke-time opening window over to the open state, and end it
  // when Settings closes so a later Enter on Home is not taken as a confirm.
  if (settings_open || settings_open_) settings_opening_ = false;
  settings_open_ = settings_open;
}

void HomedeckWin32::SetSettingsPeers(bool settings_open, bool autostart) {
  if (!settings_open) RecentsDiagnostic().Close();
  NoteSettingsOpen(settings_open);
  HWND parent = window_ != nullptr ? window_->GetHandle() : nullptr;
  autostart_peer_.SetToggleState(autostart);
  settings_open_peer_.SetOnInvokeNow([this]() {
    settings_opening_ = true;
    settings_opening_tick_ = GetTickCount();
  });
  settings_open_peer_.SetVisible(parent, !settings_open,
                                 [this]() { HandleSettingsOpenInvoke(); },
                                 kSettingsPeerSwapMs);
  autostart_peer_.SetVisible(parent, settings_open,
                             [this]() { HandleAutostartToggle(); },
                             kSettingsPeerSwapMs);
  clear_recents_peer_.SetVisible(parent, settings_open,
                                 [this]() { NotifyRecentsPeer("clear"); },
                                 kSettingsPeerSwapMs);
}

void HomedeckWin32::NotifyRecentsPeer(const char* action) {
  if (channel_ != nullptr) {
    channel_->InvokeMethod(
        "recentsPeer",
        std::make_unique<flutter::EncodableValue>(std::string(action)));
  }
}

void HomedeckWin32::SetLibraryPeers(bool library_tab,
                                    const std::wstring& open_folder,
                                    const std::wstring& folder_status) {
  AppendScanTrace("library_focus open=" + Utf8FromUtf16(open_folder.c_str()) +
                  " status=" + Utf8FromUtf16(folder_status.c_str()));
  HWND parent = window_ != nullptr ? window_->GetHandle() : nullptr;
  const bool in_folder = !folder_status.empty();
  SettingsUiaPeer* navigation[] = {&library_open_peer_, &folder_open_peer_,
                                   &folder_prev_peer_, &folder_next_peer_,
                                   &folder_back_peer_};
  for (auto* peer : navigation) {
    peer->SetOnInvokeNow([this]() { BeginPeerNavigation(); });
    peer->SetOnInvokeCancelled([this]() { EndPeerNavigation(); });
  }
  library_open_peer_.SetVisible(parent, library_tab,
                                [this]() { NotifyLibraryPeer("library", true); });
  if (!open_folder.empty()) {
    folder_open_peer_.SetName(L"Open " + open_folder);
  }
  folder_open_peer_.SetVisible(parent, !open_folder.empty(),
                               [this]() { NotifyLibraryPeer("open", true); });
  if (in_folder) {
    folder_page_peer_.SetName(folder_status);
  }
  folder_page_peer_.SetVisible(parent, in_folder, nullptr);
  folder_prev_peer_.SetVisible(parent, in_folder,
                               [this]() { NotifyLibraryPeer("previous", true); });
  folder_next_peer_.SetVisible(parent, in_folder,
                               [this]() { NotifyLibraryPeer("next", true); });
  folder_back_peer_.SetVisible(parent, in_folder,
                               [this]() { NotifyLibraryPeer("back", true); });
}

void HomedeckWin32::SetGameArtPeer(int64_t seq, const std::wstring& status) {
  // Calls from different Dart contexts can arrive out of order (CI caught
  // `art=steam` applied before an older `pending`); keep only the newest.
  if (seq <= game_art_seq_) {
    return;
  }
  game_art_seq_ = seq;
  HWND parent = window_ != nullptr ? window_->GetHandle() : nullptr;
  if (!status.empty()) {
    game_art_peer_.SetName(status);
  }
  game_art_peer_.SetVisible(parent, !status.empty(), nullptr);
}

void HomedeckWin32::SetMusicStatePeer(int64_t seq,
                                     const std::wstring& status) {
  if (seq <= music_state_seq_) {
    return;
  }
  music_state_seq_ = seq;
  HWND parent = window_ != nullptr ? window_->GetHandle() : nullptr;
  if (!status.empty()) {
    music_state_peer_.SetName(status);
  }
  music_state_peer_.SetVisible(parent, !status.empty(), nullptr);
}

void HomedeckWin32::SetPowerStatePeer(int64_t seq,
                                     const std::wstring& status) {
  if (seq <= power_state_seq_) {
    return;
  }
  power_state_seq_ = seq;
  HWND parent = window_ != nullptr ? window_->GetHandle() : nullptr;
  if (!status.empty()) {
    power_state_peer_.SetName(status);
  }
  power_state_peer_.SetVisible(parent, !status.empty(), nullptr);
}

void HomedeckWin32::RegisterPowerNotifications() {
  HWND hwnd = window_ != nullptr ? window_->GetHandle() : nullptr;
  if (hwnd == nullptr || display_notify_ != nullptr) {
    return;
  }
  // Both report display off / on; GUID_MONITOR_POWER_ON only where the
  // console display state is not available.
  display_notify_ = RegisterPowerSettingNotification(
      hwnd, &kConsoleDisplayState, DEVICE_NOTIFY_WINDOW_HANDLE);
  if (display_notify_ == nullptr) {
    display_notify_ = RegisterPowerSettingNotification(
        hwnd, &kMonitorPowerOn, DEVICE_NOTIFY_WINDOW_HANDLE);
  }
  AppendScanTrace(std::string("power_register display=") +
                  (display_notify_ != nullptr ? "1" : "0"));
}

void HomedeckWin32::HandlePowerBroadcast(WPARAM wparam, LPARAM lparam) {
  switch (wparam) {
    case PBT_APMSUSPEND:
      OnPowerSuspend("apm");
      return;
    case PBT_APMRESUMEAUTOMATIC:
      OnPowerResume("automatic");
      return;
    case PBT_APMRESUMESUSPEND:
      OnPowerResume("suspend");
      return;
    case PBT_POWERSETTINGCHANGE:
      break;
    default:
      return;
  }
  const auto* setting = reinterpret_cast<const POWERBROADCAST_SETTING*>(lparam);
  if (setting == nullptr || setting->DataLength < sizeof(DWORD) ||
      (!IsEqualGUID(setting->PowerSetting, kConsoleDisplayState) &&
       !IsEqualGUID(setting->PowerSetting, kMonitorPowerOn))) {
    return;
  }
  DWORD value = 0;
  std::memcpy(&value, setting->Data, sizeof(DWORD));
  const int previous = display_state_;
  display_state_ = static_cast<int>(value);
  if (previous < 0) {
    return;
  }
  if (value == 0 && previous != 0) {
    AppendScanTrace("display_off");
    OnPowerSuspend("display");
  } else if (value != 0 && previous == 0) {
    AppendScanTrace("display_on");
    OnPowerResume("display");
  }
}

void HomedeckWin32::HandlePowerTest(WPARAM kind) {
  HWND hwnd = window_ != nullptr ? window_->GetHandle() : nullptr;
  if (hwnd == nullptr) {
    return;
  }
  if (!PowerTestEnabled()) {
    AppendScanTrace("power_test_ignored");
    return;
  }
  AppendScanTrace("power_test kind=" + std::to_string(kind));
  if (display_state_ < 0) {
    display_state_ = 1;
  }
  struct {
    POWERBROADCAST_SETTING setting;
    BYTE extra[sizeof(DWORD)];
  } display{};
  display.setting.PowerSetting = kConsoleDisplayState;
  display.setting.DataLength = sizeof(DWORD);
  auto send_display = [&](DWORD value) {
    std::memcpy(display.setting.Data, &value, sizeof(DWORD));
    SendMessageW(hwnd, WM_POWERBROADCAST, PBT_POWERSETTINGCHANGE,
                 reinterpret_cast<LPARAM>(&display.setting));
  };
  switch (kind) {
    case kPowerTestSuspend:
      SendMessageW(hwnd, WM_POWERBROADCAST, PBT_APMSUSPEND, 0);
      send_display(0);
      return;
    case kPowerTestResume:
      SendMessageW(hwnd, WM_POWERBROADCAST, PBT_APMRESUMEAUTOMATIC, 0);
      SendMessageW(hwnd, WM_POWERBROADCAST, PBT_APMRESUMESUSPEND, 0);
      send_display(1);
      return;
    case kPowerTestDisplayOff:
      send_display(0);
      return;
    case kPowerTestDisplayOn:
      send_display(1);
      return;
    default:
      return;
  }
}

void HomedeckWin32::OnPowerSuspend(const char* src) {
  if (power_suspended_) {
    return;
  }
  power_suspended_ = true;
  power_was_front_ = IsOurForeground();
  HWND hwnd = window_ != nullptr ? window_->GetHandle() : nullptr;
  if (hwnd != nullptr) {
    KillTimer(hwnd, kPowerReclaimTimerId);
  }
  AppendScanTrace(std::string("power_suspend src=") + src +
                  " front=" + (power_was_front_ ? "1" : "0"));
  if (channel_ != nullptr) {
    flutter::EncodableMap args{
        {flutter::EncodableValue("src"),
         flutter::EncodableValue(std::string(src))},
        {flutter::EncodableValue("front"),
         flutter::EncodableValue(power_was_front_)},
    };
    channel_->InvokeMethod("powerSuspend",
                           std::make_unique<flutter::EncodableValue>(args));
  }
}

void HomedeckWin32::OnPowerResume(const char* src) {
  if (!power_suspended_) {
    // A later event of the same wake (RESUMESUSPEND after RESUMEAUTOMATIC,
    // or display on): the user is present now, so retry the reclaim.
    if (power_was_front_ && !power_resume_game_ &&
        GetTickCount64() - power_resume_tick_ < kPowerResumeWindowMs &&
        !IsOurForeground()) {
      ReclaimForegroundAfterResume(src);
    }
    return;
  }
  power_suspended_ = false;
  power_resume_tick_ = GetTickCount64();
  ++power_resumes_;
  // A game: HomeDeck was not in front at suspend, or another app is in
  // front now. Leave it alone (no chrome, no foreground).
  const bool game = !power_was_front_ || OtherAppInFront();
  power_resume_game_ = game;
  bool front = IsOurForeground();
  if (game) {
    // Input during the wake can cancel the game's foreground right.
    AllowSetForegroundWindow(ASFW_ANY);
  } else {
    RestoreChromeAfterResume();
    front = ReclaimForegroundAfterResume(src);
    HWND hwnd = window_ != nullptr ? window_->GetHandle() : nullptr;
    if (hwnd != nullptr) {
      power_reclaim_ticks_ = 0;
      SetTimer(hwnd, kPowerReclaimTimerId, kPowerReclaimTickMs,
               PowerReclaimTimerProc);
    }
  }
  power_front_sent_ = front;
  AppendScanTrace(std::string("power_resume src=") + src +
                  " count=" + std::to_string(power_resumes_) +
                  " front=" + (front ? "1" : "0") +
                  " game=" + (game ? "1" : "0"));
  if (channel_ != nullptr) {
    flutter::EncodableMap args{
        {flutter::EncodableValue("src"),
         flutter::EncodableValue(std::string(src))},
        {flutter::EncodableValue("front"), flutter::EncodableValue(front)},
        {flutter::EncodableValue("game"), flutter::EncodableValue(game)},
        {flutter::EncodableValue("count"),
         flutter::EncodableValue(static_cast<int32_t>(power_resumes_))},
    };
    channel_->InvokeMethod("powerResume",
                           std::make_unique<flutter::EncodableValue>(args));
  }
}

bool HomedeckWin32::OtherAppInFront() const {
  if (IsOurForeground()) {
    return false;
  }
  HWND foreground = GetForegroundWindow();
  return !IsShellWindow(foreground) && !IsLockScreenWindow(foreground);
}

bool HomedeckWin32::ReclaimForegroundAfterResume(const char* why) {
  if (IsOurForeground()) {
    return true;
  }
  HWND foreground = GetForegroundWindow();
  if (!IsShellWindow(foreground)) {
    // Another app or the lock screen: never take it from them.
    return false;
  }
  BringHomeDeckToForeground();
  const bool front = IsOurForeground();
  AppendScanTrace(std::string("power_reclaim src=") + why +
                  " ok=" + (front ? "1" : "0"));
  return front;
}

void HomedeckWin32::RestoreChromeAfterResume() {
  HWND hwnd = window_ != nullptr ? window_->GetHandle() : nullptr;
  if (hwnd == nullptr || !fullscreen_) {
    return;
  }
  HMONITOR monitor = MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST);
  MONITORINFO info{};
  info.cbSize = sizeof(MONITORINFO);
  RECT rect{};
  if (monitor == nullptr || !GetMonitorInfo(monitor, &info) ||
      !GetWindowRect(hwnd, &rect)) {
    return;
  }
  const bool fits = EqualRect(&rect, &info.rcMonitor) != 0 &&
                    (GetWindowLongPtr(hwnd, GWL_STYLE) & WS_POPUP) != 0;
  if (!fits) {
    // The display can come back at another mode; re-fit without moving
    // HomeDeck in the z-order or activating it.
    const RECT& target = info.rcMonitor;
    SetWindowLongPtr(hwnd, GWL_STYLE, WS_POPUP | WS_VISIBLE);
    SetWindowPos(hwnd, nullptr, target.left, target.top,
                 target.right - target.left, target.bottom - target.top,
                 SWP_FRAMECHANGED | SWP_NOZORDER | SWP_NOACTIVATE |
                     SWP_SHOWWINDOW);
    NotifyFullscreen();
  }
  AppendScanTrace(std::string("power_chrome fullscreen=1 refit=") +
                  (fits ? "0" : "1"));
}

void CALLBACK HomedeckWin32::PowerReclaimTimerProc(HWND hwnd, UINT,
                                                   UINT_PTR id, DWORD) {
  if (instance_ == nullptr) {
    KillTimer(hwnd, id);
    return;
  }
  instance_->HandlePowerReclaimTick();
}

void HomedeckWin32::HandlePowerReclaimTick() {
  HWND hwnd = window_ != nullptr ? window_->GetHandle() : nullptr;
  if (hwnd == nullptr) {
    return;
  }
  ++power_reclaim_ticks_;
  if (power_suspended_ || power_reclaim_ticks_ >= kPowerReclaimMaxTicks) {
    KillTimer(hwnd, kPowerReclaimTimerId);
    return;
  }
  if (IsOurForeground()) {
    // Back in front (reclaimed, or the lock screen went away).
    KillTimer(hwnd, kPowerReclaimTimerId);
    if (!power_front_sent_ && channel_ != nullptr) {
      power_front_sent_ = true;
      AppendScanTrace("power_front_after_resume");
      channel_->InvokeMethod("powerReclaimed", nullptr);
    }
    return;
  }
  HWND foreground = GetForegroundWindow();
  if (!IsShellWindow(foreground)) {
    if (!IsLockScreenWindow(foreground)) {
      // The user went to another app after the wake: leave it.
      KillTimer(hwnd, kPowerReclaimTimerId);
    }
    return;
  }
  if (ReclaimForegroundAfterResume("retry") && channel_ != nullptr) {
    KillTimer(hwnd, kPowerReclaimTimerId);
    power_front_sent_ = true;
    channel_->InvokeMethod("powerReclaimed", nullptr);
  }
}

void HomedeckWin32::SetRecentsPeers(int64_t seq, bool open_visible,
                                    const std::wstring& status,
                                    bool drawer_open) {
  if (seq <= recents_seq_) {
    return;
  }
  recents_seq_ = seq;
  recents_open_ = drawer_open;
  HWND parent = window_ != nullptr ? window_->GetHandle() : nullptr;
  recents_open_peer_.SetOnInvokeNow([this]() { BeginPeerNavigation(); });
  recents_open_peer_.SetOnInvokeCancelled([this]() { EndPeerNavigation(); });
  recents_open_peer_.SetVisible(parent, open_visible,
      [this]() { NotifyNavigationPeer("recentsPeer", "open", true); });
  if (!status.empty()) {
    recents_state_peer_.SetName(status);
  }
  recents_state_peer_.SetVisible(parent, !status.empty(), nullptr);
}

void HomedeckWin32::SetAchievementsPeers(int64_t seq,
                                         const std::wstring& tab,
                                         const std::wstring& game) {
  if (seq <= achievements_seq_) {
    return;
  }
  achievements_seq_ = seq;
  achievements_open_ = !tab.empty();
  HWND parent = window_ != nullptr ? window_->GetHandle() : nullptr;
  if (!tab.empty()) {
    achievements_state_peer_.SetName(tab);
  }
  achievements_state_peer_.SetVisible(parent, !tab.empty(), nullptr);
  if (!game.empty()) {
    game_achievements_state_peer_.SetName(game);
  }
  game_achievements_state_peer_.SetVisible(parent, !game.empty(), nullptr);
}

void HomedeckWin32::SetJumpBackPeers(int64_t seq, const std::wstring& status,
                                     int count) {
  if (seq <= jump_back_seq_) {
    return;
  }
  jump_back_seq_ = seq;
  HWND parent = window_ != nullptr ? window_->GetHandle() : nullptr;
  const bool visible = !status.empty();
  if (visible) {
    jump_back_state_peer_.SetName(status);
  }
  jump_back_state_peer_.SetVisible(parent, visible, nullptr);
  SettingsUiaPeer* items[] = {&jump_back_item0_peer_, &jump_back_item1_peer_,
                              &jump_back_item2_peer_, &jump_back_item3_peer_,
                              &jump_back_item4_peer_};
  for (int i = 0; i < 5; ++i) {
    items[i]->SetVisible(parent, visible && i < count, [this, i]() {
      const std::string action = "item:" + std::to_string(i);
      NotifyJumpBackPeer(action.c_str());
    });
  }
}

void HomedeckWin32::NotifyJumpBackPeer(const char* action) {
  if (channel_ != nullptr) {
    channel_->InvokeMethod(
        "jumpBackPeer",
        std::make_unique<flutter::EncodableValue>(std::string(action)));
  }
}

void HomedeckWin32::BeginPeerNavigation() {
  // Invoke and the hook run on this STA/UI thread. Do no I/O or message
  // pumping between arming and posting: that action must precede Enter.
  ++peer_navigation_pending_;
  focused_path_.clear();
}

void HomedeckWin32::EndPeerNavigation() {
  if (peer_navigation_pending_ != 0) --peer_navigation_pending_;
}

void HomedeckWin32::NotifyNavigationPeer(const char* method, const char* action,
                                         bool prearmed) {
  if (!prearmed) BeginPeerNavigation();
  if (channel_ == nullptr) {
    EndPeerNavigation();
    return;
  }
  AppendScanTrace(std::string("focus_navigation sent method=") + method +
                  " action=" + action);
  channel_->InvokeMethod(
      method, std::make_unique<flutter::EncodableValue>(std::string(action)),
      std::make_unique<flutter::MethodResultFunctions<flutter::EncodableValue>>(
          [this](const flutter::EncodableValue*) {
            EndPeerNavigation();
            RecordRecentsDiagnostic(recents_diagnostic::Event::navigation_ack, window_ ? window_->GetHandle() : nullptr, peer_navigation_pending_);
            AppendScanTrace("focus_navigation acknowledged pending=" +
                            std::to_string(peer_navigation_pending_));
          },
          [this](const std::string&, const std::string&,
                 const flutter::EncodableValue*) {
            EndPeerNavigation();
            AppendScanTrace("focus_navigation error");
          },
          [this]() {
            EndPeerNavigation();
            AppendScanTrace("focus_navigation not_implemented");
          }));
}

void HomedeckWin32::NotifyLibraryPeer(const char* action, bool prearmed) {
  NotifyNavigationPeer("libraryPeer", action, prearmed);
}

void HomedeckWin32::HandleSettingsOpenInvoke() {
  RecentsDiagnostic().Open();
  RecordRecentsDiagnostic(recents_diagnostic::Event::open, window_ ? window_->GetHandle() : nullptr, peer_navigation_pending_);
  // Native peer publication may pump messages. Enqueue the destination first
  // so immediate/reentrant Down+Enter cannot precede Settings in Dart.
  if (channel_ != nullptr) {
    channel_->InvokeMethod("openSettings", nullptr);
  }
  // Publish the toggle now so the harness does not wait on a Dart round-trip;
  // Dart's setSettingsPeers(settingsOpen: true) then hides settings-open.
  // Runs from the peer's posted activation, outside the UIA Invoke call.
  HWND parent = window_ != nullptr ? window_->GetHandle() : nullptr;
  autostart_peer_.SetVisible(parent, true,
                             [this]() { HandleAutostartToggle(); });
  clear_recents_peer_.SetVisible(parent, true,
                                 [this]() { NotifyRecentsPeer("clear"); });
}

void HomedeckWin32::HandleAutostartToggle() {
  // Registry write happens here, not after a Dart round-trip, so the Run
  // value tracks the UIA Toggle even if Dart is slow to persist.
  const bool next = !autostart_peer_.toggle_on();
  SetAutostart(next, std::wstring());
  if (channel_ != nullptr) {
    channel_->InvokeMethod("autostartChanged",
                           std::make_unique<flutter::EncodableValue>(next));
  }
}

void HomedeckWin32::SetSetupPeers(const std::wstring& status, bool back,
                                  bool skip, bool next, bool look, bool rom,
                                  const std::wstring& browse) {
  HWND parent = window_ != nullptr ? window_->GetHandle() : nullptr;
  const bool visible = !status.empty();
  if (visible) {
    setup_state_peer_.SetName(status);
    settings_open_peer_.SetVisible(parent, false, nullptr);
    autostart_peer_.SetVisible(parent, false, nullptr);
    clear_recents_peer_.SetVisible(parent, false, nullptr);
    run_setup_peer_.SetVisible(parent, false, nullptr);
  }
  setup_state_peer_.SetVisible(parent, visible, nullptr);
  setup_back_peer_.SetVisible(parent, visible && back,
                              [this]() { NotifySetupPeer("back"); });
  setup_skip_peer_.SetVisible(parent, visible && skip,
                              [this]() { NotifySetupPeer("skip"); });
  setup_next_peer_.SetVisible(parent, visible && next,
                              [this]() { NotifySetupPeer("next"); });
  // M81 look & layout and ROM folder peers.
  setup_theme_peer_.SetVisible(parent, visible && look,
                               [this]() { NotifySetupPeer("theme"); });
  setup_layout_peer_.SetVisible(parent, visible && look,
                                [this]() { NotifySetupPeer("layout"); });
  setup_rom_yes_peer_.SetVisible(parent, visible && rom,
                                 [this]() { NotifySetupPeer("rom-yes"); });
  setup_rom_no_peer_.SetVisible(parent, visible && rom,
                                [this]() { NotifySetupPeer("rom-no"); });
  const bool browsing = visible && !browse.empty();
  if (browsing) setup_rom_browse_peer_.SetName(browse);
  setup_rom_browse_peer_.SetVisible(parent, browsing, nullptr);
  setup_rom_down_peer_.SetVisible(parent, browsing,
                                  [this]() { NotifySetupPeer("rom-down"); });
  setup_rom_open_peer_.SetVisible(parent, browsing,
                                  [this]() { NotifySetupPeer("rom-open"); });
  setup_rom_up_peer_.SetVisible(parent, browsing,
                                [this]() { NotifySetupPeer("rom-up"); });
  setup_rom_use_peer_.SetVisible(parent, browsing,
                                 [this]() { NotifySetupPeer("rom-use"); });
}

void HomedeckWin32::SetRunSetupPeer(bool visible) {
  HWND parent = window_ != nullptr ? window_->GetHandle() : nullptr;
  run_setup_peer_.SetVisible(parent, visible,
                             [this]() { NotifySetupPeer("run"); });
}

void HomedeckWin32::NotifySetupPeer(const char* action) {
  if (channel_ != nullptr) {
    channel_->InvokeMethod(
        "setupPeer",
        std::make_unique<flutter::EncodableValue>(std::string(action)));
  }
}

void HomedeckWin32::SetMediaPeers(int64_t seq, bool open_visible,
                                 const std::wstring& status,
                                 bool typing, bool online) {
  if (seq <= media_seq_) return;
  media_seq_ = seq;
  const bool visible = !status.empty();
  const bool slots_visible = visible && !online;
  media_open_ = visible;
  media_typing_ = visible && online && typing;
  if (visible) media_opening_ = false;
  HWND parent = window_ != nullptr ? window_->GetHandle() : nullptr;
  if (visible) media_state_peer_.SetName(status);
  if (seq != media_seq_) return;
  media_state_peer_.SetVisible(parent, visible, nullptr);
  if (seq != media_seq_) return;
  // Installed once: reassigning this std::function on every media-state
  // update (each focus move / message) replaced it under any UIA Invoke
  // that was re-entrantly in flight on the UI thread.
  if (!media_invoke_now_installed_) {
    media_invoke_now_installed_ = true;
    media_open_peer_.SetOnInvokeNow([this]() {
      // Only native state here: the hook runs before the posted activation.
      media_opening_ = true;
      media_opening_tick_ = GetTickCount();
      SetFocusedLaunch(L"", L"");
    });
  }
  media_open_peer_.SetVisible(parent, open_visible,
      [this]() { NotifyMediaPeer("open"); });
  if (seq != media_seq_) return;
  media_choose_cover_peer_.SetVisible(parent, slots_visible, [this]() { NotifyMediaPeer("choose-cover"); });
  if (seq != media_seq_) return;
  media_reset_cover_peer_.SetVisible(parent, slots_visible, [this]() { NotifyMediaPeer("reset-cover"); });
  if (seq != media_seq_) return;
  media_choose_hero_peer_.SetVisible(parent, slots_visible, [this]() { NotifyMediaPeer("choose-hero"); });
  if (seq != media_seq_) return;
  media_reset_hero_peer_.SetVisible(parent, slots_visible, [this]() { NotifyMediaPeer("reset-hero"); });
  if (seq != media_seq_) return;
  media_choose_logo_peer_.SetVisible(parent, slots_visible, [this]() { NotifyMediaPeer("choose-logo"); });
  if (seq != media_seq_) return;
  media_reset_logo_peer_.SetVisible(parent, slots_visible, [this]() { NotifyMediaPeer("reset-logo"); });
  if (seq != media_seq_) return;
  media_choose_icon_peer_.SetVisible(parent, slots_visible, [this]() { NotifyMediaPeer("choose-icon"); });
  if (seq != media_seq_) return;
  media_reset_icon_peer_.SetVisible(parent, slots_visible, [this]() { NotifyMediaPeer("reset-icon"); });
  if (seq != media_seq_) return;
}

void HomedeckWin32::NotifyMediaPeer(const char* action) {
  if (std::string(action) == "open") {
    // Immediate Enter after Invoke belongs to the overlay, before Dart's
    // next frame clears the launch mirror.
    media_open_ = true;
    SetFocusedLaunch(L"", L"");
  }
  if (channel_ != nullptr) {
    channel_->InvokeMethod("mediaPeer",
        std::make_unique<flutter::EncodableValue>(std::string(action)));
  }
}

void HomedeckWin32::SetHomeEditPeers(int64_t seq, const std::wstring& status,
                                    bool button_visible, bool editing,
                                    bool pages) {
  if (seq <= home_edit_seq_) return;
  home_edit_seq_ = seq;
  home_edit_open_ = editing;
  if (editing || !button_visible) home_edit_opening_ = false;
  if (editing) SetFocusedLaunch(L"", L"");
  HWND parent = window_ != nullptr ? window_->GetHandle() : nullptr;
  const bool visible = !status.empty();
  if (visible) home_edit_state_peer_.SetName(status);
  home_edit_state_peer_.SetVisible(parent, visible, nullptr);
  if (seq != home_edit_seq_) return;
  if (!home_edit_invoke_now_installed_) {
    home_edit_invoke_now_installed_ = true;
    home_edit_button_peer_.SetOnInvokeNow([this]() {
      // Native state only: an immediate Enter belongs to edit mode before
      // Dart reports it (same rule as media-open).
      if (!home_edit_open_) {
        home_edit_opening_ = true;
        home_edit_opening_tick_ = GetTickCount();
        SetFocusedLaunch(L"", L"");
      }
    });
  }
  home_edit_button_peer_.SetVisible(parent, visible && button_visible,
      [this]() { NotifyHomeEditPeer("toggle"); });
  if (seq != home_edit_seq_) return;
  const bool bar = visible && editing;
  home_edit_done_peer_.SetVisible(parent, bar, [this]() { NotifyHomeEditPeer("done"); });
  if (seq != home_edit_seq_) return;
  home_edit_remove_peer_.SetVisible(parent, bar, [this]() { NotifyHomeEditPeer("remove"); });
  if (seq != home_edit_seq_) return;
  // Page peers only where the bar offers pages (Standard, M79 Ally FAIL).
  home_edit_add_page_peer_.SetVisible(parent, bar && pages, [this]() { NotifyHomeEditPeer("add-page"); });
  if (seq != home_edit_seq_) return;
  home_edit_remove_page_peer_.SetVisible(parent, bar && pages, [this]() { NotifyHomeEditPeer("remove-page"); });
  if (seq != home_edit_seq_) return;
  home_edit_media_peer_.SetVisible(parent, bar, [this]() { NotifyHomeEditPeer("media"); });
  if (seq != home_edit_seq_) return;
  home_edit_layout_peer_.SetVisible(parent, bar, [this]() { NotifyHomeEditPeer("layout"); });
}

void HomedeckWin32::NotifyHomeEditPeer(const char* action) {
  if (channel_ != nullptr) {
    channel_->InvokeMethod("homeEditPeer",
        std::make_unique<flutter::EncodableValue>(std::string(action)));
  }
}

void HomedeckWin32::SetGameDetailPeers(int64_t seq, bool open_visible,
                                       const std::wstring& status) {
  if (seq <= game_detail_seq_) {
    return;
  }
  game_detail_seq_ = seq;
  HWND parent = window_ != nullptr ? window_->GetHandle() : nullptr;
  const bool page_open = !status.empty();
  game_detail_open_ = page_open;
  game_detail_open_peer_.SetVisible(
      parent, open_visible, [this]() { NotifyGameDetailPeer("open"); });
  if (page_open) {
    game_detail_state_peer_.SetName(status);
  }
  game_detail_state_peer_.SetVisible(parent, page_open, nullptr);
  game_detail_play_peer_.SetVisible(
      parent, page_open, [this]() { NotifyGameDetailPeer("play"); });
  game_detail_pin_peer_.SetVisible(
      parent, page_open, [this]() { NotifyGameDetailPeer("pin"); });
  game_detail_back_peer_.SetVisible(
      parent, page_open, [this]() { NotifyGameDetailPeer("back"); });
}

void HomedeckWin32::SetGameSettingsPeers(int64_t seq,
                                         const std::wstring& status,
                                         bool open_visible, bool typing,
                                         bool show_hidden_visible,
                                         bool show_hidden) {
  if (seq <= game_settings_seq_) {
    return;
  }
  game_settings_seq_ = seq;
  HWND parent = window_ != nullptr ? window_->GetHandle() : nullptr;
  const bool open = !status.empty();
  game_settings_open_ = open;
  game_settings_typing_ = open && typing;
  if (open) {
    game_settings_state_peer_.SetName(status);
  }
  game_settings_state_peer_.SetVisible(parent, open, nullptr);
  game_settings_open_peer_.SetVisible(
      parent, open_visible && !open,
      [this]() { NotifyGameSettingsPeer("open"); });
  game_settings_rename_peer_.SetVisible(
      parent, open, [this]() { NotifyGameSettingsPeer("rename"); });
  game_settings_hide_peer_.SetVisible(
      parent, open, [this]() { NotifyGameSettingsPeer("hide"); });
  game_settings_folder_peer_.SetVisible(
      parent, open, [this]() { NotifyGameSettingsPeer("folder"); });
  game_settings_args_peer_.SetVisible(
      parent, open, [this]() { NotifyGameSettingsPeer("args"); });
  game_settings_cwd_peer_.SetVisible(
      parent, open, [this]() { NotifyGameSettingsPeer("cwd"); });
  game_settings_reset_peer_.SetVisible(
      parent, open, [this]() { NotifyGameSettingsPeer("reset"); });
  game_settings_done_peer_.SetVisible(
      parent, open, [this]() { NotifyGameSettingsPeer("done"); });
  settings_show_hidden_peer_.SetToggleState(show_hidden);
  settings_show_hidden_peer_.SetVisible(
      parent, show_hidden_visible,
      [this]() { NotifyGameSettingsPeer("show-hidden"); });
}

void HomedeckWin32::SetNotificationsPeers(int64_t seq,
                                          const std::wstring& status,
                                          bool open_visible, bool panel_open,
                                          bool row_focused) {
  if (seq <= notifications_seq_) {
    return;
  }
  notifications_seq_ = seq;
  HWND parent = window_ != nullptr ? window_->GetHandle() : nullptr;
  const bool visible = !status.empty();
  if (visible) {
    notifications_state_peer_.SetName(status);
  }
  notifications_state_peer_.SetVisible(parent, visible, nullptr);
  notifications_open_peer_.SetVisible(
      parent, visible && open_visible && !panel_open,
      [this]() { NotifyNotificationsPeer("open"); });
  const bool open = visible && panel_open;
  notifications_activate_peer_.SetVisible(
      parent, open, [this]() { NotifyNotificationsPeer("activate"); });
  notifications_dismiss_peer_.SetVisible(
      parent, open && row_focused,
      [this]() { NotifyNotificationsPeer("dismiss"); });
  notifications_clear_peer_.SetVisible(
      parent, open, [this]() { NotifyNotificationsPeer("clear"); });
  notifications_close_peer_.SetVisible(
      parent, open, [this]() { NotifyNotificationsPeer("close"); });
}

void HomedeckWin32::SetAchievementNotifyPeer(int64_t seq,
                                             const std::wstring& status) {
  if (seq <= achievement_notify_seq_) {
    return;
  }
  achievement_notify_seq_ = seq;
  HWND parent = window_ != nullptr ? window_->GetHandle() : nullptr;
  const bool visible = !status.empty();
  if (visible) {
    achievement_notify_state_peer_.SetName(status);
  }
  achievement_notify_state_peer_.SetVisible(parent, visible, nullptr);
}

void HomedeckWin32::SetDockRevealPeer(int64_t seq, bool visible) {
  if (seq <= dock_reveal_seq_) {
    return;
  }
  dock_reveal_seq_ = seq;
  HWND parent = window_ != nullptr ? window_->GetHandle() : nullptr;
  dock_reveal_peer_.SetVisible(parent, visible,
                               [this]() { NotifyDockRevealPeer(); });
}

void HomedeckWin32::NotifyDockRevealPeer() {
  if (channel_ != nullptr) {
    channel_->InvokeMethod("dockRevealPeer", nullptr);
  }
}

void HomedeckWin32::SetStartPagePeers(int64_t seq, bool row_visible,
                                      const std::wstring& row_name,
                                      const std::wstring& status) {
  if (seq <= start_page_seq_) {
    return;
  }
  start_page_seq_ = seq;
  HWND parent = window_ != nullptr ? window_->GetHandle() : nullptr;
  const bool show_row = row_visible && !row_name.empty();
  if (show_row) {
    start_page_row_peer_.SetName(row_name);
  }
  start_page_row_peer_.SetVisible(parent, show_row,
                                  [this]() { NotifyStartPagePeer(); });
  const bool show_state = !status.empty();
  if (show_state) {
    start_page_state_peer_.SetName(status);
  }
  start_page_state_peer_.SetVisible(parent, show_state, nullptr);
}

void HomedeckWin32::NotifyStartPagePeer() {
  if (channel_ != nullptr) {
    channel_->InvokeMethod("startPagePeer", nullptr);
  }
}

void HomedeckWin32::SetHomeMusicPeers(int64_t seq, bool row_visible,
                                      const std::wstring& row_name,
                                      const std::wstring& status) {
  if (seq <= home_music_seq_) {
    return;
  }
  home_music_seq_ = seq;
  HWND parent = window_ != nullptr ? window_->GetHandle() : nullptr;
  const bool show_row = row_visible && !row_name.empty();
  if (show_row) {
    home_music_row_peer_.SetName(row_name);
  }
  home_music_row_peer_.SetVisible(parent, show_row,
                                  [this]() { NotifyHomeMusicPeer(); });
  const bool show_state = !status.empty();
  if (show_state) {
    home_music_state_peer_.SetName(status);
  }
  home_music_state_peer_.SetVisible(parent, show_state, nullptr);
}

void HomedeckWin32::NotifyHomeMusicPeer() {
  if (channel_ != nullptr) {
    channel_->InvokeMethod("homeMusicPeer", nullptr);
  }
}

void HomedeckWin32::SetSwapButtonsPeers(int64_t seq, bool row_visible,
                                        const std::wstring& row_name,
                                        const std::wstring& status) {
  if (seq <= swap_buttons_seq_) {
    return;
  }
  swap_buttons_seq_ = seq;
  HWND parent = window_ != nullptr ? window_->GetHandle() : nullptr;
  const bool show_row = row_visible && !row_name.empty();
  if (show_row) {
    swap_buttons_row_peer_.SetName(row_name);
  }
  swap_buttons_row_peer_.SetVisible(parent, show_row,
                                    [this]() { NotifySwapButtonsPeer(); });
  const bool show_state = !status.empty();
  if (show_state) {
    swap_buttons_state_peer_.SetName(status);
  }
  swap_buttons_state_peer_.SetVisible(parent, show_state, nullptr);
}

void HomedeckWin32::NotifySwapButtonsPeer() {
  if (channel_ != nullptr) {
    channel_->InvokeMethod("swapButtonsPeer", nullptr);
  }
}

void HomedeckWin32::SetRightStickPeers(int64_t seq, bool row_visible,
                                       const std::wstring& row_name,
                                        const std::wstring& status) {
  if (seq <= right_stick_seq_) {
    return;
  }
  right_stick_seq_ = seq;
  HWND parent = window_ != nullptr ? window_->GetHandle() : nullptr;
  const bool show_row = row_visible && !row_name.empty();
  if (show_row) {
    right_stick_row_peer_.SetName(row_name);
  }
  right_stick_row_peer_.SetVisible(parent, show_row,
                                   [this]() { NotifyRightStickPeer(); });
  const bool show_state = !status.empty();
  if (show_state) {
    right_stick_state_peer_.SetName(status);
  }
  right_stick_state_peer_.SetVisible(parent, show_state, nullptr);
}

void HomedeckWin32::NotifyRightStickPeer() {
  if (channel_ != nullptr) {
    channel_->InvokeMethod("rightStickPeer", nullptr);
  }
}

void HomedeckWin32::SetRetroPeers(int64_t seq, bool row_visible,
                                  const std::wstring& sign_in_name,
                                  const std::wstring& sign_out_name,
                                  const std::wstring& status, bool typing) {
  if (seq <= retro_seq_) {
    return;
  }
  retro_seq_ = seq;
  retro_typing_ = row_visible && typing;
  HWND parent = window_ != nullptr ? window_->GetHandle() : nullptr;
  // Showing / hiding a peer HWND and raising UIA events can pump messages,
  // so a newer setRetroPeers can run nested inside this one (CI a45e4d8:
  // the sign-out's final `retro-state` was overwritten by the stale one it
  // interrupted and reached UIA only ~15 s later). Write the status first,
  // and stop as soon as a newer call has run.
  const bool show_state = !status.empty();
  if (show_state) {
    retro_state_peer_.SetName(status);
  }
  retro_state_peer_.SetVisible(parent, show_state, nullptr);
  const auto button = [&](SettingsUiaPeer& peer, const std::wstring& name,
                          const char* action) {
    if (retro_seq_ != seq) {
      return;
    }
    const bool show = row_visible && !name.empty();
    if (show) {
      peer.SetName(name);
    }
    peer.SetVisible(parent, show, [this, action]() {
      RestoreRetroViewFocus(action);
      NotifyRetroPeer(action);
    });
  };
  button(retro_signin_peer_, sign_in_name, "signin");
  button(retro_signout_peer_, sign_out_name, "signout");
}

void HomedeckWin32::RestoreRetroViewFocus(const char* action) {
  // M97 (Ally #129 RA3) diagnostics only: the sign-in sheet types through
  // the keyboard, so at a RetroAchievements peer action the Flutter view
  // should hold keyboard focus whenever HomeDeck is foreground (the top-
  // level window forwards WM_SETFOCUS to it; peers refuse focus). If it
  // does not, trace who holds it. Focus is not moved here: doing it inside
  // the Invoke reordered the view-focus event with the action (sign-out
  // state reached UIA ~15 s late in CI at fcf53b3).
  HWND top = window_ != nullptr ? window_->GetHandle() : nullptr;
  if (top == nullptr || GetForegroundWindow() != top) {
    return;
  }
  HWND view = FindWindowExW(top, nullptr, L"FLUTTERVIEW", nullptr);
  HWND focus = GetFocus();
  if (view == nullptr || focus == view) {
    return;
  }
  wchar_t holder[64] = L"none";
  if (focus != nullptr) {
    GetClassNameW(focus, holder,
                  static_cast<int>(sizeof(holder) / sizeof(holder[0])));
  }
  // Window class names are ASCII; keep the trace line plain.
  std::string from;
  for (const wchar_t* c = holder; *c != L'\0'; ++c) {
    from.push_back(*c < 0x80 ? static_cast<char>(*c) : '?');
  }
  AppendScanTrace(std::string("retro_peer_focus action=") + action +
                  " view=0 holder=" + from);
}

void HomedeckWin32::NotifyRetroPeer(const char* action) {
  if (channel_ != nullptr) {
    channel_->InvokeMethod(
        "retroPeer",
        std::make_unique<flutter::EncodableValue>(std::string(action)));
  }
}

void HomedeckWin32::SetDisplayPeers(int64_t seq, bool row_visible,
                                    const std::wstring& hints_name,
                                    const std::wstring& status_name,
                                    const std::wstring& status,
                                    const std::wstring& geometry) {
  if (seq <= display_seq_) {
    return;
  }
  display_seq_ = seq;
  HWND parent = window_ != nullptr ? window_->GetHandle() : nullptr;
  const auto row = [&](SettingsUiaPeer& peer, const std::wstring& name,
                       const char* action) {
    const bool show = row_visible && !name.empty();
    if (show) {
      peer.SetName(name);
    }
    peer.SetVisible(parent, show,
                    [this, action]() { NotifyDisplayPeer(action); });
  };
  row(display_hints_peer_, hints_name, "hints");
  row(display_status_peer_, status_name, "status");
  const bool show_state = !status.empty();
  if (show_state) {
    display_state_peer_.SetName(status);
  }
  display_state_peer_.SetVisible(parent, show_state, nullptr);
  const bool show_geometry = !geometry.empty();
  if (show_geometry) {
    display_geometry_peer_.SetName(geometry);
  }
  display_geometry_peer_.SetVisible(parent, show_geometry, nullptr);
}

void HomedeckWin32::NotifyDisplayPeer(const char* row) {
  if (channel_ != nullptr) {
    channel_->InvokeMethod(
        "displayPeer",
        std::make_unique<flutter::EncodableValue>(std::string(row)));
  }
}

void HomedeckWin32::SetAutoArtPeers(int64_t seq, bool row_visible,
                                    const std::wstring& toggle_name,
                                    const std::wstring& run_name,
                                    const std::wstring& status) {
  if (seq <= autoart_seq_) {
    return;
  }
  autoart_seq_ = seq;
  HWND parent = window_ != nullptr ? window_->GetHandle() : nullptr;
  const auto row = [&](SettingsUiaPeer& peer, const std::wstring& name,
                       const char* action) {
    const bool show = row_visible && !name.empty();
    if (show) {
      peer.SetName(name);
    }
    peer.SetVisible(parent, show,
                    [this, action]() { NotifyAutoArtPeer(action); });
  };
  row(autoart_toggle_peer_, toggle_name, "toggle");
  row(autoart_run_peer_, run_name, "run");
  const bool show_state = !status.empty();
  if (show_state) {
    autoart_state_peer_.SetName(status);
  }
  autoart_state_peer_.SetVisible(parent, show_state, nullptr);
}

void HomedeckWin32::NotifyAutoArtPeer(const char* row) {
  if (channel_ != nullptr) {
    channel_->InvokeMethod(
        "autoArtPeer",
        std::make_unique<flutter::EncodableValue>(std::string(row)));
  }
}

void HomedeckWin32::SetCustomMusicPeers(int64_t seq, bool row_visible,
                                        const std::wstring& row_name,
                                        const std::wstring& status,
                                        bool picker_open) {
  if (seq <= custom_music_seq_) {
    return;
  }
  custom_music_seq_ = seq;
  HWND parent = window_ != nullptr ? window_->GetHandle() : nullptr;
  const bool show_row = row_visible && !row_name.empty();
  if (show_row) {
    custom_music_row_peer_.SetName(row_name);
  }
  custom_music_row_peer_.SetVisible(
      parent, show_row, [this]() { NotifyCustomMusicPeer("open"); });
  const bool show_state = !status.empty();
  if (show_state) {
    custom_music_state_peer_.SetName(status);
  }
  custom_music_state_peer_.SetVisible(parent, show_state, nullptr);
  custom_music_select_peer_.SetVisible(
      parent, picker_open, [this]() { NotifyCustomMusicPeer("select"); });
  custom_music_back_peer_.SetVisible(
      parent, picker_open, [this]() { NotifyCustomMusicPeer("back"); });
}

void HomedeckWin32::SetMotionPeers(int64_t seq, bool row_visible,
                                   const std::wstring& transition_name,
                                   const std::wstring& heroes_name,
                                   const std::wstring& settle_name,
                                   const std::wstring& status) {
  if (seq <= motion_seq_) {
    return;
  }
  motion_seq_ = seq;
  HWND parent = window_ != nullptr ? window_->GetHandle() : nullptr;
  const auto row = [&](SettingsUiaPeer& peer, const std::wstring& name,
                       const char* action) {
    const bool show = row_visible && !name.empty();
    if (show) {
      peer.SetName(name);
    }
    peer.SetVisible(parent, show,
                    [this, action]() { NotifyMotionPeer(action); });
  };
  row(motion_transition_peer_, transition_name, "transition");
  row(motion_heroes_peer_, heroes_name, "heroes");
  row(motion_settle_peer_, settle_name, "settle");
  const bool show_state = !status.empty();
  if (show_state) {
    motion_state_peer_.SetName(status);
  }
  motion_state_peer_.SetVisible(parent, show_state, nullptr);
}

void HomedeckWin32::NotifyMotionPeer(const char* row) {
  if (channel_ != nullptr) {
    channel_->InvokeMethod(
        "motionPeer",
        std::make_unique<flutter::EncodableValue>(std::string(row)));
  }
}

void HomedeckWin32::NotifyCustomMusicPeer(const char* action) {
  if (channel_ != nullptr) {
    channel_->InvokeMethod(
        "customMusicPeer",
        std::make_unique<flutter::EncodableValue>(std::string(action)));
  }
}

void HomedeckWin32::SetRomFolderPeers(int64_t seq, bool add_visible,
                                      const std::wstring& remove_name,
                                      const std::wstring& status,
                                      bool browse_open) {
  if (seq <= rom_folders_seq_) {
    return;
  }
  rom_folders_seq_ = seq;
  HWND parent = window_ != nullptr ? window_->GetHandle() : nullptr;
  const bool show_state = !status.empty();
  if (show_state) {
    rom_folders_state_peer_.SetName(status);
  }
  rom_folders_state_peer_.SetVisible(parent, show_state, nullptr);
  rom_add_peer_.SetVisible(parent, add_visible,
                           [this]() { NotifyRomFolderPeer("add"); });
  const bool show_remove = !remove_name.empty();
  if (show_remove) {
    rom_remove_peer_.SetName(remove_name);
  }
  rom_remove_peer_.SetVisible(parent, show_remove,
                              [this]() { NotifyRomFolderPeer("remove"); });
  rom_browse_down_peer_.SetVisible(parent, browse_open,
                                   [this]() { NotifyRomFolderPeer("down"); });
  rom_browse_open_peer_.SetVisible(parent, browse_open,
                                   [this]() { NotifyRomFolderPeer("open"); });
  rom_browse_up_peer_.SetVisible(parent, browse_open,
                                 [this]() { NotifyRomFolderPeer("up"); });
  rom_browse_use_peer_.SetVisible(parent, browse_open,
                                  [this]() { NotifyRomFolderPeer("use"); });
}

void HomedeckWin32::NotifyRomFolderPeer(const char* action) {
  if (channel_ != nullptr) {
    channel_->InvokeMethod(
        "romFolderPeer",
        std::make_unique<flutter::EncodableValue>(std::string(action)));
  }
}

void HomedeckWin32::SetCollectionHomePeers(int64_t seq,
                                           const std::wstring& status,
                                           bool pin, bool unpin, bool open,
                                           bool reorder, bool reordering) {
  if (seq <= collection_home_seq_) {
    return;
  }
  collection_home_seq_ = seq;
  HWND parent = window_ != nullptr ? window_->GetHandle() : nullptr;
  const bool visible = !status.empty();
  collection_home_focus_ = visible && open;
  collection_reordering_ = visible && reordering;
  if (visible) {
    collection_home_state_peer_.SetName(status);
  }
  collection_home_state_peer_.SetVisible(parent, visible, nullptr);
  collection_home_pin_peer_.SetVisible(
      parent, visible && pin, [this]() { NotifyCollectionHomePeer("pin"); });
  collection_home_unpin_peer_.SetVisible(
      parent, visible && unpin,
      [this]() { NotifyCollectionHomePeer("unpin"); });
  collection_home_open_peer_.SetVisible(
      parent, visible && open, [this]() { NotifyCollectionHomePeer("open"); });
  collection_reorder_peer_.SetVisible(
      parent, visible && reorder,
      [this]() { NotifyCollectionHomePeer("reorder"); });
  collection_reorder_drop_peer_.SetVisible(
      parent, collection_reordering_,
      [this]() { NotifyCollectionHomePeer("drop"); });
  collection_reorder_cancel_peer_.SetVisible(
      parent, collection_reordering_,
      [this]() { NotifyCollectionHomePeer("cancel"); });
}

void HomedeckWin32::NotifyCollectionHomePeer(const char* action) {
  if (channel_ != nullptr) {
    channel_->InvokeMethod(
        "collectionHomePeer",
        std::make_unique<flutter::EncodableValue>(std::string(action)));
  }
}

void HomedeckWin32::NotifyNotificationsPeer(const char* action) {
  if (channel_ != nullptr) {
    channel_->InvokeMethod(
        "notificationsPeer",
        std::make_unique<flutter::EncodableValue>(std::string(action)));
  }
}

void HomedeckWin32::NotifyGameSettingsPeer(const char* action) {
  if (channel_ != nullptr) {
    channel_->InvokeMethod(
        "gameSettingsPeer",
        std::make_unique<flutter::EncodableValue>(std::string(action)));
  }
}

void HomedeckWin32::SetAppearancePeers(int64_t seq,
                                       const std::wstring& status) {
  if (seq <= appearance_seq_) {
    return;
  }
  appearance_seq_ = seq;
  HWND parent = window_ != nullptr ? window_->GetHandle() : nullptr;
  const bool visible = !status.empty();
  if (visible) {
    appearance_state_peer_.SetName(status);
  }
  appearance_state_peer_.SetVisible(parent, visible, nullptr);
  appearance_accent_peer_.SetVisible(
      parent, visible, [this]() { NotifyAppearancePeer("accent"); });
  appearance_blur_peer_.SetVisible(
      parent, visible, [this]() { NotifyAppearancePeer("blur"); });
  appearance_bgopacity_peer_.SetVisible(
      parent, visible, [this]() { NotifyAppearancePeer("bgopacity"); });
  appearance_gradient_peer_.SetVisible(
      parent, visible, [this]() { NotifyAppearancePeer("gradient"); });
  appearance_font_peer_.SetVisible(
      parent, visible, [this]() { NotifyAppearancePeer("font"); });
  appearance_borders_peer_.SetVisible(
      parent, visible, [this]() { NotifyAppearancePeer("borders"); });
  appearance_icons_peer_.SetVisible(
      parent, visible, [this]() { NotifyAppearancePeer("icons"); });
  appearance_reset_peer_.SetVisible(
      parent, visible, [this]() { NotifyAppearancePeer("reset"); });
  appearance_layout_standard_peer_.SetVisible(
      parent, visible, [this]() { NotifyAppearancePeer("layout-standard"); });
  appearance_layout_carousel_peer_.SetVisible(
      parent, visible, [this]() { NotifyAppearancePeer("layout-carousel"); });
  appearance_layout_xmb_peer_.SetVisible(
      parent, visible, [this]() { NotifyAppearancePeer("layout-xmb"); });
}

void HomedeckWin32::SetHomeLayoutPeer(int64_t seq,
                                      const std::wstring& status) {
  if (seq <= home_layout_seq_) {
    return;
  }
  home_layout_seq_ = seq;
  const ULONGLONG timing_start = LayoutTimingEnabled() ? GetTickCount64() : 0;
  HWND parent = window_ != nullptr ? window_->GetHandle() : nullptr;
  if (!status.empty()) {
    home_layout_state_peer_.SetName(status);
  }
  home_layout_state_peer_.SetVisible(parent, !status.empty(), nullptr);
  if (LayoutTimingEnabled() && !status.empty()) {
    const ULONGLONG now = GetTickCount64();
    AppendScanTrace("layout_peer seq=" + std::to_string(seq) +
                    " nudge_to_peer_ms=" +
                    (layout_nudge_tick_ == 0 ? std::string("none")
                                            : std::to_string(now - layout_nudge_tick_)) +
                    " update_ms=" + std::to_string(now - timing_start));
  }
}

void HomedeckWin32::NotifyAppearancePeer(const char* action) {
  if (channel_ != nullptr) {
    channel_->InvokeMethod(
        "appearancePeer",
        std::make_unique<flutter::EncodableValue>(std::string(action)));
  }
}

void HomedeckWin32::NotifyGameDetailPeer(const char* action) {
  if (channel_ != nullptr) {
    channel_->InvokeMethod(
        "gameDetailPeer",
        std::make_unique<flutter::EncodableValue>(std::string(action)));
  }
}

void HomedeckWin32::SetSearchPeers(int64_t seq, bool open_visible,
                                   const std::wstring& status,
                                   bool recent_visible, bool filters_visible,
                                   bool filter_clear_visible) {
  if (seq <= search_seq_) {
    return;
  }
  search_seq_ = seq;
  HWND parent = window_ != nullptr ? window_->GetHandle() : nullptr;
  const bool open = !status.empty();
  search_open_ = open;
  search_open_peer_.SetOnInvokeNow([this]() { BeginPeerNavigation(); });
  search_open_peer_.SetOnInvokeCancelled([this]() { EndPeerNavigation(); });
  search_open_peer_.SetVisible(parent, open_visible,
      [this]() { NotifyNavigationPeer("searchPeer", "open", true); });
  if (open) {
    search_state_peer_.SetName(status);
  }
  search_state_peer_.SetVisible(parent, open, nullptr);
  search_activate_peer_.SetVisible(
      parent, open, [this]() { NotifySearchPeer("activate"); });
  search_next_peer_.SetVisible(parent, open,
                               [this]() { NotifySearchPeer("next"); });
  search_previous_peer_.SetVisible(
      parent, open, [this]() { NotifySearchPeer("previous"); });
  search_detail_peer_.SetVisible(parent, open,
                                 [this]() { NotifySearchPeer("detail"); });
  search_back_peer_.SetVisible(parent, open,
                               [this]() { NotifySearchPeer("back"); });
  const bool recent = open && recent_visible;
  search_recent_run_peer_.SetVisible(
      parent, recent, [this]() { NotifySearchPeer("recent-run"); });
  search_recent_remove_peer_.SetVisible(
      parent, recent, [this]() { NotifySearchPeer("recent-remove"); });
  search_recent_next_peer_.SetVisible(
      parent, recent, [this]() { NotifySearchPeer("recent-next"); });
  search_recent_previous_peer_.SetVisible(
      parent, recent, [this]() { NotifySearchPeer("recent-previous"); });
  const bool filters = open && filters_visible;
  search_filter_next_peer_.SetVisible(
      parent, filters, [this]() { NotifySearchPeer("filter-next"); });
  search_filter_previous_peer_.SetVisible(
      parent, filters, [this]() { NotifySearchPeer("filter-previous"); });
  search_filter_clear_peer_.SetVisible(
      parent, open && filter_clear_visible,
      [this]() { NotifySearchPeer("filter-clear"); });
}

void HomedeckWin32::NotifySearchPeer(const char* action) {
  if (channel_ != nullptr) {
    channel_->InvokeMethod(
        "searchPeer",
        std::make_unique<flutter::EncodableValue>(std::string(action)));
  }
}

void HomedeckWin32::SetTileMenuPeer(int64_t seq, const std::wstring& status) {
  if (seq <= tile_menu_seq_) {
    return;
  }
  tile_menu_seq_ = seq;
  HWND parent = window_ != nullptr ? window_->GetHandle() : nullptr;
  const bool visible = !status.empty();
  // The runner owns Enter while the menu is open (see HandleEnter).
  tile_menu_open_ = visible;
  if (visible) {
    tile_menu_state_peer_.SetName(status);
  }
  tile_menu_state_peer_.SetVisible(parent, visible, nullptr);
}

void HomedeckWin32::SetCollectionPeers(int64_t seq, const std::wstring& status,
                                       bool add, bool create, bool overlay,
                                       bool manage, bool remove, bool typing) {
  if (seq <= collections_seq_) {
    return;
  }
  collections_seq_ = seq;
  HWND parent = window_ != nullptr ? window_->GetHandle() : nullptr;
  const bool on = !status.empty();
  collection_overlay_ = on && overlay;
  collection_typing_ = on && typing;
  collection_opening_ = false;
  const auto opening = [this]() {
    collection_opening_ = true;
    collection_opening_tick_ = GetTickCount();
  };
  collection_add_peer_.SetOnInvokeNow(opening);
  collection_new_peer_.SetOnInvokeNow(opening);
  collection_rename_peer_.SetOnInvokeNow(opening);
  collection_delete_peer_.SetOnInvokeNow(opening);
  if (on) {
    collections_state_peer_.SetName(status);
  }
  // Show / hide can pump messages (UIA COM), so a newer call may run nested
  // inside this one. Once it has, stop: the rest of this call is stale.
  const auto stale = [this, seq]() { return collections_seq_ != seq; };
  collections_state_peer_.SetVisible(parent, on, nullptr);
  if (stale()) {
    return;
  }
  collection_add_peer_.SetVisible(parent, on && add,
                                  [this]() { NotifyCollectionsPeer("add"); });
  if (stale()) {
    return;
  }
  collection_new_peer_.SetVisible(parent, on && create,
                                  [this]() { NotifyCollectionsPeer("new"); });
  if (stale()) {
    return;
  }
  collection_confirm_peer_.SetVisible(
      parent, collection_overlay_,
      [this]() { NotifyCollectionsPeer("confirm"); });
  if (stale()) {
    return;
  }
  collection_cancel_peer_.SetVisible(
      parent, collection_overlay_,
      [this]() { NotifyCollectionsPeer("cancel"); });
  if (stale()) {
    return;
  }
  collection_rename_peer_.SetVisible(
      parent, on && manage, [this]() { NotifyCollectionsPeer("rename"); });
  if (stale()) {
    return;
  }
  collection_delete_peer_.SetVisible(
      parent, on && manage, [this]() { NotifyCollectionsPeer("delete"); });
  if (stale()) {
    return;
  }
  collection_remove_peer_.SetVisible(
      parent, on && remove, [this]() { NotifyCollectionsPeer("remove"); });
}

void HomedeckWin32::NotifyCollectionsPeer(const char* action) {
  if (channel_ != nullptr) {
    channel_->InvokeMethod(
        "collectionsPeer",
        std::make_unique<flutter::EncodableValue>(std::string(action)));
  }
}

HomedeckWin32::SearchKey HomedeckWin32::ClassifySearchKey(
    DWORD vk, int rc, const wchar_t* buf, bool symbols) {
  SearchKey key;
  if (vk == VK_BACK) {
    key.kind = SearchKey::Kind::kBack;
    key.ch = static_cast<wchar_t>(VK_BACK);
    return key;
  }
  if (rc < 0) {
    // Dead key: |buf| holds its spacing form (`^`, `¨`, `´`, `~`, …).
    if (buf[0] >= 0x20 && buf[0] != 0x7F) {
      key.kind = SearchKey::Kind::kDead;
      key.ch = buf[0];
    }
    return key;
  }
  if (rc != 1) {
    return key;  // Nothing, or a multi-character ligature.
  }
  const wchar_t ch = buf[0];
  if (ch == L' ') {
    key.kind = SearchKey::Kind::kChar;
    key.ch = ch;
    return key;
  }
  // M82: Game settings arguments / working folder also take printable
  // ASCII punctuation (`-`, `\`, `:`, `"`, …).
  if (symbols && ch > 0x20 && ch < 0x7F) {
    key.kind = SearchKey::Kind::kChar;
    key.ch = ch;
    return key;
  }
  // Never insert control characters, surrogates or symbols.
  if (ch < 0x20 || (ch >= 0x7F && ch < 0xA0) ||
      (ch >= 0xD800 && ch <= 0xDFFF) || !IsCharAlphaNumericW(ch)) {
    return key;
  }
  key.kind = SearchKey::Kind::kChar;
  key.ch = ch;
  return key;
}

HomedeckWin32::SearchKey HomedeckWin32::TranslateSearchKey(DWORD vk,
                                                           DWORD scan,
                                                           bool symbols) {
  if (vk == VK_BACK) {
    return ClassifySearchKey(vk, 0, L"");
  }
  if (vk == VK_PACKET) {
    // SendInput KEYEVENTF_UNICODE (on-screen keyboards, IMEs, harness): the
    // scan code is the UTF-16 unit itself.
    const wchar_t packet[2] = {static_cast<wchar_t>(scan & 0xFFFF), 0};
    return ClassifySearchKey(vk, 1, packet, symbols);
  }
  const auto down = [](int key) {
    return (GetAsyncKeyState(key) & 0x8000) != 0;
  };
  if (down(VK_LWIN) || down(VK_RWIN)) {
    return SearchKey{};
  }
  // AltGr is Right Alt (Windows also reports a fake Left Ctrl with it).
  // Any other Ctrl / Alt chord is a shortcut, not typing.
  const bool alt_gr = down(VK_RMENU);
  if (!alt_gr && (down(VK_CONTROL) || down(VK_MENU))) {
    return SearchKey{};
  }
  BYTE state[256] = {};
  if (down(VK_SHIFT)) {
    state[VK_SHIFT] = 0x80;
    state[down(VK_RSHIFT) ? VK_RSHIFT : VK_LSHIFT] = 0x80;
  }
  if ((GetKeyState(VK_CAPITAL) & 0x0001) != 0) {
    state[VK_CAPITAL] = 0x01;
  }
  if ((GetKeyState(VK_NUMLOCK) & 0x0001) != 0) {
    state[VK_NUMLOCK] = 0x01;
  }
  if (alt_gr) {
    state[VK_CONTROL] = state[VK_LCONTROL] = 0x80;
    state[VK_MENU] = state[VK_RMENU] = 0x80;
  }
  HWND foreground = GetForegroundWindow();
  const DWORD thread =
      foreground != nullptr ? GetWindowThreadProcessId(foreground, nullptr)
                            : 0;
  HKL layout = GetKeyboardLayout(thread);
  if (scan == 0) {
    scan = MapVirtualKeyExW(vk, MAPVK_VK_TO_VSC, layout);
  }
  wchar_t buf[8] = {};
  // Bit 2: do not change the keyboard state (no dead-key buffer side
  // effects for the window that gets the key; Windows 10 1607+).
  const int rc = ToUnicodeEx(vk, scan, state, buf,
                             static_cast<int>(sizeof(buf) / sizeof(buf[0])),
                             0x4, layout);
  return ClassifySearchKey(vk, rc, buf, symbols);
}

bool HomedeckWin32::PostSearchKey(const SearchKey& key) {
  HWND hwnd = window_ != nullptr ? window_->GetHandle() : nullptr;
  if (key.kind == SearchKey::Kind::kNone || hwnd == nullptr) {
    return false;
  }
  PostMessageW(hwnd, WM_HOMEDECK_SEARCH_CHAR, static_cast<WPARAM>(key.ch),
               key.kind == SearchKey::Kind::kDead ? 1 : 0);
  return true;
}

void HomedeckWin32::HandleSearchChar(WPARAM ch, bool dead) {
  if (picking_file_ || channel_ == nullptr || ch == 0) {
    return;
  }
  std::string key;
  if (ch == VK_BACK && !dead) {
    key = "back";
  } else {
    // M80: any BMP letter, UTF-8 encoded (é, ñ, …).
    const wchar_t wide[2] = {static_cast<wchar_t>(ch & 0xFFFF), 0};
    char utf8[8] = {};
    const int written = WideCharToMultiByte(CP_UTF8, 0, wide, 1, utf8,
                                            sizeof(utf8), nullptr, nullptr);
    if (written <= 0) {
      return;
    }
    key.assign(utf8, static_cast<size_t>(written));
    if (dead) {
      key = "dead:" + key;
    }
  }
  channel_->InvokeMethod("searchChar",
                         std::make_unique<flutter::EncodableValue>(key));
}

void HomedeckWin32::HandleFirstFrameShown() {
  if (!autostart_launch_) {
    return;
  }
  ClaimAutostartForeground();
  HWND hwnd = window_ != nullptr ? window_->GetHandle() : nullptr;
  if (hwnd != nullptr) {
    SetTimer(hwnd, kAutostartForegroundTimerId, kAutostartForegroundRetryMs,
             AutostartForegroundTimerProc);
  }
}

void CALLBACK HomedeckWin32::AutostartForegroundTimerProc(HWND hwnd, UINT,
                                                          UINT_PTR id, DWORD) {
  KillTimer(hwnd, id);
  if (instance_ != nullptr) {
    instance_->ClaimAutostartForeground();
  }
}

void HomedeckWin32::ClaimAutostartForeground() {
  if (IsOurForeground()) {
    return;
  }
  if (!IsShellWindow(GetForegroundWindow())) {
    return;
  }
  BringHomeDeckToForeground();
}

void HomedeckWin32::NotifyEmptyRescan() {
  HWND hwnd = window_ != nullptr ? window_->GetHandle() : nullptr;
  if (hwnd == nullptr) {
    AllyM60Breadcrumb("notify_empty_rescan_skipped_no_hwnd");
    return;
  }
  // Runs inside IInvokeProvider::Invoke: hand off to the UI thread and do no
  // Dart work here (the request kicks after Invoke returns).
  AllyM60Breadcrumb("notify_empty_rescan");
  SendMessageW(hwnd, WM_HOMEDECK_KICK_EMPTY_RESCAN, kEmptyRescanKickNotify, 0);
}

void HomedeckWin32::HandleShowRescanningPeer(bool arm_hold) {
  HWND parent = window_ != nullptr ? window_->GetHandle() : nullptr;
  library_rescanning_peer_.Reveal(parent, arm_hold);
}

void HomedeckWin32::ConfirmBusyPeerInvoke() {
  library_rescanning_peer_.ConfirmBusyInvoke();
  BeginEmptyRescanRequest("confirm");
}

void HomedeckWin32::HandleCancelUnconfirmedBusy() {
  library_rescanning_peer_.CancelUnconfirmedBusy();
}

void HomedeckWin32::FlushBusyPeerPublish() {
  HWND parent = window_ != nullptr ? window_->GetHandle() : nullptr;
  if (parent == nullptr) {
    return;
  }
  library_rescanning_peer_.FlushPublishedPeer(parent);
}

void HomedeckWin32::BeginEmptyRescanRequest(const char* source) {
  HWND hwnd = window_ != nullptr ? window_->GetHandle() : nullptr;
  char line[160];
  if (hwnd == nullptr) {
    std::snprintf(line, sizeof(line),
                  "empty_rescan_request_skipped_no_hwnd src=%s", source);
    AllyM60Breadcrumb(line);
    return;
  }
  if (empty_rescan_pending_ && !EmptyRescanRequestExpired()) {
    std::snprintf(line, sizeof(line),
                  "empty_rescan_request_already_pending seq=%lld src=%s",
                  static_cast<long long>(empty_rescan_seq_), source);
    AllyM60Breadcrumb(line);
    return;
  }
  empty_rescan_seq_ += 1;
  empty_rescan_pending_ = true;
  empty_rescan_begin_tick_ = GetTickCount();
  empty_rescan_last_kick_tick_ = 0;
  empty_rescan_attempts_ = 0;
  empty_rescan_skip_logged_ = 0;
  empty_rescan_watch_->current_seq.store(empty_rescan_seq_);
  // Ack checks only read breadcrumbs after this marker, so a
  // dart_empty_rescan left by an earlier run cannot count as this ack.
  std::snprintf(line, sizeof(line), "kick_session_begin seq=%lld",
                static_cast<long long>(empty_rescan_seq_));
  AllyM60BreadcrumbSessionMark(line);
  std::snprintf(line, sizeof(line), "empty_rescan_request_armed seq=%lld src=%s",
                static_cast<long long>(empty_rescan_seq_), source);
  AllyM60Breadcrumb(line);
  if (!PostMessageW(hwnd, WM_HOMEDECK_KICK_EMPTY_RESCAN,
                    kEmptyRescanKickRequest,
                    static_cast<LPARAM>(empty_rescan_seq_))) {
    AllyM60Breadcrumb("empty_rescan_request_post_failed");
  }
  ArmEmptyRescanRetimer();
  StartEmptyRescanWatchdog(empty_rescan_seq_);
}

bool HomedeckWin32::EmptyRescanRequestExpired() {
  if (!empty_rescan_pending_) {
    return false;
  }
  if (GetTickCount() - empty_rescan_begin_tick_ < kEmptyRescanGiveUpMs) {
    return false;
  }
  char line[160];
  std::snprintf(line, sizeof(line),
                "empty_rescan_request_exhausted seq=%lld attempts=%d",
                static_cast<long long>(empty_rescan_seq_),
                empty_rescan_attempts_);
  AllyM60Breadcrumb(line);
  empty_rescan_pending_ = false;
  StopEmptyRescanRetimer();
  return true;
}

void HomedeckWin32::LogEmptyRescanSkipOnce(unsigned bit, const char* reason,
                                           const char* source) {
  if ((empty_rescan_skip_logged_ & bit) != 0) {
    return;
  }
  empty_rescan_skip_logged_ |= bit;
  char line[160];
  std::snprintf(line, sizeof(line),
                "kick_empty_rescan_skipped_%s src=%s seq=%lld", reason, source,
                static_cast<long long>(empty_rescan_seq_));
  AllyM60Breadcrumb(line);
}

void HomedeckWin32::HandleKickEmptyRescan(WPARAM source, LPARAM seq) {
  const char* src = EmptyRescanKickSourceName(source);
  if (source == kEmptyRescanKickNotify) {
    // Inside Invoke (SendMessage): keep the Invoked HWND alive until the
    // posted flush, and arm the request if Confirm did not.
    empty_rescan_peer_.SetDeferDestroy(true);
    BeginEmptyRescanRequest("notify");
    HWND hwnd = window_ != nullptr ? window_->GetHandle() : nullptr;
    if (hwnd != nullptr) {
      PostMessageW(hwnd, WM_HOMEDECK_EMPTY_RESCAN, 0, 0);
    }
    return;
  }
  if (EmptyRescanRequestExpired() || !empty_rescan_pending_) {
    const int64_t acked = empty_rescan_watch_->acked_seq.load();
    if (empty_rescan_seq_ != 0 && acked >= empty_rescan_seq_) {
      LogEmptyRescanSkipOnce(kSkipAcked, "acked", src);
    } else {
      LogEmptyRescanSkipOnce(kSkipNoRequest, "no_request", src);
    }
    StopEmptyRescanRetimer();
    return;
  }
  if (seq != 0 && static_cast<int64_t>(seq) != empty_rescan_seq_) {
    LogEmptyRescanSkipOnce(kSkipStaleSeq, "stale_seq", src);
    return;
  }
  if (in_empty_rescan_kick_) {
    LogEmptyRescanSkipOnce(kSkipReentrant, "reentrant", src);
    return;
  }
  if (channel_ == nullptr) {
    LogEmptyRescanSkipOnce(kSkipNoChannel, "no_channel", src);
    return;
  }
  const DWORD now = GetTickCount();
  if (empty_rescan_attempts_ > 0 &&
      now - empty_rescan_last_kick_tick_ < kEmptyRescanMinKickGapMs) {
    return;
  }
  KickEmptyRescanChannel(src);
}

void HomedeckWin32::KickEmptyRescanChannel(const char* source) {
  in_empty_rescan_kick_ = true;
  empty_rescan_attempts_ += 1;
  empty_rescan_last_kick_tick_ = GetTickCount();
  const long long seq = static_cast<long long>(empty_rescan_seq_);
  const bool from_getobject = std::strcmp(source, "getobject") == 0;
  // Never Destroy+Create the busy HWND inside its own WM_GETOBJECT.
  if (!from_getobject) {
    FlushBusyPeerPublish();
  }
  char line[160];
  std::snprintf(line, sizeof(line),
                "kick_empty_rescan_invoke_method_%s seq=%lld attempt=%d ms=%lu",
                source, seq, empty_rescan_attempts_,
                static_cast<unsigned long>(empty_rescan_last_kick_tick_ -
                                           empty_rescan_begin_tick_));
  AllyM60Breadcrumb(line);
  channel_->InvokeMethod("emptyRescan",
                         std::make_unique<flutter::EncodableValue>(
                             static_cast<int64_t>(empty_rescan_seq_)));
  // M61: no forced drain while classic Open is modal; its own loop
  // dispatches the task-runner wake.
  if (picking_file_) {
    LogEmptyRescanSkipOnce(kSkipPickingFile, "drain_picking_file", source);
  } else {
    DrainFlutterTaskRunner(/*force_wake=*/true);
  }
  std::snprintf(line, sizeof(line), "kick_empty_rescan_drained_%s seq=%lld",
                source, seq);
  AllyM60Breadcrumb(line);
  in_empty_rescan_kick_ = false;
  if (empty_rescan_pending_ &&
      AllyM60BreadcrumbHasSinceSession("dart_empty_rescan")) {
    HandleEmptyRescanAck(empty_rescan_seq_, "breadcrumb");
  }
}

void HomedeckWin32::PumpEmptyRescanRequest(UINT message) {
  // SHOW / CONFIRM / CANCEL / KICK can be SendMessage'd from inside a UIA
  // call; WM_ENTERIDLE is the M61 Open-dialog idle ping.
  if (!empty_rescan_pending_ || in_empty_rescan_kick_ ||
      message == WM_ENTERIDLE || message == WM_HOMEDECK_KICK_EMPTY_RESCAN ||
      message == WM_HOMEDECK_SHOW_RESCANNING ||
      message == WM_HOMEDECK_CONFIRM_BUSY_INVOKE ||
      message == WM_HOMEDECK_CANCEL_UNCONFIRMED_BUSY) {
    return;
  }
  if (GetTickCount() - empty_rescan_last_kick_tick_ < kEmptyRescanRetimerMs) {
    return;
  }
  HandleKickEmptyRescan(kEmptyRescanKickPump, 0);
}

void HomedeckWin32::HandleEmptyRescanAck(int64_t seq, const char* via) {
  char line[160];
  if (seq <= 0 || seq != empty_rescan_seq_) {
    std::snprintf(line, sizeof(line),
                  "empty_rescan_ack_ignored seq=%lld current=%lld via=%s",
                  static_cast<long long>(seq),
                  static_cast<long long>(empty_rescan_seq_), via);
    AllyM60Breadcrumb(line);
    return;
  }
  if (empty_rescan_watch_->acked_seq.load() >= seq) {
    return;
  }
  empty_rescan_watch_->acked_seq.store(seq);
  empty_rescan_pending_ = false;
  StopEmptyRescanRetimer();
  std::snprintf(line, sizeof(line),
                "dart_empty_rescan_acked seq=%lld via=%s attempts=%d ms=%lu",
                static_cast<long long>(seq), via, empty_rescan_attempts_,
                static_cast<unsigned long>(GetTickCount() -
                                           empty_rescan_begin_tick_));
  AllyM60Breadcrumb(line);
}

void HomedeckWin32::ArmEmptyRescanRetimer() {
  HWND hwnd = window_ != nullptr ? window_->GetHandle() : nullptr;
  if (hwnd == nullptr || empty_rescan_retimer_armed_) {
    return;
  }
  if (SetTimer(hwnd, kEmptyRescanRetimerId, kEmptyRescanRetimerMs, nullptr) ==
      0) {
    AllyM60Breadcrumb("empty_rescan_retimer_failed");
    return;
  }
  empty_rescan_retimer_armed_ = true;
}

void HomedeckWin32::StopEmptyRescanRetimer() {
  HWND hwnd = window_ != nullptr ? window_->GetHandle() : nullptr;
  if (hwnd != nullptr && empty_rescan_retimer_armed_) {
    KillTimer(hwnd, kEmptyRescanRetimerId);
  }
  empty_rescan_retimer_armed_ = false;
}

void HomedeckWin32::StartEmptyRescanWatchdog(int64_t seq) {
  HWND hwnd = window_ != nullptr ? window_->GetHandle() : nullptr;
  if (hwnd == nullptr) {
    return;
  }
  // WM_TIMER is the lowest-priority message; a steady stream of posted
  // task-runner wakes can starve it. Posts from another thread queue in
  // order with those wakes.
  std::thread([watch = empty_rescan_watch_, hwnd, seq]() {
    const ULONGLONG start = GetTickCount64();
    while (GetTickCount64() - start < kEmptyRescanGiveUpMs) {
      Sleep(kEmptyRescanWatchdogMs);
      if (watch->stop.load() || watch->current_seq.load() != seq ||
          watch->acked_seq.load() >= seq) {
        return;
      }
      if (!PostMessageW(hwnd, WM_HOMEDECK_KICK_EMPTY_RESCAN,
                        kEmptyRescanKickWatchdog, static_cast<LPARAM>(seq))) {
        return;
      }
    }
  }).detach();
}

void HomedeckWin32::HandleEmptyRescanRetimer() {
  HandleKickEmptyRescan(kEmptyRescanKickRetimer, 0);
}

void HomedeckWin32::HandleEmptyRescanInvoke() {
  // Posted from Invoke, so it runs after Invoke returned: publish the busy
  // peer if still pending, then release the Invoked empty-rescan HWND.
  AllyM60Breadcrumb("empty_rescan_invoke_flush");
  FlushBusyPeerPublish();
  empty_rescan_peer_.SetDeferDestroy(false);
}

void HomedeckWin32::HandleAddKey() {
  if (picking_file_) {
    return;
  }
  OutputDebugStringW(L"homedeck: HandleAddKey opening classic Open\n");
  const std::wstring path =
      PickOpenFile(L"Windows apps", L"exe,lnk", L"Add to HomeDeck");
  if (path.empty()) {
    return;
  }
  NotifyPickedPath(path);
}

void HomedeckWin32::HandleScanSteamKey() {
  if (picking_file_) {
    return;
  }
  if (channel_ == nullptr) {
    return;
  }
  OutputDebugStringW(L"homedeck: HandleScanSteamKey → Dart scanSteam\n");
  channel_->InvokeMethod("scanSteam", nullptr);
}

void HomedeckWin32::HandleScanStartMenuKey() {
  if (picking_file_) {
    return;
  }
  if (channel_ == nullptr) {
    return;
  }
  OutputDebugStringW(
      L"homedeck: HandleScanStartMenuKey → Dart scanStartMenu\n");
  channel_->InvokeMethod("scanStartMenu", nullptr);
}

void HomedeckWin32::HandleScanRomsKey() {
  if (picking_file_) {
    return;
  }
  if (channel_ == nullptr) {
    return;
  }
  OutputDebugStringW(L"homedeck: HandleScanRomsKey → Dart scanRoms\n");
  channel_->InvokeMethod("scanRoms", nullptr);
}

void HomedeckWin32::HandleScanEpicKey() {
  if (picking_file_) {
    return;
  }
  if (channel_ == nullptr) {
    return;
  }
  OutputDebugStringW(L"homedeck: HandleScanEpicKey → Dart scanEpic\n");
  channel_->InvokeMethod("scanEpic", nullptr);
}

void HomedeckWin32::HandleScanGogKey() {
  if (picking_file_) {
    return;
  }
  if (channel_ == nullptr) {
    return;
  }
  OutputDebugStringW(L"homedeck: HandleScanGogKey → Dart scanGog\n");
  channel_->InvokeMethod("scanGog", nullptr);
}

void HomedeckWin32::HandleScanUbisoftKey() {
  if (picking_file_) {
    return;
  }
  if (channel_ == nullptr) {
    return;
  }
  OutputDebugStringW(L"homedeck: HandleScanUbisoftKey → Dart scanUbisoft\n");
  channel_->InvokeMethod("scanUbisoft", nullptr);
}

void HomedeckWin32::HandleScanEaKey() {
  if (picking_file_) {
    return;
  }
  if (channel_ == nullptr) {
    return;
  }
  OutputDebugStringW(L"homedeck: HandleScanEaKey → Dart scanEa\n");
  channel_->InvokeMethod("scanEa", nullptr);
}

void HomedeckWin32::HandleScanBattlenetKey() {
  if (picking_file_) {
    return;
  }
  if (channel_ == nullptr) {
    return;
  }
  OutputDebugStringW(L"homedeck: HandleScanBattlenetKey → Dart scanBattlenet\n");
  channel_->InvokeMethod("scanBattlenet", nullptr);
}

void HomedeckWin32::HandleScanXboxKey() {
  if (picking_file_) {
    return;
  }
  if (channel_ == nullptr) {
    return;
  }
  OutputDebugStringW(L"homedeck: HandleScanXboxKey → Dart scanXbox\n");
  channel_->InvokeMethod("scanXbox", nullptr);
}

void HomedeckWin32::HandlePinHomeKey() {
  if (picking_file_) {
    return;
  }
  if (channel_ == nullptr) {
    return;
  }
  OutputDebugStringW(
      L"homedeck: HandlePinHomeKey → Dart pinFocusedToHome\n");
  channel_->InvokeMethod("pinFocusedToHome", nullptr);
}

void HomedeckWin32::HandleRemoveKey() {
  if (picking_file_) {
    return;
  }
  if (channel_ == nullptr) {
    return;
  }
  // Mirror already cleared + armed in the LL hook (Delete→Enter race).
  OutputDebugStringW(
      L"homedeck: HandleRemoveKey → Dart removeFocused\n");
  channel_->InvokeMethod("removeFocused", nullptr);
}

void HomedeckWin32::HandleOpenMenuKey() {
  if (picking_file_) {
    return;
  }
  if (channel_ == nullptr) {
    return;
  }
  // Soft FG reclaim before Dart openMenu so Ally UIA sees Customize Home /
  // Manage Library after OEM_PLUS under brief non-elevated steals.
  BringHomeDeckToForeground();
  OutputDebugStringW(L"homedeck: HandleOpenMenuKey → Dart openMenu\n");
  channel_->InvokeMethod("openMenu", nullptr);
}

void HomedeckWin32::HandleOpenDetailsKey() {
  if (picking_file_) {
    return;
  }
  if (channel_ == nullptr) {
    return;
  }
  OutputDebugStringW(
      L"homedeck: HandleOpenDetailsKey → Dart openDetails\n");
  channel_->InvokeMethod("openDetails", nullptr);
}

void HomedeckWin32::HandleOpenSearchKey() {
  if (picking_file_) {
    return;
  }
  if (channel_ == nullptr) {
    return;
  }
  OutputDebugStringW(
      L"homedeck: HandleOpenSearchKey → Dart openSearch\n");
  channel_->InvokeMethod("openSearch", nullptr);
}

void HomedeckWin32::HandleOpenNotificationsKey() {
  if (picking_file_) {
    return;
  }
  if (channel_ == nullptr) {
    return;
  }
  OutputDebugStringW(
      L"homedeck: HandleOpenNotificationsKey → Dart openNotifications\n");
  channel_->InvokeMethod("openNotifications", nullptr);
}

void HomedeckWin32::HandleOpenFriendsKey() {
  if (picking_file_) {
    return;
  }
  if (channel_ == nullptr) {
    return;
  }
  OutputDebugStringW(
      L"homedeck: HandleOpenFriendsKey → Dart openFriends\n");
  channel_->InvokeMethod("openFriends", nullptr);
}

void HomedeckWin32::HandleOpenRecentsKey() {
  if (picking_file_) {
    return;
  }
  if (channel_ == nullptr) {
    return;
  }
  OutputDebugStringW(
      L"homedeck: HandleOpenRecentsKey → Dart openRecents\n");
  channel_->InvokeMethod("openRecents", nullptr);
}

void HomedeckWin32::HandleGotoAchievementsKey() {
  if (picking_file_) {
    return;
  }
  if (channel_ == nullptr) {
    return;
  }
  OutputDebugStringW(
      L"homedeck: HandleGotoAchievementsKey → Dart gotoAchievements\n");
  channel_->InvokeMethod("gotoAchievements", nullptr);
}

void HomedeckWin32::HandleDismissKey() {
  if (picking_file_) {
    if (dismiss_pending_ != 0) --dismiss_pending_;
    return;
  }
  if (channel_ == nullptr) {
    if (dismiss_pending_ != 0) --dismiss_pending_;
    return;
  }
  OutputDebugStringW(
      L"homedeck: HandleDismissKey → Dart dismissOverlay\n");
  channel_->InvokeMethod(
      "dismissOverlay", nullptr,
      std::make_unique<flutter::MethodResultFunctions<flutter::EncodableValue>>(
          [this](const flutter::EncodableValue*) {
            if (dismiss_pending_ != 0) --dismiss_pending_;
            AppendScanTrace("focus_dismiss acknowledged pending=" +
                            std::to_string(dismiss_pending_));
          },
          [this](const std::string&, const std::string&,
                 const flutter::EncodableValue*) {
            if (dismiss_pending_ != 0) --dismiss_pending_;
            AppendScanTrace("focus_dismiss error");
          },
          [this]() {
            if (dismiss_pending_ != 0) --dismiss_pending_;
            AppendScanTrace("focus_dismiss not_implemented");
          }));
}

void HomedeckWin32::HandleNudgeKey(WPARAM vk) {
  if (picking_file_) {
    EndPeerNavigation();
    return;
  }
  if (channel_ == nullptr) {
    EndPeerNavigation();
    return;
  }
  const char* direction = nullptr;
  switch (vk) {
    case VK_LEFT:
      direction = "left";
      break;
    case VK_UP:
      direction = "up";
      break;
    case VK_RIGHT:
      direction = "right";
      break;
    case VK_DOWN:
      direction = "down";
      break;
    case VK_PRIOR:
      direction = "previousFolder";
      break;
    case VK_NEXT:
      direction = "nextFolder";
      break;
    default:
      EndPeerNavigation();
      return;
  }
  OutputDebugStringW(L"homedeck: HandleNudgeKey → Dart nudge\n");
  if (LayoutTimingEnabled()) {
    layout_nudge_tick_ = GetTickCount64();
    AppendScanTrace(std::string("layout_nudge direction=") + direction);
  }
  RecordRecentsDiagnostic(recents_diagnostic::Event::navigation_sent, window_ ? window_->GetHandle() : nullptr, peer_navigation_pending_);
  NotifyNavigationPeer("nudge", direction, true);
}

void HomedeckWin32::HandleConfirmKey() {
  RecordRecentsDiagnostic(recents_diagnostic::Event::confirm, window_ ? window_->GetHandle() : nullptr, peer_navigation_pending_);
  if (picking_file_) {
    return;
  }
  if (channel_ == nullptr) {
    return;
  }
  OutputDebugStringW(
      L"homedeck: HandleConfirmKey → Dart confirmFocused\n");
  channel_->InvokeMethod("confirmFocused", nullptr);
}

void HomedeckWin32::NotifyPickedPath(const std::wstring& path) {
  if (channel_ == nullptr || path.empty()) {
    return;
  }
  channel_->InvokeMethod(
      "addPickedPath",
      std::make_unique<flutter::EncodableValue>(Utf8FromUtf16(path.c_str())));
}

std::wstring HomedeckWin32::PickOpenFile(const std::wstring& filter_label,
                                         const std::wstring& extensions,
                                         const std::wstring& ok_label) {
  // Automation bypass: Ally / CI can set HOMEDECK_ADD_PATH to a real
  // notepad.exe / .lnk (or a deliberately bad path) and skip the modal.
  wchar_t env_path[32768];
  const DWORD env_len =
      GetEnvironmentVariableW(L"HOMEDECK_ADD_PATH", env_path, ARRAYSIZE(env_path));
  if (env_len > 0 && env_len < ARRAYSIZE(env_path)) {
    OutputDebugStringW(
        L"homedeck: pickOpenFile using HOMEDECK_ADD_PATH bypass\n");
    return std::wstring(env_path, env_len);
  }

  std::wstring filter = BuildFilter(filter_label, extensions);
  wchar_t file[32768] = {};
  PickHookState hook_state;
  hook_state.ok_label = ok_label.c_str();

  OPENFILENAMEW ofn{};
  ofn.lStructSize = sizeof(ofn);
  ofn.hwndOwner = window_ != nullptr ? window_->GetHandle() : nullptr;
  ofn.lpstrFilter = filter.c_str();
  ofn.nFilterIndex = 1;
  ofn.lpstrFile = file;
  ofn.nMaxFile = ARRAYSIZE(file);
  // Exact title Ally Phase2 FindWindow(null, "Open") expects. Class #32770.
  // OK button text is separately "Add to HomeDeck" via PickOpenHook — do not
  // put that string in lpstrTitle.
  ofn.lpstrTitle = L"Open";
  // No OFN_FILEMUSTEXIST so Ally can type a bad/missing .exe path and still
  // get a Dart callback → icons/<id>.png placeholder.
  ofn.Flags = OFN_EXPLORER | OFN_HIDEREADONLY | OFN_NOCHANGEDIR |
              OFN_ENABLEHOOK | OFN_ENABLESIZING;
  ofn.lpfnHook = PickOpenHook;
  ofn.lCustData = reinterpret_cast<LPARAM>(&hook_state);

  if (ofn.hwndOwner != nullptr) {
    SetForegroundWindow(ofn.hwndOwner);
  }

  OutputDebugStringW(L"homedeck: GetOpenFileNameW showing classic Open\n");
  picking_file_ = true;
  const BOOL ok = GetOpenFileNameW(&ofn);
  picking_file_ = false;
  if (!ok) {
    const DWORD err = CommDlgExtendedError();
    if (err != 0) {
      OutputDebugStringW(L"homedeck: GetOpenFileNameW failed (CommDlg error)\n");
    } else {
      OutputDebugStringW(L"homedeck: GetOpenFileNameW cancelled\n");
    }
    return std::wstring();
  }
  OutputDebugStringW(L"homedeck: GetOpenFileNameW accepted path\n");
  return std::wstring(file);
}

bool HomedeckWin32::SetFullscreen(bool fullscreen) {
  if (window_ == nullptr) {
    return false;
  }
  HWND hwnd = window_->GetHandle();
  if (hwnd == nullptr) {
    return false;
  }
  AppendScanTrace(std::string("fullscreen_request value=") +
                  (fullscreen ? "true" : "false") + " prior=" +
                  (fullscreen_ ? "true" : "false") + " watching=" +
                  (watching_active_ ? "true" : "false"));

  if (fullscreen) {
    if (!has_restore_) {
      restore_style_ = GetWindowLongPtr(hwnd, GWL_STYLE);
      GetWindowRect(hwnd, &restore_rect_);
      has_restore_ = true;
    }
    HMONITOR monitor = MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST);
    MONITORINFO info{};
    info.cbSize = sizeof(MONITORINFO);
    RECT target = restore_rect_;
    if (monitor != nullptr && GetMonitorInfo(monitor, &info)) {
      target = info.rcMonitor;
    } else {
      // Observable size change vs Ally harness 1280×720 captioned window.
      target.right = target.left + 1920;
      target.bottom = target.top + 1080;
    }
    SetWindowLongPtr(hwnd, GWL_STYLE, WS_POPUP | WS_VISIBLE);
    SetWindowPos(hwnd, HWND_TOP, target.left, target.top,
                 target.right - target.left, target.bottom - target.top,
                 SWP_FRAMECHANGED | SWP_SHOWWINDOW);
    fullscreen_ = true;
    // Ally Enter / Dart launch apply chrome after ShellExecute — mark so
    // game-exit restore can leave that chrome without touching a prior F11.
    if (watching_active_) {
      entered_fullscreen_for_launch_ = true;
    }
    AppendScanTrace(std::string("fullscreen_applied value=true entered=") +
                    (entered_fullscreen_for_launch_ ? "true" : "false"));
    NotifyFullscreen();
    return true;
  }

  LONG_PTR style =
      has_restore_ ? restore_style_ : (WS_OVERLAPPEDWINDOW | WS_VISIBLE);
  SetWindowLongPtr(hwnd, GWL_STYLE, style);
  RECT rect = has_restore_ ? restore_rect_ : RECT{10, 10, 1290, 810};
  SetWindowPos(hwnd, nullptr, rect.left, rect.top, rect.right - rect.left,
               rect.bottom - rect.top, SWP_FRAMECHANGED | SWP_SHOWWINDOW);
  fullscreen_ = false;
  AppendScanTrace(std::string("fullscreen_applied value=false popup=") +
                  ((GetWindowLongPtr(hwnd, GWL_STYLE) & WS_POPUP) != 0
                       ? "true" : "false") + " restore_popup=" +
                  ((style & WS_POPUP) != 0 ? "true" : "false"));
  NotifyFullscreen();
  return true;
}

bool HomedeckWin32::LaunchInFlight() const {
  return pending_launch_.seq != 0 &&
         GetTickCount64() - pending_launch_.dispatch_tick < kLaunchStaleMs;
}

bool HomedeckWin32::DropLaunch(const std::wstring& path, const char* source) {
  if (LaunchInFlight()) {
    // The press itself cancelled the foreground grant, so grant it again.
    AllowSetForegroundWindow(ASFW_ANY);
    AppendScanTrace(std::string("launch_dropped in_flight path=") + source);
    return true;
  }
  // One confirm, one ShellExecute: a second launch of the same path this
  // soon after dispatch is a duplicate delivery of the same press (Steam
  // queues a second rungameid and starts the game again after it exits).
  if (last_launch_tick_ != 0 &&
      GetTickCount64() - last_launch_tick_ < kLaunchDedupMs &&
      path == last_launch_path_) {
    AllowSetForegroundWindow(ASFW_ANY);
    AppendScanTrace("launch_dedup_dropped path=" +
                      Utf8FromUtf16(path.c_str()));
    return true;
  }
  return false;
}

bool HomedeckWin32::Launch(const std::wstring& path, const std::wstring& args,
                           std::function<void(bool ok)> done,
                           const char* source, const std::wstring& cwd,
                           bool maximized, bool cwd_optional) {
  if (path.empty() || DropLaunch(path, source)) {
    return false;
  }
  if (pending_launch_.seq != 0) {
    // Stale: its worker never reported. Settle it so its caller is not
    // left waiting; a late payload no longer matches and is dropped.
    auto stale = std::move(pending_launch_.done);
    pending_launch_ = PendingLaunch{};
    AppendScanTrace("launch_result ok=false ms=" +
                    std::to_string(kLaunchStaleMs) + " stale=true");
    if (stale) {
      stale(false);
    }
  }
  const ULONGLONG start = GetTickCount64();
  const bool is_uri = LooksLikeLaunchUri(path);
  last_launch_tick_ = start;
  last_launch_path_ = path;
  last_any_launch_tick_ = start;
  pending_launch_.seq = ++launch_seq_;
  pending_launch_.path = path;
  pending_launch_.is_uri = is_uri;
  pending_launch_.dispatch_tick = start;
  pending_launch_.done = std::move(done);
  // ShellExecute from a worker thread: let the launched game (or the store
  // client it hands off to) take the foreground HomeDeck holds now.
  AllowSetForegroundWindow(ASFW_ANY);
  // Bookkeeping precedes ShellExecute/thread creation, independently of any
  // diagnostic enqueue or disk acknowledgement. Acceptance verifies this count.
  native_trace::FileSink().Dispatch();
  const char* kind = is_uri ? "uri" : "exe";
  HWND hwnd = window_ != nullptr ? window_->GetHandle() : nullptr;
  if (hwnd == nullptr || LaunchSyncForTest()) {
    auto* payload = new LaunchDonePayload(
        RunShellExecute(path, args, cwd, maximized, cwd_optional));
    payload->seq = pending_launch_.seq;
    AppendScanTrace(std::string("launch_dispatch path=") + kind +
                    " thread=ui ms=" +
                    std::to_string(GetTickCount64() - start) +
                    " source=" + source +
                    " target=" + Utf8FromUtf16(path.c_str()));
    HandleLaunchDone(reinterpret_cast<LPARAM>(payload));
    return true;
  }
  const uint64_t seq = pending_launch_.seq;
  std::thread([hwnd, seq, path, args, cwd, maximized, cwd_optional]() {
    auto* payload = new LaunchDonePayload(
        RunShellExecute(path, args, cwd, maximized, cwd_optional));
    payload->seq = seq;
    if (!PostMessageW(hwnd, WM_HOMEDECK_LAUNCH_DONE, 0,
                      reinterpret_cast<LPARAM>(payload))) {
      // Window gone: nobody is left to watch or answer.
      if (payload->process != nullptr) {
        CloseHandle(payload->process);
      }
      delete payload;
    }
  }).detach();
  AppendScanTrace(std::string("launch_dispatch path=") + kind +
                  " thread=worker ms=" +
                  std::to_string(GetTickCount64() - start) +
                  " source=" + source +
                  " target=" + Utf8FromUtf16(path.c_str()) +
                  (cwd.empty() && !maximized
                       ? std::string()
                       : std::string(" cwd=") + Utf8FromUtf16(cwd.c_str()) +
                             " max=" + (maximized ? "1" : "0")));
  return true;
}

void HomedeckWin32::HandleLaunchDone(LPARAM lparam) {
  std::unique_ptr<LaunchDonePayload> payload(
      reinterpret_cast<LaunchDonePayload*>(lparam));
  if (payload == nullptr) {
    return;
  }
  if (payload->seq == 0 || payload->seq != pending_launch_.seq) {
    if (payload->process != nullptr) {
      CloseHandle(payload->process);
    }
    return;
  }
  const bool is_uri = pending_launch_.is_uri;
  auto done = std::move(pending_launch_.done);
  if (!payload->ok && pending_launch_.path == last_launch_path_) {
    // A failed launch is not a press to dedupe: the retry must run.
    last_launch_tick_ = 0;
    last_launch_path_.clear();
  }
  if (!payload->ok) {
    last_any_launch_tick_ = 0;
  }
  pending_launch_ = PendingLaunch{};
  AppendScanTrace(std::string("launch_result ok=") +
                  (payload->ok ? "true" : "false") +
                  " ms=" + std::to_string(payload->ms));
  if (payload->ok) {
    // Input during a slow launch cancels the grant made at dispatch; the
    // store client may start the game only after this.
    AllowSetForegroundWindow(ASFW_ANY);
  }
  auto report = [done = std::move(done), ok = payload->ok]() {
    if (done) {
      done(ok);
    }
  };
  if (payload->process != nullptr) {
    if (is_uri) {
      CloseHandle(payload->process);
    } else {
      StartWatchingProcess(payload->process, std::move(report));
      return;
    }
  }
  report();
}

bool HomedeckWin32::WriteFileBytes(const std::wstring& path,
                                   const std::vector<uint8_t>& bytes) {
  if (path.empty() || bytes.empty()) {
    return false;
  }
  // Ensure parent directory exists (icons\).
  const size_t slash = path.find_last_of(L"\\/");
  if (slash != std::wstring::npos && slash > 0) {
    const std::wstring dir = path.substr(0, slash);
    if (!dir.empty()) {
      SHCreateDirectoryExW(nullptr, dir.c_str(), nullptr);
    }
  }
  HANDLE file = CreateFileW(path.c_str(), GENERIC_WRITE, 0, nullptr,
                            CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
  if (file == INVALID_HANDLE_VALUE) {
    return false;
  }
  DWORD written = 0;
  const BOOL ok =
      ::WriteFile(file, bytes.data(), static_cast<DWORD>(bytes.size()),
                  &written, nullptr);
  FlushFileBuffers(file);
  CloseHandle(file);
  return ok && written == bytes.size();
}

bool HomedeckWin32::HandleIconDone(LPARAM lparam) {
  auto* payload = reinterpret_cast<IconDonePayload*>(lparam);
  if (payload == nullptr || payload->result == nullptr) {
    delete payload;
    return true;
  }
  if (payload->png.has_value() && !payload->png->empty()) {
    payload->result->Success(
        flutter::EncodableValue(std::move(payload->png.value())));
  } else {
    payload->result->Success(flutter::EncodableValue());
  }
  delete payload;
  return true;
}

std::optional<std::vector<uint8_t>> HomedeckWin32::ExtractIconPng(
    const std::wstring& path, int size) {
  if (path.empty() || size <= 0) {
    return std::nullopt;
  }
  // Fail fast for Ally "bad path" — do not sit in Shell APIs on missing files.
  const DWORD attrs = GetFileAttributesW(path.c_str());
  if (attrs == INVALID_FILE_ATTRIBUTES) {
    return std::nullopt;
  }

  const HRESULT init = CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
  const bool should_uninit = init == S_OK;
  if (FAILED(init) && init != RPC_E_CHANGED_MODE && init != S_FALSE) {
    return std::nullopt;
  }

  std::vector<std::wstring> sources;
  if (EndsWithIgnoreCase(path, L".lnk")) {
    const std::wstring resolved = ResolveShortcutTarget(path);
    if (!resolved.empty()) {
      sources.push_back(resolved);
    }
  }
  sources.push_back(path);

  std::optional<std::vector<uint8_t>> png;
  for (const auto& source : sources) {
    HICON icon = LoadFileIcon(source, size);
    if (icon == nullptr) {
      continue;
    }
    std::vector<uint8_t> bgra;
    const bool raster_ok = HiconToBgra(icon, size, &bgra);
    DestroyIcon(icon);
    if (!raster_ok) {
      continue;
    }
    std::vector<uint8_t> encoded;
    if (EncodePngWic(bgra, size, &encoded)) {
      png = std::move(encoded);
      break;
    }
  }

  if (should_uninit) {
    CoUninitialize();
  }
  return png;
}

void HomedeckWin32::NotifyFullscreen() {
  if (channel_ == nullptr) {
    return;
  }
  channel_->InvokeMethod(
      "fullscreenChanged",
      std::make_unique<flutter::EncodableValue>(fullscreen_));
}

void HomedeckWin32::NotifyGameExited() {
  if (channel_ == nullptr) {
    return;
  }
  channel_->InvokeMethod("gameExited", nullptr);
}

void HomedeckWin32::NotifyGameSessionEnded() {
  if (channel_ == nullptr) {
    return;
  }
  channel_->InvokeMethod("gameSessionEnded", nullptr);
}

void HomedeckWin32::NotifyLaunchedFocused(const std::wstring& path) {
  if (channel_ == nullptr || path.empty()) {
    return;
  }
  channel_->InvokeMethod(
      "launchedFocused",
      std::make_unique<flutter::EncodableValue>(Utf8FromUtf16(path.c_str())));
}
