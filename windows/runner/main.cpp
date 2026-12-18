#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include <algorithm>
#include <cctype>
#include <string>

#include "flutter_window.h"
#include "utils.h"
#include "native_trace_sink.h"

namespace {

std::string Lower(std::string value) {
  std::transform(value.begin(), value.end(), value.begin(),
                 [](unsigned char c) { return static_cast<char>(std::tolower(c)); });
  return value;
}

// M84: opt-in renderer override. The stock engine renders with Impeller
// (OpenGL ES through ANGLE's D3D11 backend) and picks the D3D11 device
// itself: hardware, then feature level 9_3, then WARP only if hardware
// fails. There is no runtime switch for WARP, so the only lever without
// shipping a custom engine is Impeller vs Skia (both on ANGLE D3D11).
// `--renderer=skia|impeller` wins over HOMEDECK_RENDERER; anything else
// (including nothing) keeps the engine default. lib/core/renderer_choice.dart
// parses the same inputs to trace which one ran.
flutter::ImpellerSwitch RendererChoice(
    const std::vector<std::string>& arguments) {
  std::string choice;
  char env[32] = {};
  const DWORD length =
      ::GetEnvironmentVariableA("HOMEDECK_RENDERER", env, sizeof(env));
  if (length > 0 && length < sizeof(env)) {
    choice = Lower(std::string(env, length));
  }
  const std::string flag = "--renderer=";
  for (const auto& argument : arguments) {
    if (argument.rfind(flag, 0) == 0) {
      choice = Lower(argument.substr(flag.size()));
    }
  }
  if (choice == "skia") {
    return flutter::ImpellerSwitch::Disabled;
  }
  if (choice == "impeller") {
    return flutter::ImpellerSwitch::Enabled;
  }
  return flutter::ImpellerSwitch::Default;
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  const int trace_helper = native_trace::HelperMain();
  if (trace_helper >= 0) return trace_helper;
  for (const auto& argument : GetCommandLineArguments()) {
    if (argument == "--native-trace-self-test") return native_trace::SelfTest();
  }
  // Initialize the owned diagnostic helper before any UI window exists.
  (void)native_trace::FileSink();
  native_trace::ShutdownGuard trace_shutdown;
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  // Ally M59: IAccessibleEx alone still left AutomationId empty on Ally X
  // (.NET UIA via MSAA proxy; FLUTTER_ENGINE_USE_UIA is off in stock
  // engines). Keep the opt-in; real AutomationIds for Empty Rescan + busy
  // chrome are the native HWND peers (empty_rescan_uia_peer.cpp /
  // library_rescanning_uia_peer.cpp).
  project.set_accessibility_mode(flutter::AccessibilityMode::IAccessibleEx);

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_impeller_switch(RendererChoice(command_line_arguments));

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  // Match Dart prepareInitialFrame / proof screenshots (1280×800).
  Win32Window::Size size(1280, 800);
  if (!window.Create(L"HomeDeck", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  native_trace::StopAccepting();
  ::CoUninitialize();
  return EXIT_SUCCESS;
}
