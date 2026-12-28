import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/auto_art.dart';
import 'package:homedeck/app.dart';
import 'package:homedeck/core/app_paths.dart';
import 'package:homedeck/core/collections.dart';
import 'package:homedeck/core/icon_cache.dart';
import 'package:homedeck/core/device_status.dart';
import 'package:homedeck/core/game_art_cache.dart';
import 'package:homedeck/core/gamepad.dart';
import 'package:homedeck/core/library_controller.dart';
import 'package:homedeck/core/menu_music.dart';
import 'package:homedeck/core/models/app_platform.dart';
import 'package:homedeck/core/models/launch_outcome.dart';
import 'package:homedeck/core/models/launch_target.dart';
import 'package:homedeck/core/notifications.dart';
import 'package:homedeck/core/preferences_repository.dart';
import 'package:homedeck/core/recents.dart';
import 'package:homedeck/core/window_mode.dart';
import 'package:homedeck/platform/windows_io.dart';
import 'package:homedeck/ui/home_screen.dart';
import 'package:homedeck/ui/library_view.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'fake_platform_adapter.dart';

class SequentialIds {
  SequentialIds([this.prefix = 'app']);

  final String prefix;
  var _n = 0;

  String call() {
    _n += 1;
    return '$prefix-$_n';
  }
}

class MemoryWindowsIo implements WindowsIo {
  MemoryWindowsIo({
    Set<String>? existing,
    Set<String>? directories,
    Set<String>? readyVolumes,
    Map<String, String>? textFiles,
    Map<String, List<String>>? directoryEntries,
    this.permissionDenied = const {},
  }) : existing = existing ?? {},
       directories = directories ?? {},
       readyVolumes = readyVolumes ?? {},
       textFiles = textFiles ?? {},
       directoryEntries = directoryEntries ?? {};

  final Set<String> existing;
  final Set<String> directories;
  final Set<String> readyVolumes;
  final Map<String, String> textFiles;
  final Map<String, List<String>> directoryEntries;
  final Set<String> permissionDenied;
  final launches =
      <({String executable, List<String> arguments, bool shortcut})>[];
  final launchDirectories = <String?>[];

  @override
  Future<bool> fileExists(String path) async =>
      existing.contains(path) || textFiles.containsKey(path);

  @override
  Future<bool> directoryExists(String path) async =>
      directories.contains(path) || directoryEntries.containsKey(path);

  @override
  Future<List<String>> listDirectory(String path) async {
    if (permissionDenied.contains(path)) {
      throw FileSystemException(
        'Access denied',
        path,
        const OSError('Access denied', 5),
      );
    }
    return List<String>.from(directoryEntries[path] ?? const []);
  }

  @override
  Future<String> readTextFile(String path) async {
    final text = textFiles[path];
    if (text == null) {
      throw FileSystemException('File not found', path);
    }
    return text;
  }

  @override
  Future<bool> volumeReady(String rootPrefix) async =>
      readyVolumes.contains(rootPrefix);

  @override
  Future<void> checkReadable(String path) async {
    if (permissionDenied.contains(path)) {
      throw const FileSystemException(
        'Access denied',
        null,
        OSError('Access denied', 5),
      );
    }
  }

  @override
  Future<void> startDetached({
    required String executable,
    required List<String> arguments,
    required bool shortcut,
    String? workingDirectory,
    bool maximized = false,
    String? startIn,
  }) async {
    launchDirectories.add(workingDirectory ?? startIn);
    launches.add((
      executable: executable,
      arguments: arguments,
      shortcut: shortcut,
    ));
  }
}

class Harness {
  Harness({
    required this.directory,
    required this.paths,
    required this.adapter,
    required this.controller,
    required this.windowMode,
    required this.gamepad,
    required this.deviceStatus,
    required this.music,
    required this.musicPlayer,
  });

  final Directory directory;
  final AppPaths paths;
  final FakePlatformAdapter adapter;
  final LibraryController controller;
  final MemoryWindowModeController windowMode;
  final MemoryGamepadSource gamepad;
  final MemoryDeviceStatus deviceStatus;
  final MenuMusicController music;
  final SilentMenuMusicPlayer musicPlayer;
}

Future<Harness> createHarness({
  FakePlatformAdapter? adapter,
  bool seedDemo = false,
  GameArtCache? art,
  SilentMenuMusicPlayer? musicPlayer,
  RecentsStore Function(AppPaths paths)? recents,
  CollectionsStore Function(AppPaths paths)? collections,
  NotificationsStore Function(AppPaths paths)? notifications,
  AutoArtService Function(AppPaths paths)? autoArt,
  Directory? reuseDirectory,
}) async {
  final directory =
      reuseDirectory ?? Directory.systemTemp.createTempSync('homedeck_');
  if (reuseDirectory == null) {
    addTearDown(() => _tryDeleteTemp(directory));
  }
  final paths = AppPaths(directory);
  final fake = adapter ?? FakePlatformAdapter();
  final controller = LibraryController(
    adapter: fake,
    preferences: PreferencesRepository(paths),
    icons: IconCache(paths),
    idFactory: SequentialIds().call,
    seedDemo: seedDemo,
    art: art,
    recents: recents?.call(paths),
    collections: collections?.call(paths),
    notifications: notifications?.call(paths),
    autoArt: autoArt?.call(paths),
  );
  await controller.load();
  await controller.setAudioPrefs(
    controller.state.audio.copyWith(uiClicksEnabled: false),
  );
  final player = musicPlayer ?? SilentMenuMusicPlayer();
  final music = MenuMusicController(
    player: player,
    randomInt: (max) => 0,
    prefs: controller.state.audio,
    persist: controller.setAudioPrefs,
    fadeIn: Duration.zero,
    fadeOut: Duration.zero,
  );
  addTearDown(music.dispose);
  return Harness(
    directory: directory,
    paths: paths,
    adapter: fake,
    controller: controller,
    windowMode: MemoryWindowModeController(),
    gamepad: MemoryGamepadSource(),
    deviceStatus: MemoryDeviceStatus(batteryPercent: 100),
    music: music,
    musicPlayer: player,
  );
}

Future<Harness> createHarnessForWidgets(
  WidgetTester tester, {
  FakePlatformAdapter? adapter,
  bool seedDemo = false,
  GameArtCache? art,
  SilentMenuMusicPlayer? musicPlayer,
  RecentsStore Function(AppPaths paths)? recents,
  CollectionsStore Function(AppPaths paths)? collections,
  NotificationsStore Function(AppPaths paths)? notifications,
  AutoArtService Function(AppPaths paths)? autoArt,
  Directory? reuseDirectory,
}) async {
  final harness = await tester.runAsync(
    () => createHarness(
      adapter: adapter,
      seedDemo: seedDemo,
      art: art,
      musicPlayer: musicPlayer,
      recents: recents,
      collections: collections,
      notifications: notifications,
      autoArt: autoArt,
      reuseDirectory: reuseDirectory,
    ),
  );
  return harness!;
}

Future<void> addSampleAppsForWidgets(
  WidgetTester tester,
  Harness harness, {
  int count = 3,
  LaunchFailure? validation,
}) async {
  await tester.runAsync(
    () => addSampleApps(harness, count: count, validation: validation),
  );
}

Future<void> pumpHomeDeck(
  WidgetTester tester,
  Harness harness, {
  bool autostart = false,
  Duration powerRescanAfter = const Duration(minutes: 10),
  Duration powerRescanDelay = const Duration(seconds: 5),
}) async {
  HomeScreen.tickClock = false;
  FolderHero.settle = Duration.zero;
  addTearDown(() {
    HomeScreen.tickClock = true;
    FolderHero.settle = const Duration(milliseconds: 350);
  });
  await tester.pumpWidget(
    HomeDeckApp(
      controller: harness.controller,
      windowMode: harness.windowMode,
      gamepad: harness.gamepad,
      deviceStatus: harness.deviceStatus,
      music: harness.music,
      autostart: autostart,
      powerRescanAfter: powerRescanAfter,
      powerRescanDelay: powerRescanDelay,
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 200));
}

LaunchTarget windowsTarget(String value, {LaunchTargetKind? kind}) {
  return LaunchTarget(
    platform: AppPlatform.windows,
    kind:
        kind ??
        (p.windows.extension(value).toLowerCase() == '.lnk'
            ? LaunchTargetKind.windowsShortcut
            : LaunchTargetKind.windowsExecutable),
    value: value,
  );
}

Future<void> addSampleApps(
  Harness harness, {
  int count = 3,
  LaunchFailure? validation,
}) async {
  harness.adapter.validation = validation;
  for (var i = 0; i < count; i++) {
    final name = 'Tile ${i + 1}';
    await harness.controller.addRecord(
      displayName: name,
      target: windowsTarget(p.join(harness.directory.path, '$name.exe')),
      pinToHome: true,
      homeSlot: i,
    );
  }
}

bool focusOn(WidgetTester tester, Key key) {
  final focus = find.descendant(
    of: find.byKey(key),
    matching: find.byType(Focus),
  );
  return tester.widget<Focus>(focus).focusNode?.hasFocus ?? false;
}

Future<void> _tryDeleteTemp(Directory directory) async {
  for (var attempt = 0; attempt < 8; attempt++) {
    try {
      if (directory.existsSync()) {
        directory.deleteSync(recursive: true);
      }
      return;
    } on FileSystemException {
      await Future<void>.delayed(Duration(milliseconds: 40 * (attempt + 1)));
    }
  }
}

Future<void> sendArrow(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}
