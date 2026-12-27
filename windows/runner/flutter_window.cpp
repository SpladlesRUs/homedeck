#include "flutter_window.h"

#include <optional>

#include "flutter/generated_plugin_registrant.h"
#include "utils.h"

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  win32_.Register(flutter_controller_->engine()->messenger(), this);
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
    win32_.HandleFirstFrameShown();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // M60 FIX4/FIX6/FIX7: Ally's cross-thread WM_GETOBJECT SendMessage flood
  // starves FlutterTaskRunnerWindow PostMessage wakes. Force-wake + drain
  // on every top-level message so Epic-first async continuations run inside
  // the populate wait. FIX7 publishes busy on GetPatternProvider (SHOW);
  // Flush remains a post-Invoke fallback if Prepare was skipped.
  // M61: never while classic Open is modal (or on WM_ENTERIDLE). Inside
  // OFN's modal loop the owner gets WM_ENTERIDLE whenever the dialog queue
  // is empty → post WM_NULL → drain → idle again: Open took ~35s to appear.
  // Gate on modal state, not time — a post-Invoke time window starved the
  // M60 populate kick (Epic fallback 102.8s @ 0f1c16b).
  if (message != WM_ENTERIDLE && !win32_.PickingFile()) {
    DrainFlutterTaskRunner(/*force_wake=*/true);
  }
  // M97 (Ally #129 RA3): keyboard focus never rests on the top-level window.
  // Activation can leave it here (a WM_ACTIVATE handled before the template's
  // SetFocus(child)); the Flutter view then had no keyboard focus, which a
  // focus guard or a screen reader sees although HomeDeck is foreground.
  // Hand it to the view at once, before plugins see the message.
  if (message == WM_SETFOCUS) {
    HWND view = flutter_controller_ && flutter_controller_->view()
                    ? flutter_controller_->view()->GetNativeWindow()
                    : nullptr;
    if (view != nullptr && view != hwnd && IsWindowVisible(view)) {
      SetFocus(view);
      return 0;
    }
  }
  if (message != WM_HOMEDECK_SHOW_RESCANNING &&
      message != WM_HOMEDECK_KICK_EMPTY_RESCAN &&
      message != WM_HOMEDECK_CONFIRM_BUSY_INVOKE &&
      message != WM_HOMEDECK_CANCEL_UNCONFIRMED_BUSY) {
    win32_.FlushBusyPeerPublish();
  }

  if (message == WM_TIMER && wparam == 0x4552) {
    win32_.HandleEmptyRescanRetimer();
    return 0;
  }
  // M66: any top-level traffic also kicks a pending empty-rescan request.
  win32_.PumpEmptyRescanRequest(message);

  // Ally Phase2 primarily uses WScript.SendKeys (Flutter view child), which
  // the WH_KEYBOARD_LL hook in HomedeckWin32 handles. Keep this top-level
  // path for PostMessage / real keyboard focus on the frame window.
  if (message == WM_HOMEDECK_SHOW_RESCANNING) {
    // WPARAM 1 = rare probe (no hold); 0 = FIX8/FIX11 hold Reveal.
    win32_.HandleShowRescanningPeer(/*arm_hold=*/wparam == 0);
    return 0;
  }
  if (message == WM_HOMEDECK_CONFIRM_BUSY_INVOKE) {
    win32_.ConfirmBusyPeerInvoke();
    return 0;
  }
  if (message == WM_HOMEDECK_CANCEL_UNCONFIRMED_BUSY) {
    win32_.HandleCancelUnconfirmedBusy();
    return 0;
  }
  if (message == WM_HOMEDECK_KICK_EMPTY_RESCAN) {
    win32_.HandleKickEmptyRescan(wparam, lparam);
    return 0;
  }
  if (message == WM_HOMEDECK_EMPTY_RESCAN) {
    win32_.HandleEmptyRescanInvoke();
    return 0;
  }
  if (message == WM_HOMEDECK_ADD) {
    win32_.HandleAddKey();
    return 0;
  }
  if (message == WM_HOMEDECK_SCAN_STEAM) {
    win32_.HandleScanSteamKey();
    return 0;
  }
  if (message == WM_HOMEDECK_SCAN_START_MENU) {
    win32_.HandleScanStartMenuKey();
    return 0;
  }
  if (message == WM_HOMEDECK_SCAN_ROMS) {
    win32_.HandleScanRomsKey();
    return 0;
  }
  if (message == WM_HOMEDECK_SCAN_EPIC) {
    win32_.HandleScanEpicKey();
    return 0;
  }
  if (message == WM_HOMEDECK_SCAN_GOG) {
    win32_.HandleScanGogKey();
    return 0;
  }
  if (message == WM_HOMEDECK_SCAN_UBISOFT) {
    win32_.HandleScanUbisoftKey();
    return 0;
  }
  if (message == WM_HOMEDECK_SCAN_EA) {
    win32_.HandleScanEaKey();
    return 0;
  }
  if (message == WM_HOMEDECK_SCAN_BATTLENET) {
    win32_.HandleScanBattlenetKey();
    return 0;
  }
  if (message == WM_HOMEDECK_SCAN_XBOX) {
    win32_.HandleScanXboxKey();
    return 0;
  }
  if (message == WM_HOMEDECK_PIN_HOME) {
    win32_.HandlePinHomeKey();
    return 0;
  }
  if (message == WM_HOMEDECK_REMOVE) {
    win32_.HandleRemoveKey();
    return 0;
  }
  if (message == WM_HOMEDECK_OPEN_MENU) {
    win32_.HandleOpenMenuKey();
    return 0;
  }
  if (message == WM_HOMEDECK_OPEN_DETAILS) {
    win32_.HandleOpenDetailsKey();
    return 0;
  }
  if (message == WM_HOMEDECK_OPEN_SEARCH) {
    win32_.HandleOpenSearchKey();
    return 0;
  }
  if (message == WM_HOMEDECK_OPEN_NOTIFICATIONS) {
    win32_.HandleOpenNotificationsKey();
    return 0;
  }
  if (message == WM_HOMEDECK_OPEN_FRIENDS) {
    win32_.HandleOpenFriendsKey();
    return 0;
  }
  if (message == WM_HOMEDECK_OPEN_RECENTS) {
    win32_.HandleOpenRecentsKey();
    return 0;
  }
  if (message == WM_HOMEDECK_GOTO_ACHIEVEMENTS) {
    win32_.HandleGotoAchievementsKey();
    return 0;
  }
  if (message == WM_HOMEDECK_DISMISS) {
    win32_.HandleDismissKey();
    return 0;
  }
  if (message == WM_HOMEDECK_NUDGE) {
    win32_.HandleNudgeKey(wparam);
    return 0;
  }
  if (message == WM_HOMEDECK_CONFIRM) {
    win32_.HandleConfirmKey();
    return 0;
  }
  if (message == WM_HOMEDECK_LAUNCH_FOCUSED) {
    win32_.HandleLaunchFocusedKey();
    return 0;
  }
  if (message == WM_HOMEDECK_SEARCH_CHAR) {
    win32_.HandleSearchChar(wparam, lparam != 0);
    return 0;
  }
  if (message == WM_HOMEDECK_GAME_EXIT) {
    const uint64_t generation =
        (static_cast<uint64_t>(static_cast<uint32_t>(lparam)) << 32) |
        static_cast<uint32_t>(wparam);
    win32_.HandleGameExit(generation);
    return 0;
  }
  // Ally Phase2: F11 posted to the top-level HWND never changed chrome when
  // Dart only used FindWindow / window_manager. Toggle via the real HWND and
  // let Dart sync badge/prefs over the method channel event.
  if ((message == WM_KEYDOWN || message == WM_SYSKEYDOWN) &&
      wparam == VK_F11) {
    win32_.SetFullscreen(!win32_.IsFullscreen());
    return 0;
  }
  if ((message == WM_KEYDOWN || message == WM_SYSKEYDOWN) &&
      wparam == VK_RETURN) {
    if (win32_.HandleWindowEnter()) {
      return 0;
    }
  }
  // M70: keys posted to the top-level HWND type into an open Search, same
  // as the hook, instead of the bare-key actions below.
  if ((message == WM_KEYDOWN || message == WM_SYSKEYDOWN) &&
      win32_.TextEntryOpen()) {
    const auto key = HomedeckWin32::TranslateSearchKey(
        static_cast<DWORD>(wparam),
        static_cast<DWORD>((lparam >> 16) & 0xFF));
    if (key.kind != HomedeckWin32::SearchKey::Kind::kNone) {
      win32_.HandleSearchChar(
          static_cast<WPARAM>(key.ch),
          key.kind == HomedeckWin32::SearchKey::Kind::kDead);
      return 0;
    }
  }
  if ((message == WM_KEYDOWN || message == WM_SYSKEYDOWN) && wparam == 'A') {
    const bool mods = (GetKeyState(VK_CONTROL) & 0x8000) != 0 ||
                      (GetKeyState(VK_MENU) & 0x8000) != 0 ||
                      (GetKeyState(VK_LWIN) & 0x8000) != 0 ||
                      (GetKeyState(VK_RWIN) & 0x8000) != 0;
    if (!mods) {
      win32_.HandleAddKey();
      return 0;
    }
  }
  if ((message == WM_KEYDOWN || message == WM_SYSKEYDOWN) && wparam == 'S') {
    const bool mods = (GetKeyState(VK_CONTROL) & 0x8000) != 0 ||
                      (GetKeyState(VK_MENU) & 0x8000) != 0 ||
                      (GetKeyState(VK_LWIN) & 0x8000) != 0 ||
                      (GetKeyState(VK_RWIN) & 0x8000) != 0;
    if (!mods) {
      win32_.HandleScanSteamKey();
      return 0;
    }
  }
  if ((message == WM_KEYDOWN || message == WM_SYSKEYDOWN) && wparam == 'R') {
    const bool mods = (GetKeyState(VK_CONTROL) & 0x8000) != 0 ||
                      (GetKeyState(VK_MENU) & 0x8000) != 0 ||
                      (GetKeyState(VK_LWIN) & 0x8000) != 0 ||
                      (GetKeyState(VK_RWIN) & 0x8000) != 0;
    if (!mods) {
      win32_.HandleScanRomsKey();
      return 0;
    }
  }
  if ((message == WM_KEYDOWN || message == WM_SYSKEYDOWN) && wparam == 'E') {
    const bool mods = (GetKeyState(VK_CONTROL) & 0x8000) != 0 ||
                      (GetKeyState(VK_MENU) & 0x8000) != 0 ||
                      (GetKeyState(VK_LWIN) & 0x8000) != 0 ||
                      (GetKeyState(VK_RWIN) & 0x8000) != 0;
    if (!mods) {
      win32_.HandleScanEpicKey();
      return 0;
    }
  }
  if ((message == WM_KEYDOWN || message == WM_SYSKEYDOWN) && wparam == 'G') {
    const bool mods = (GetKeyState(VK_CONTROL) & 0x8000) != 0 ||
                      (GetKeyState(VK_MENU) & 0x8000) != 0 ||
                      (GetKeyState(VK_LWIN) & 0x8000) != 0 ||
                      (GetKeyState(VK_RWIN) & 0x8000) != 0;
    if (!mods) {
      win32_.HandleScanGogKey();
      return 0;
    }
  }
  if ((message == WM_KEYDOWN || message == WM_SYSKEYDOWN) && wparam == 'U') {
    const bool mods = (GetKeyState(VK_CONTROL) & 0x8000) != 0 ||
                      (GetKeyState(VK_MENU) & 0x8000) != 0 ||
                      (GetKeyState(VK_LWIN) & 0x8000) != 0 ||
                      (GetKeyState(VK_RWIN) & 0x8000) != 0;
    if (!mods) {
      win32_.HandleScanUbisoftKey();
      return 0;
    }
  }
  if ((message == WM_KEYDOWN || message == WM_SYSKEYDOWN) && wparam == 'O') {
    const bool mods = (GetKeyState(VK_CONTROL) & 0x8000) != 0 ||
                      (GetKeyState(VK_MENU) & 0x8000) != 0 ||
                      (GetKeyState(VK_LWIN) & 0x8000) != 0 ||
                      (GetKeyState(VK_RWIN) & 0x8000) != 0;
    if (!mods) {
      win32_.HandleScanEaKey();
      return 0;
    }
  }
  if ((message == WM_KEYDOWN || message == WM_SYSKEYDOWN) && wparam == 'H') {
    const bool mods = (GetKeyState(VK_CONTROL) & 0x8000) != 0 ||
                      (GetKeyState(VK_MENU) & 0x8000) != 0 ||
                      (GetKeyState(VK_LWIN) & 0x8000) != 0 ||
                      (GetKeyState(VK_RWIN) & 0x8000) != 0;
    if (!mods) {
      win32_.HandlePinHomeKey();
      return 0;
    }
  }
  if ((message == WM_KEYDOWN || message == WM_SYSKEYDOWN) &&
      (wparam == VK_DELETE || wparam == VK_BACK)) {
    const bool mods = (GetKeyState(VK_CONTROL) & 0x8000) != 0 ||
                      (GetKeyState(VK_MENU) & 0x8000) != 0 ||
                      (GetKeyState(VK_LWIN) & 0x8000) != 0 ||
                      (GetKeyState(VK_RWIN) & 0x8000) != 0;
    if (!mods) {
      win32_.SetRemoveArmed(true);
      win32_.SetFocusedLaunch(L"", L"");
      win32_.HandleRemoveKey();
      return 0;
    }
  }

  // Background extractIcon worker finished — complete the MethodChannel on
  // the platform thread (must not call MethodResult from the worker).
  if (message == WM_HOMEDECK_ICON_DONE) {
    win32_.HandleIconDone(lparam);
    return 0;
  }

  // Launch worker finished ShellExecuteExW: watch / answer on this thread.
  if (message == WM_HOMEDECK_LAUNCH_DONE) {
    win32_.HandleLaunchDone(lparam);
    return 0;
  }

  // M74: sleep / resume and display off / on. Plugins still see it below.
  if (message == WM_POWERBROADCAST) {
    win32_.HandlePowerBroadcast(wparam, lparam);
  }
  if (message == WM_HOMEDECK_POWER_TEST) {
    win32_.HandlePowerTest(wparam);
    return 0;
  }

  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  // Forward unhandled key messages to the Flutter view when the top-level
  // window received them (Ally harness PostMessage) but focus is elsewhere.
  if (message == WM_KEYDOWN || message == WM_KEYUP ||
      message == WM_SYSKEYDOWN || message == WM_SYSKEYUP ||
      message == WM_CHAR || message == WM_SYSCHAR) {
    HWND child = flutter_controller_ && flutter_controller_->view()
                     ? flutter_controller_->view()->GetNativeWindow()
                     : nullptr;
    // Real keyboard input goes to the focused view's own window proc, so a
    // key that reaches the top-level was posted here: forward it.
    if (child != nullptr) {
      return SendMessage(child, message, wparam, lparam);
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
