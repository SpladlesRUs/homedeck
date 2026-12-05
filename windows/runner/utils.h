#ifndef RUNNER_UTILS_H_
#define RUNNER_UTILS_H_

#include <string>
#include <vector>

// Creates a console for the process, and redirects stdout and stderr to
// it for both the runner and the Flutter library.
void CreateAndAttachConsole();

// Takes a null-terminated wchar_t* encoded in UTF-16 and returns a std::string
// encoded in UTF-8. Returns an empty std::string on failure.
std::string Utf8FromUtf16(const wchar_t* utf16_string);

// Gets the command line arguments passed in as a std::vector<std::string>,
// encoded as UTF-8. Returns an empty std::vector<std::string> on failure.
std::vector<std::string> GetCommandLineArguments();

// Ally M60 FIX4/FIX6: Flutter schedules Dart platform tasks by PostMessage
// (WM_NULL) to a message-only FlutterTaskRunnerWindow. Cross-thread
// SendMessage (Ally WM_GETOBJECT) is delivered before posted messages, so
// that wake is starved and MethodChannel emptyRescan / Epic Futures stall
// under the flood. Drain the task-runner HWND during Ally polls. When
// |force_wake| is true, PostMessage WM_NULL first so a coalesced/lost wake
// still runs ProcessTasks (kick + MessageHandler + busy GETOBJECT).
void DrainFlutterTaskRunner(bool force_wake = false);

// Append one line to %TEMP%\homedeck-m60-ally-breadcrumb.txt (Ally-readable).
void AllyM60Breadcrumb(const char* event);

// Append a `kick_session_begin…` marker (M66: appended, not truncated, so
// the pre-Invoke chain stays readable). |marker| must start with
// `kick_session_begin`; anything else writes the bare marker.
void AllyM60BreadcrumbSessionMark(const char* marker);

// True when |event| appears after the last session marker. A file left by
// an earlier run (the %TEMP% file outlives processes) cannot satisfy it.
bool AllyM60BreadcrumbHasSinceSession(const char* event);

#endif  // RUNNER_UTILS_H_
