import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart';

/// Method channel to the Windows runner (`homedeck/win32`).
///
/// Ally Phase2 SendKeys land on the Flutter view child — Shortcuts often
/// never see `a`, so MethodChannel `pickOpenFile` never ran and the harness
/// logged "Open dialog not found". The runner WH_KEYBOARD_LL hook posts
/// `WM_HOMEDECK_ADD`, shows classic `GetOpenFileName` titled **Open**
/// (class `#32770`), then invokes [onAddPickedPath]. Bare `s` posts
/// `WM_HOMEDECK_SCAN_STEAM` → [onScanSteam] (Steam discover without Settings
/// UIA). Bare `p` posts `WM_HOMEDECK_SCAN_START_MENU` → [onScanStartMenu]
/// (Start Menu Programs discover without Settings UIA). Bare `r` posts
/// `WM_HOMEDECK_SCAN_ROMS` → [onScanRoms] (ROM-folder discover without
/// Settings UIA). Bare `e` posts `WM_HOMEDECK_SCAN_EPIC` → [onScanEpic]
/// (Epic Games discover without Settings UIA). Bare `g` posts
/// `WM_HOMEDECK_SCAN_GOG` → [onScanGog] (GOG Galaxy discover without
/// Settings UIA). Bare `u` posts `WM_HOMEDECK_SCAN_UBISOFT` → [onScanUbisoft]
/// (Ubisoft Connect discover without Settings UIA). Bare `o` posts
/// `WM_HOMEDECK_SCAN_EA` → [onScanEa] (EA App / Origin discover without
/// Settings UIA). Bare `n` posts `WM_HOMEDECK_SCAN_BATTLENET` →
/// [onScanBattlenet] (Battle.net discover without Settings UIA). Bare `w`
/// posts `WM_HOMEDECK_SCAN_XBOX` → [onScanXbox] (Xbox / Microsoft Store
/// discover without Settings UIA). Bare `h` posts `WM_HOMEDECK_PIN_HOME` →
/// [onPinFocusedToHome] (same as UI Add to Home — no UIA on the menu). Bare
/// Delete/Backspace posts `WM_HOMEDECK_REMOVE` → [onRemoveFocused] (same as
/// RemoveFocusedIntent). While Library remove is pending, Enter posts
/// `WM_HOMEDECK_CONFIRM` → [onConfirmFocused] (not ShellExecute). Bare
/// VK_OEM_PLUS / VK_ADD posts `WM_HOMEDECK_OPEN_MENU` → [onOpenMenu] (same
/// as OpenMenuIntent — idle-hide drops Shortcuts focus so Ally SendKeys
/// `=` never opened the menu). Bare VK_OEM_MINUS posts
/// `WM_HOMEDECK_OPEN_DETAILS` → [onOpenDetails] (same as OpenDetailsIntent
/// — idle-hide drops Shortcuts focus so Ally SendKeys `-` never opened
/// Details). Bare `y` posts `WM_HOMEDECK_OPEN_SEARCH` → [onOpenSearch]
/// (same as OpenSearchIntent — idle-hide drops Shortcuts focus so Ally
/// SendKeys `y` never opened Global Search). Bare `t` posts
/// `WM_HOMEDECK_OPEN_NOTIFICATIONS` → [onOpenNotifications] (same as
/// OpenNotificationsIntent — idle-hide drops Shortcuts focus so Ally
/// SendKeys `t` never opened Notifications). Bare `f` posts
/// `WM_HOMEDECK_OPEN_FRIENDS` → [onOpenFriends] (same as
/// OpenFriendsIntent — idle-hide drops Shortcuts focus so Ally
/// SendKeys `f` never opened Friends). Bare `d` posts
/// `WM_HOMEDECK_OPEN_RECENTS` → [onOpenRecents] (same as
/// OpenRecentsIntent — idle-hide drops Shortcuts focus so Ally
/// SendKeys `d` never opened Recents). Bare `c` posts
/// `WM_HOMEDECK_GOTO_ACHIEVEMENTS` → [onGotoAchievements] (same as
/// GotoAchievementsIntent — idle-hide drops Shortcuts focus so Ally
/// SendKeys `c` never selected Achievements). Bare Esc posts
/// `WM_HOMEDECK_DISMISS` → [onDismissOverlay] (same as
/// DismissOverlayIntent — idle-hide drops Shortcuts focus so Ally
/// SendKeys Escape never closed overlays). Bare arrow keys post
/// `WM_HOMEDECK_NUDGE` → [onNudge] (same as `_onDirection` / move-mode
/// folder swap — Ally @1c87412 HardwareKeyboard-only left storeFolderOrder
/// empty). The same hook handles F11 chrome and Enter→focused path; Dart
/// mirrors the target via [setFocusedLaunch] and handles a native
/// [onLaunchFocused] fallback when the mirrored path is empty.
class WindowsNativeBridge {
  WindowsNativeBridge._();

  static const MethodChannel _channel = MethodChannel('homedeck/win32');

  static final StreamController<bool> _fullscreenChanges =
      StreamController<bool>.broadcast();

  static bool _listening = false;

  /// Runner asks Dart to launch the focused tile when the mirrored path is
  /// empty (Enter via WH_KEYBOARD_LL / top-level WM_KEYDOWN).
  static Future<void> Function()? onLaunchFocused;

  /// Runner finished a native Open pick (WH_KEYBOARD_LL `A` / WM_HOMEDECK_ADD)
  /// and wants Dart to persist + write `icons/<id>.png`.
  static Future<void> Function(String path)? onAddPickedPath;

  /// Runner WH_KEYBOARD_LL bare `S` / `WM_HOMEDECK_SCAN_STEAM` asks Dart to
  /// run Steam `discover()` → `importDiscovered` (same as Settings scan).
  static Future<void> Function()? onScanSteam;

  /// Runner WH_KEYBOARD_LL bare `P` / `WM_HOMEDECK_SCAN_START_MENU` asks Dart
  /// to run Start Menu Programs `discover()` → `importDiscovered`.
  static Future<void> Function()? onScanStartMenu;

  /// Runner WH_KEYBOARD_LL bare `R` / `WM_HOMEDECK_SCAN_ROMS` asks Dart to
  /// run ROM-folder `discover()` → `importRoms`.
  static Future<void> Function()? onScanRoms;

  /// Runner WH_KEYBOARD_LL bare `E` / `WM_HOMEDECK_SCAN_EPIC` asks Dart to
  /// run Epic Games `discoverEpic()` → `importEpic`.
  static Future<void> Function()? onScanEpic;

  /// Runner WH_KEYBOARD_LL bare `G` / `WM_HOMEDECK_SCAN_GOG` asks Dart to
  /// run GOG Galaxy `discoverGog()` → `importGog`.
  static Future<void> Function()? onScanGog;

  /// Runner WH_KEYBOARD_LL bare `U` / `WM_HOMEDECK_SCAN_UBISOFT` asks Dart to
  /// run Ubisoft Connect `discoverUbisoft()` → `importUbisoft`.
  static Future<void> Function()? onScanUbisoft;

  /// Runner WH_KEYBOARD_LL bare `O` / `WM_HOMEDECK_SCAN_EA` asks Dart to
  /// run EA App / Origin `discoverEa()` → `importEa`.
  static Future<void> Function()? onScanEa;

  /// Runner WH_KEYBOARD_LL bare `N` / `WM_HOMEDECK_SCAN_BATTLENET` asks Dart
  /// to run Battle.net `discoverBattlenet()` → `importBattlenet`.
  static Future<void> Function()? onScanBattlenet;

  /// Runner WH_KEYBOARD_LL bare `W` / `WM_HOMEDECK_SCAN_XBOX` asks Dart to
  /// run Xbox / Microsoft Store `discoverXbox()` → `importXbox`.
  static Future<void> Function()? onScanXbox;

  /// Runner WH_KEYBOARD_LL bare `H` / `WM_HOMEDECK_PIN_HOME` asks Dart to pin
  /// the focused Library record onto Home (same as UI Add to Home).
  static Future<void> Function()? onPinFocusedToHome;

  /// Runner WH_KEYBOARD_LL bare Delete/Backspace / `WM_HOMEDECK_REMOVE` asks
  /// Dart to unpin (Home) or show Library remove confirm (`_requestRemove`).
  static Future<void> Function()? onRemoveFocused;

  /// Runner WH_KEYBOARD_LL bare VK_OEM_PLUS / VK_ADD / `WM_HOMEDECK_OPEN_MENU`
  /// asks Dart to open the TileMenu (same as OpenMenuIntent).
  static Future<void> Function()? onOpenMenu;

  /// Runner WH_KEYBOARD_LL bare VK_OEM_MINUS / `WM_HOMEDECK_OPEN_DETAILS`
  /// asks Dart to open the Details menu (same as OpenDetailsIntent).
  static Future<void> Function()? onOpenDetails;

  /// Runner WH_KEYBOARD_LL bare `Y` / `WM_HOMEDECK_OPEN_SEARCH` asks Dart
  /// to open Global Search (same as OpenSearchIntent / `_openSearch`).
  static Future<void> Function()? onOpenSearch;

  /// Runner WH_KEYBOARD_LL bare `T` / `WM_HOMEDECK_OPEN_NOTIFICATIONS` asks
  /// Dart to open Notifications (same as OpenNotificationsIntent /
  /// `_openNotifications`).
  static Future<void> Function()? onOpenNotifications;

  /// Runner WH_KEYBOARD_LL bare `F` / `WM_HOMEDECK_OPEN_FRIENDS` asks Dart
  /// to open Friends (same as OpenFriendsIntent / `_openFriends`).
  static Future<void> Function()? onOpenFriends;

  /// Runner WH_KEYBOARD_LL bare `D` / `WM_HOMEDECK_OPEN_RECENTS` asks Dart
  /// to open Recents (same as OpenRecentsIntent / `_openRecents`).
  static Future<void> Function()? onOpenRecents;

  /// Runner WH_KEYBOARD_LL bare `C` / `WM_HOMEDECK_GOTO_ACHIEVEMENTS` asks
  /// Dart to select the Achievements dock tab (same as GotoAchievementsIntent
  /// / `_gotoAchievements`).
  static Future<void> Function()? onGotoAchievements;

  /// Runner WH_KEYBOARD_LL bare Esc / `WM_HOMEDECK_DISMISS` asks Dart to
  /// dismiss the open overlay (same as DismissOverlayIntent / `_dismiss`).
  static Future<void> Function()? onDismissOverlay;

  /// Runner WH_KEYBOARD_LL bare arrow / `WM_HOMEDECK_NUDGE` asks Dart to
  /// nudge focus or swap in move mode (`_onDirection`). Argument is
  /// `"left"` / `"right"` / `"up"` / `"down"`.
  static Future<void> Function(String direction)? onNudge;

  /// M69 first-run UIA peer Invoked: `next`, `back` or `skip`.
  static void Function(String action)? onSetupPeer;

  /// M69 `settings-run-setup` UIA peer Invoked.
  static void Function()? onRunSetup;

  /// Runner WH_KEYBOARD_LL Enter while remove-armed / `WM_HOMEDECK_CONFIRM`
  /// asks Dart `_handleConfirm` (Library remove) without ShellExecute.
  static Future<void> Function()? onConfirmFocused;

  /// Runner finished waiting on a tracked local launch process and restored
  /// HomeDeck (when Settings restore-on-exit is ON). Dart unducks music and
  /// persists window prefs; chrome/foreground already applied natively.
  static Future<void> Function()? onGameExited;

  /// Native Empty Library Rescan UIA peer Invoked (AutomationId
  /// `library-empty-rescan`). Same as tapping the Empty Rescan CTA.
  /// Sync void — async Future gap deferred `_onRescanAllPressed` past the
  /// FlutterTaskRunner ProcessTasks turn (populate miss @ 600a555).
  ///
  /// M66: the runner re-sends the same request [seq] until
  /// [ackEmptyRescan] reaches it, so handlers must treat repeats as one.
  static void Function(int seq)? onEmptyRescan;

  /// Native UIA peer `settings-open` Invoked: open Settings.
  static Future<void> Function()? onOpenSettings;

  /// Native UIA peer `settings-autostart` Toggled. The runner has already
  /// written/removed the Run value; Dart persists the pref.
  static Future<void> Function(bool enabled)? onAutostartChanged;

  /// M64 Library UIA peer Invoked: `library`, `open`, `previous`, `next`
  /// or `back` (see [LibraryPeerState]).
  static void Function(String action)? onLibraryPeer;

  /// M67: the runner ShellExecuted the mirrored focused [path] itself (bare
  /// Enter via WH_KEYBOARD_LL), without a Dart launch call.
  static void Function(String path)? onLaunchedFocused;

  /// M67: a tracked local launch process exited (sent whatever the
  /// restore-on-exit setting is; [onGameExited] only fires when it is on).
  static void Function()? onGameSessionEnded;

  /// M67 `recents-open` UIA peer Invoked (action `open`).
  static void Function(String action)? onRecentsPeer;

  /// Ensure the platform method handler is registered. Call from HomeScreen
  /// init on Windows.
  static void ensureInitialized() => _ensureListening();

  /// Absolute fullscreen notifications from the runner (native F11 path).
  static Stream<bool> get fullscreenChanges {
    _ensureListening();
    return _fullscreenChanges.stream;
  }

  static void _ensureListening() {
    if (_listening || !Platform.isWindows) {
      return;
    }
    _listening = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'fullscreenChanged') {
        final value = call.arguments;
        if (value is bool) {
          _fullscreenChanges.add(value);
        }
        return;
      }
      if (call.method == 'launchFocused') {
        final handler = onLaunchFocused;
        if (handler != null) {
          await handler();
        }
        return;
      }
      if (call.method == 'addPickedPath') {
        final raw = call.arguments;
        final path = raw is String ? raw.trim() : '';
        if (path.isEmpty) {
          return;
        }
        final handler = onAddPickedPath;
        if (handler != null) {
          await handler(path);
        }
        return;
      }
      if (call.method == 'scanSteam') {
        final handler = onScanSteam;
        if (handler != null) {
          await handler();
        }
        return;
      }
      if (call.method == 'scanStartMenu') {
        final handler = onScanStartMenu;
        if (handler != null) {
          await handler();
        }
        return;
      }
      if (call.method == 'scanRoms') {
        final handler = onScanRoms;
        if (handler != null) {
          await handler();
        }
        return;
      }
      if (call.method == 'scanEpic') {
        final handler = onScanEpic;
        if (handler != null) {
          await handler();
        }
        return;
      }
      if (call.method == 'scanGog') {
        final handler = onScanGog;
        if (handler != null) {
          await handler();
        }
        return;
      }
      if (call.method == 'scanUbisoft') {
        final handler = onScanUbisoft;
        if (handler != null) {
          await handler();
        }
        return;
      }
      if (call.method == 'scanEa') {
        final handler = onScanEa;
        if (handler != null) {
          await handler();
        }
        return;
      }
      if (call.method == 'scanBattlenet') {
        final handler = onScanBattlenet;
        if (handler != null) {
          await handler();
        }
        return;
      }
      if (call.method == 'scanXbox') {
        final handler = onScanXbox;
        if (handler != null) {
          await handler();
        }
        return;
      }
      if (call.method == 'pinFocusedToHome') {
        final handler = onPinFocusedToHome;
        if (handler != null) {
          await handler();
        }
        return;
      }
      if (call.method == 'removeFocused') {
        final handler = onRemoveFocused;
        if (handler != null) {
          await handler();
        }
        return;
      }
      if (call.method == 'openMenu') {
        final handler = onOpenMenu;
        if (handler != null) {
          await handler();
        }
        return;
      }
      if (call.method == 'openDetails') {
        final handler = onOpenDetails;
        if (handler != null) {
          await handler();
        }
        return;
      }
      if (call.method == 'openSearch') {
        final handler = onOpenSearch;
        if (handler != null) {
          await handler();
        }
        return;
      }
      if (call.method == 'openNotifications') {
        final handler = onOpenNotifications;
        if (handler != null) {
          await handler();
        }
        return;
      }
      if (call.method == 'openFriends') {
        final handler = onOpenFriends;
        if (handler != null) {
          await handler();
        }
        return;
      }
      if (call.method == 'openRecents') {
        final handler = onOpenRecents;
        if (handler != null) {
          await handler();
        }
        return;
      }
      if (call.method == 'gotoAchievements') {
        final handler = onGotoAchievements;
        if (handler != null) {
          await handler();
        }
        return;
      }
      if (call.method == 'dismissOverlay') {
        final handler = onDismissOverlay;
        if (handler != null) {
          await handler();
        }
        return;
      }
      if (call.method == 'nudge') {
        final raw = call.arguments;
        final direction = raw is String ? raw : '';
        final handler = onNudge;
        if (handler != null && direction.isNotEmpty) {
          await handler(direction);
        }
        return;
      }
      if (call.method == 'setupPeer') {
        final value = call.arguments;
        if (value == 'run') {
          onRunSetup?.call();
        } else if (value is String) {
          onSetupPeer?.call(value);
        }
        return;
      }
      if (call.method == 'confirmFocused') {
        final handler = onConfirmFocused;
        if (handler != null) {
          await handler();
        }
        return;
      }
      if (call.method == 'gameExited') {
        final handler = onGameExited;
        if (handler != null) {
          await handler();
        }
        return;
      }
      if (call.method == 'emptyRescan') {
        // Sync: start Rescan all on this platform-message turn so Epic-first
        // begins inside DrainFlutterTaskRunner (async unawaited deferred the
        // body to a microtask that Ally's flood starved @ 600a555).
        final handler = onEmptyRescan;
        final seq = call.arguments;
        if (handler != null) {
          handler(seq is int ? seq : 0);
        }
        return;
      }
      if (call.method == 'openSettings') {
        final handler = onOpenSettings;
        if (handler != null) {
          await handler();
        }
        return;
      }
      if (call.method == 'autostartChanged') {
        final value = call.arguments;
        final handler = onAutostartChanged;
        if (handler != null && value is bool) {
          await handler(value);
        }
        return;
      }
      if (call.method == 'libraryPeer') {
        final value = call.arguments;
        final handler = onLibraryPeer;
        if (handler != null && value is String) {
          handler(value);
        }
        return;
      }
      if (call.method == 'launchedFocused') {
        final value = call.arguments;
        final handler = onLaunchedFocused;
        if (handler != null && value is String && value.isNotEmpty) {
          handler(value);
        }
        return;
      }
      if (call.method == 'gameSessionEnded') {
        onGameSessionEnded?.call();
        return;
      }
      if (call.method == 'recentsPeer') {
        final value = call.arguments;
        final handler = onRecentsPeer;
        if (handler != null && value is String) {
          handler(value);
        }
        return;
      }
      if (call.method == 'notificationsPeer') {
        final value = call.arguments;
        final handler = onNotificationsPeer;
        if (handler != null && value is String) {
          handler(value);
        }
        return;
      }
      if (call.method == 'gameSettingsPeer') {
        final value = call.arguments;
        final handler = onGameSettingsPeer;
        if (handler != null && value is String) {
          handler(value);
        }
        return;
      }
      if (call.method == 'gameDetailPeer') {
        final value = call.arguments;
        final handler = onGameDetailPeer;
        if (handler != null && value is String) {
          handler(value);
        }
        return;
      }
      if (call.method == 'searchPeer') {
        final value = call.arguments;
        final handler = onSearchPeer;
        if (handler != null && value is String) {
          handler(value);
        }
        return;
      }
      if (call.method == 'collectionsPeer') {
        final value = call.arguments;
        final handler = onCollectionsPeer;
        if (handler != null && value is String) {
          handler(value);
        }
        return;
      }
      if (call.method == 'dockRevealPeer') {
        onDockRevealPeer?.call();
        return;
      }
      if (call.method == 'startPagePeer') {
        onStartPagePeer?.call();
        return;
      }
      if (call.method == 'motionPeer') {
        final value = call.arguments;
        if (value is String) {
          onMotionPeer?.call(value);
        }
        return;
      }
      if (call.method == 'rightStickPeer') {
        onRightStickPeer?.call();
        return;
      }
      if (call.method == 'retroPeer') {
        final action = call.arguments;
        if (action is String) {
          onRetroPeer?.call(action);
        }
        return;
      }
      if (call.method == 'displayPeer') {
        final row = call.arguments;
        if (row is String) {
          onDisplayPeer?.call(row);
        }
        return;
      }
      if (call.method == 'autoArtPeer') {
        final row = call.arguments;
        if (row is String) {
          onAutoArtPeer?.call(row);
        }
        return;
      }
      if (call.method == 'romFolderPeer') {
        final action = call.arguments;
        if (action is String) {
          onRomFolderPeer?.call(action);
        }
        return;
      }
      if (call.method == 'swapButtonsPeer') {
        onSwapButtonsPeer?.call();
        return;
      }
      if (call.method == 'homeMusicPeer') {
        onHomeMusicPeer?.call();
        return;
      }
      if (call.method == 'customMusicPeer') {
        final value = call.arguments;
        if (value is String) {
          onCustomMusicPeer?.call(value);
        }
        return;
      }
      if (call.method == 'collectionHomePeer') {
        final value = call.arguments;
        final handler = onCollectionHomePeer;
        if (handler != null && value is String) {
          handler(value);
        }
        return;
      }
      if (call.method == 'searchChar') {
        final value = call.arguments;
        final handler = onSearchChar;
        if (handler != null && value is String && value.isNotEmpty) {
          handler(value);
        }
        return;
      }
      if (call.method == 'powerSuspend') {
        final args = call.arguments;
        final src = args is Map ? args['src'] : null;
        onPowerSuspend?.call(src is String ? src : 'unknown');
        return;
      }
      if (call.method == 'powerResume') {
        final args = call.arguments;
        if (args is Map) {
          final src = args['src'];
          onPowerResume?.call(
            PowerResumeEvent(
              src: src is String ? src : 'unknown',
              front: args['front'] == true,
              game: args['game'] == true,
            ),
          );
        }
        return;
      }
      if (call.method == 'powerReclaimed') {
        onPowerReclaimed?.call();
        return;
      }
      if (call.method == 'appearancePeer') {
        final value = call.arguments;
        final handler = onAppearancePeer;
        if (handler != null && value is String) {
          handler(value);
        }
        return;
      }
      if (call.method == 'mediaPeer') {
        if (call.arguments case final String action) onMediaPeer?.call(action);
        return;
      }
      if (call.method == 'homeEditPeer') {
        if (call.arguments case final String action) {
          onHomeEditPeer?.call(action);
        }
        return;
      }
      if (call.method == 'jumpBackPeer') {
        final value = call.arguments;
        final handler = onJumpBackPeer;
        if (handler != null && value is String) {
          handler(value);
        }
        return;
      }
    });
  }

  /// M74: the runner saw the system suspend or the display turn off
  /// (`src` is `apm` or `display`). Once per sleep.
  static void Function(String src)? onPowerSuspend;

  /// M74: the first resume event of a wake (see [PowerResumeEvent]).
  static void Function(PowerResumeEvent event)? onPowerResume;

  /// M74: HomeDeck came back in front after a resume that left it behind
  /// the shell or the lock screen.
  static void Function()? onPowerReclaimed;

  static int _powerStatePeerSeq = 0;

  /// M74 `power-state` Text peer (Name [status], e.g. `last=resume count=2
  /// rescan=skipped`); empty hides it. Rising `seq` like [setGameArtPeer].
  static Future<void> setPowerStatePeer(String status) async {
    if (!Platform.isWindows) {
      return;
    }
    final seq = ++_powerStatePeerSeq;
    _ensureListening();
    try {
      await _channel.invokeMethod<void>(
        'setPowerStatePeer',
        <String, Object?>{'status': status, 'seq': seq},
      );
    } on MissingPluginException {
      // Tests / non-runner hosts.
    } on PlatformException {
      // Ignore — peers are harness Assist.
    }
  }

  static int _recentsPeerSeq = 0;

  /// Show / hide the M67 `recents-open` button peer ([openVisible]) and the
  /// `recents-state` Text peer (Name [status], e.g. `count=2 first=Portal`;
  /// empty hides it). Carries a rising `seq` like [setGameArtPeer].
  /// [drawerOpen]: the drawer is up, so the runner turns Enter into one
  /// consumed confirm.
  static Future<void> setRecentsPeers({
    required bool openVisible,
    required String status,
    bool drawerOpen = false,
  }) async {
    if (!Platform.isWindows) {
      return;
    }
    final seq = ++_recentsPeerSeq;
    _ensureListening();
    try {
      await _channel.invokeMethod<void>('setRecentsPeers', <String, Object?>{
        'openVisible': openVisible,
        'status': status,
        'drawerOpen': drawerOpen,
        'seq': seq,
      });
    } on MissingPluginException {
      // Tests / non-runner hosts.
    } on PlatformException {
      // Ignore — peers are harness Assist.
    }
  }

  static int _homeLayoutPeerSeq = 0;

  /// Show the M75 `home-layout-state` Text peer (Name [status], e.g.
  /// `layout=carousel focus=<id> index=3/12 game=Portal`); empty hides it.
  /// Carries a rising `seq` like [setGameArtPeer].
  static Future<void> setHomeLayoutPeer(String status) async {
    if (!Platform.isWindows) {
      return;
    }
    final seq = ++_homeLayoutPeerSeq;
    _ensureListening();
    try {
      await _channel.invokeMethod<void>('setHomeLayoutPeer', <String, Object?>{
        'status': status,
        'seq': seq,
      });
    } on MissingPluginException {
      // Tests / non-runner hosts.
    } on PlatformException {
      // Ignore — peers are harness Assist.
    }
  }

  /// M76 `jump-back-item-<i>` UIA peer Invoked: `item:<i>`.
  static void Function(String action)? onJumpBackPeer;
  static void Function(String action)? onMediaPeer;
  static int _mediaPeerSeq = 0;
  static Future<void> setMediaPeers({
    required bool openVisible,
    required String status,
    bool typing = false,
    bool online = false,
  }) async {
    if (!Platform.isWindows) return;
    _ensureListening();
    try {
      await _channel.invokeMethod<void>('setMediaPeers', {
        'seq': ++_mediaPeerSeq,
        'openVisible': openVisible,
        'status': status,
        'typing': typing,
        'online': online,
      });
    } on MissingPluginException {
      /* Non-runner hosts. */
    } on PlatformException {
      /* UIA assist only. */
    }
  }

  /// M79 `home-edit-*` UIA peer Invoked: `toggle`, `done`, `remove`,
  /// `add-page`, `remove-page`, `media` or `layout`.
  static void Function(String action)? onHomeEditPeer;
  static int _homeEditPeerSeq = 0;

  /// M79: `home-edit-state` (Name [status]; empty hides every home-edit
  /// peer), `home-edit-button` while [buttonVisible], and the edit bar
  /// buttons while [editing] (the runner then turns Enter into one
  /// consumed confirm, so edit mode never launches). Rising `seq`.
  static Future<void> setHomeEditPeers({
    required String status,
    required bool buttonVisible,
    required bool editing,
    bool pages = false,
  }) async {
    if (!Platform.isWindows) {
      return;
    }
    final seq = ++_homeEditPeerSeq;
    _ensureListening();
    try {
      await _channel.invokeMethod<void>('setHomeEditPeers', <String, Object?>{
        'status': status,
        'buttonVisible': buttonVisible,
        'editing': editing,
        'pages': pages,
        'seq': seq,
      });
    } on MissingPluginException {
      // Tests / non-runner hosts.
    } on PlatformException {
      // Ignore — peers are harness Assist.
    }
  }

  static int _achievementsPeerSeq = 0;

  /// M78 `achievements-state` Text peer (Name [tab], e.g. `tab=open
  /// games=2 recent=3 focus=290340 col=games state=ready`) and
  /// `game-achievements-state` (Name [game], e.g. `game=290340 unlocked=3
  /// total=5 state=ready section=open`). Empty hides a peer. While [tab]
  /// shows, the runner turns Enter into one WM_HOMEDECK_CONFIRM.
  static Future<void> setAchievementsPeers({
    required String tab,
    required String game,
  }) async {
    if (!Platform.isWindows) {
      return;
    }
    final seq = ++_achievementsPeerSeq;
    _ensureListening();
    try {
      await _channel.invokeMethod<void>('setAchievementsPeers', {
        'tab': tab,
        'game': game,
        'seq': seq,
      });
    } on MissingPluginException {
      // Tests / non-runner hosts.
    } on PlatformException {
      // Ignore — peers are harness Assist.
    }
  }

  static int _achievementNotifyPeerSeq = 0;

  /// M85 (x slot 180; 181-184 spare): `achievement-notify-state` Text peer,
  /// Name [status] (see `achievementNotifyStatus`); empty hides it.
  static Future<void> setAchievementNotifyPeer(String status) async {
    if (!Platform.isWindows) {
      return;
    }
    final seq = ++_achievementNotifyPeerSeq;
    _ensureListening();
    try {
      await _channel.invokeMethod<void>('setAchievementNotifyPeer', {
        'status': status,
        'seq': seq,
      });
    } on MissingPluginException {
      // Tests / non-runner hosts.
    } on PlatformException {
      // Ignore — peers are harness Assist.
    }
  }

  static int _jumpBackPeerSeq = 0;

  /// Show the M76 `jump-back-state` Text peer (Name [status], e.g.
  /// `count=2 focus=none order=Alpha|Bravo`; empty hides it) and the first
  /// [count] `jump-back-item-<i>` Invoke peers. Carries a rising `seq`.
  static Future<void> setJumpBackPeers({
    required String status,
    required int count,
  }) async {
    if (!Platform.isWindows) {
      return;
    }
    final seq = ++_jumpBackPeerSeq;
    _ensureListening();
    try {
      await _channel.invokeMethod<void>('setJumpBackPeers', <String, Object?>{
        'status': status,
        'count': count,
        'seq': seq,
      });
    } on MissingPluginException {
      // Tests / non-runner hosts.
    } on PlatformException {
      // Ignore — peers are harness Assist.
    }
  }

  /// M71 Appearance UIA peer Invoked: `accent`, `blur`, `bgopacity`,
  /// `gradient`, `font`, `borders`, `icons` or `reset`; M75 adds
  /// `layout-standard`, `layout-carousel` and `layout-xmb`.
  static void Function(String action)? onAppearancePeer;

  static int _appearancePeerSeq = 0;

  /// Show the M71 `appearance-state` Text peer (Name [status], e.g.
  /// `accent=#7AE7FF font=system blur=10 …`) and the `appearance-*` change
  /// buttons; empty [status] hides them all. Carries a rising `seq`.
  static Future<void> setAppearancePeers(String status) async {
    if (!Platform.isWindows) {
      return;
    }
    final seq = ++_appearancePeerSeq;
    _ensureListening();
    try {
      await _channel.invokeMethod<void>('setAppearancePeers', <String, Object?>{
        'status': status,
        'seq': seq,
      });
    } on MissingPluginException {
      // Tests / non-runner hosts.
    } on PlatformException {
      // Ignore — peers are harness Assist.
    }
  }

  static int _tileMenuPeerSeq = 0;

  /// Show the M73 `tile-menu-state` Text peer (Name [status], e.g.
  /// `row=menu-add-to-collection index=3 rows=12`) while the Start / `+`
  /// menu is open; empty [status] hides it. Carries a rising `seq`.
  static Future<void> setTileMenuPeer(String status) async {
    if (!Platform.isWindows) {
      return;
    }
    final seq = ++_tileMenuPeerSeq;
    try {
      await _channel.invokeMethod<void>('setTileMenuPeer', <String, Object?>{
        'status': status,
        'seq': seq,
      });
    } on MissingPluginException {
      // Tests / non-runner hosts.
    } on PlatformException {
      // Ignore — peers are harness Assist.
    }
  }

  /// M70 Search UIA peer Invoked: `open`, `activate`, `next`, `previous`,
  /// `detail` or `back` (M80 `recent-*`, M87 `filter-next`,
  /// `filter-previous`, `filter-clear`).
  static void Function(String action)? onSearchPeer;

  /// M70: a key the runner hook took while Search is open — one lowercase
  /// letter (any script since M80) / digit / space, or `back` for
  /// Backspace.
  static void Function(String key)? onSearchChar;

  static int _searchPeerSeq = 0;

  /// Show / hide the M70 `search-open` button ([openVisible]) and, while
  /// Search is open (non-empty [status]), the `search-state` Text peer
  /// (Name [status]) plus `search-result-activate` / `-next` / `-previous`
  /// / `-detail` and `search-back`. A non-empty [status] also routes the
  /// runner hook's letters, digits, space, Backspace and Enter to Search.
  /// [recentVisible] (M80) shows `search-recent-run` / `-remove` / `-next`
  /// / `-previous` while the recent-query list is up. [filtersVisible]
  /// (M87) shows `search-filter-next` / `-previous` while the library has
  /// store / platform filters; [filterClearVisible] shows
  /// `search-filter-clear` while one is set.
  static Future<void> setSearchPeers({
    required bool openVisible,
    required String status,
    bool recentVisible = false,
    bool filtersVisible = false,
    bool filterClearVisible = false,
  }) async {
    if (!Platform.isWindows) {
      return;
    }
    final seq = ++_searchPeerSeq;
    _ensureListening();
    try {
      await _channel.invokeMethod<void>('setSearchPeers', <String, Object?>{
        'openVisible': openVisible,
        'status': status,
        'recentVisible': recentVisible,
        'filtersVisible': filtersVisible,
        'filterClearVisible': filterClearVisible,
        'seq': seq,
      });
    } on MissingPluginException {
      // Tests / non-runner hosts.
    } on PlatformException {
      // Ignore — peers are harness Assist.
    }
  }

  /// M73 collections UIA peer Invoked: `add`, `new`, `confirm`, `rename`,
  /// `delete`, `remove` or `cancel`.
  static void Function(String action)? onCollectionsPeer;

  static int _collectionsPeerSeq = 0;

  /// M73 collection peers (x slots 70-77). [status] is the
  /// `collections-state` Name (empty hides it); each flag shows one button
  /// peer: `collection-add`, `-new`, `-confirm` / `-cancel` ([overlay]),
  /// `-rename` / `-delete` ([manage]) and `-remove`. [overlay] also makes
  /// the runner consume Enter into one confirm; [typing] routes the hook's
  /// letters, digits, space and Backspace to the name keyboard (as Search).
  static Future<void> setCollectionPeers({
    required String status,
    bool add = false,
    bool create = false,
    bool overlay = false,
    bool manage = false,
    bool remove = false,
    bool typing = false,
  }) async {
    if (!Platform.isWindows) {
      return;
    }
    final seq = ++_collectionsPeerSeq;
    _ensureListening();
    try {
      await _channel.invokeMethod<void>('setCollectionPeers', <String, Object?>{
        'status': status,
        'add': add,
        'create': create,
        'overlay': overlay,
        'manage': manage,
        'remove': remove,
        'typing': typing,
        'seq': seq,
      });
    } on MissingPluginException {
      // Tests / non-runner hosts.
    } on PlatformException {
      // Ignore — peers are harness Assist.
    }
  }

  /// Home `dock-reveal-hit` peer Invoked (reveal the idle-hidden dock).
  static void Function()? onDockRevealPeer;

  static int _dockRevealPeerSeq = 0;

  /// Show / hide the `dock-reveal-hit` button peer (x slot 200; 201-204
  /// spare; Name `Show tabs`) while the tab dock is idle-hidden. Flutter's
  /// strip Semantics never reaches UIA AutomationId on Windows. Carries a
  /// rising `seq` like [setGameArtPeer].
  static Future<void> setDockRevealPeer({required bool visible}) async {
    if (!Platform.isWindows) {
      return;
    }
    final seq = ++_dockRevealPeerSeq;
    _ensureListening();
    try {
      await _channel.invokeMethod<void>('setDockRevealPeer', <String, Object?>{
        'visible': visible,
        'seq': seq,
      });
    } on MissingPluginException {
      // Tests / non-runner hosts.
    } on PlatformException {
      // Ignore — peers are harness Assist.
    }
  }

  /// Settings `settings-start-page` peer Invoked (switch the saved start
  /// page between Home and Library).
  static void Function()? onStartPagePeer;

  static int _startPagePeerSeq = 0;

  /// Settings "Start on" peers (x slots 205-206; 207-209 spare):
  /// `settings-start-page` Button (Name [rowName]) while [rowVisible], and
  /// the `start-page-state` Text (Name [status]) while [status] is not
  /// empty. Carries a rising `seq` like [setDockRevealPeer].
  static Future<void> setStartPagePeers({
    required bool rowVisible,
    required String rowName,
    required String status,
  }) async {
    if (!Platform.isWindows) {
      return;
    }
    final seq = ++_startPagePeerSeq;
    _ensureListening();
    try {
      await _channel.invokeMethod<void>('setStartPagePeers', <String, Object?>{
        'rowVisible': rowVisible,
        'rowName': rowName,
        'status': status,
        'seq': seq,
      });
    } on MissingPluginException {
      // Tests / non-runner hosts.
    } on PlatformException {
      // Ignore — peers are harness Assist.
    }
  }

  /// Settings `settings-home-music` peer Invoked (pick the next Home
  /// music: Shuffle → track 1 … 10 → Shuffle).
  static void Function()? onHomeMusicPeer;

  static int _homeMusicPeerSeq = 0;

  /// M90 Settings "Home music" peers (x slots 210-211; 212-213 M91, 214 spare):
  /// `settings-home-music` Button (Name [rowName]) while [rowVisible], and
  /// the `home-music-state` Text (Name [status]) while [status] is not
  /// empty. Carries a rising `seq` like [setStartPagePeers].
  static Future<void> setHomeMusicPeers({
    required bool rowVisible,
    required String rowName,
    required String status,
  }) async {
    if (!Platform.isWindows) {
      return;
    }
    final seq = ++_homeMusicPeerSeq;
    _ensureListening();
    try {
      await _channel.invokeMethod<void>('setHomeMusicPeers', <String, Object?>{
        'rowVisible': rowVisible,
        'rowName': rowName,
        'status': status,
        'seq': seq,
      });
    } on MissingPluginException {
      // Tests / non-runner hosts.
    } on PlatformException {
      // Ignore — peers are harness Assist.
    }
  }

  /// M91 Settings `settings-swap-buttons` peer Invoked (toggle "Swap A/B
  /// and X/Y").
  static void Function()? onSwapButtonsPeer;

  static int _swapButtonsPeerSeq = 0;

  /// M91 Settings "Swap A/B and X/Y" peers (x slots 212-213; 214 spare):
  /// `settings-swap-buttons` Button (Name [rowName], e.g.
  /// `Swap A/B and X/Y: On`) while [rowVisible], and the
  /// `face-buttons-state` Text (Name [status], e.g.
  /// `swap=on select=B back=A search=X group=Y`) while [status] is not
  /// empty. Carries a rising `seq` like [setStartPagePeers].
  static Future<void> setSwapButtonsPeers({
    required bool rowVisible,
    required String rowName,
    required String status,
  }) async {
    if (!Platform.isWindows) {
      return;
    }
    final seq = ++_swapButtonsPeerSeq;
    _ensureListening();
    try {
      await _channel.invokeMethod<void>('setSwapButtonsPeers', <String, Object?>{
        'rowVisible': rowVisible,
        'rowName': rowName,
        'status': status,
        'seq': seq,
      });
    } on MissingPluginException {
      // Tests / non-runner hosts.
    } on PlatformException {
      // Ignore — peers are harness Assist.
    }
  }

  /// M95 Settings "Motion" row peer Invoked: `transition`
  /// (`settings-page-transition`), `heroes` (`settings-animate-heroes`) or
  /// `settle` (`settings-art-settle`).
  static void Function(String row)? onMotionPeer;

  static int _motionPeerSeq = 0;

  /// M95 Settings "Motion" peers (x slots 230-233; 234 spare): the three
  /// row Buttons (Names [transitionName], [heroesName], [settleName], e.g.
  /// `Page transition: Pop`) while [rowVisible], and the `motion-state`
  /// Text (Name [status], e.g. `transition=pop heroes=on settle=standard
  /// played=1 last=home page=2/3 style=pop`) while [status] is not empty.
  /// Carries a rising `seq` like [setRightStickPeers].
  static Future<void> setMotionPeers({
    required bool rowVisible,
    required String transitionName,
    required String heroesName,
    required String settleName,
    required String status,
  }) async {
    if (!Platform.isWindows) {
      return;
    }
    final seq = ++_motionPeerSeq;
    _ensureListening();
    try {
      await _channel.invokeMethod<void>('setMotionPeers', <String, Object?>{
        'rowVisible': rowVisible,
        'transitionName': transitionName,
        'heroesName': heroesName,
        'settleName': settleName,
        'status': status,
        'seq': seq,
      });
    } on MissingPluginException {
      // Tests / non-runner hosts.
    } on PlatformException {
      // Ignore — peers are harness Assist.
    }
  }

  /// M97 Settings "RetroAchievements" peer Invoked: `signin`
  /// (`settings-retro-signin`) or `signout` (`settings-retro-signout`).
  static void Function(String action)? onRetroPeer;

  static int _retroPeerSeq = 0;

  /// M97 Settings "RetroAchievements" peers (x slots 250-252; 253-259
  /// spare): the `retro-state` Text (Name [status], e.g. `signed_in=no
  /// busy=no requests=0 last=none matched=0 sheet=closed armed=no`; never
  /// the user name or key) while [status] is not empty, and while
  /// [rowVisible] the `settings-retro-signin` / `settings-retro-signout`
  /// Buttons whose Name is not empty. While [typing], the runner hook types
  /// letters, digits and Backspace into the sign-in sheet (`searchChar`).
  /// Carries a rising `seq` like [setDisplayPeers].
  static Future<void> setRetroPeers({
    required bool rowVisible,
    required String signInName,
    required String signOutName,
    required String status,
    required bool typing,
  }) async {
    if (!Platform.isWindows) {
      return;
    }
    final seq = ++_retroPeerSeq;
    _ensureListening();
    try {
      await _channel.invokeMethod<void>('setRetroPeers', <String, Object?>{
        'rowVisible': rowVisible,
        'signInName': signInName,
        'signOutName': signOutName,
        'status': status,
        'typing': typing,
        'seq': seq,
      });
    } on MissingPluginException {
      // Tests / non-runner hosts.
    } on PlatformException {
      // Ignore — peers are harness Assist.
    }
  }

  /// M96 Settings "Display" row peer Invoked: `hints`
  /// (`settings-button-hints`) or `status` (`settings-system-status`).
  static void Function(String row)? onDisplayPeer;

  static int _displayPeerSeq = 0;

  /// M96 Settings "Display" peers (x slots 241-244; 240 is
  /// `native-trace-state`, 245-249 spare): the `settings-button-hints` and
  /// `settings-system-status` Buttons (Names [hintsName], [statusName],
  /// e.g. `Button hints: Off`) while [rowVisible], and the `display-state`
  /// Text (Name [status], e.g. `hints=on status=off`) while [status] is not
  /// empty, and the `display-geometry` Text (Name [geometry], e.g.
  /// `bell=816,29,18,18 title=… back=none select=none`) while [geometry] is
  /// not empty. Carries a rising `seq` like [setRightStickPeers].
  static Future<void> setDisplayPeers({
    required bool rowVisible,
    required String hintsName,
    required String statusName,
    required String status,
    required String geometry,
  }) async {
    if (!Platform.isWindows) {
      return;
    }
    final seq = ++_displayPeerSeq;
    _ensureListening();
    try {
      await _channel.invokeMethod<void>('setDisplayPeers', <String, Object?>{
        'rowVisible': rowVisible,
        'hintsName': hintsName,
        'statusName': statusName,
        'status': status,
        'geometry': geometry,
        'seq': seq,
      });
    } on MissingPluginException {
      // Tests / non-runner hosts.
    } on PlatformException {
      // Ignore — peers are harness Assist.
    }
  }

  /// M98 Settings "Artwork" row peer Invoked: `toggle`
  /// (`settings-autoart-toggle`) or `run` (`settings-autoart-run`).
  static void Function(String row)? onAutoArtPeer;

  static int _autoArtPeerSeq = 0;

  /// M98 automatic-artwork peers (x slots 260-262; 250-252 are M97's,
  /// 263-269 spare): the `settings-autoart-toggle` and
  /// `settings-autoart-run` Buttons (Names [toggleName], [runName]) while
  /// [rowVisible], and the `autoart-state` Text (Name [status], counts and
  /// fixed words only) while [status] is not empty. Rising `seq`.
  static Future<void> setAutoArtPeers({
    required bool rowVisible,
    required String toggleName,
    required String runName,
    required String status,
  }) async {
    if (!Platform.isWindows) {
      return;
    }
    final seq = ++_autoArtPeerSeq;
    _ensureListening();
    try {
      await _channel.invokeMethod<void>('setAutoArtPeers', <String, Object?>{
        'rowVisible': rowVisible,
        'toggleName': toggleName,
        'runName': runName,
        'status': status,
        'seq': seq,
      });
    } on MissingPluginException {
      // Tests / non-runner hosts.
    } on PlatformException {
      // Ignore — peers are harness Assist.
    }
  }

  /// M93 Settings `settings-right-stick` peer Invoked (toggle "Right stick
  /// pages").
  static void Function()? onRightStickPeer;

  static int _rightStickPeerSeq = 0;

  /// M93 Settings "Right stick pages" peers (x slots 220-221; 222 spare):
  /// `settings-right-stick` Button (Name [rowName], e.g.
  /// `Right stick pages: On`) while [rowVisible], and the
  /// `right-stick-state` Text (Name [status], e.g.
  /// `paging=on last=library-folder page=2/5`) while [status] is not
  /// empty. Carries a rising `seq` like [setStartPagePeers].
  static Future<void> setRightStickPeers({
    required bool rowVisible,
    required String rowName,
    required String status,
  }) async {
    if (!Platform.isWindows) {
      return;
    }
    final seq = ++_rightStickPeerSeq;
    _ensureListening();
    try {
      await _channel.invokeMethod<void>('setRightStickPeers', <String, Object?>{
        'rowVisible': rowVisible,
        'rowName': rowName,
        'status': status,
        'seq': seq,
      });
    } on MissingPluginException {
      // Tests / non-runner hosts.
    } on PlatformException {
      // Ignore — peers are harness Assist.
    }
  }

  /// M92 Settings "Custom music" peer Invoked: `open` (the
  /// `settings-custom-music` row), `select` (A in the browser) or `back`
  /// (B in the browser).
  static void Function(String action)? onCustomMusicPeer;

  static int _customMusicPeerSeq = 0;

  /// M92 Settings "Custom music" peers (x slots 215-218; see
  /// docs/DECISIONS.md): `settings-custom-music` Button (Name [rowName])
  /// while [rowVisible]; `custom-music-state` Text (Name [status]) while
  /// [status] is not empty; `custom-music-select` and `custom-music-back`
  /// Buttons while [pickerOpen]. Carries a rising `seq`.
  static Future<void> setCustomMusicPeers({
    required bool rowVisible,
    required String rowName,
    required String status,
    required bool pickerOpen,
  }) async {
    if (!Platform.isWindows) {
      return;
    }
    final seq = ++_customMusicPeerSeq;
    _ensureListening();
    try {
      await _channel.invokeMethod<void>(
        'setCustomMusicPeers',
        <String, Object?>{
          'rowVisible': rowVisible,
          'rowName': rowName,
          'status': status,
          'pickerOpen': pickerOpen,
          'seq': seq,
        },
      );
    } on MissingPluginException {
      // Tests / non-runner hosts.
    } on PlatformException {
      // Ignore — peers are harness Assist.
    }
  }

  /// M94 Settings "ROM folders" peer Invoked: `add`, `remove`, `down`,
  /// `open`, `up` or `use`.
  static void Function(String action)? onRomFolderPeer;

  static int _romFolderPeerSeq = 0;

  /// M94 Settings "ROM folders" peers (x slots 223-229; 230-233 are M95's, 234-239 spare):
  /// `rom-folders-state` Text (Name [status], e.g. `folders=2 armed=none
  /// scan=idle last=added browse=closed paths=D:\Roms|E:\Roms`) while
  /// [status] is not empty; `settings-rom-add` Button while [addVisible];
  /// `settings-rom-remove` Button (Name [removeName]) while it is not
  /// empty; `rom-browse-down` / `-open` / `-up` / `-use` Buttons while
  /// [browseOpen]. Carries a rising `seq` like [setRightStickPeers].
  static Future<void> setRomFolderPeers({
    required bool addVisible,
    required String removeName,
    required String status,
    required bool browseOpen,
  }) async {
    if (!Platform.isWindows) {
      return;
    }
    final seq = ++_romFolderPeerSeq;
    _ensureListening();
    try {
      await _channel.invokeMethod<void>('setRomFolderPeers', <String, Object?>{
        'addVisible': addVisible,
        'removeName': removeName,
        'status': status,
        'browseOpen': browseOpen,
        'seq': seq,
      });
    } on MissingPluginException {
      // Tests / non-runner hosts.
    } on PlatformException {
      // Ignore — peers are harness Assist.
    }
  }

  /// M86 collection Home / reorder peer Invoked: `pin`, `unpin`, `open`,
  /// `reorder`, `drop` or `cancel`.
  static void Function(String action)? onCollectionHomePeer;

  static int _collectionHomePeerSeq = 0;

  /// M86 (x slots 190-196; 197-199 spare): `collection-home-state` (Text,
  /// non-empty [status], see `collectionHomeStatus`) and the Invoke peers
  /// `collection-home-pin` ([pin]), `collection-home-unpin` ([unpin]),
  /// `collection-home-open` ([open]: a Home collection tile is focused;
  /// the runner then takes Enter as one confirm for Dart),
  /// `collection-reorder` ([reorder]) and, while [reordering],
  /// `collection-reorder-drop` / `collection-reorder-cancel` (the runner
  /// takes Enter as one confirm, never a launch).
  static Future<void> setCollectionHomePeers({
    required String status,
    bool pin = false,
    bool unpin = false,
    bool open = false,
    bool reorder = false,
    bool reordering = false,
  }) async {
    if (!Platform.isWindows) {
      return;
    }
    final seq = ++_collectionHomePeerSeq;
    _ensureListening();
    try {
      await _channel.invokeMethod<void>(
        'setCollectionHomePeers',
        <String, Object?>{
          'status': status,
          'pin': pin,
          'unpin': unpin,
          'open': open,
          'reorder': reorder,
          'reordering': reordering,
          'seq': seq,
        },
      );
    } on MissingPluginException {
      // Tests / non-runner hosts.
    } on PlatformException {
      // Ignore — peers are harness Assist.
    }
  }

  /// M68 game detail UIA peer Invoked: `open`, `play`, `pin` or `back`.
  static void Function(String action)? onGameDetailPeer;

  static int _gameDetailPeerSeq = 0;

  /// Show / hide the M68 `game-detail-open` button ([openVisible]) and,
  /// while a detail page is open (non-empty [status]), the
  /// `game-detail-state` Text peer (Name [status], e.g.
  /// `game=Portal 2 source=steam pinned=no`) plus `game-detail-play`,
  /// `game-detail-pin` and `game-detail-back`. Carries a rising `seq` like
  /// [setGameArtPeer].
  static Future<void> setGameDetailPeers({
    required bool openVisible,
    required String status,
  }) async {
    if (!Platform.isWindows) {
      return;
    }
    final seq = ++_gameDetailPeerSeq;
    _ensureListening();
    try {
      await _channel.invokeMethod<void>('setGameDetailPeers', <String, Object?>{
        'openVisible': openVisible,
        'status': status,
        'seq': seq,
      });
    } on MissingPluginException {
      // Tests / non-runner hosts.
    } on PlatformException {
      // Ignore — peers are harness Assist.
    }
  }

  /// M83 Notifications peer Invoked: `open` / `activate` / `dismiss` /
  /// `clear` / `close`.
  static void Function(String action)? onNotificationsPeer;

  static int _notificationsPeerSeq = 0;

  /// M83 (x slots 170-175): `notifications-state` (Text, non-empty
  /// [status], see `notificationsStatus`), `notifications-open` while [openVisible], and while
  /// [panelOpen] `notifications-activate` (A on the focused row; Clear all
  /// when that is focused), `notifications-clear` and `notifications-close`;
  /// `notifications-dismiss` only while a notification row is focused
  /// ([rowFocused]). While [panelOpen] the runner consumes Enter as one
  /// confirm for Dart.
  static Future<void> setNotificationsPeers({
    required String status,
    required bool openVisible,
    required bool panelOpen,
    required bool rowFocused,
  }) async {
    if (!Platform.isWindows) {
      return;
    }
    final seq = ++_notificationsPeerSeq;
    _ensureListening();
    try {
      await _channel.invokeMethod<void>(
        'setNotificationsPeers',
        <String, Object?>{
          'status': status,
          'openVisible': openVisible,
          'panelOpen': panelOpen,
          'rowFocused': rowFocused,
          'seq': seq,
        },
      );
    } on MissingPluginException {
      // Tests / non-runner hosts.
    } on PlatformException {
      // Ignore — peers are harness Assist.
    }
  }

  /// M82 Game settings peer Invoked: `open` / `rename` / `hide` /
  /// `folder` / `args` / `cwd` / `reset` / `done`, or `show-hidden`
  /// (Settings → Show hidden games).
  static void Function(String action)? onGameSettingsPeer;

  static int _gameSettingsPeerSeq = 0;

  /// M82: `game-settings-state` (non-empty [status] while the panel is
  /// open) with its Invoke peers, `game-settings-open` while
  /// [openVisible], `settings-show-hidden` while [showHiddenVisible].
  /// [typing] marks the panel keyboard open: the runner's hook then types
  /// letters, digits and symbols into it instead of bare-key actions.
  static Future<void> setGameSettingsPeers({
    required bool openVisible,
    required String status,
    required bool typing,
    required bool showHiddenVisible,
    required bool showHidden,
  }) async {
    if (!Platform.isWindows) {
      return;
    }
    final seq = ++_gameSettingsPeerSeq;
    _ensureListening();
    try {
      await _channel.invokeMethod<void>(
        'setGameSettingsPeers',
        <String, Object?>{
          'openVisible': openVisible,
          'status': status,
          'typing': typing,
          'showHiddenVisible': showHiddenVisible,
          'showHidden': showHidden,
          'seq': seq,
        },
      );
    } on MissingPluginException {
      // Tests / non-runner hosts.
    } on PlatformException {
      // Ignore — peers are harness Assist.
    }
  }

  /// Show / hide / rename the M64 Library UIA peers (see [LibraryPeerState]).
  static Future<void> setLibraryPeers(LibraryPeerState state) async {
    if (!Platform.isWindows) {
      return;
    }
    _ensureListening();
    try {
      await _channel.invokeMethod<void>('setLibraryPeers', state.toMap());
    } on MissingPluginException {
      // Tests / non-runner hosts.
    } on PlatformException {
      // Ignore — peers are harness Assist.
    }
  }

  static int _gameArtPeerSeq = 0;
  static int _musicStatePeerSeq = 0;

  /// Show (non-empty [status]) or hide the M65 `game-art-state` UIA peer.
  /// Name is [status], e.g. `art=steam hero=yes game=Portal 2`.
  ///
  /// Each call carries a rising `seq`: calls made from different contexts
  /// (post-frame vs. art listener) can reach the runner out of order, and
  /// the runner drops any call older than the last one it applied.
  /// `music-state` Text peer: `playing=<bool> volume=<0-1> ducked=<bool>`
  /// (see [MenuMusicController.stateLabel]). Rising `seq` like
  /// [setGameArtPeer].
  static Future<void> setMusicStatePeer(String status) async {
    if (!Platform.isWindows) {
      return;
    }
    final seq = ++_musicStatePeerSeq;
    _ensureListening();
    try {
      await _channel.invokeMethod<void>('setMusicStatePeer', <String, Object?>{
        'status': status,
        'seq': seq,
      });
    } on MissingPluginException {
      // Tests / non-runner hosts.
    } on PlatformException {
      // Ignore — peers are harness Assist.
    }
  }

  static Future<void> setGameArtPeer(String status) async {
    if (!Platform.isWindows) {
      return;
    }
    final seq = ++_gameArtPeerSeq;
    _ensureListening();
    try {
      await _channel.invokeMethod<void>('setGameArtPeer', <String, Object?>{
        'status': status,
        'seq': seq,
      });
    } on MissingPluginException {
      // Tests / non-runner hosts.
    } on PlatformException {
      // Ignore — peers are harness Assist.
    }
  }

  /// Register (`enabled`) or remove HomeDeck in the per-user Run key
  /// (`HKCU\Software\Microsoft\Windows\CurrentVersion\Run\HomeDeck`).
  /// [command] is the full Run value; the runner falls back to
  /// `"<exe>" --autostart`. Returns false when unavailable or the write failed.
  static Future<bool> setAutostart({
    required bool enabled,
    String? command,
  }) async {
    if (!Platform.isWindows) {
      return false;
    }
    _ensureListening();
    try {
      final result = await _channel.invokeMethod<bool>(
        'setAutostart',
        <String, Object?>{'enabled': enabled, 'command': command ?? ''},
      );
      return result ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Plays a UI tick [wav] with an async PlaySound in the runner (cached
  /// per [hz]). False when the runner is absent, so callers can fall back.
  static Future<bool> playClick(int hz, Uint8List wav) async {
    if (!Platform.isWindows) {
      return false;
    }
    try {
      final result = await _channel.invokeMethod<bool>(
        'playClick',
        <String, Object?>{'hz': hz, 'wav': wav},
      );
      return result ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Show `settings-open` (Settings closed) or `settings-autostart`
  /// (Settings open) native UIA peers; [autostart] is the toggle state.
  static Future<void> setSettingsPeers({
    required bool settingsOpen,
    required bool autostart,
  }) async {
    if (!Platform.isWindows) {
      return;
    }
    _ensureListening();
    try {
      await _channel.invokeMethod<void>('setSettingsPeers', <String, Object?>{
        'settingsOpen': settingsOpen,
        'autostart': autostart,
      });
    } on MissingPluginException {
      // Tests / non-runner hosts.
    } on PlatformException {
      // Ignore — peers are harness Assist.
    }
  }

  /// M66: tell the runner empty-rescan request [seq] reached Dart so it
  /// stops re-sending it.
  static Future<void> ackEmptyRescan(int seq) async {
    if (!Platform.isWindows) {
      return;
    }
    try {
      await _channel.invokeMethod<void>('emptyRescanAck', seq);
    } on MissingPluginException {
      // Tests / non-runner hosts.
    } on PlatformException {
      // Runner keeps re-sending; the breadcrumb ack still lands.
    }
  }

  /// Show/hide the native UIA peer with AutomationId `library-empty-rescan`.
  ///
  /// Stock Flutter Windows never surfaces Semantics.identifier as Ally
  /// AutomationId (IAccessibleEx still empty @ cae5652). The peer is a
  /// real HWND provider Ally can Find/Invoke.
  static Future<void> setEmptyRescanPeer({required bool visible}) async {
    if (!Platform.isWindows) {
      return;
    }
    _ensureListening();
    try {
      await _channel.invokeMethod<void>('setEmptyRescanPeer', <String, Object?>{
        'visible': visible,
      });
    } on MissingPluginException {
      // Tests / non-runner hosts.
    } on PlatformException {
      // Ignore — peer is Ally-only Assist.
    }
  }

  /// Show/hide the native UIA peer with AutomationId `library-rescanning`
  /// and Name `Rescanning libraries...` (Ally M59 FIX4 busy chrome).
  static Future<void> setLibraryRescanningPeer({required bool visible}) async {
    if (!Platform.isWindows) {
      return;
    }
    _ensureListening();
    try {
      await _channel.invokeMethod<void>(
        'setLibraryRescanningPeer',
        <String, Object?>{'visible': visible},
      );
    } on MissingPluginException {
      // Tests / non-runner hosts.
    } on PlatformException {
      // Ignore — peer is Ally-only Assist.
    }
  }

  /// M69 first-run peers: `setup-state` Text (Name [status], e.g.
  /// `step=stores stores=3 pins=0`) plus the `setup-back` / `setup-skip` /
  /// `setup-next` buttons that apply on this step. Empty [status] hides all
  /// four. While setup shows, the runner also hides the Settings peers.
  ///
  /// M81: [look] shows `setup-theme-next` / `setup-layout-next`; [rom] shows
  /// `setup-rom-yes` / `setup-rom-no`; a non-empty [browse] shows the
  /// `setup-rom-browse` Text (Name [browse]) and the `setup-rom-down` /
  /// `-open` / `-up` / `-use` buttons. Invoke posts `setupPeer` with
  /// `theme` / `layout` / `rom-yes` / `rom-no` / `rom-down` / `rom-open` /
  /// `rom-up` / `rom-use`.
  static Future<void> setSetupPeers({
    required String status,
    bool back = false,
    bool skip = false,
    bool next = false,
    bool look = false,
    bool rom = false,
    String browse = '',
  }) async {
    if (!Platform.isWindows) {
      return;
    }
    _ensureListening();
    try {
      await _channel.invokeMethod<void>('setSetupPeers', <String, Object?>{
        'status': status,
        'back': back,
        'skip': skip,
        'next': next,
        'look': look,
        'rom': rom,
        'browse': browse,
      });
    } on MissingPluginException {
      // Tests / non-runner hosts.
    } on PlatformException {
      // Ignore — peers are harness Assist.
    }
  }

  /// M81: a modal Windows dialog (the folder picker) is up. The runner
  /// treats it like M61's classic Open: the low-level hook leaves every key
  /// to the dialog (no Esc → back, no arrows → nudge, no Enter mirror) and
  /// the per-message force-wake drain pauses, which otherwise keeps the
  /// dialog's modal loop busy so it paints blank for a minute or more.
  static Future<void> setModalDialog(bool open) async {
    if (!Platform.isWindows) {
      return;
    }
    _ensureListening();
    try {
      await _channel.invokeMethod<void>('setModalDialog', open);
    } on MissingPluginException {
      // Tests / non-runner hosts.
    } on PlatformException {
      // Older runner: the dialog still works, with the old key leak.
    }
  }

  /// M69 `settings-run-setup` button peer (shown while Settings is open).
  static Future<void> setRunSetupPeer({required bool visible}) async {
    if (!Platform.isWindows) {
      return;
    }
    _ensureListening();
    try {
      await _channel.invokeMethod<void>('setRunSetupPeer', <String, Object?>{
        'visible': visible,
      });
    } on MissingPluginException {
      // Tests / non-runner hosts.
    } on PlatformException {
      // Ignore — peers are harness Assist.
    }
  }

  /// Resolve a `.lnk` via IShellLink GetPath / GetArguments.
  ///
  /// Returns a map with optional `target` (String) and `arguments` (String
  /// command line), or null when unavailable. UWP / URL-only shortcuts often
  /// have an empty GetPath — callers should keep the `.lnk` itself.
  static Future<Map<String, Object?>?> resolveShortcut(String lnkPath) async {
    if (!Platform.isWindows) {
      return null;
    }
    final trimmed = lnkPath.trim();
    if (trimmed.isEmpty) {
      return null;
    }
    try {
      final result = await _channel.invokeMethod<dynamic>(
        'resolveShortcut',
        <String, Object?>{'path': trimmed},
      );
      if (result is! Map) {
        return null;
      }
      return Map<String, Object?>.from(result);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// Ask the runner to apply frameless monitor-cover chrome.
  /// Returns false when the plugin is missing (tests / non-Windows).
  static Future<bool> setFullscreen(bool fullscreen) async {
    if (!Platform.isWindows) {
      return false;
    }
    _ensureListening();
    try {
      final result = await _channel.invokeMethod<bool>(
        'setFullscreen',
        <String, Object?>{'fullscreen': fullscreen},
      );
      return result ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// ShellExecuteW via the runner (on its launch worker thread; the result
  /// arrives when ShellExecute returns). Returns false when unavailable /
  /// failed. Throws [LaunchInFlightException] when the runner dropped it
  /// because another launch has not returned yet.
  static Future<bool> launch(
    String path, {
    List<String> arguments = const [],
    String? workingDirectory,
    bool maximized = false,
    String? startIn,
  }) async {
    if (!Platform.isWindows) {
      return false;
    }
    try {
      final result = await _channel.invokeMethod<bool>(
        'launch',
        <String, Object?>{
          'path': path,
          'arguments': arguments,
          // M82 per-game working folder / maximized hint.
          // A scanned "Start in" goes as an optional folder: missing, the
          // runner uses the .exe's folder instead of failing.
          'workingDirectory': ?(workingDirectory ?? startIn),
          if (workingDirectory == null && startIn != null)
            'workingDirectoryOptional': true,
          if (maximized) 'maximized': true,
        },
      );
      return result ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException catch (error) {
      if (error.code == 'launch_in_flight') {
        throw const LaunchInFlightException();
      }
      return false;
    }
  }

  /// Observe the requested runner target without native I/O in widget tests.
  @visibleForTesting
  static void Function(String? path)? focusedLaunchObserver;

  /// Tell the runner which path Enter should ShellExecute (keyboard hook).
  static Future<void> setFocusedLaunch(
    String? path, {
    List<String> arguments = const [],
    String? workingDirectory,
    bool maximized = false,
    String? startIn,
  }) async {
    focusedLaunchObserver?.call(path);
    if (!Platform.isWindows) {
      return;
    }
    _ensureListening();
    try {
      await _channel.invokeMethod<void>('setFocusedLaunch', <String, Object?>{
        'path': path ?? '',
        'arguments': arguments,
        'workingDirectory': workingDirectory ?? startIn ?? '',
        'workingDirectoryOptional': workingDirectory == null && startIn != null,
        'maximized': maximized,
      });
    } on MissingPluginException {
      // Tests / non-runner.
    } on PlatformException {
      // Ignore — Dart Enter path remains.
    }
  }

  /// Soft reclaim of the HomeDeck HWND after brief non-elevated FG steals
  /// (ToddlerDesk). Used before menu open so Ally OEM_PLUS / `menu-open-hit`
  /// still surface Customize Home / Manage Library. Elevated AsHotplugCtrl
  /// typically ignores SetForegroundWindow (owner-side, not product FAIL).
  /// Returns true when we appear to own FG after the attempt; false when
  /// unavailable (tests / non-Windows) or reclaim did not stick.
  static Future<bool> bringToForeground() async {
    if (!Platform.isWindows) {
      return false;
    }
    _ensureListening();
    try {
      final result = await _channel.invokeMethod<bool>('bringToForeground');
      return result ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Whether a HomeDeck window is the foreground window; null off the runner.
  /// M78: who owns the foreground window: HomeDeck ([self]), the shell /
  /// desktop / lock screen ([shell]), or another process ([exe], its file
  /// name, e.g. `steamwebhelper.exe`). Null off the runner.
  static Future<({bool self, bool shell, String exe})?>
  foregroundProcess() async {
    if (!Platform.isWindows) {
      return null;
    }
    _ensureListening();
    try {
      final map = await _channel.invokeMapMethod<String, Object?>(
        'foregroundProcess',
      );
      if (map == null) {
        return null;
      }
      return (
        self: map['self'] == true,
        shell: map['shell'] == true,
        exe: '${map['exe'] ?? ''}',
      );
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    } catch (_) {
      // An older runner / test host answering something else: unknown.
      return null;
    }
  }

  static Future<bool?> isForeground() async {
    if (!Platform.isWindows) {
      return null;
    }
    _ensureListening();
    try {
      return await _channel.invokeMethod<bool>('isForeground');
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// Ally Delete→Enter: while [armed], Enter confirms Library remove instead
  /// of ShellExecute. Cleared after Home unpin or confirm/cancel.
  static Future<void> setRemoveArmed(bool armed) async {
    if (!Platform.isWindows) {
      return;
    }
    _ensureListening();
    try {
      await _channel.invokeMethod<void>('setRemoveArmed', <String, Object?>{
        'armed': armed,
      });
    } on MissingPluginException {
      // Tests / non-runner.
    } on PlatformException {
      // Ignore — Dart Shortcuts path remains.
    }
  }

  /// Mirror Settings “Fullscreen on launch” so Ally Enter (native ShellExecute
  /// without a Dart round-trip) can enter the same F11 chrome after launch.
  static Future<void> setFullscreenOnLaunch(bool enabled) async {
    if (!Platform.isWindows) {
      return;
    }
    _ensureListening();
    try {
      await _channel.invokeMethod<void>(
        'setFullscreenOnLaunch',
        <String, Object?>{'enabled': enabled},
      );
    } on MissingPluginException {
      // Tests / non-runner.
    } on PlatformException {
      // Ignore — Dart launch path still honors the pref.
    }
  }

  /// Mirror Settings “Return to HomeDeck when game exits” so Ally Enter
  /// (native ShellExecute without a Dart round-trip) restores on process exit.
  static Future<void> setRestoreOnExit(bool enabled) async {
    if (!Platform.isWindows) {
      return;
    }
    _ensureListening();
    try {
      await _channel.invokeMethod<void>('setRestoreOnExit', <String, Object?>{
        'enabled': enabled,
      });
    } on MissingPluginException {
      // Tests / non-runner.
    } on PlatformException {
      // Ignore — native default stays ON until mirrored.
    }
  }

  /// Extract a PE / `.lnk` icon as PNG bytes via the runner (WIC).
  /// Returns null when unavailable, missing plugin, or extraction fails.
  static Future<Uint8List?> extractIconPng(
    String path, {
    int size = 256,
  }) async {
    if (!Platform.isWindows) {
      return null;
    }
    final trimmed = path.trim();
    if (trimmed.isEmpty) {
      return null;
    }
    try {
      final result = await _channel.invokeMethod<dynamic>(
        'extractIcon',
        <String, Object?>{'path': trimmed, 'size': size},
      );
      if (result is Uint8List && result.isNotEmpty) {
        return result;
      }
      if (result is List<int> && result.isNotEmpty) {
        return Uint8List.fromList(result);
      }
      return null;
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// Classic GetOpenFileName titled `Open` (Ally FindWindow / SendKeys).
  ///
  /// Returns the selected path, `null` when cancelled. Optional
  /// `HOMEDECK_ADD_PATH` env bypasses the modal with a fixed path.
  /// Throws [MissingPluginException] when the runner channel is absent.
  static Future<String?> pickOpenFile({
    required String label,
    required List<String> extensions,
    String confirmButtonText = 'Add to HomeDeck',
  }) async {
    if (!Platform.isWindows) {
      return null;
    }
    _ensureListening();
    final result = await _channel.invokeMethod<String>(
      'pickOpenFile',
      <String, Object?>{
        'label': label,
        'extensions': extensions,
        'confirmButtonText': confirmButtonText,
      },
    );
    if (result == null || result.trim().isEmpty) {
      return null;
    }
    return result;
  }

  /// Write [bytes] to an absolute [path] via Win32 CreateFile + FlushFileBuffers.
  /// Used as a dual-write for IconCache so Ally sees PNGs under AppData.
  static Future<bool> writeFile(String path, Uint8List bytes) async {
    if (!Platform.isWindows) {
      return false;
    }
    final trimmed = path.trim();
    if (trimmed.isEmpty || bytes.isEmpty) {
      return false;
    }
    try {
      final result = await _channel.invokeMethod<bool>(
        'writeFile',
        <String, Object?>{'path': trimmed, 'bytes': bytes},
      );
      return result ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }
}

/// Which M64 Library UIA peers the runner shows (all hidden by default):
///
/// - `library-open` (Library tab not selected): Invoke selects Library.
/// - `library-folder-open` (Library root, a folder focused): Name
///   `Open <folder>`; Invoke opens it (same as A).
/// - `library-folder-page` (inside a folder): Name is [folderStatus];
///   `library-folder-prev-page` / `library-folder-next-page` page the game
///   grid; `library-folder-back` returns to the root (same as B).
class LibraryPeerState {
  const LibraryPeerState({
    this.libraryTab = false,
    this.openFolder,
    this.folderStatus,
  });

  final bool libraryTab;
  final String? openFolder;
  final String? folderStatus;

  Map<String, Object?> toMap() => <String, Object?>{
    'libraryTab': libraryTab,
    'openFolder': openFolder ?? '',
    'folderStatus': folderStatus ?? '',
  };

  @override
  bool operator ==(Object other) =>
      other is LibraryPeerState &&
      other.libraryTab == libraryTab &&
      other.openFolder == openFolder &&
      other.folderStatus == folderStatus;

  @override
  int get hashCode => Object.hash(libraryTab, openFolder, folderStatus);
}

/// M74: the first resume event of a wake.
///
/// - [src]: `automatic`, `suspend` (PBT_APMRESUME*) or `display`.
/// - [front]: HomeDeck is the foreground window (after the runner's
///   reclaim from the shell).
/// - [game]: HomeDeck was not in front at suspend, or another app is in
///   front now. The runner left it alone; so does Dart.
class PowerResumeEvent {
  const PowerResumeEvent({
    required this.src,
    required this.front,
    required this.game,
  });

  final String src;
  final bool front;
  final bool game;
}

/// The runner dropped a `launch` because another launch had not returned
/// yet. Callers must not fall back to another launch path.
class LaunchInFlightException implements Exception {
  const LaunchInFlightException();

  @override
  String toString() => 'LaunchInFlightException';
}
