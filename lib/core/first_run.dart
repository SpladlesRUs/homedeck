import 'dart:convert';
import 'dart:io';

import 'package:homedeck/platform/battlenet_library.dart';
import 'package:homedeck/platform/ea_library.dart';
import 'package:homedeck/platform/epic_library.dart';
import 'package:homedeck/platform/gog_library.dart';
import 'package:homedeck/platform/rom_library.dart';
import 'package:homedeck/platform/start_menu_library.dart';
import 'package:homedeck/platform/steam_library.dart';
import 'package:homedeck/platform/ubisoft_library.dart';
import 'package:homedeck/platform/xbox_library.dart';

/// Command-line flag that skips first-run setup for this launch (harnesses
/// that start from a deleted AppData and expect the empty Library).
const String kSkipFirstRunFlag = '--skip-first-run';

/// Environment variable with the same effect as [kSkipFirstRunFlag] when
/// set to `1` / `true`.
const String kSkipFirstRunEnv = 'HOMEDECK_SKIP_FIRST_RUN';

/// True when this launch must not show first-run setup.
bool skipFirstRunRequested(List<String> args, Map<String, String> env) {
  if (args.contains(kSkipFirstRunFlag)) {
    return true;
  }
  final value = env[kSkipFirstRunEnv]?.trim().toLowerCase();
  return value == '1' || value == 'true' || value == 'yes';
}

/// `setup.json` in the support directory: whether first-run setup finished.
///
/// No file means setup has never been seen. A library that already has games
/// at that point (an install from before setup existed) is marked finished
/// without showing it.
class FirstRunStore {
  FirstRunStore(this.path);

  final String path;

  /// Null when the file is missing or unreadable.
  Future<bool?> readCompleted() async {
    try {
      final file = File(path);
      if (!await file.exists()) {
        return null;
      }
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is Map && decoded['completed'] is bool) {
        return decoded['completed'] as bool;
      }
    } on FileSystemException {
      return null;
    } on FormatException {
      return null;
    }
    return null;
  }

  Future<void> markCompleted() => _write(true);

  /// Settings "Run setup again": setup shows now and on the next launch
  /// until it is finished.
  Future<void> reset() => _write(false);

  /// Whether to open setup on this launch. [libraryHasApps] is read after
  /// the library has loaded.
  Future<bool> shouldShow({
    required bool skip,
    required bool libraryHasApps,
  }) async {
    if (skip) {
      return false;
    }
    final completed = await readCompleted();
    if (completed == null && libraryHasApps) {
      await markCompleted();
      return false;
    }
    return completed != true;
  }

  Future<void> _write(bool completed) async {
    try {
      final file = File(path);
      await file.parent.create(recursive: true);
      await file.writeAsString(
        jsonEncode({'version': 1, 'completed': completed}),
        flush: true,
      );
    } on FileSystemException {
      // Unwritable support dir: setup simply shows again next launch.
    }
  }
}

/// Stores the setup flow can scan, in Rescan all order (Start Menu last: it
/// is the slowest walk).
enum SetupStore {
  epic('Epic Games'),
  steam('Steam'),
  gog('GOG Galaxy'),
  ubisoft('Ubisoft Connect'),
  ea('EA app'),
  battlenet('Battle.net'),
  xbox('Xbox / Microsoft Store'),
  roms('ROM folder'),
  startMenu('Start Menu apps');

  const SetupStore(this.label);

  final String label;
}

/// Which stores look installed: any candidate root the scanner would read
/// exists. Cheap directory checks only (no registry, no walk). Sync and
/// sendable, so callers run it through an `OffThreadRunner`.
Map<String, bool> detectSetupStoresSync({String? romRoot}) {
  bool any(List<String> paths) {
    for (final path in paths) {
      try {
        if (path.trim().isNotEmpty && Directory(path).existsSync()) {
          return true;
        }
      } on FileSystemException {
        // Unreadable root: not detected.
      }
    }
    return false;
  }

  if (!Platform.isWindows) {
    return {for (final store in SetupStore.values) store.name: false};
  }
  return {
    SetupStore.epic.name: any(
      EpicLibraryScanner.defaultCandidateManifestRoots(),
    ),
    SetupStore.steam.name: any(SteamLibraryScanner.defaultCandidateRoots()),
    SetupStore.gog.name: any(GogLibraryScanner.defaultCandidateRoots()),
    SetupStore.ubisoft.name: any(UbisoftLibraryScanner.defaultCandidateRoots()),
    SetupStore.ea.name: any(EaLibraryScanner.defaultCandidateRoots()),
    SetupStore.battlenet.name: any(
      BattlenetLibraryScanner.defaultCandidateRoots(),
    ),
    SetupStore.xbox.name: any(XboxLibraryScanner.defaultCandidateRoots()),
    SetupStore.roms.name: any(
      RomFolderScanner.defaultRomRoots(configured: romRoot),
    ),
    SetupStore.startMenu.name: any(StartMenuScanner.defaultProgramRoots()),
  };
}
