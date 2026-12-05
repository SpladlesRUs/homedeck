#include "utils.h"

#include <flutter_windows.h>
#include <io.h>
#include <stdio.h>
#include <windows.h>

#include <cstring>
#include <iostream>
#include <cstdio>

void CreateAndAttachConsole() {
  if (::AllocConsole()) {
    FILE *unused;
    if (freopen_s(&unused, "CONOUT$", "w", stdout)) {
      _dup2(_fileno(stdout), 1);
    }
    if (freopen_s(&unused, "CONOUT$", "w", stderr)) {
      _dup2(_fileno(stdout), 2);
    }
    std::ios::sync_with_stdio();
    FlutterDesktopResyncOutputStreams();
  }
}

std::vector<std::string> GetCommandLineArguments() {
  // Convert the UTF-16 command line arguments to UTF-8 for the Engine to use.
  int argc;
  wchar_t** argv = ::CommandLineToArgvW(::GetCommandLineW(), &argc);
  if (argv == nullptr) {
    return std::vector<std::string>();
  }

  std::vector<std::string> command_line_arguments;

  // Skip the first argument as it's the binary name.
  for (int i = 1; i < argc; i++) {
    command_line_arguments.push_back(Utf8FromUtf16(argv[i]));
  }

  ::LocalFree(argv);

  return command_line_arguments;
}

std::string Utf8FromUtf16(const wchar_t* utf16_string) {
  if (utf16_string == nullptr) {
    return std::string();
  }
  // First, find the length of the string with a safe upper bound (CWE-126).
  // UNICODE_STRING_MAX_CHARS (32767) is the maximum length of a UNICODE_STRING.
  int input_length = static_cast<int>(wcsnlen(utf16_string, UNICODE_STRING_MAX_CHARS));
  // Now use that bounded length to determine the required buffer size.
  // When an explicit length is passed, WideCharToMultiByte does not include
  // the null terminator in its returned size.
  int target_length = ::WideCharToMultiByte(
      CP_UTF8, WC_ERR_INVALID_CHARS, utf16_string,
      input_length, nullptr, 0, nullptr, nullptr);
  std::string utf8_string;
  if (target_length == 0 || static_cast<size_t>(target_length) > utf8_string.max_size()) {
    return utf8_string;
  }
  utf8_string.resize(target_length);
  int converted_length = ::WideCharToMultiByte(
      CP_UTF8, WC_ERR_INVALID_CHARS, utf16_string,
      input_length, utf8_string.data(), target_length, nullptr, nullptr);
  if (converted_length == 0) {
    return std::string();
  }
  return utf8_string;
}

void DrainFlutterTaskRunner(bool force_wake) {
  // HWND_MESSAGE window — FindWindowW will not see it.
  HWND task_runner =
      ::FindWindowExW(HWND_MESSAGE, nullptr, L"FlutterTaskRunnerWindow",
                      nullptr);
  if (task_runner == nullptr || !::IsWindow(task_runner)) {
    return;
  }
  if (force_wake) {
    // TaskRunnerWindow::WakeUp coalesces WM_NULL; under nested SendMessage
    // the posted wake can be lost relative to Ally traffic. Force one.
    ::PostMessageW(task_runner, WM_NULL, 0, 0);
  }
  MSG msg;
  // Bound: Dart work may post further wakes; Ally's next GETOBJECT drains again.
  for (int i = 0; i < 64; ++i) {
    if (!::PeekMessageW(&msg, task_runner, 0, 0, PM_REMOVE)) {
      break;
    }
    ::TranslateMessage(&msg);
    ::DispatchMessageW(&msg);
  }
}

namespace {

std::wstring AllyM60BreadcrumbPath() {
  wchar_t temp_dir[MAX_PATH];
  const DWORD len = ::GetTempPathW(MAX_PATH, temp_dir);
  if (len == 0 || len >= MAX_PATH) {
    return std::wstring();
  }
  std::wstring path(temp_dir);
  path += L"homedeck-m60-ally-breadcrumb.txt";
  return path;
}

}  // namespace

void ScanTraceAppend(const std::string& event) {
  wchar_t temp_dir[MAX_PATH];
  const DWORD len = ::GetTempPathW(MAX_PATH, temp_dir);
  if (len == 0 || len >= MAX_PATH) {
    return;
  }
  std::wstring path(temp_dir);
  path += L"homedeck-m63-scan-trace.txt";
  FILETIME ft;
  ::GetSystemTimeAsFileTime(&ft);
  ULARGE_INTEGER t;
  t.LowPart = ft.dwLowDateTime;
  t.HighPart = ft.dwHighDateTime;
  const unsigned long long epoch_ms =
      (t.QuadPart - 116444736000000000ULL) / 10000ULL;
  const std::string line = std::to_string(epoch_ms) + " " + event + "\n";
  HANDLE file = ::CreateFileW(path.c_str(), FILE_APPEND_DATA,
                              FILE_SHARE_READ | FILE_SHARE_WRITE, nullptr,
                              OPEN_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
  if (file == INVALID_HANDLE_VALUE) {
    return;
  }
  DWORD written = 0;
  ::WriteFile(file, line.data(), static_cast<DWORD>(line.size()), &written,
              nullptr);
  ::CloseHandle(file);
}

void AllyM60Breadcrumb(const char* event) {
  if (event == nullptr || event[0] == '\0') {
    return;
  }
  const std::wstring path = AllyM60BreadcrumbPath();
  if (path.empty()) {
    return;
  }
  FILE* out = nullptr;
  if (_wfopen_s(&out, path.c_str(), L"a") != 0 || out == nullptr) {
    return;
  }
  std::fprintf(out, "%lu %s\n", static_cast<unsigned long>(::GetTickCount()),
               event);
  std::fclose(out);
}

void AllyM60BreadcrumbSessionBegin(const char* marker) {
  const std::wstring path = AllyM60BreadcrumbPath();
  if (path.empty()) {
    return;
  }
  FILE* out = nullptr;
  if (_wfopen_s(&out, path.c_str(), L"w") != 0 || out == nullptr) {
    return;
  }
  const char* event =
      (marker != nullptr && marker[0] != '\0') ? marker : "kick_session_begin";
  std::fprintf(out, "%lu %s\n", static_cast<unsigned long>(::GetTickCount()),
               event);
  std::fclose(out);
}

bool AllyM60BreadcrumbHas(const char* event) {
  if (event == nullptr || event[0] == '\0') {
    return false;
  }
  const std::wstring path = AllyM60BreadcrumbPath();
  if (path.empty()) {
    return false;
  }
  FILE* in = nullptr;
  if (_wfopen_s(&in, path.c_str(), L"r") != 0 || in == nullptr) {
    return false;
  }
  char line[512];
  bool found = false;
  while (std::fgets(line, sizeof(line), in) != nullptr) {
    if (std::strstr(line, event) != nullptr) {
      found = true;
      break;
    }
  }
  std::fclose(in);
  return found;
}
