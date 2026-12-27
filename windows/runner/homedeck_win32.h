#ifndef RUNNER_HOMEDECK_WIN32_H_
#define RUNNER_HOMEDECK_WIN32_H_

#include <flutter/method_channel.h>
#include <flutter/encodable_value.h>

#include <atomic>
#include <cstdint>
#include <functional>
#include <map>
#include <memory>
#include <optional>
#include <string>
#include <vector>

#include "empty_rescan_uia_peer.h"
#include "library_rescanning_uia_peer.h"
#include "settings_uia_peer.h"
#include "win32_window.h"

// Custom message: background extractIcon finished; LPARAM owns the payload.
#ifndef WM_HOMEDECK_ICON_DONE
#define WM_HOMEDECK_ICON_DONE (WM_APP + 0x4D44)  // 'MD'
#endif

// Posted from Empty Rescan UIA peer Invoke: DestroyWindow the Invoked
// empty-rescan peer (must not DestroyWindow inside Invoke()). Dart rescan
// is kicked earlier via WM_HOMEDECK_KICK_EMPTY_RESCAN (Ally M59 FIX7).
#ifndef WM_HOMEDECK_EMPTY_RESCAN
#define WM_HOMEDECK_EMPTY_RESCAN (WM_APP + 0xE5)
#endif

// SendMessage'd (sync) from Empty Rescan GetPatternProvider (FIX7, before
// Invoke) and again from Invoke: publish ControlView-born library-rescanning
// on the UI thread. Mid/post-Invoke-only CreateWindow stayed Ally-blind
// (FIX4–6 @ 600a555/ca77864/d297a97).
#ifndef WM_HOMEDECK_SHOW_RESCANNING
#define WM_HOMEDECK_SHOW_RESCANNING (WM_APP + 0xE6)
#endif

// M66: one kick of the pending empty-rescan request (MethodChannel
// emptyRescan + drain). WPARAM = kEmptyRescanKick* source, LPARAM = request
// seq (0 = current). Sources that cannot reach Dart log why they skipped.
#ifndef WM_HOMEDECK_KICK_EMPTY_RESCAN
#define WM_HOMEDECK_KICK_EMPTY_RESCAN (WM_APP + 0xE7)
#endif

// WPARAM values for WM_HOMEDECK_KICK_EMPTY_RESCAN.
constexpr WPARAM kEmptyRescanKickLegacy = 0;
constexpr WPARAM kEmptyRescanKickGetObject = 1;  // busy peer WM_GETOBJECT
constexpr WPARAM kEmptyRescanKickRequest = 2;    // first kick, posted at arm
constexpr WPARAM kEmptyRescanKickWatchdog = 3;   // posted by watchdog thread
constexpr WPARAM kEmptyRescanKickNotify = 4;     // SendMessage from Invoke
constexpr WPARAM kEmptyRescanKickRetimer = 5;    // WM_TIMER (not posted)
constexpr WPARAM kEmptyRescanKickPump = 6;       // any top-level message

// FIX9: IInvokeProvider::Invoke Confirms GetPatternProvider probe hold
// before NotifyEmptyRescan (so busy GETOBJECT cancel cannot drop sawBusy).
#ifndef WM_HOMEDECK_CONFIRM_BUSY_INVOKE
#define WM_HOMEDECK_CONFIRM_BUSY_INVOKE (WM_APP + 0xE8)
#endif
// FIX11: deferred dump-cancel after GetPatternProvider Reveal. Sync FIX9
// cancel on the first busy GETOBJECT killed FIX8 re-kick / NotifyWinEvent
// follow-ups before Invoke Confirm; PostMessage lets Confirm win the race.
#ifndef WM_HOMEDECK_CANCEL_UNCONFIRMED_BUSY
#define WM_HOMEDECK_CANCEL_UNCONFIRMED_BUSY (WM_APP + 0xE9)
#endif

// Posted by the WH_KEYBOARD_LL hook when Ally SendKeys `a` (or a real A key)
// should open the classic FindWindow-able Open dialog on the UI thread.
#ifndef WM_HOMEDECK_ADD
#define WM_HOMEDECK_ADD (WM_APP + 0x41)
#endif

// Posted by the WH_KEYBOARD_LL hook when Ally SendKeys `s` (or a real S key)
// should run Steam library discover → Library import (no Settings UIA).
#ifndef WM_HOMEDECK_SCAN_STEAM
#define WM_HOMEDECK_SCAN_STEAM (WM_APP + 0x53)
#endif

// Posted by the WH_KEYBOARD_LL hook when Ally SendKeys `p` (or a real P key)
// should run Start Menu Programs discover → Library import (no Settings UIA).
#ifndef WM_HOMEDECK_SCAN_START_MENU
#define WM_HOMEDECK_SCAN_START_MENU (WM_APP + 0x50)
#endif

// Posted by the WH_KEYBOARD_LL hook when Ally SendKeys `r` (or a real R key)
// should run ROM-folder discover → Library import (no Settings UIA).
#ifndef WM_HOMEDECK_SCAN_ROMS
#define WM_HOMEDECK_SCAN_ROMS (WM_APP + 0x52)
#endif

// Posted by the WH_KEYBOARD_LL hook when Ally SendKeys `e` (or a real E key)
// should run Epic Games discover → Library import (no Settings UIA).
#ifndef WM_HOMEDECK_SCAN_EPIC
#define WM_HOMEDECK_SCAN_EPIC (WM_APP + 0x45)
#endif

// Posted by the WH_KEYBOARD_LL hook when Ally SendKeys `g` (or a real G key)
// should run GOG Galaxy discover → Library import (no Settings UIA).
// Uses 0x67 ('g'), not 0x47 ('G'), so it does not collide with
// WM_HOMEDECK_GAME_EXIT.
#ifndef WM_HOMEDECK_SCAN_GOG
#define WM_HOMEDECK_SCAN_GOG (WM_APP + 0x67)
#endif

// Posted by the WH_KEYBOARD_LL hook when Ally SendKeys `u` (or a real U key)
// should run Ubisoft Connect discover → Library import (no Settings UIA).
#ifndef WM_HOMEDECK_SCAN_UBISOFT
#define WM_HOMEDECK_SCAN_UBISOFT (WM_APP + 0x55)
#endif

// Posted by the WH_KEYBOARD_LL hook when Ally SendKeys `o` (or a real O key)
// should run EA App / Origin discover → Library import (no Settings UIA).
#ifndef WM_HOMEDECK_SCAN_EA
#define WM_HOMEDECK_SCAN_EA (WM_APP + 0x4F)
#endif

// Posted by the WH_KEYBOARD_LL hook when Ally SendKeys `n` (or a real N key)
// should run Battle.net discover → Library import (no Settings UIA).
#ifndef WM_HOMEDECK_SCAN_BATTLENET
#define WM_HOMEDECK_SCAN_BATTLENET (WM_APP + 0x4E)
#endif

// Posted by the WH_KEYBOARD_LL hook when Ally SendKeys `w` (or a real W key)
// should run Xbox / Microsoft Store discover → Library import (no Settings
// UIA). Uses 0x57 ('W'); free of A/S/P/R/E/G/U/O/N/H and GAME_EXIT.
#ifndef WM_HOMEDECK_SCAN_XBOX
#define WM_HOMEDECK_SCAN_XBOX (WM_APP + 0x57)
#endif

// Posted by the WH_KEYBOARD_LL hook when Ally SendKeys `h` (or a real H key)
// should pin the focused Library record onto Home (same as UI Add to Home).
#ifndef WM_HOMEDECK_PIN_HOME
#define WM_HOMEDECK_PIN_HOME (WM_APP + 0x48)
#endif

// Posted by the WH_KEYBOARD_LL hook when Ally SendKeys Delete/Backspace
// should unpin (Home) or ask to remove (Library) the focused tile.
#ifndef WM_HOMEDECK_REMOVE
#define WM_HOMEDECK_REMOVE (WM_APP + 0x2E)  // VK_DELETE
#endif

// Posted while remove-armed (Library confirm pending): Enter must confirm
// remove via Dart, not ShellExecute the prior mirrored path.
#ifndef WM_HOMEDECK_CONFIRM
#define WM_HOMEDECK_CONFIRM (WM_APP + 0x0D)  // VK_RETURN
#endif

// Posted by the WH_KEYBOARD_LL hook for a bare Enter on a mirrored tile.
// The UI thread hands the launch to the worker (M72): doing anything slow
// inside the hook overruns the LL-hook timeout, and Windows then delivers
// the same Enter to Flutter, which launched the tile a second time.
#ifndef WM_HOMEDECK_LAUNCH_FOCUSED
#define WM_HOMEDECK_LAUNCH_FOCUSED (WM_APP + 0x0E)
#endif

// Posted by the game-exit watcher thread when a tracked .exe/.lnk process
// terminates. WPARAM/LPARAM carry the 64-bit watch generation.
#ifndef WM_HOMEDECK_GAME_EXIT
#define WM_HOMEDECK_GAME_EXIT (WM_APP + 0x47)  // 'G'
#endif

// Posted by the WH_KEYBOARD_LL hook when Ally SendKeys `=` / `+` (or a real
// OEM+ / numpad + key) should open the TileMenu. Uses 0xBB (VK_OEM_PLUS);
// free of A/S/P/R/E/G/U/O/N/W/H/Y, REMOVE, CONFIRM, GAME_EXIT, OPEN_DETAILS,
// and OPEN_SEARCH.
#ifndef WM_HOMEDECK_OPEN_MENU
#define WM_HOMEDECK_OPEN_MENU (WM_APP + 0xBB)  // VK_OEM_PLUS
#endif

// Posted by the WH_KEYBOARD_LL hook when Ally SendKeys `-` (or a real OEM-
// key) should open the Details menu. Uses 0xBD (VK_OEM_MINUS); free of
// A/S/P/R/E/G/U/O/N/W/H/Y, REMOVE, CONFIRM, GAME_EXIT, OPEN_MENU, and
// OPEN_SEARCH.
#ifndef WM_HOMEDECK_OPEN_DETAILS
#define WM_HOMEDECK_OPEN_DETAILS (WM_APP + 0xBD)  // VK_OEM_MINUS
#endif

// Posted by the WH_KEYBOARD_LL hook when Ally SendKeys `y` (or a real Y key)
// should open Global Search. Uses 0x59 ('Y'); free of A/S/P/R/E/G/U/O/N/W/H/T,
// REMOVE, CONFIRM, GAME_EXIT, OPEN_MENU, OPEN_DETAILS, and OPEN_NOTIFICATIONS.
#ifndef WM_HOMEDECK_OPEN_SEARCH
#define WM_HOMEDECK_OPEN_SEARCH (WM_APP + 0x59)  // 'Y'
#endif

// Posted by the WH_KEYBOARD_LL hook when Ally SendKeys `t` (or a real T key)
// should open the Notifications panel. Uses 0x54 ('T'); free of
// A/S/P/R/E/G/U/O/N/W/H/Y/F, REMOVE, CONFIRM, GAME_EXIT, OPEN_MENU,
// OPEN_DETAILS, OPEN_SEARCH, and OPEN_FRIENDS.
#ifndef WM_HOMEDECK_OPEN_NOTIFICATIONS
#define WM_HOMEDECK_OPEN_NOTIFICATIONS (WM_APP + 0x54)  // 'T'
#endif

// Posted by the WH_KEYBOARD_LL hook when Ally SendKeys `f` (or a real F key)
// should open the Friends panel. Uses 0x46 ('F'); free of
// A/S/P/R/E/G/U/O/N/W/H/Y/T, REMOVE, CONFIRM, GAME_EXIT, OPEN_MENU,
// OPEN_DETAILS, OPEN_SEARCH, and OPEN_NOTIFICATIONS.
#ifndef WM_HOMEDECK_OPEN_FRIENDS
#define WM_HOMEDECK_OPEN_FRIENDS (WM_APP + 0x46)  // 'F'
#endif

// Posted by the WH_KEYBOARD_LL hook when Ally SendKeys `c` (or a real C key)
// should select the Achievements dock tab. Uses 0x43 ('C'); free of
// A/S/P/R/E/G/U/O/N/W/H/Y/T/F, REMOVE, CONFIRM, GAME_EXIT, OPEN_MENU,
// OPEN_DETAILS, OPEN_SEARCH, OPEN_NOTIFICATIONS, and OPEN_FRIENDS.
#ifndef WM_HOMEDECK_GOTO_ACHIEVEMENTS
#define WM_HOMEDECK_GOTO_ACHIEVEMENTS (WM_APP + 0x43)  // 'C'
#endif

// Posted by the WH_KEYBOARD_LL hook when Ally SendKeys `d` (or a real D key)
// should open the Recents / app-drawer panel. Uses 0x44 ('D'); free of
// A/S/P/R/E/G/U/O/N/W/H/Y/T/F/C, REMOVE, CONFIRM, GAME_EXIT, OPEN_MENU,
// OPEN_DETAILS, OPEN_SEARCH, OPEN_NOTIFICATIONS, OPEN_FRIENDS,
// GOTO_ACHIEVEMENTS, and DISMISS.
#ifndef WM_HOMEDECK_OPEN_RECENTS
#define WM_HOMEDECK_OPEN_RECENTS (WM_APP + 0x44)  // 'D'
#endif

// Posted by the WH_KEYBOARD_LL hook when Ally SendKeys Escape (or a real Esc
// key) should dismiss the open overlay. Uses 0x1B (VK_ESCAPE); free of
// A/S/P/R/E/G/U/O/N/W/H/Y/T/F/C/D, REMOVE, CONFIRM, GAME_EXIT, OPEN_MENU,
// OPEN_DETAILS, OPEN_SEARCH, OPEN_NOTIFICATIONS, OPEN_FRIENDS,
// GOTO_ACHIEVEMENTS, and OPEN_RECENTS.
#ifndef WM_HOMEDECK_DISMISS
#define WM_HOMEDECK_DISMISS (WM_APP + 0x1B)  // VK_ESCAPE
#endif

// Posted by the WH_KEYBOARD_LL hook when Ally SendKeys arrow keys (or a real
// arrow) should nudge focus / reorder. wParam is VK_LEFT / VK_UP / VK_RIGHT /
// VK_DOWN. Uses 0x24 (below VK_LEFT 0x25); free of letter/OEM/Esc/Delete
// offsets above. Ally @1c87412: HardwareKeyboard-only arrows still left
// storeFolderOrder empty — SendKeys never reached Flutter after idle-hide.
#ifndef WM_HOMEDECK_NUDGE
#define WM_HOMEDECK_NUDGE (WM_APP + 0x24)
#endif

// M70: posted by the WH_KEYBOARD_LL hook while Global Search is open for a
// bare letter / digit / space (wParam = lowercase ASCII) or Backspace
// (wParam = VK_BACK). Those keys type into Search instead of running the
// bare-key actions above.
#ifndef WM_HOMEDECK_SEARCH_CHAR
#define WM_HOMEDECK_SEARCH_CHAR (WM_APP + 0xF0)
#endif

// M72: the launch worker thread finished ShellExecuteExW; LPARAM owns a
// LaunchDonePayload (result and hProcess) for the UI thread.
#ifndef WM_HOMEDECK_LAUNCH_DONE
#define WM_HOMEDECK_LAUNCH_DONE (WM_APP + 0xF2)
#endif

// M74 CI hook: posted by the power smoke. With HOMEDECK_POWER_TEST=1 the
// runner sends itself the WM_POWERBROADCAST sequence for WPARAM
// (kPowerTest*); without it the message is ignored.
#ifndef WM_HOMEDECK_POWER_TEST
#define WM_HOMEDECK_POWER_TEST (WM_APP + 0xF4)
#endif

constexpr WPARAM kPowerTestSuspend = 1;     // APMSUSPEND, then display off
constexpr WPARAM kPowerTestResume = 2;      // RESUMEAUTOMATIC, RESUMESUSPEND,
                                            // then display on
constexpr WPARAM kPowerTestDisplayOff = 3;  // display off only
constexpr WPARAM kPowerTestDisplayOn = 4;   // display on only

// Native Win32 helpers for Ally: launch, F11 chrome, Enter→focused path,
// PE/.lnk icon extraction, classic GetOpenFileName for Phase2 FindWindow,
// bare S → Steam library scan, bare P → Start Menu Programs scan, bare R →
// ROM-folder scan, bare E → Epic Games scan, bare G → GOG Galaxy scan,
// bare U → Ubisoft Connect scan, bare O → EA App / Origin scan, bare N →
// Battle.net scan, bare W → Xbox / Microsoft Store scan, bare H → pin
// focused Library tile to Home, bare Delete/Backspace → unpin /
// Library remove, bare VK_OEM_PLUS / VK_ADD → open TileMenu, bare
// VK_OEM_MINUS → open Details menu, bare Y → open Global Search,
// bare T → open Notifications, bare F → open Friends, bare D →
// open Recents, bare C → select Achievements, bare Esc →
// dismiss overlay, and bare arrow keys → nudge (move mode / focus).
//
// Ally SendKeys land on the Flutter view child — Flutter Shortcuts often never
// see `a`, so pickOpenFile never ran and the harness logged "Open dialog not
// found". WH_KEYBOARD_LL posts WM_HOMEDECK_ADD; the UI thread shows OFN titled
// exactly "Open" (class #32770), then notifies Dart via addPickedPath. Bare
// `s` posts WM_HOMEDECK_SCAN_STEAM → Dart `scanSteam` (Settings scan without
// opening the overlay). Bare `p` posts WM_HOMEDECK_SCAN_START_MENU → Dart
// `scanStartMenu`. Bare `r` posts WM_HOMEDECK_SCAN_ROMS → Dart `scanRoms`.
// Bare `e` posts WM_HOMEDECK_SCAN_EPIC → Dart `scanEpic`. Bare `g` posts
// WM_HOMEDECK_SCAN_GOG → Dart `scanGog`. Bare `u` posts
// WM_HOMEDECK_SCAN_UBISOFT → Dart `scanUbisoft`. Bare `o` posts
// WM_HOMEDECK_SCAN_EA → Dart `scanEa`. Bare `n` posts
// WM_HOMEDECK_SCAN_BATTLENET → Dart `scanBattlenet`. Bare `w` posts
// WM_HOMEDECK_SCAN_XBOX → Dart `scanXbox`. Bare `h` posts
// WM_HOMEDECK_PIN_HOME → Dart `pinFocusedToHome` (UI Add to Home without menu
// UIA). Bare Delete/Backspace posts WM_HOMEDECK_REMOVE → Dart `removeFocused`
// (same as RemoveFocusedIntent / `_requestRemove`). While Library remove
// confirm is pending, Enter posts WM_HOMEDECK_CONFIRM (not ShellExecute) until
// Dart clears remove-armed. Bare VK_OEM_PLUS / VK_ADD posts
// WM_HOMEDECK_OPEN_MENU → Dart `openMenu` (same as OpenMenuIntent; idle-hide
// drops Shortcuts focus so Ally SendKeys `=` never opened the menu). Bare
// VK_OEM_MINUS posts WM_HOMEDECK_OPEN_DETAILS → Dart `openDetails` (same as
// OpenDetailsIntent / `_openDetails`). Bare `y` posts
// WM_HOMEDECK_OPEN_SEARCH → Dart `openSearch` (same as OpenSearchIntent /
// `_openSearch`; idle-hide drops Shortcuts focus so Ally SendKeys `y` never
// opened search). Bare `t` posts WM_HOMEDECK_OPEN_NOTIFICATIONS → Dart
// `openNotifications` (same as OpenNotificationsIntent / `_openNotifications`;
// idle-hide drops Shortcuts focus so Ally SendKeys `t` never opened
// Notifications). Bare `f` posts WM_HOMEDECK_OPEN_FRIENDS → Dart
// `openFriends` (same as OpenFriendsIntent / `_openFriends`; idle-hide drops
// Shortcuts focus so Ally SendKeys `f` never opened Friends). Bare `d` posts
// WM_HOMEDECK_OPEN_RECENTS → Dart `openRecents` (same as OpenRecentsIntent /
// `_openRecents`; idle-hide drops Shortcuts focus so Ally SendKeys `d` never
// opened Recents). Bare `c` posts WM_HOMEDECK_GOTO_ACHIEVEMENTS → Dart
// `gotoAchievements` (same as GotoAchievementsIntent / `_gotoAchievements`;
// idle-hide drops Shortcuts focus so Ally SendKeys `c` never selected
// Achievements). Bare Esc posts WM_HOMEDECK_DISMISS → Dart `dismissOverlay`
// (same as DismissOverlayIntent / `_dismiss`; idle-hide drops Shortcuts focus
// so Ally SendKeys Escape never closed Friends / Notifications / Recents /
// Search / Menu / Details). Bare arrow keys post WM_HOMEDECK_NUDGE
// (wParam = VK_LEFT/UP/RIGHT/DOWN) → Dart `nudge` (same as `_onDirection` /
// move-mode folder swap; Ally @1c87412 HardwareKeyboard-only left
// storeFolderOrder empty). The same hook handles F11 chrome and
// Enter→mirrored path (with a Dart launchFocused fallback when the mirror is
// empty).
class HomedeckWin32 {
 public:
  HomedeckWin32() = default;
  ~HomedeckWin32();

  void Register(flutter::BinaryMessenger* messenger, Win32Window* window);

  // Absolute fullscreen chrome. Returns true when the HWND was updated.
  bool SetFullscreen(bool fullscreen);

  bool IsFullscreen() const { return fullscreen_; }

  // ShellExecuteEx the path (.exe / .lnk / URI) on a launch worker thread;
  // |done| runs on the UI thread with the result. Local .exe/.lnk: tracks
  // sets up tracking before |done|, starts its exit waiter after |done|,
  // and restores HomeDeck on exit when
  // restore-on-exit is enabled. Store URIs (steam:// etc.) are best-effort
  // launch only — no process wait / Steam overlay hooks. Returns false
  // without dispatching (and never calls |done|) while another launch is in
  // flight, or for the same path again within kLaunchDedupMs of its
  // dispatch (a second delivery of one press): one confirm, one launch.
  // |source| labels the drop trace.
  // M82: |cwd| (non-empty) is ShellExecute's lpDirectory and |maximized|
  // starts the game with SW_SHOWMAXIMIZED (per-game Game settings). A
  // missing |cwd| fails the launch unless |cwd_optional| (a scanned
  // shortcut's "Start in"). With no usable |cwd| an .exe starts in its own
  // folder, never HomeDeck's current directory.
  bool Launch(const std::wstring& path, const std::wstring& args,
              std::function<void(bool ok)> done, const char* source,
              const std::wstring& cwd = std::wstring(),
              bool maximized = false, bool cwd_optional = false);

  // In flight or a same-path duplicate: traces the drop and returns true.
  bool DropLaunch(const std::wstring& path, const char* source);

  // Mirrored-tile Enter (hook post or window procedure): launch on the
  // worker, then Recents notify and fullscreen on launch.
  void LaunchMirrored(const std::wstring& path, const std::wstring& args,
                      const std::wstring& cwd = std::wstring(),
                      bool maximized = false, bool cwd_optional = false);

  // True while a dispatched launch has not reported back.
  bool LaunchInFlight() const;

  // UI-thread handler for WM_HOMEDECK_LAUNCH_DONE.
  void HandleLaunchDone(LPARAM lparam);

  // Launch the path Dart last reported as focused (Enter / A). Returns true
  // when Enter is consumed: dispatched, or dropped because a launch is
  // already in flight.
  bool LaunchFocused();

  // Remember the focused tile launch target for the keyboard hook.
  void SetFocusedLaunch(const std::wstring& path, const std::wstring& args,
                        const std::wstring& cwd = std::wstring(),
                        bool maximized = false, bool cwd_optional = false);

  // Mirror Dart WindowPrefs.fullscreenOnLaunch (default true).
  void SetFullscreenOnLaunch(bool enabled);

  bool FullscreenOnLaunch() const { return fullscreen_on_launch_; }

  // Mirror Dart WindowPrefs.restoreOnExit (default true).
  void SetRestoreOnExit(bool enabled);

  bool RestoreOnExit() const { return restore_on_exit_; }

  // UI-thread handler for WM_HOMEDECK_GAME_EXIT: leave launch fullscreen
  // (when we entered it) and bring HomeDeck to the foreground.
  void HandleGameExit(uint64_t generation);

  // Ask Dart to launch the focused tile when [focused_path_] is empty.
  void RequestDartLaunch();

  // Enter: ShellExecute mirrored path, else ask Dart. Always returns true
  // while HomeDeck should own the key (caller still checks foreground).
  // [from_hook]: post the mirrored launch instead of running it in the hook.
  bool HandleEnter(bool from_hook = false);

  // UI-thread handler for WM_HOMEDECK_LAUNCH_FOCUSED.
  void HandleLaunchFocusedKey();

  // WM_KEYDOWN Enter on the top-level window: HandleEnter unless the
  // keyboard hook already handled this press.
  bool HandleWindowEnter();

  // Extract associated / PE icon as PNG bytes (empty optional on failure).
  static std::optional<std::vector<uint8_t>> ExtractIconPng(
      const std::wstring& path, int size);

  // Durable CreateFile write for IconCache dual-write to AppData.
  static bool WriteFileBytes(const std::wstring& path,
                             const std::vector<uint8_t>& bytes);

  // Classic GetOpenFileName titled "Open" (Ally FindWindow class #32770).
  // OK button label defaults to "Add to HomeDeck". Empty when cancelled.
  // HOMEDECK_ADD_PATH env bypasses the modal with a fixed path.
  std::wstring PickOpenFile(const std::wstring& filter_label,
                            const std::wstring& extensions,
                            const std::wstring& ok_label);

  // UI-thread handler for WM_HOMEDECK_ADD: show classic Open (or honor
  // HOMEDECK_ADD_PATH) then notify Dart via addPickedPath.
  void HandleAddKey();

  // UI-thread handler for WM_HOMEDECK_SCAN_STEAM: ask Dart to run the same
  // Steam discover → importDiscovered path as Settings → Scan Steam library.
  void HandleScanSteamKey();

  // UI-thread handler for WM_HOMEDECK_SCAN_START_MENU: ask Dart to run Start
  // Menu Programs discover → importDiscovered (Settings → Scan Start Menu).
  void HandleScanStartMenuKey();

  // UI-thread handler for WM_HOMEDECK_SCAN_ROMS: ask Dart to run ROM-folder
  // discover → importRoms (Settings → Scan ROM folder).
  void HandleScanRomsKey();

  // UI-thread handler for WM_HOMEDECK_SCAN_EPIC: ask Dart to run Epic Games
  // discover → importEpic (Settings → Scan Epic Games).
  void HandleScanEpicKey();

  // UI-thread handler for WM_HOMEDECK_SCAN_GOG: ask Dart to run GOG Galaxy
  // discover → importGog (Settings → Scan GOG).
  void HandleScanGogKey();

  // UI-thread handler for WM_HOMEDECK_SCAN_UBISOFT: ask Dart to run Ubisoft
  // Connect discover → importUbisoft (Settings → Scan Ubisoft Connect).
  void HandleScanUbisoftKey();

  // UI-thread handler for WM_HOMEDECK_SCAN_EA: ask Dart to run EA App / Origin
  // discover → importEa (Settings → Scan EA App).
  void HandleScanEaKey();

  // UI-thread handler for WM_HOMEDECK_SCAN_BATTLENET: ask Dart to run
  // Battle.net discover → importBattlenet (Settings → Scan Battle.net).
  void HandleScanBattlenetKey();

  // UI-thread handler for WM_HOMEDECK_SCAN_XBOX: ask Dart to run Xbox /
  // Microsoft Store discover → importXbox (Settings → Scan Xbox).
  void HandleScanXboxKey();

  // UI-thread handler for WM_HOMEDECK_PIN_HOME: ask Dart to pin the focused
  // Library record onto Home (same as UI Add to Home).
  void HandlePinHomeKey();

  // UI-thread handler for WM_HOMEDECK_REMOVE: ask Dart to unpin (Home) or
  // show Library remove confirm (same as RemoveFocusedIntent).
  void HandleRemoveKey();

  // UI-thread handler for WM_HOMEDECK_OPEN_MENU: ask Dart to open the
  // TileMenu (same as OpenMenuIntent / `_menuOpen = true`).
  void HandleOpenMenuKey();

  // UI-thread handler for WM_HOMEDECK_OPEN_DETAILS: ask Dart to open the
  // Details menu (same as OpenDetailsIntent / `_openDetails`).
  void HandleOpenDetailsKey();

  // UI-thread handler for WM_HOMEDECK_OPEN_SEARCH: ask Dart to open Global
  // Search (same as OpenSearchIntent / `_openSearch`).
  void HandleOpenSearchKey();

  // UI-thread handler for WM_HOMEDECK_OPEN_NOTIFICATIONS: ask Dart to open
  // Notifications (same as OpenNotificationsIntent / `_openNotifications`).
  void HandleOpenNotificationsKey();

  // UI-thread handler for WM_HOMEDECK_OPEN_FRIENDS: ask Dart to open Friends
  // (same as OpenFriendsIntent / `_openFriends`).
  void HandleOpenFriendsKey();

  // UI-thread handler for WM_HOMEDECK_OPEN_RECENTS: ask Dart to open Recents
  // (same as OpenRecentsIntent / `_openRecents`).
  void HandleOpenRecentsKey();

  // UI-thread handler for WM_HOMEDECK_GOTO_ACHIEVEMENTS: ask Dart to select
  // the Achievements dock tab (same as GotoAchievementsIntent /
  // `_gotoAchievements`).
  void HandleGotoAchievementsKey();

  // UI-thread handler for WM_HOMEDECK_DISMISS: ask Dart to dismiss the open
  // overlay (same as DismissOverlayIntent / `_dismiss`).
  void HandleDismissKey();

  // UI-thread handler for WM_HOMEDECK_NUDGE: ask Dart to nudge focus /
  // reorder in the given direction (wParam = VK_LEFT/UP/RIGHT/DOWN).
  void HandleNudgeKey(WPARAM vk);

  // UI-thread handler for WM_HOMEDECK_CONFIRM: ask Dart `_handleConfirm`
  // (Library remove Enter) without ShellExecute.
  void HandleConfirmKey();

  // Ally Delete→Enter: while armed, Enter confirms remove instead of launch.
  void SetRemoveArmed(bool armed);

  bool RemoveArmed() const { return remove_armed_; }

  // Drain a WM_HOMEDECK_ICON_DONE posted from the extract worker.
  // Returns true when the message was handled.
  bool HandleIconDone(LPARAM lparam);

  // Ally M59: show/hide native UIA peer with AutomationId=library-empty-rescan.
  // Flutter Semantics.identifier never reaches Ally AutomationId (IAccessibleEx
  // opt-in still empty @ cae5652). Peer Invoke asks Dart `emptyRescan`.
  void SetEmptyRescanPeer(bool visible);

  // Ally M59/M60 FIX: show/hide native UIA peer with AutomationId=
  // library-rescanning + Name "Rescanning libraries...". FIX9: Empty mount
  // does not EnsureCreated; GetPatternProvider probe Reveal + Invoke Confirm
  // publish the peer; Destroy+suppress clears empty rest.
  void SetLibraryRescanningPeer(bool visible);

  // UI-thread handler for WM_HOMEDECK_SHOW_RESCANNING (SendMessage from
  // GetPatternProvider before Invoke, and from Invoke): publish ControlView-
  // born busy peer. WPARAM 1 = probe (FIX9 dump GetCurrentPattern); 0 = arm
  // min-hold (Invoke / Dart chrome).
  void HandleShowRescanningPeer(bool arm_hold = true);

  // IInvokeProvider::Invoke after GetPatternProvider — mark confirmed so
  // deferred dump-cancel no-ops, then arm the empty-rescan request.
  void ConfirmBusyPeerInvoke();

  // UI-thread handler for WM_HOMEDECK_CANCEL_UNCONFIRMED_BUSY.
  void HandleCancelUnconfirmedBusy();

  // Post-Invoke fallback: replace dormant busy HWND if Reveal was skipped.
  void FlushBusyPeerPublish();

  // M66 empty-rescan request. A real Invoke arms one request (seq); it is
  // kicked by a posted message right after Invoke returns, a 100ms UI timer,
  // a watchdog thread that posts kicks, every top-level message, and busy
  // peer WM_GETOBJECT — until Dart acks that seq or kEmptyRescanGiveUpMs.
  // None of these need a UIA client to call back.
  void BeginEmptyRescanRequest(const char* source);

  // UI-thread handler for WM_HOMEDECK_KICK_EMPTY_RESCAN (|wparam| source).
  void HandleKickEmptyRescan(WPARAM source, LPARAM seq);

  // Kick from the top-level message pump when a request is due.
  void PumpEmptyRescanRequest(UINT message);

  // Dart `emptyRescanAck(seq)` (or its breadcrumb) — stop kicking.
  void HandleEmptyRescanAck(int64_t seq, const char* via);

  // UI-thread handler for WM_HOMEDECK_EMPTY_RESCAN (posted from peer Invoke):
  // flush busy publish + clear defer-destroy of the Invoked peer.
  void HandleEmptyRescanInvoke();

  // WM_TIMER retimer tick for the pending request.
  void HandleEmptyRescanRetimer();

  // True while classic GetOpenFileName is modal (bare A / pickOpenFile).
  bool PickingFile() const { return picking_file_; }

  // M62: write (|enabled|) or remove the per-user Run value
  // HKCU\Software\Microsoft\Windows\CurrentVersion\Run\HomeDeck. |command|
  // empty → `"<this exe>" --autostart`. Returns true when the key matches.
  bool SetAutostart(bool enabled, const std::wstring& command);

  // M62: `settings-open` (Settings closed) / `settings-autostart` (Settings
  // open) UIA peers. |autostart| is the persisted toggle value.
  void SetSettingsPeers(bool settings_open, bool autostart);
  void NoteSettingsOpen(bool settings_open);

  // M68: `game-detail-open` Button (shown while |open_visible|) and, while a
  // detail page is open (non-empty |status|), the `game-detail-state` Text
  // peer (Name `game=<name> source=<store> pinned=<yes|no>`) plus
  // `game-detail-play` / `-pin` / `-back` Buttons. Invoke posts
  // `gameDetailPeer` (open/play/pin/back) to Dart. Stale |seq| is ignored.
  void SetGameDetailPeers(int64_t seq, bool open_visible,
                          const std::wstring& status);

  // M70: `search-open` Button (shown while |open_visible|) and, while Search
  // is open (non-empty |status|), the `search-state` Text peer (Name
  // `query=<q> results=<n> focused=<name> keyboard=<on|off>[ key=<k>]`)
  // plus `search-result-activate` / `-next` / `-previous` / `-detail` and
  // `search-back`. Invoke posts `searchPeer` to Dart. While open, the hook
  // sends letters / digits / space / Backspace to Dart `searchChar` and
  // Enter posts one WM_HOMEDECK_CONFIRM. Stale |seq| is ignored.
  // M80: |recent_visible| shows `search-recent-run` / `-remove` / `-next`
  // / `-previous` (x slots 140-143) while the recent-query list is up.
  // M87: |filters_visible| shows `search-filter-next` / `-previous` (x 144-
  // 145) and |filter_clear_visible| `search-filter-clear` (146).
  void SetSearchPeers(int64_t seq, bool open_visible,
                      const std::wstring& status, bool recent_visible,
                      bool filters_visible, bool filter_clear_visible);

  bool SearchOpen() const { return search_open_; }

  // M73 collections (x slots 70-77; 78-79 reserved). |status| non-empty
  // shows `collections-state` (Text, Name `count=<n> names=<a|b>
  // focused=<name> items=<k> ui=<mode>[ <detail>]`); each flag shows one
  // Button: |add| `collection-add`, |create| `collection-new`, |overlay|
  // `collection-confirm` + `collection-cancel`, |manage| `collection-rename`
  // + `collection-delete`, |remove| `collection-remove`. Invoke posts
  // `collectionsPeer` to Dart. While |overlay|, Enter posts one
  // WM_HOMEDECK_CONFIRM (consumed); while |typing|, the hook sends letters /
  // digits / space / Backspace to Dart `searchChar` (the name keyboard).
  // Stale |seq| is ignored.
  // M73: Start / `+` menu D-pad row (`tile-menu-state`); empty hides it.
  void SetTileMenuPeer(int64_t seq, const std::wstring& status);
  // M78: `achievements-state` Text peer (Name |tab|, e.g. `tab=open games=2
  // recent=3 focus=290340 col=games state=ready`) and
  // `game-achievements-state` (Name |game|, e.g. `game=290340 unlocked=3
  // total=5 state=ready section=open`); empty hides each. While |tab| is
  // shown, Enter posts one WM_HOMEDECK_CONFIRM (consumed). Stale |seq| is
  // ignored.
  void SetAchievementsPeers(int64_t seq, const std::wstring& tab,
                            const std::wstring& game);
  void SetMediaPeers(int64_t seq, bool open_visible, const std::wstring& status,
                     bool typing = false, bool online = false);
  void NotifyMediaPeer(const char* action);
  // M79 Home edit mode (x slots 130-139). Non-empty |status| shows
  // `home-edit-state` (e.g. `edit=on picked=none focus=app-1 page=0`);
  // |button_visible| shows `home-edit-button`; |editing| shows the done /
  // remove / add-page / remove-page / media / layout buttons and makes
  // Enter one consumed confirm (edit mode can never launch). Invoke posts
  // `homeEditPeer` "<action>" to Dart. Stale |seq| is ignored.
  void SetHomeEditPeers(int64_t seq, const std::wstring& status,
                        bool button_visible, bool editing, bool pages);
  void NotifyHomeEditPeer(const char* action);
  void SetCollectionPeers(int64_t seq, const std::wstring& status, bool add,
                          bool create, bool overlay, bool manage, bool remove,
                          bool typing);

  // M82 Game settings (x slots 160-169). Non-empty |status| shows
  // `game-settings-state` (Text) and the rename / hide / folder / args /
  // cwd / reset / done Buttons, and makes Enter one consumed
  // WM_HOMEDECK_CONFIRM. |open_visible| shows `game-settings-open`;
  // |show_hidden_visible| shows the `settings-show-hidden` Toggle (Settings
  // open, state |show_hidden|). While |typing|, the hook types letters,
  // digits, symbols, space and Backspace into the panel keyboard (Dart
  // `searchChar`). Invoke posts `gameSettingsPeer` to Dart. Stale |seq| is
  // ignored.
  void SetGameSettingsPeers(int64_t seq, const std::wstring& status,
                            bool open_visible, bool typing,
                            bool show_hidden_visible, bool show_hidden);
  void NotifyGameSettingsPeer(const char* action);

  // M83 Notifications (x slots 170-175). Non-empty |status| shows
  // `notifications-state` (Text). |open_visible| shows `notifications-open`;
  // |panel_open| shows `notifications-activate` / `-clear` / `-close`, and
  // `notifications-dismiss` while |row_focused|. Invoke posts
  // `notificationsPeer` to Dart. Stale |seq| is ignored.
  void SetNotificationsPeers(int64_t seq, const std::wstring& status,
                             bool open_visible, bool panel_open,
                             bool row_focused);
  void NotifyNotificationsPeer(const char* action);

  // M85 achievement notifications (x slot 180; 181-184 spare). Non-empty
  // |status| shows `achievement-notify-state` (Text). Stale |seq| ignored.
  void SetAchievementNotifyPeer(int64_t seq, const std::wstring& status);

  // Home dock reveal (x slot 200; 201-204 spare). |visible| shows the
  // `dock-reveal-hit` Button (Name `Show tabs`) while the tab dock is
  // idle-hidden and no overlay is open. Flutter's `dock-reveal-hit`
  // Semantics never reaches AutomationId (MSAA-only bridge, see M59), so
  // this peer is the Ally's handle on the bottom reveal strip. Invoke posts
  // `dockRevealPeer` to Dart, which reveals the dock without moving focus
  // (the peer HWND is WS_EX_NOACTIVATE). Stale |seq| is ignored.
  void SetDockRevealPeer(int64_t seq, bool visible);
  void NotifyDockRevealPeer();

  // Settings "Start on" (x slots 205-206; 207-209 spare). |row_visible|
  // shows the `settings-start-page` Button (Name |row_name|, e.g.
  // `Start on: Library`) while Settings is open; Invoke posts
  // `startPagePeer` to Dart, which switches the saved start page between
  // Home and Library (the current tab never changes). Non-empty |status|
  // shows `start-page-state` (Text, e.g. `start=library tab=library`).
  // Flutter Semantics never reaches AutomationId (MSAA-only bridge, M59).
  // Stale |seq| is ignored.
  void SetStartPagePeers(int64_t seq, bool row_visible,
                         const std::wstring& row_name,
                         const std::wstring& status);
  void NotifyStartPagePeer();

  // M90 Settings "Home music" (x slots 210-211; 212-213 M91, 214 spare).
  // |row_visible| shows the `settings-home-music` Button (Name |row_name|,
  // e.g. `Home music: Shuffle`) while Settings is open; Invoke posts
  // `homeMusicPeer` to Dart, which picks the next Home music (Shuffle →
  // track 1 … 10 → Shuffle; focus and tab never change, nothing launches).
  // Non-empty |status| shows `home-music-state` (Text, e.g.
  // `pick=menu-03 now=menu-03`). Stale |seq| is ignored.
  void SetHomeMusicPeers(int64_t seq, bool row_visible,
                         const std::wstring& row_name,
                         const std::wstring& status);
  void NotifyHomeMusicPeer();

  // M91 Settings "Swap A/B and X/Y" (x slots 212-213; 214 spare).
  // |row_visible| shows the `settings-swap-buttons` Button (Name
  // |row_name|, e.g. `Swap A/B and X/Y: On`) while Settings is open;
  // Invoke posts `swapButtonsPeer` to Dart, which toggles the swap (focus
  // and tab never change, nothing launches). Non-empty |status| shows
  // `face-buttons-state` (Text, e.g.
  // `swap=on select=B back=A search=X group=Y`). Stale |seq| is ignored.
  void SetSwapButtonsPeers(int64_t seq, bool row_visible,
                           const std::wstring& row_name,
                           const std::wstring& status);
  void NotifySwapButtonsPeer();

  // M93 Settings "Right stick pages" (x slots 220-221; 222 spare; 215-219
  // are M92's). |row_visible| shows the `settings-right-stick` Button (Name
  // |row_name|, e.g. `Right stick pages: On`) while Settings is open;
  // Invoke posts `rightStickPeer` to Dart, which toggles the setting (focus
  // and tab never change, nothing launches). Non-empty |status| shows
  // `right-stick-state` (Text, e.g.
  // `paging=on last=library-folder page=2/5`). Stale |seq| is ignored.
  void SetRightStickPeers(int64_t seq, bool row_visible,
                          const std::wstring& row_name,
                          const std::wstring& status);
  void NotifyRightStickPeer();

  // M97 Settings "RetroAchievements" (x slots 250-252; 253-259 spare).
  // Non-empty |status| shows `retro-state` (Text, 250: e.g. `signed_in=no
  // busy=no requests=0 last=none matched=0 sheet=closed armed=no`; never
  // the user name or key). While |row_visible| (Settings open), a
  // non-empty |sign_in_name| shows `settings-retro-signin` (251) and a
  // non-empty |sign_out_name| `settings-retro-signout` (252); Invoke posts
  // `retroPeer` with `signin` / `signout` to Dart (nothing launches). While
  // |typing| (the sign-in sheet is open), the hook sends letters / digits /
  // Backspace to Dart `searchChar`. Stale |seq| is ignored.
  void SetRetroPeers(int64_t seq, bool row_visible,
                     const std::wstring& sign_in_name,
                     const std::wstring& sign_out_name,
                     const std::wstring& status, bool typing);
  void NotifyRetroPeer(const char* action);
  // Before a RetroAchievements peer acts: if HomeDeck is foreground and the
  // Flutter view does not hold keyboard focus, trace who does
  // (`retro_peer_focus action=<a> view=0 holder=<class>`; diagnostics only).
  void RestoreRetroViewFocus(const char* action);

  // M96 Settings "Display" (x slots 241-244; 240 is native-trace-state,
  // 245-249 spare; 230-233 are M95's). |row_visible| shows the
  // `settings-button-hints` and `settings-system-status` Buttons (Names
  // |hints_name|, |status_name|, e.g. `Button hints: On`) while Settings is
  // open; Invoke posts `displayPeer` with `hints` / `status` to Dart, which
  // toggles that setting (focus and tab never change, nothing launches).
  // Non-empty |status| shows `display-state` (Text, e.g.
  // `hints=on status=off`); non-empty |geometry| shows `display-geometry`
  // (Text, 244: the chrome rectangles, e.g. `bell=816,29,18,18 … back=none
  // select=none`). Stale |seq| is ignored.
  void SetDisplayPeers(int64_t seq, bool row_visible,
                       const std::wstring& hints_name,
                       const std::wstring& status_name,
                       const std::wstring& status,
                       const std::wstring& geometry);
  void NotifyDisplayPeer(const char* row);

  // M98 automatic artwork (x slots 260-262; 250-252 are M97's, 263-269
  // spare). |row_visible| shows the `settings-autoart-toggle` and
  // `settings-autoart-run` Buttons (Names |toggle_name|, |run_name|) while
  // Settings is open; Invoke posts `autoArtPeer` with `toggle` / `run` to
  // Dart. Non-empty |status| shows `autoart-state` (Text: counts and fixed
  // words only, never a URL or key). Stale |seq| is ignored.
  void SetAutoArtPeers(int64_t seq, bool row_visible,
                       const std::wstring& toggle_name,
                       const std::wstring& run_name,
                       const std::wstring& status);
  void NotifyAutoArtPeer(const char* row);

  // M92 Settings "Custom music" (x slots 215-218; 219 spare; 212-214 are
  // M91's). |row_visible| shows the `settings-custom-music` Button (Name
  // |row_name|, e.g. `Custom music: None`) while Settings is open and the
  // browser closed; Invoke posts `customMusicPeer` "open". Non-empty
  // |status| shows `custom-music-state` (Text, e.g. `file=none
  // failed=false picker=closed`). |picker_open| shows
  // `custom-music-select` (Invoke = A on the browser row: open a folder or
  // pick a file) and `custom-music-back` (Invoke = B: up a folder, then
  // close). Nothing launches. Stale |seq| is ignored.
  void SetCustomMusicPeers(int64_t seq, bool row_visible,
                           const std::wstring& row_name,
                           const std::wstring& status, bool picker_open);
  void NotifyCustomMusicPeer(const char* action);

  // M94 Settings "ROM folders" (x slots 223-229; 230-233 are M95's, 234-239 spare). Non-empty
  // |status| shows `rom-folders-state` (Text, 223). |add_visible| shows
  // `settings-rom-add` (Button, 224; Invoke opens the folder browser).
  // Non-empty |remove_name| shows `settings-rom-remove` (Button, 225, Name
  // e.g. `Remove ROM folder: D:\Roms`; Invoke presses that Remove: the
  // first arms it, the second unlinks the folder and removes its games).
  // |browse_open| shows `rom-browse-down` / `-open` / `-up` / `-use`
  // (Buttons, 226-229). Invoke posts `romFolderPeer` with `add` /
  // `remove` / `down` / `open` / `up` / `use`; nothing launches. Stale
  // |seq| is ignored.
  void SetRomFolderPeers(int64_t seq, bool add_visible,
                         const std::wstring& remove_name,
                         const std::wstring& status, bool browse_open);
  void NotifyRomFolderPeer(const char* action);
  // M95 Settings "Motion" (x slots 230-233; 234 spare; 223-229 are M94's).
  // |row_visible| shows the `settings-page-transition`,
  // `settings-animate-heroes` and `settings-art-settle` Buttons (Names
  // |transition_name|, |heroes_name|, |settle_name|) while Settings is open;
  // Invoke posts `motionPeer` with `transition` / `heroes` / `settle` to
  // Dart, which cycles / toggles that value (focus and tab never change,
  // nothing launches). Non-empty |status| shows `motion-state` (Text).
  // Stale |seq| is ignored.
  void SetMotionPeers(int64_t seq, bool row_visible,
                      const std::wstring& transition_name,
                      const std::wstring& heroes_name,
                      const std::wstring& settle_name,
                      const std::wstring& status);
  void NotifyMotionPeer(const char* row);

  // M86 collections on Home and reorder (x slots 190-196; 197-199 spare).
  // Non-empty |status| shows `collection-home-state` (Text). Buttons:
  // |pin| `collection-home-pin`, |unpin| `collection-home-unpin`, |open|
  // `collection-home-open`, |reorder| `collection-reorder`, and while
  // |reordering| `collection-reorder-drop` + `collection-reorder-cancel`.
  // Invoke posts `collectionHomePeer` to Dart. While |open| (a Home
  // collection tile is focused) or |reordering|, Enter posts one
  // WM_HOMEDECK_CONFIRM (consumed, never a launch). Stale |seq| ignored.
  void SetCollectionHomePeers(int64_t seq, const std::wstring& status,
                              bool pin, bool unpin, bool open, bool reorder,
                              bool reordering);
  void NotifyCollectionHomePeer(const char* action);

  // Search, the collection name keyboard or the M82 Game settings keyboard
  // takes typed keys.
  bool TextEntryOpen() const {
    return search_open_ || collection_typing_ || game_settings_typing_ ||
           media_typing_ || retro_typing_;
  }

  // What a key press types into Search / the name keyboard (M80).
  struct SearchKey {
    enum class Kind { kNone, kChar, kDead, kBack };
    Kind kind = Kind::kNone;
    // kChar: the letter / digit / space; kDead: the dead key's spacing
    // accent (`^`, `¨`, `´`, …), composed with the next letter in Dart.
    wchar_t ch = 0;
  };

  // Translates |vk| / |scan| with ToUnicodeEx in the foreground thread's
  // keyboard layout and the live Shift / Caps Lock / AltGr state, without
  // touching the system's dead-key buffer (wFlags bit 2). Only letters and
  // digits in any script, space and Backspace type; plain Ctrl / Alt / Win
  // chords, control characters and symbols are kNone (their bare-key
  // actions still run). Dead keys are kDead.
  // M82: |symbols| also types printable ASCII punctuation (Game settings
  // arguments and working folder).
  static SearchKey TranslateSearchKey(DWORD vk, DWORD scan,
                                      bool symbols = false);

  // Pure part of TranslateSearchKey: the ToUnicodeEx result |rc| / |buf|
  // for |vk| → a SearchKey (exposed for the debug self-check).
  static SearchKey ClassifySearchKey(DWORD vk, int rc, const wchar_t* buf,
                                     bool symbols = false);

  // UI-thread handler for WM_HOMEDECK_SEARCH_CHAR: |ch| is a character
  // or VK_BACK; |dead| marks a dead-key accent.
  void HandleSearchChar(WPARAM ch, bool dead = false);

  // Posts |key| to Dart (WM_HOMEDECK_SEARCH_CHAR); false for kNone.
  bool PostSearchKey(const SearchKey& key);

  // M71: `appearance-state` Text peer (Name = |status|, e.g.
  // `accent=#7AE7FF font=system blur=10 gradient=sweep bgopacity=25
  // borders=off icons=on ...`) plus the `appearance-*` change Buttons
  // (accent preset, blur, background opacity, ring style, font, dynamic
  // borders, platform icons, reset). Empty |status| hides them. Invoke posts
  // `appearancePeer` (accent/blur/bgopacity/gradient/font/borders/icons/
  // reset) to Dart. Stale |seq| is ignored.
  void SetAppearancePeers(int64_t seq, const std::wstring& status);

  // M75: `home-layout-state` Text peer (Name = |status|, e.g.
  // `layout=xmb category=home focus=<id> index=1/6 game=<name>`); empty
  // hides it. The `appearance-layout-standard` / `-carousel` / `-xmb`
  // Buttons show with the appearance peers and post `appearancePeer`
  // `layout-<name>`. Stale |seq| is ignored.
  void SetHomeLayoutPeer(int64_t seq, const std::wstring& status);

  // M64: Library UIA peers. |library_tab| shows `library-open`;
  // non-empty |open_folder| shows `library-folder-open` ("Open <folder>");
  // non-empty |folder_status| shows `library-folder-page` (Name = status)
  // plus `library-folder-prev-page` / `-next-page` / `-back`. Invoke posts
  // `libraryPeer` (library/open/previous/next/back) to Dart.
  void SetLibraryPeers(bool library_tab, const std::wstring& open_folder,
                       const std::wstring& folder_status);

  // M69: first-run `setup-state` Text peer (Name |status|) plus the
  // `setup-back` / `setup-skip` / `setup-next` buttons that apply on this
  // step. Empty |status| hides all four. While setup shows, the Settings
  // peers are hidden. Invoke posts `setupPeer` (back/skip/next) to Dart.
  // M81: |look| shows `setup-theme-next` / `setup-layout-next` (x 150-151);
  // |rom| shows `setup-rom-yes` / `setup-rom-no` (152-153); non-empty
  // |browse| shows the `setup-rom-browse` Text (Name |browse|, 154) and the
  // `setup-rom-down` / `-open` / `-up` / `-use` buttons (155-158).
  void SetSetupPeers(const std::wstring& status, bool back, bool skip,
                     bool next, bool look, bool rom,
                     const std::wstring& browse);

  // M69: `settings-run-setup` button (Settings open). Invoke posts
  // `setupPeer` "run" to Dart.
  void SetRunSetupPeer(bool visible);

  // M65: `game-art-state` Text peer. Non-empty |status| shows it with that
  // Name (`art=<source> hero=<yes|no> game=<name>`); empty hides it. Calls
  // with |seq| not above the last applied one are stale and ignored.
  void SetGameArtPeer(int64_t seq, const std::wstring& status);
  void SetMusicStatePeer(int64_t seq, const std::wstring& status);

  // M67: `recents-open` Button (shown while |open_visible|; Invoke posts
  // `recentsPeer` "open" to Dart) and `recents-state` Text peer (Name
  // `count=<n> first=<name>`; empty hides it). Stale |seq| is ignored, as
  // for the game-art peer. |drawer_open|: the Recents drawer is up.
  void SetRecentsPeers(int64_t seq, bool open_visible,
                       const std::wstring& status, bool drawer_open);

  // M76: `jump-back-state` Text peer (Name |status|, e.g. `count=2
  // focus=none order=Alpha|Bravo`; empty hides every jump-back peer) and
  // `jump-back-item-<i>` Buttons for i < |count| (max 5). Invoke posts
  // `jumpBackPeer` "item:<i>" to Dart. Stale |seq| is ignored.
  void SetJumpBackPeers(int64_t seq, const std::wstring& status, int count);

  // Called once after the first frame shows the window. With --autostart,
  // claims foreground only from the shell / desktop (never from another
  // app), plus one delayed retry while the sign-in shell settles.
  void HandleFirstFrameShown();

  // M74: WM_POWERBROADCAST on the top-level window (the caller returns
  // TRUE). Suspend (PBT_APMSUSPEND, display off) and resume
  // (PBT_APMRESUMEAUTOMATIC / PBT_APMRESUMESUSPEND, display on) are folded
  // into one suspend and one resume per sleep, traced and sent to Dart
  // (`powerSuspend` / `powerResume`). On resume, when HomeDeck was in front
  // at suspend and no other app is in front now, the runner re-fits
  // fullscreen and reclaims the foreground from the shell only.
  void HandlePowerBroadcast(WPARAM wparam, LPARAM lparam);

  // M74: WM_HOMEDECK_POWER_TEST. Ignored unless HOMEDECK_POWER_TEST=1.
  void HandlePowerTest(WPARAM kind);

  // M74: `power-state` Text peer (Name `last=<suspend|resume> count=<n>
  // rescan=<...>`); empty hides it. Stale |seq| is ignored.
  void SetPowerStatePeer(int64_t seq, const std::wstring& status);

 private:
  void RegisterPowerNotifications();
  void OnPowerSuspend(const char* src);
  void OnPowerResume(const char* src);
  // Foreground is HomeDeck, none, the shell, or the lock screen.
  bool OtherAppInFront() const;
  // Soft reclaim, only from the shell / desktop (never from another app or
  // the lock screen). Returns true when HomeDeck is in front afterwards.
  bool ReclaimForegroundAfterResume(const char* why);
  void RestoreChromeAfterResume();
  void HandlePowerReclaimTick();
  static void CALLBACK PowerReclaimTimerProc(HWND hwnd, UINT message,
                                             UINT_PTR id, DWORD time);

  void NotifyLibraryPeer(const char* action, bool prearmed = false);
  void BeginPeerNavigation();
  void EndPeerNavigation();
  void NotifyNavigationPeer(const char* method, const char* action,
                            bool prearmed = false);
  void NotifySetupPeer(const char* action);
  void NotifyGameDetailPeer(const char* action);
  void NotifyAppearancePeer(const char* action);
  void NotifySearchPeer(const char* action);
  void NotifyCollectionsPeer(const char* action);
  void HandleSettingsOpenInvoke();
  void HandleAutostartToggle();
  void ClaimAutostartForeground();
  static void CALLBACK AutostartForegroundTimerProc(HWND hwnd, UINT message,
                                                    UINT_PTR id, DWORD time);
  void NotifyEmptyRescan();
  void NotifyFullscreen();
  void NotifyGameExited();
  void NotifyGameSessionEnded();
  void NotifyRecentsPeer(const char* action);
  void NotifyJumpBackPeer(const char* action);
  void NotifyLaunchedFocused(const std::wstring& path);
  void NotifyPickedPath(const std::wstring& path);
  void InstallHook();
  void RemoveHook();
  bool IsOurForeground() const;
  void StartWatchingProcess(HANDLE process, std::function<void()> on_started);
  // Soft reclaim of our HWND after brief non-elevated FG steals (ToddlerDesk).
  // Elevated AsHotplugCtrl typically ignores SetForegroundWindow — owner-side.
  void BringHomeDeckToForeground();
  // MSVC is case-sensitive: definition + hook calls must match this name.
  static bool ModifierHeld();
  // M82: letter / digit / OEM symbol / Delete / Backspace / Space (keys
  // with bare-key actions), blocked while the Game settings panel is up.
  static bool IsBareActionKey(DWORD vk);
  // File-scope lowercase alias in .cpp — workers keep typing modifierHeld.
  friend bool modifierHeld();

  static LRESULT CALLBACK LowLevelKeyboardProc(int n_code, WPARAM w_param,
                                               LPARAM l_param);

  Win32Window* window_ = nullptr;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  bool fullscreen_ = false;
  LONG_PTR restore_style_ = 0;
  RECT restore_rect_{};
  bool has_restore_ = false;
  std::wstring focused_path_;
  std::wstring focused_args_;
  // M82 per-game working folder / maximized hint of the focused tile.
  std::wstring focused_cwd_;
  bool focused_maximized_ = false;
  bool focused_cwd_optional_ = false;
  // Mirror snapshot the hook posted with WM_HOMEDECK_LAUNCH_FOCUSED.
  std::wstring posted_launch_path_;
  std::wstring posted_launch_args_;
  std::wstring posted_launch_cwd_;
  bool posted_launch_maximized_ = false;
  bool posted_launch_cwd_optional_ = false;
  // Launch() dispatch: a second launch of the same path within
  // kLaunchDedupMs is dropped (one confirm, one ShellExecute).
  ULONGLONG last_launch_tick_ = 0;
  std::wstring last_launch_path_;
  // GetTickCount64() at the last dispatch of any path (0 = none, or it
  // failed): a window-procedure Enter on the mirror within kLaunchDedupMs
  // is a redelivered press and is dropped.
  ULONGLONG last_any_launch_tick_ = 0;
  // Default ON — console feel; Dart mirrors Settings via setFullscreenOnLaunch.
  bool fullscreen_on_launch_ = true;
  // Default ON — return to launcher when a tracked local process exits.
  bool restore_on_exit_ = true;
  // True while WaitForSingleObject is pending for the latest local launch.
  bool watching_active_ = false;
  // True when SetFullscreen(true) ran while watching_active_ (fullscreen-on-
  // launch for this session — not a prior standalone F11).
  bool entered_fullscreen_for_launch_ = false;
  // Bumped on each new watch / destructor so stale exit posts are ignored.
  std::atomic<uint64_t> watch_generation_{0};
  // The dispatched launch awaiting WM_HOMEDECK_LAUNCH_DONE (seq 0 = none).
  struct PendingLaunch {
    uint64_t seq = 0;
    bool is_uri = false;
    ULONGLONG dispatch_tick = 0;
    std::wstring path;
    std::function<void(bool ok)> done;
  };
  PendingLaunch pending_launch_;
  uint64_t launch_seq_ = 0;
  HHOOK keyboard_hook_ = nullptr;
  // True while GetOpenFileName is modal — do not steal Enter/F11/A from OFN.
  bool picking_file_ = false;
  // True after bare Delete/Backspace until Dart clears (Home unpin done, or
  // Library remove confirmed/cancelled). Suppresses Enter→ShellExecute.
  bool remove_armed_ = false;
  EmptyRescanUiaPeer empty_rescan_peer_;
  LibraryRescanningUiaPeer library_rescanning_peer_;
  // Shared with the watchdog thread (outlives this object if detached).
  struct EmptyRescanWatch {
    std::atomic<int64_t> current_seq{0};
    std::atomic<int64_t> acked_seq{0};
    std::atomic<bool> stop{false};
  };
  std::shared_ptr<EmptyRescanWatch> empty_rescan_watch_ =
      std::make_shared<EmptyRescanWatch>();
  int64_t empty_rescan_seq_ = 0;
  bool empty_rescan_pending_ = false;
  DWORD empty_rescan_begin_tick_ = 0;
  DWORD empty_rescan_last_kick_tick_ = 0;
  int empty_rescan_attempts_ = 0;
  // One breadcrumb per skip reason per request (GETOBJECT floods).
  unsigned empty_rescan_skip_logged_ = 0;
  bool in_empty_rescan_kick_ = false;
  bool empty_rescan_retimer_armed_ = false;
  void ArmEmptyRescanRetimer();
  void StopEmptyRescanRetimer();
  void StartEmptyRescanWatchdog(int64_t seq);
  void KickEmptyRescanChannel(const char* source);
  void LogEmptyRescanSkipOnce(unsigned bit, const char* reason,
                              const char* source);
  bool EmptyRescanRequestExpired();
  SettingsUiaPeer settings_open_peer_{SettingsUiaPeer::Kind::kButton,
                                      L"HomeDeckSettingsOpenUiaPeer",
                                      L"settings-open", L"Settings", 2};
  SettingsUiaPeer autostart_peer_{SettingsUiaPeer::Kind::kToggle,
                                  L"HomeDeckSettingsAutostartUiaPeer",
                                  L"settings-autostart",
                                  L"Start HomeDeck at sign-in", 3};
  SettingsUiaPeer library_open_peer_{SettingsUiaPeer::Kind::kButton,
                                     L"HomeDeckLibraryOpenUiaPeer",
                                     L"library-open", L"Library", 4};
  SettingsUiaPeer folder_open_peer_{SettingsUiaPeer::Kind::kButton,
                                    L"HomeDeckFolderOpenUiaPeer",
                                    L"library-folder-open", L"Open folder", 5};
  SettingsUiaPeer folder_page_peer_{SettingsUiaPeer::Kind::kText,
                                    L"HomeDeckFolderPageUiaPeer",
                                    L"library-folder-page", L"", 6};
  SettingsUiaPeer folder_prev_peer_{SettingsUiaPeer::Kind::kButton,
                                    L"HomeDeckFolderPrevUiaPeer",
                                    L"library-folder-prev-page",
                                    L"Previous page", 7};
  SettingsUiaPeer folder_next_peer_{SettingsUiaPeer::Kind::kButton,
                                    L"HomeDeckFolderNextUiaPeer",
                                    L"library-folder-next-page", L"Next page",
                                    8};
  SettingsUiaPeer folder_back_peer_{SettingsUiaPeer::Kind::kButton,
                                    L"HomeDeckFolderBackUiaPeer",
                                    L"library-folder-back", L"Back to Library",
                                    9};
  SettingsUiaPeer setup_state_peer_{SettingsUiaPeer::Kind::kText,
                                    L"HomeDeckSetupStateUiaPeer",
                                    L"setup-state", L"", 20};
  SettingsUiaPeer setup_back_peer_{SettingsUiaPeer::Kind::kButton,
                                   L"HomeDeckSetupBackUiaPeer", L"setup-back",
                                   L"Back", 21};
  SettingsUiaPeer setup_skip_peer_{SettingsUiaPeer::Kind::kButton,
                                   L"HomeDeckSetupSkipUiaPeer", L"setup-skip",
                                   L"Skip setup", 22};
  SettingsUiaPeer setup_next_peer_{SettingsUiaPeer::Kind::kButton,
                                   L"HomeDeckSetupNextUiaPeer", L"setup-next",
                                   L"Next", 23};
  SettingsUiaPeer setup_theme_peer_{SettingsUiaPeer::Kind::kButton,
                                    L"HomeDeckSetupThemeUiaPeer",
                                    L"setup-theme-next", L"Next theme", 150};
  SettingsUiaPeer setup_layout_peer_{SettingsUiaPeer::Kind::kButton,
                                     L"HomeDeckSetupLayoutUiaPeer",
                                     L"setup-layout-next", L"Next layout",
                                     151};
  SettingsUiaPeer setup_rom_yes_peer_{SettingsUiaPeer::Kind::kButton,
                                      L"HomeDeckSetupRomYesUiaPeer",
                                      L"setup-rom-yes",
                                      L"Choose ROM folder", 152};
  SettingsUiaPeer setup_rom_no_peer_{SettingsUiaPeer::Kind::kButton,
                                     L"HomeDeckSetupRomNoUiaPeer",
                                     L"setup-rom-no", L"Skip ROMs", 153};
  SettingsUiaPeer setup_rom_browse_peer_{SettingsUiaPeer::Kind::kText,
                                         L"HomeDeckSetupRomBrowseUiaPeer",
                                         L"setup-rom-browse", L"", 154};
  SettingsUiaPeer setup_rom_down_peer_{SettingsUiaPeer::Kind::kButton,
                                       L"HomeDeckSetupRomDownUiaPeer",
                                       L"setup-rom-down", L"Next folder",
                                       155};
  SettingsUiaPeer setup_rom_open_peer_{SettingsUiaPeer::Kind::kButton,
                                       L"HomeDeckSetupRomOpenUiaPeer",
                                       L"setup-rom-open", L"Open folder",
                                       156};
  SettingsUiaPeer setup_rom_up_peer_{SettingsUiaPeer::Kind::kButton,
                                     L"HomeDeckSetupRomUpUiaPeer",
                                     L"setup-rom-up", L"Up", 157};
  SettingsUiaPeer setup_rom_use_peer_{SettingsUiaPeer::Kind::kButton,
                                      L"HomeDeckSetupRomUseUiaPeer",
                                      L"setup-rom-use", L"Use this folder",
                                      158};
  SettingsUiaPeer run_setup_peer_{SettingsUiaPeer::Kind::kButton,
                                  L"HomeDeckRunSetupUiaPeer",
                                  L"settings-run-setup", L"Run setup again",
                                  24};
  SettingsUiaPeer game_detail_open_peer_{SettingsUiaPeer::Kind::kButton,
                                         L"HomeDeckGameDetailOpenUiaPeer",
                                         L"game-detail-open", L"Details", 30};
  SettingsUiaPeer game_detail_state_peer_{SettingsUiaPeer::Kind::kText,
                                          L"HomeDeckGameDetailStateUiaPeer",
                                          L"game-detail-state", L"", 31};
  SettingsUiaPeer game_detail_play_peer_{SettingsUiaPeer::Kind::kButton,
                                         L"HomeDeckGameDetailPlayUiaPeer",
                                         L"game-detail-play", L"Play", 32};
  SettingsUiaPeer game_detail_pin_peer_{SettingsUiaPeer::Kind::kButton,
                                        L"HomeDeckGameDetailPinUiaPeer",
                                        L"game-detail-pin", L"Pin to Home",
                                        33};
  SettingsUiaPeer game_detail_back_peer_{SettingsUiaPeer::Kind::kButton,
                                         L"HomeDeckGameDetailBackUiaPeer",
                                         L"game-detail-back", L"Back", 34};
  int64_t game_detail_seq_ = 0;
  // M82 Game settings (x slots 160-169).
  SettingsUiaPeer game_settings_state_peer_{SettingsUiaPeer::Kind::kText,
                                            L"HomeDeckGameSettingsStateUiaPeer",
                                            L"game-settings-state", L"", 160};
  SettingsUiaPeer game_settings_open_peer_{
      SettingsUiaPeer::Kind::kButton, L"HomeDeckGameSettingsOpenUiaPeer",
      L"game-settings-open", L"Game settings", 161};
  SettingsUiaPeer game_settings_rename_peer_{
      SettingsUiaPeer::Kind::kButton, L"HomeDeckGameSettingsRenameUiaPeer",
      L"game-settings-rename", L"Rename", 162};
  SettingsUiaPeer game_settings_hide_peer_{
      SettingsUiaPeer::Kind::kButton, L"HomeDeckGameSettingsHideUiaPeer",
      L"game-settings-hide", L"Hide or show", 163};
  SettingsUiaPeer game_settings_folder_peer_{
      SettingsUiaPeer::Kind::kButton, L"HomeDeckGameSettingsFolderUiaPeer",
      L"game-settings-folder", L"Next folder", 164};
  SettingsUiaPeer game_settings_args_peer_{
      SettingsUiaPeer::Kind::kButton, L"HomeDeckGameSettingsArgsUiaPeer",
      L"game-settings-args", L"Launch arguments", 165};
  SettingsUiaPeer game_settings_cwd_peer_{
      SettingsUiaPeer::Kind::kButton, L"HomeDeckGameSettingsCwdUiaPeer",
      L"game-settings-cwd", L"Working folder", 166};
  SettingsUiaPeer game_settings_reset_peer_{
      SettingsUiaPeer::Kind::kButton, L"HomeDeckGameSettingsResetUiaPeer",
      L"game-settings-reset", L"Reset game settings", 167};
  SettingsUiaPeer game_settings_done_peer_{
      SettingsUiaPeer::Kind::kButton, L"HomeDeckGameSettingsDoneUiaPeer",
      L"game-settings-done", L"Done", 168};
  SettingsUiaPeer settings_show_hidden_peer_{
      SettingsUiaPeer::Kind::kToggle, L"HomeDeckSettingsShowHiddenUiaPeer",
      L"settings-show-hidden", L"Show hidden games", 169};
  int64_t game_settings_seq_ = 0;
  bool game_settings_open_ = false;
  bool game_settings_typing_ = false;
  // M83 Notifications (x slots 170-175; 176-179 spare).
  SettingsUiaPeer notifications_state_peer_{
      SettingsUiaPeer::Kind::kText, L"HomeDeckNotificationsStateUiaPeer",
      L"notifications-state", L"", 170};
  SettingsUiaPeer notifications_open_peer_{
      SettingsUiaPeer::Kind::kButton, L"HomeDeckNotificationsOpenUiaPeer",
      L"notifications-open", L"Open notifications", 171};
  SettingsUiaPeer notifications_activate_peer_{
      SettingsUiaPeer::Kind::kButton, L"HomeDeckNotificationsActivateUiaPeer",
      L"notifications-activate", L"Open notification", 172};
  SettingsUiaPeer notifications_dismiss_peer_{
      SettingsUiaPeer::Kind::kButton, L"HomeDeckNotificationsDismissUiaPeer",
      L"notifications-dismiss", L"Dismiss notification", 173};
  SettingsUiaPeer notifications_clear_peer_{
      SettingsUiaPeer::Kind::kButton, L"HomeDeckNotificationsClearUiaPeer",
      L"notifications-clear", L"Clear all notifications", 174};
  SettingsUiaPeer notifications_close_peer_{
      SettingsUiaPeer::Kind::kButton, L"HomeDeckNotificationsCloseUiaPeer",
      L"notifications-close", L"Close notifications", 175};
  int64_t notifications_seq_ = 0;
  // M85 achievement notifications (x slot 180; 181-184 spare).
  SettingsUiaPeer achievement_notify_state_peer_{
      SettingsUiaPeer::Kind::kText, L"HomeDeckAchievementNotifyStateUiaPeer",
      L"achievement-notify-state", L"", 180};
  int64_t achievement_notify_seq_ = 0;
  // Home dock reveal (x slot 200; 201-204 spare).
  SettingsUiaPeer dock_reveal_peer_{SettingsUiaPeer::Kind::kButton,
                                    L"HomeDeckDockRevealUiaPeer",
                                    L"dock-reveal-hit", L"Show tabs", 200};
  int64_t dock_reveal_seq_ = 0;
  // Settings "Start on" (x slots 205-206; 207-209 spare).
  SettingsUiaPeer start_page_row_peer_{SettingsUiaPeer::Kind::kButton,
                                       L"HomeDeckStartPageUiaPeer",
                                       L"settings-start-page",
                                       L"Start on: Home", 205};
  SettingsUiaPeer start_page_state_peer_{SettingsUiaPeer::Kind::kText,
                                         L"HomeDeckStartPageStateUiaPeer",
                                         L"start-page-state", L"", 206};
  int64_t start_page_seq_ = 0;
  // M90 Settings "Home music" (x slots 210-211; 212-213 M91, 214 spare).
  SettingsUiaPeer home_music_row_peer_{SettingsUiaPeer::Kind::kButton,
                                       L"HomeDeckHomeMusicUiaPeer",
                                       L"settings-home-music",
                                       L"Home music: Shuffle", 210};
  SettingsUiaPeer home_music_state_peer_{SettingsUiaPeer::Kind::kText,
                                         L"HomeDeckHomeMusicStateUiaPeer",
                                         L"home-music-state", L"", 211};
  int64_t home_music_seq_ = 0;
  // M92 Settings "Custom music" (x slots 215-218; 219 spare).
  SettingsUiaPeer custom_music_row_peer_{SettingsUiaPeer::Kind::kButton,
                                         L"HomeDeckCustomMusicUiaPeer",
                                         L"settings-custom-music",
                                         L"Custom music: None", 215};
  SettingsUiaPeer custom_music_state_peer_{
      SettingsUiaPeer::Kind::kText, L"HomeDeckCustomMusicStateUiaPeer",
      L"custom-music-state", L"", 216};
  SettingsUiaPeer custom_music_select_peer_{
      SettingsUiaPeer::Kind::kButton, L"HomeDeckCustomMusicSelectUiaPeer",
      L"custom-music-select", L"Custom music: select", 217};
  SettingsUiaPeer custom_music_back_peer_{SettingsUiaPeer::Kind::kButton,
                                          L"HomeDeckCustomMusicBackUiaPeer",
                                          L"custom-music-back",
                                          L"Custom music: back", 218};
  int64_t custom_music_seq_ = 0;
  // M91 Settings "Swap A/B and X/Y" (x slots 212-213; 214 spare).
  SettingsUiaPeer swap_buttons_row_peer_{SettingsUiaPeer::Kind::kButton,
                                         L"HomeDeckSwapButtonsUiaPeer",
                                         L"settings-swap-buttons",
                                         L"Swap A/B and X/Y: Off", 212};
  SettingsUiaPeer swap_buttons_state_peer_{SettingsUiaPeer::Kind::kText,
                                           L"HomeDeckFaceButtonsStateUiaPeer",
                                           L"face-buttons-state", L"", 213};
  int64_t swap_buttons_seq_ = 0;
  // M93 Settings "Right stick pages" (x slots 220-221; 222 spare).
  SettingsUiaPeer right_stick_row_peer_{SettingsUiaPeer::Kind::kButton,
                                        L"HomeDeckRightStickUiaPeer",
                                        L"settings-right-stick",
                                        L"Right stick pages: On", 220};
  SettingsUiaPeer right_stick_state_peer_{SettingsUiaPeer::Kind::kText,
                                          L"HomeDeckRightStickStateUiaPeer",
                                          L"right-stick-state", L"", 221};
  int64_t right_stick_seq_ = 0;
  // M96 Settings "Display" (x slots 241-244; 240 is native-trace-state,
  // 245-249 spare).
  SettingsUiaPeer display_hints_peer_{SettingsUiaPeer::Kind::kButton,
                                      L"HomeDeckButtonHintsUiaPeer",
                                      L"settings-button-hints",
                                      L"Button hints: On", 241};
  SettingsUiaPeer display_status_peer_{SettingsUiaPeer::Kind::kButton,
                                       L"HomeDeckSystemStatusUiaPeer",
                                       L"settings-system-status",
                                       L"System status: On", 242};
  SettingsUiaPeer display_state_peer_{SettingsUiaPeer::Kind::kText,
                                      L"HomeDeckDisplayStateUiaPeer",
                                      L"display-state", L"", 243};
  SettingsUiaPeer display_geometry_peer_{SettingsUiaPeer::Kind::kText,
                                         L"HomeDeckDisplayGeometryUiaPeer",
                                         L"display-geometry", L"", 244};
  int64_t display_seq_ = 0;
  // M97 Settings "RetroAchievements" (x slots 250-252; 253-259 spare).
  SettingsUiaPeer retro_state_peer_{SettingsUiaPeer::Kind::kText,
                                    L"HomeDeckRetroStateUiaPeer",
                                    L"retro-state", L"", 250};
  SettingsUiaPeer retro_signin_peer_{SettingsUiaPeer::Kind::kButton,
                                     L"HomeDeckRetroSignInUiaPeer",
                                     L"settings-retro-signin",
                                     L"Sign in to RetroAchievements", 251};
  SettingsUiaPeer retro_signout_peer_{SettingsUiaPeer::Kind::kButton,
                                      L"HomeDeckRetroSignOutUiaPeer",
                                      L"settings-retro-signout",
                                      L"Sign out of RetroAchievements", 252};
  int64_t retro_seq_ = 0;
  bool retro_typing_ = false;

  // M98 automatic artwork (x slots 260-262; 263-269 spare).
  SettingsUiaPeer autoart_toggle_peer_{SettingsUiaPeer::Kind::kButton,
                                       L"HomeDeckAutoArtToggleUiaPeer",
                                       L"settings-autoart-toggle",
                                       L"Automatic artwork: Off", 260};
  SettingsUiaPeer autoart_run_peer_{SettingsUiaPeer::Kind::kButton,
                                    L"HomeDeckAutoArtRunUiaPeer",
                                    L"settings-autoart-run",
                                    L"Download missing artwork now: Off",
                                    261};
  SettingsUiaPeer autoart_state_peer_{SettingsUiaPeer::Kind::kText,
                                      L"HomeDeckAutoArtStateUiaPeer",
                                      L"autoart-state", L"", 262};
  int64_t autoart_seq_ = 0;
  // M94 Settings "ROM folders" (x slots 223-229; 230-233 are M95's, 234-239 spare).
  SettingsUiaPeer rom_folders_state_peer_{SettingsUiaPeer::Kind::kText,
                                          L"HomeDeckRomFoldersStateUiaPeer",
                                          L"rom-folders-state", L"", 223};
  SettingsUiaPeer rom_add_peer_{SettingsUiaPeer::Kind::kButton,
                                L"HomeDeckRomAddUiaPeer", L"settings-rom-add",
                                L"Add ROM folder", 224};
  SettingsUiaPeer rom_remove_peer_{SettingsUiaPeer::Kind::kButton,
                                   L"HomeDeckRomRemoveUiaPeer",
                                   L"settings-rom-remove",
                                   L"Remove ROM folder", 225};
  SettingsUiaPeer rom_browse_down_peer_{SettingsUiaPeer::Kind::kButton,
                                        L"HomeDeckRomBrowseDownUiaPeer",
                                        L"rom-browse-down", L"Next folder",
                                        226};
  SettingsUiaPeer rom_browse_open_peer_{SettingsUiaPeer::Kind::kButton,
                                        L"HomeDeckRomBrowseOpenUiaPeer",
                                        L"rom-browse-open", L"Open folder",
                                        227};
  SettingsUiaPeer rom_browse_up_peer_{SettingsUiaPeer::Kind::kButton,
                                      L"HomeDeckRomBrowseUpUiaPeer",
                                      L"rom-browse-up", L"Up", 228};
  SettingsUiaPeer rom_browse_use_peer_{SettingsUiaPeer::Kind::kButton,
                                       L"HomeDeckRomBrowseUseUiaPeer",
                                       L"rom-browse-use", L"Add this folder",
                                       229};
  int64_t rom_folders_seq_ = 0;
  // M95 Settings "Motion" (x slots 230-233; 234 spare).
  SettingsUiaPeer motion_transition_peer_{SettingsUiaPeer::Kind::kButton,
                                          L"HomeDeckPageTransitionUiaPeer",
                                          L"settings-page-transition",
                                          L"Page transition: Off", 230};
  SettingsUiaPeer motion_heroes_peer_{SettingsUiaPeer::Kind::kButton,
                                      L"HomeDeckAnimateHeroesUiaPeer",
                                      L"settings-animate-heroes",
                                      L"Animate heroes: On", 231};
  SettingsUiaPeer motion_settle_peer_{SettingsUiaPeer::Kind::kButton,
                                      L"HomeDeckArtSettleUiaPeer",
                                      L"settings-art-settle",
                                      L"Art settle: Standard", 232};
  SettingsUiaPeer motion_state_peer_{SettingsUiaPeer::Kind::kText,
                                     L"HomeDeckMotionStateUiaPeer",
                                     L"motion-state", L"", 233};
  int64_t motion_seq_ = 0;
  // M86 collections on Home and reorder (x slots 190-196; 197-199 spare).
  SettingsUiaPeer collection_home_state_peer_{
      SettingsUiaPeer::Kind::kText, L"HomeDeckCollectionHomeStateUiaPeer",
      L"collection-home-state", L"", 190};
  SettingsUiaPeer collection_home_pin_peer_{
      SettingsUiaPeer::Kind::kButton, L"HomeDeckCollectionHomePinUiaPeer",
      L"collection-home-pin", L"Pin collection to Home", 191};
  SettingsUiaPeer collection_home_unpin_peer_{
      SettingsUiaPeer::Kind::kButton, L"HomeDeckCollectionHomeUnpinUiaPeer",
      L"collection-home-unpin", L"Unpin collection from Home", 192};
  SettingsUiaPeer collection_home_open_peer_{
      SettingsUiaPeer::Kind::kButton, L"HomeDeckCollectionHomeOpenUiaPeer",
      L"collection-home-open", L"Open collection", 193};
  SettingsUiaPeer collection_reorder_peer_{
      SettingsUiaPeer::Kind::kButton, L"HomeDeckCollectionReorderUiaPeer",
      L"collection-reorder", L"Reorder games", 194};
  SettingsUiaPeer collection_reorder_drop_peer_{
      SettingsUiaPeer::Kind::kButton, L"HomeDeckCollectionReorderDropUiaPeer",
      L"collection-reorder-drop", L"Drop game", 195};
  SettingsUiaPeer collection_reorder_cancel_peer_{
      SettingsUiaPeer::Kind::kButton,
      L"HomeDeckCollectionReorderCancelUiaPeer", L"collection-reorder-cancel",
      L"Cancel reorder", 196};
  int64_t collection_home_seq_ = 0;
  // A Home collection tile is focused, or a collection is being reordered:
  // Enter is one consumed WM_HOMEDECK_CONFIRM.
  bool collection_home_focus_ = false;
  bool collection_reordering_ = false;
  SettingsUiaPeer appearance_state_peer_{SettingsUiaPeer::Kind::kText,
                                         L"HomeDeckAppearanceStateUiaPeer",
                                         L"appearance-state", L"", 60};
  SettingsUiaPeer appearance_accent_peer_{
      SettingsUiaPeer::Kind::kButton, L"HomeDeckAppearanceAccentUiaPeer",
      L"appearance-accent-next", L"Next accent preset", 61};
  SettingsUiaPeer appearance_blur_peer_{
      SettingsUiaPeer::Kind::kButton, L"HomeDeckAppearanceBlurUiaPeer",
      L"appearance-blur-next", L"Next glass blur", 62};
  SettingsUiaPeer appearance_bgopacity_peer_{
      SettingsUiaPeer::Kind::kButton, L"HomeDeckAppearanceBgOpacityUiaPeer",
      L"appearance-bgopacity-next", L"Next background opacity", 63};
  SettingsUiaPeer appearance_gradient_peer_{
      SettingsUiaPeer::Kind::kButton, L"HomeDeckAppearanceGradientUiaPeer",
      L"appearance-gradient-next", L"Next selection style", 64};
  SettingsUiaPeer appearance_font_peer_{
      SettingsUiaPeer::Kind::kButton, L"HomeDeckAppearanceFontUiaPeer",
      L"appearance-font-next", L"Next font", 65};
  SettingsUiaPeer appearance_borders_peer_{
      SettingsUiaPeer::Kind::kButton, L"HomeDeckAppearanceBordersUiaPeer",
      L"appearance-borders-toggle", L"Toggle dynamic borders", 66};
  SettingsUiaPeer appearance_icons_peer_{
      SettingsUiaPeer::Kind::kButton, L"HomeDeckAppearanceIconsUiaPeer",
      L"appearance-icons-toggle", L"Toggle platform icons", 67};
  SettingsUiaPeer appearance_reset_peer_{
      SettingsUiaPeer::Kind::kButton, L"HomeDeckAppearanceResetUiaPeer",
      L"appearance-reset", L"Restore appearance defaults", 68};
  int64_t appearance_seq_ = 0;
  SettingsUiaPeer home_layout_state_peer_{SettingsUiaPeer::Kind::kText,
                                          L"HomeDeckHomeLayoutStateUiaPeer",
                                          L"home-layout-state", L"", 90};
  int64_t home_layout_seq_ = 0;
  ULONGLONG layout_nudge_tick_ = 0;  // HOMEDECK_LAYOUT_TIMING only.
  SettingsUiaPeer appearance_layout_standard_peer_{
      SettingsUiaPeer::Kind::kButton,
      L"HomeDeckAppearanceLayoutStandardUiaPeer",
      L"appearance-layout-standard", L"Standard layout", 91};
  SettingsUiaPeer appearance_layout_carousel_peer_{
      SettingsUiaPeer::Kind::kButton,
      L"HomeDeckAppearanceLayoutCarouselUiaPeer",
      L"appearance-layout-carousel", L"Carousel layout", 92};
  SettingsUiaPeer appearance_layout_xmb_peer_{
      SettingsUiaPeer::Kind::kButton, L"HomeDeckAppearanceLayoutXmbUiaPeer",
      L"appearance-layout-xmb", L"XMB layout", 93};
  bool game_detail_open_ = false;
  SettingsUiaPeer search_open_peer_{SettingsUiaPeer::Kind::kButton,
                                    L"HomeDeckSearchOpenUiaPeer",
                                    L"search-open", L"Search", 50};
  SettingsUiaPeer search_state_peer_{SettingsUiaPeer::Kind::kText,
                                     L"HomeDeckSearchStateUiaPeer",
                                     L"search-state", L"", 51};
  SettingsUiaPeer search_activate_peer_{SettingsUiaPeer::Kind::kButton,
                                        L"HomeDeckSearchActivateUiaPeer",
                                        L"search-result-activate", L"Open",
                                        52};
  SettingsUiaPeer search_next_peer_{SettingsUiaPeer::Kind::kButton,
                                    L"HomeDeckSearchNextUiaPeer",
                                    L"search-result-next", L"Next result",
                                    53};
  SettingsUiaPeer search_previous_peer_{SettingsUiaPeer::Kind::kButton,
                                        L"HomeDeckSearchPreviousUiaPeer",
                                        L"search-result-previous",
                                        L"Previous result", 54};
  SettingsUiaPeer search_detail_peer_{SettingsUiaPeer::Kind::kButton,
                                      L"HomeDeckSearchDetailUiaPeer",
                                      L"search-result-detail", L"Details",
                                      55};
  SettingsUiaPeer search_back_peer_{SettingsUiaPeer::Kind::kButton,
                                    L"HomeDeckSearchBackUiaPeer",
                                    L"search-back", L"Back", 56};
  SettingsUiaPeer search_recent_run_peer_{SettingsUiaPeer::Kind::kButton,
                                         L"HomeDeckSearchRecentRunUiaPeer",
                                         L"search-recent-run",
                                         L"Search again", 140};
  SettingsUiaPeer search_recent_remove_peer_{
      SettingsUiaPeer::Kind::kButton, L"HomeDeckSearchRecentRemoveUiaPeer",
      L"search-recent-remove", L"Remove recent search", 141};
  SettingsUiaPeer search_recent_next_peer_{SettingsUiaPeer::Kind::kButton,
                                          L"HomeDeckSearchRecentNextUiaPeer",
                                          L"search-recent-next",
                                          L"Next recent search", 142};
  SettingsUiaPeer search_recent_previous_peer_{
      SettingsUiaPeer::Kind::kButton, L"HomeDeckSearchRecentPreviousUiaPeer",
      L"search-recent-previous", L"Previous recent search", 143};
  // M87 store / platform filters (x slots 144-146; 147-149 spare).
  SettingsUiaPeer search_filter_next_peer_{
      SettingsUiaPeer::Kind::kButton, L"HomeDeckSearchFilterNextUiaPeer",
      L"search-filter-next", L"Next filter", 144};
  SettingsUiaPeer search_filter_previous_peer_{
      SettingsUiaPeer::Kind::kButton, L"HomeDeckSearchFilterPreviousUiaPeer",
      L"search-filter-previous", L"Previous filter", 145};
  SettingsUiaPeer search_filter_clear_peer_{
      SettingsUiaPeer::Kind::kButton, L"HomeDeckSearchFilterClearUiaPeer",
      L"search-filter-clear", L"Clear filter", 146};
  int64_t search_seq_ = 0;
  bool search_open_ = false;
  SettingsUiaPeer collections_state_peer_{SettingsUiaPeer::Kind::kText,
                                          L"HomeDeckCollectionsStateUiaPeer",
                                          L"collections-state", L"", 70};
  SettingsUiaPeer collection_add_peer_{SettingsUiaPeer::Kind::kButton,
                                       L"HomeDeckCollectionAddUiaPeer",
                                       L"collection-add", L"Add to collection",
                                       71};
  SettingsUiaPeer collection_new_peer_{SettingsUiaPeer::Kind::kButton,
                                       L"HomeDeckCollectionNewUiaPeer",
                                       L"collection-new", L"New collection",
                                       72};
  SettingsUiaPeer collection_confirm_peer_{SettingsUiaPeer::Kind::kButton,
                                           L"HomeDeckCollectionConfirmUiaPeer",
                                           L"collection-confirm", L"Confirm",
                                           73};
  SettingsUiaPeer collection_rename_peer_{SettingsUiaPeer::Kind::kButton,
                                          L"HomeDeckCollectionRenameUiaPeer",
                                          L"collection-rename",
                                          L"Rename collection", 74};
  SettingsUiaPeer collection_delete_peer_{SettingsUiaPeer::Kind::kButton,
                                          L"HomeDeckCollectionDeleteUiaPeer",
                                          L"collection-delete",
                                          L"Delete collection", 75};
  SettingsUiaPeer collection_remove_peer_{SettingsUiaPeer::Kind::kButton,
                                          L"HomeDeckCollectionRemoveUiaPeer",
                                          L"collection-remove",
                                          L"Remove from collection", 76};
  SettingsUiaPeer collection_cancel_peer_{SettingsUiaPeer::Kind::kButton,
                                          L"HomeDeckCollectionCancelUiaPeer",
                                          L"collection-cancel", L"Cancel", 77};
  SettingsUiaPeer tile_menu_state_peer_{SettingsUiaPeer::Kind::kText,
                                        L"HomeDeckTileMenuStateUiaPeer",
                                        L"tile-menu-state", L"", 78};
  int64_t tile_menu_seq_ = 0;
  // `tile-menu-state` is shown: Enter is one WM_HOMEDECK_CONFIRM.
  bool tile_menu_open_ = false;
  int64_t collections_seq_ = 0;
  bool collection_overlay_ = false;
  bool collection_typing_ = false;
  // A collection peer that opens a sheet was just Invoked: Enter belongs
  // to the sheet before Dart has reported it open.
  bool collection_opening_ = false;
  DWORD collection_opening_tick_ = 0;
  SettingsUiaPeer game_art_peer_{SettingsUiaPeer::Kind::kText,
                                 L"HomeDeckGameArtUiaPeer", L"game-art-state",
                                 L"", 10};
  int64_t game_art_seq_ = 0;
  SettingsUiaPeer music_state_peer_{SettingsUiaPeer::Kind::kText,
                                    L"HomeDeckMusicStateUiaPeer",
                                    L"music-state", L"", 40};
  int64_t music_state_seq_ = 0;
  SettingsUiaPeer power_state_peer_{SettingsUiaPeer::Kind::kText,
                                    L"HomeDeckPowerStateUiaPeer",
                                    L"power-state", L"", 80};
  int64_t power_state_seq_ = 0;
  HPOWERNOTIFY display_notify_ = nullptr;
  // Last display state from the power-setting notification: -1 unknown,
  // 0 off, 1 on, 2 dimmed. The first notification (sent on registration)
  // only sets it.
  int display_state_ = -1;
  bool power_suspended_ = false;
  // HomeDeck was the foreground window when the suspend arrived.
  bool power_was_front_ = false;
  int power_resumes_ = 0;
  ULONGLONG power_resume_tick_ = 0;
  int power_reclaim_ticks_ = 0;
  // Dart has been told HomeDeck is in front since the last resume.
  bool power_front_sent_ = false;
  // The last resume left a game in front.
  bool power_resume_game_ = false;
  SettingsUiaPeer recents_open_peer_{SettingsUiaPeer::Kind::kButton,
                                     L"HomeDeckRecentsOpenUiaPeer",
                                     L"recents-open", L"Recents", 11};
  SettingsUiaPeer recents_state_peer_{SettingsUiaPeer::Kind::kText,
                                      L"HomeDeckRecentsStateUiaPeer",
                                      L"recents-state", L"", 12};
  // Shown with settings-autostart while Settings is open; Invoke clears
  // Recents (`recentsPeer` "clear").
  SettingsUiaPeer clear_recents_peer_{SettingsUiaPeer::Kind::kButton,
                                      L"HomeDeckClearRecentsUiaPeer",
                                      L"settings-clear-recents",
                                      L"Clear Recents", 13};
  int64_t recents_seq_ = 0;
  // M76 Home "Jump back in" strip peers (x slots 100-105).
  SettingsUiaPeer jump_back_state_peer_{SettingsUiaPeer::Kind::kText,
                                        L"HomeDeckJumpBackStateUiaPeer",
                                        L"jump-back-state", L"", 100};
  SettingsUiaPeer jump_back_item0_peer_{SettingsUiaPeer::Kind::kButton,
                                        L"HomeDeckJumpBackItem0UiaPeer",
                                        L"jump-back-item-0",
                                        L"Jump back in 1", 101};
  SettingsUiaPeer jump_back_item1_peer_{SettingsUiaPeer::Kind::kButton,
                                        L"HomeDeckJumpBackItem1UiaPeer",
                                        L"jump-back-item-1",
                                        L"Jump back in 2", 102};
  SettingsUiaPeer jump_back_item2_peer_{SettingsUiaPeer::Kind::kButton,
                                        L"HomeDeckJumpBackItem2UiaPeer",
                                        L"jump-back-item-2",
                                        L"Jump back in 3", 103};
  SettingsUiaPeer jump_back_item3_peer_{SettingsUiaPeer::Kind::kButton,
                                        L"HomeDeckJumpBackItem3UiaPeer",
                                        L"jump-back-item-3",
                                        L"Jump back in 4", 104};
  SettingsUiaPeer jump_back_item4_peer_{SettingsUiaPeer::Kind::kButton,
                                        L"HomeDeckJumpBackItem4UiaPeer",
                                        L"jump-back-item-4",
                                        L"Jump back in 5", 105};
  int64_t jump_back_seq_ = 0;
  // M77 reserved range 110-119. Do not reuse other milestone slots.
  SettingsUiaPeer trace_state_peer_{SettingsUiaPeer::Kind::kText,
      L"HomeDeckNativeTraceState", L"native-trace-state", L"", 240};
  SettingsUiaPeer media_state_peer_{SettingsUiaPeer::Kind::kText,
      L"HomeDeckMediaStateUiaPeer", L"media-state", L"", 110};
  SettingsUiaPeer media_open_peer_{SettingsUiaPeer::Kind::kButton,
      L"HomeDeckMediaOpenUiaPeer", L"media-open", L"Manage Media", 111};
  SettingsUiaPeer media_choose_cover_peer_{SettingsUiaPeer::Kind::kButton,
      L"HomeDeckMediaChooseCoverUiaPeer", L"media-choose-cover", L"Choose cover", 112};
  SettingsUiaPeer media_reset_cover_peer_{SettingsUiaPeer::Kind::kButton,
      L"HomeDeckMediaResetCoverUiaPeer", L"media-reset-cover", L"Reset cover", 113};
  SettingsUiaPeer media_choose_hero_peer_{SettingsUiaPeer::Kind::kButton,
      L"HomeDeckMediaChooseHeroUiaPeer", L"media-choose-hero", L"Choose hero", 114};
  SettingsUiaPeer media_reset_hero_peer_{SettingsUiaPeer::Kind::kButton,
      L"HomeDeckMediaResetHeroUiaPeer", L"media-reset-hero", L"Reset hero", 115};
  SettingsUiaPeer media_choose_logo_peer_{SettingsUiaPeer::Kind::kButton,
      L"HomeDeckMediaChooseLogoUiaPeer", L"media-choose-logo", L"Choose logo", 116};
  SettingsUiaPeer media_reset_logo_peer_{SettingsUiaPeer::Kind::kButton,
      L"HomeDeckMediaResetLogoUiaPeer", L"media-reset-logo", L"Reset logo", 117};
  SettingsUiaPeer media_choose_icon_peer_{SettingsUiaPeer::Kind::kButton,
      L"HomeDeckMediaChooseIconUiaPeer", L"media-choose-icon", L"Choose icon", 118};
  SettingsUiaPeer media_reset_icon_peer_{SettingsUiaPeer::Kind::kButton,
      L"HomeDeckMediaResetIconUiaPeer", L"media-reset-icon", L"Reset icon", 119};
  // M79 Home edit mode peers (x slots 130-139; 138-139 spare).
  SettingsUiaPeer home_edit_state_peer_{SettingsUiaPeer::Kind::kText,
      L"HomeDeckHomeEditStateUiaPeer", L"home-edit-state", L"", 130};
  SettingsUiaPeer home_edit_button_peer_{SettingsUiaPeer::Kind::kButton,
      L"HomeDeckHomeEditButtonUiaPeer", L"home-edit-button", L"Edit Home", 131};
  SettingsUiaPeer home_edit_done_peer_{SettingsUiaPeer::Kind::kButton,
      L"HomeDeckHomeEditDoneUiaPeer", L"home-edit-done", L"Done", 132};
  SettingsUiaPeer home_edit_remove_peer_{SettingsUiaPeer::Kind::kButton,
      L"HomeDeckHomeEditRemoveUiaPeer", L"home-edit-remove", L"Remove from Home", 133};
  SettingsUiaPeer home_edit_add_page_peer_{SettingsUiaPeer::Kind::kButton,
      L"HomeDeckHomeEditAddPageUiaPeer", L"home-edit-add-page", L"Add page", 134};
  SettingsUiaPeer home_edit_remove_page_peer_{SettingsUiaPeer::Kind::kButton,
      L"HomeDeckHomeEditRemovePageUiaPeer", L"home-edit-remove-page", L"Remove page", 135};
  SettingsUiaPeer home_edit_media_peer_{SettingsUiaPeer::Kind::kButton,
      L"HomeDeckHomeEditMediaUiaPeer", L"home-edit-media", L"Manage Media", 136};
  SettingsUiaPeer home_edit_layout_peer_{SettingsUiaPeer::Kind::kButton,
      L"HomeDeckHomeEditLayoutUiaPeer", L"home-edit-layout", L"Layout", 137};
  int64_t home_edit_seq_ = 0;
  // Edit mode is on (Dart reported it), or `home-edit-button` was just
  // Invoked and Dart has not reported yet: Enter is one consumed confirm.
  bool home_edit_open_ = false;
  bool home_edit_opening_ = false;
  DWORD home_edit_opening_tick_ = 0;
  bool home_edit_invoke_now_installed_ = false;
  int64_t media_seq_ = 0;
  // M78 reserved range 120-129.
  SettingsUiaPeer achievements_state_peer_{SettingsUiaPeer::Kind::kText,
      L"HomeDeckAchievementsStateUiaPeer", L"achievements-state", L"", 120};
  SettingsUiaPeer game_achievements_state_peer_{SettingsUiaPeer::Kind::kText,
      L"HomeDeckGameAchievementsStateUiaPeer", L"game-achievements-state",
      L"", 121};
  int64_t achievements_seq_ = 0;
  // `achievements-state` shown: Enter is one WM_HOMEDECK_CONFIRM.
  bool achievements_open_ = false;
  bool media_open_ = false;
  bool media_typing_ = false;
  bool media_opening_ = false;
  bool media_invoke_now_installed_ = false;
  DWORD media_opening_tick_ = 0;
  // M67 Recents drawer open: Enter posts one WM_HOMEDECK_CONFIRM, consumed.
  bool recents_open_ = false;
  // Set inside the `settings-open` Invoke and handed over to
  // settings_open_ when Dart reports Settings mounted (or expired after
  // kSettingsOpeningMs); meanwhile Enter confirms in Settings.
  bool settings_opening_ = false;
  DWORD settings_opening_tick_ = 0;
  // Dart's setSettingsPeers(settingsOpen): while Settings is up, Enter posts
  // one WM_HOMEDECK_CONFIRM and is consumed, like every other overlay. The
  // unconsumed key only reached Settings through Flutter keyboard focus,
  // which is absent after a game returns (CI Recents recents_cleared_by_keys).
  bool settings_open_ = false;
  // Set when the hook ran HandleEnter for a press it did not consume.
  bool hook_enter_pending_ = false;
  DWORD hook_enter_tick_ = 0;
  // Escape has been queued, but Dart has not acknowledged its focus change.
  unsigned int dismiss_pending_ = 0;
  unsigned int peer_navigation_pending_ = 0;
  // `playClick` WAVs by frequency; PlaySound(SND_ASYNC) reads them while
  // playing, so they live as long as the runner.
  std::map<int32_t, std::vector<uint8_t>> click_wavs_;
  std::wstring autostart_command_;
  bool autostart_launch_ = false;

  static HomedeckWin32* instance_;
};

#endif  // RUNNER_HOMEDECK_WIN32_H_
