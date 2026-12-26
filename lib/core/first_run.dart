import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

import 'package:homedeck/platform/battlenet_library.dart';
import 'package:homedeck/platform/ea_library.dart';
import 'package:homedeck/platform/epic_library.dart';
import 'package:homedeck/platform/gog_library.dart';
import 'package:homedeck/platform/rom_library.dart';
import 'package:homedeck/platform/start_menu_library.dart';
import 'package:homedeck/platform/steam_library.dart';
import 'package:homedeck/platform/ubisoft_library.dart';
import 'package:homedeck/platform/xbox_library.dart';
import 'package:path/path.dart' as p;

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

/// Extra folders the setup ROM browser lists first (`;`-separated). Lets a
/// harness reach a fixture ROM folder without walking from a drive root.
const String kRomBrowseRootsEnv = 'HOMEDECK_ROM_BROWSE_ROOTS';

/// Most subfolders one browser listing shows.
const int kSetupFolderListLimit = 400;

/// ROM count stops here; a count at the limit shows as "N+".
const int kSetupRomCountLimit = 20000;

/// Starting places of the setup ROM folder browser: [kRomBrowseRootsEnv]
/// entries, then (Windows) the drives Windows reports, then the user's
/// home, Documents and Downloads. Missing folders are left out. Cheap
/// enough to run on the UI isolate (no disk access for drives).
List<String> setupFolderRootsSync() {
  final env = Platform.environment;
  final envRoots = <String>[
    ...?env[kRomBrowseRootsEnv]
        ?.split(';')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty),
  ];
  final home = env['USERPROFILE'] ?? env['HOME'];
  final drives = Platform.isWindows ? _windowsDrives() : const ['/'];
  final sep = Platform.pathSeparator;
  final homes = home == null || home.isEmpty
      ? const <String>[]
      : [home, '$home${sep}Documents', '$home${sep}Downloads'];
  final seen = <String>{};
  final roots = <String>[];
  void add(String path, {required bool probe}) {
    final key = Platform.isWindows ? path.toLowerCase() : path;
    if (!seen.add(key)) {
      return;
    }
    if (!probe) {
      roots.add(path);
      return;
    }
    try {
      if (Directory(path).existsSync()) {
        roots.add(path);
      }
    } on FileSystemException {
      // Unreadable: left out.
    }
  }

  // Env roots first, then drives (never probed: an idle network or
  // card-reader drive can take seconds to answer), then the home folders.
  for (final path in envRoots) {
    add(path, probe: true);
  }
  for (final drive in drives) {
    add(drive, probe: false);
  }
  for (final path in homes) {
    add(path, probe: true);
  }
  return roots;
}

/// The drive roots the setup browser lists (no disk access); empty off
/// Windows. Shared with the M92 custom music browser.
List<String> windowsDriveRootsSync() =>
    Platform.isWindows ? _windowsDrives() : const [];

/// Drive roots from `GetLogicalDrives` (a bitmask, no disk access), minus
/// CD / DVD drives and letters with no root (`GetDriveTypeW`). Empty when
/// the call fails.
List<String> _windowsDrives() {
  try {
    final kernel = DynamicLibrary.open('kernel32.dll');
    final getLogicalDrives = kernel
        .lookupFunction<Uint32 Function(), int Function()>('GetLogicalDrives');
    final getDriveType = kernel
        .lookupFunction<
          Uint32 Function(Pointer<Utf16>),
          int Function(Pointer<Utf16>)
        >('GetDriveTypeW');
    final mask = getLogicalDrives();
    final drives = <String>[];
    for (var i = 2; i < 26; i++) {
      if (mask & (1 << i) == 0) {
        continue;
      }
      final root = '${String.fromCharCode(0x41 + i)}:\\';
      final native = root.toNativeUtf16();
      try {
        final type = getDriveType(native);
        // 0 unknown, 1 no root directory, 5 CD-ROM.
        if (type != 0 && type != 1 && type != 5) {
          drives.add(root);
        }
      } finally {
        calloc.free(native);
      }
    }
    return drives;
  } catch (_) {
    return const [];
  }
}

/// The visible subfolders of [path], sorted case-insensitively. Hidden and
/// system-looking names (`.x`, `$x`) are skipped; an unreadable folder lists
/// as empty. Sync and sendable.
List<String> listSetupSubfoldersSync(String path) {
  final found = <String>[];
  try {
    for (final entity in Directory(path).listSync(followLinks: false)) {
      if (entity is! Directory) {
        continue;
      }
      final name = p.basename(entity.path);
      if (name.isEmpty || name.startsWith('.') || name.startsWith(r'$')) {
        continue;
      }
      found.add(entity.path);
      if (found.length >= kSetupFolderListLimit) {
        break;
      }
    }
  } on FileSystemException {
    return const [];
  }
  found.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  return found;
}

/// How many files under [root] (recursively) have a ROM extension
/// ([isRomFileName]: [kRomExtensions], `.bin` beside a `.cue` excluded),
/// stopping at [kSetupRomCountLimit]. Sync and sendable.
int countRomFilesSync(String root) => countRomFilesBudgetedSync(root).count;

/// Entries the setup ROM step walks on the UI isolate before handing the
/// rest of the count to a worker isolate.
const int kSetupRomInlineEntries = 3000;

/// [countRomFilesSync] that gives up after looking at [maxEntries] files
/// and folders (null = no budget). `complete` is false when it gave up.
({int count, bool complete}) countRomFilesBudgetedSync(
  String root, {
  int? maxEntries,
}) {
  var count = 0;
  var seen = 0;
  final pending = <Directory>[Directory(root)];
  while (pending.isNotEmpty && count < kSetupRomCountLimit) {
    final dir = pending.removeLast();
    List<FileSystemEntity> children;
    try {
      children = dir.listSync(followLinks: false);
    } on FileSystemException {
      continue;
    }
    seen += children.length;
    if (maxEntries != null && seen > maxEntries) {
      return (count: count, complete: false);
    }
    final hasCue = namesHaveCue(children.map((e) => p.basename(e.path)));
    for (final entity in children) {
      if (entity is Directory) {
        pending.add(entity);
      } else if (entity is File) {
        if (isRomFileName(p.basename(entity.path), dirHasCue: hasCue)) {
          count++;
          if (count >= kSetupRomCountLimit) {
            break;
          }
        }
      }
    }
  }
  return (count: count, complete: true);
}

/// Parent of [path], or null at a drive / filesystem root.
String? setupParentFolder(String path) {
  final windows =
      Platform.isWindows ||
      path.contains(r'\') ||
      RegExp(r'^[A-Za-z]:').hasMatch(path);
  final context = windows ? p.windows : p.posix;
  final parent = context.dirname(path);
  if (parent == path || parent.isEmpty || parent == '.') {
    return null;
  }
  return parent;
}
