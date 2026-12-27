import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:homedeck/app.dart';
import 'package:homedeck/core/app_paths.dart';
import 'package:homedeck/core/auto_art.dart';
import 'package:homedeck/core/autostart.dart';
import 'package:homedeck/core/collections.dart';
import 'package:homedeck/core/first_run.dart';
import 'package:homedeck/core/game_art_cache.dart';
import 'package:homedeck/core/icon_cache.dart';
import 'package:homedeck/core/library_controller.dart';
import 'package:homedeck/core/menu_music.dart';
import 'package:homedeck/core/notifications.dart';
import 'package:homedeck/core/off_thread.dart';
import 'package:homedeck/core/preferences_repository.dart';
import 'package:homedeck/core/recents.dart';
import 'package:homedeck/core/renderer_choice.dart';
import 'package:homedeck/core/scan_trace.dart';
import 'package:homedeck/core/retro_service.dart';
import 'package:homedeck/core/steam_achievements.dart';
import 'package:homedeck/core/search_history.dart';
import 'package:homedeck/core/native_window_mode.dart';
import 'package:homedeck/platform/select_adapter.dart';
import 'package:homedeck/platform/select_device.dart';
import 'package:homedeck/platform/select_menu_music.dart';
import 'package:homedeck/platform/windows_native_bridge.dart';
import 'package:path_provider/path_provider.dart';

/// Off in release. Pass `--dart-define=HOMEDECK_SEED_DEMO=true` in debug/tests.
const seedDemo = bool.fromEnvironment('HOMEDECK_SEED_DEMO');

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  // M84: which renderer this run asked the runner for (Ally crash triage).
  ScanTrace.write(
    'renderer ${rendererChoice(args, Platform.environment).traceName}',
  );
  final support = await getApplicationSupportDirectory();
  final paths = AppPaths(support);
  // Dual-write icons via runner CreateFile so Ally's AppData watcher sees
  // bytes even if dart:io flush is unreliable on the handheld.
  final icons = IconCache(
    paths,
    nativeWrite: WindowsNativeBridge.writeFile,
    offThread: runInIsolate,
  );
  final preferences = PreferencesRepository(paths);
  final controller = LibraryController(
    adapter: selectPlatformAdapter(),
    preferences: preferences,
    icons: icons,
    seedDemo: seedDemo,
    offThread: runInIsolate,
    art: GameArtCache(
      indexPath: paths.artIndexFile,
      customRoot: paths.customArtDirectory,
      offThread: runInIsolate,
    ),
    // M98: off by default; constructs no HTTP client until turned on.
    autoArt: AutoArtService.forApp(paths.autoArtDirectory),
    recents: RecentsStore(path: paths.recentsFile, offThread: runInIsolate),
    collections: CollectionsStore(
      path: paths.collectionsFile,
      offThread: runInIsolate,
    ),
    searchHistory: SearchHistoryStore(
      path: paths.searchHistoryFile,
      offThread: runInIsolate,
    ),
    notifications: NotificationsStore(
      path: paths.notificationsFile,
      offThread: runInIsolate,
    ),
  );
  await controller.load();
  // M85: achievement unlock snapshot, and the harness's unlock overlay.
  AchievementsLoader.defaultSnapshotPath = paths.achievementSnapshotFile;
  // M97: RetroAchievements cache (only written while signed in).
  RetroService.defaultCacheDirectory = paths.retroCacheDirectory;
  final unlockOverlay = Platform.environment['HOMEDECK_ACHIEVEMENTS_UNLOCKS']
      ?.trim();
  if (unlockOverlay != null && unlockOverlay.isNotEmpty) {
    AchievementsLoader.defaultOverlayPath = unlockOverlay;
  }
  final firstRun = FirstRunStore(
    '${paths.supportRoot}${Platform.pathSeparator}setup.json',
  );
  final showFirstRun = await firstRun.shouldShow(
    skip: skipFirstRunRequested(args, Platform.environment),
    libraryHasApps: controller.apps.isNotEmpty,
  );
  final windowMode = NativeWindowModeController();
  final music = MenuMusicController(
    player: selectMenuMusicPlayer(),
    randomInt: Random().nextInt,
    prefs: controller.state.audio,
    persist: controller.setAudioPrefs,
    onState: (state) => unawaited(WindowsNativeBridge.setMusicStatePeer(state)),
  );
  runApp(
    HomeDeckApp(
      controller: controller,
      windowMode: windowMode,
      gamepad: selectGamepadSource(),
      deviceStatus: selectDeviceStatus(),
      music: music,
      autostart: isAutostartLaunch(args),
      firstRun: firstRun,
      showFirstRun: showFirstRun,
      offThread: runInIsolate,
      powerRescanAfter: _envDuration(
        'HOMEDECK_POWER_RESCAN_AFTER_S',
        const Duration(minutes: 10),
        (v) => Duration(seconds: v),
      ),
      powerRescanDelay: _envDuration(
        'HOMEDECK_POWER_RESCAN_DELAY_MS',
        const Duration(seconds: 5),
        (v) => Duration(milliseconds: v),
      ),
    ),
  );
}

/// CI knobs for the M74 power smoke; unset in normal use.
Duration _envDuration(
  String name,
  Duration fallback,
  Duration Function(int value) unit,
) {
  final value = int.tryParse(Platform.environment[name]?.trim() ?? '');
  return value == null || value < 0 ? fallback : unit(value);
}
