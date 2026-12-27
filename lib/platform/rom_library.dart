import 'dart:io';

import 'package:homedeck/core/models/app_platform.dart';
import 'package:homedeck/core/models/launch_target.dart';
import 'package:homedeck/core/models/tile_kind.dart';
import 'package:homedeck/core/rom_folders.dart';
import 'package:homedeck/core/windows_paths.dart';
import 'package:homedeck/platform/platform_adapter.dart';
import 'package:homedeck/platform/store_fixtures.dart';
import 'package:homedeck/platform/windows_io.dart';
import 'package:path/path.dart' as p;

/// ROM / disc-image extensions scanned under the configured ROM root and
/// counted by first-run setup. The one list (lowercase, no dot); trim or
/// extend it here only. Archives (`zip`, `7z`) count as ROMs, as `zip`
/// always has (emulators such as RetroArch / MAME open them directly).
const List<String> kRomExtensions = [
  // Nintendo
  'nes', 'sfc', 'smc', 'snes', 'gb', 'gbc', 'gba', 'nds', '3ds', 'cia',
  'n64', 'z64', 'v64', 'wbfs', 'rvz', 'xci', 'nsp',
  // Sega
  'md', 'gen', 'smd', 'sms', 'gg',
  // NEC, Atari, SNK, Bandai
  'pce', 'a26', 'lnx', 'ngp', 'ws',
  // Disc images (PlayStation, PSP, Saturn, …)
  'iso', 'cue', 'bin', 'chd', 'cso', 'pbp',
  // Archives
  'zip', '7z',
];

/// Whether a file named [name] is a ROM. [dirHasCue]: the folder holds a
/// `.cue` sheet, whose `.bin` tracks are then not ROMs of their own (the
/// `.cue` is the game; a bare `.bin` with no sheet still counts).
bool isRomFileName(String name, {required bool dirHasCue}) {
  final lower = name.toLowerCase();
  final dot = lower.lastIndexOf('.');
  if (dot < 0 || dot == lower.length - 1) {
    return false;
  }
  final ext = lower.substring(dot + 1);
  if (ext == 'bin' && dirHasCue) {
    return false;
  }
  return kRomExtensions.contains(ext);
}

/// True when [names] (one folder's entries) include a `.cue` sheet.
bool namesHaveCue(Iterable<String> names) =>
    names.any((name) => name.toLowerCase().endsWith('.cue'));

/// Scans a configured ROM folder for common ROM files as emulated tiles.
///
/// Root resolution order: optional `HOMEDECK_ROM_ROOT` (Ally / CI fixture),
/// then the Settings-persisted [configuredRomRoot]. Emulator resolution:
/// optional `HOMEDECK_EMULATOR`, then an injected [emulatorPath] (typically
/// the single obvious emulator `.exe` already in the library), else empty
/// so the user can finish the tile via Manual Add / edit.
class RomFolderScanner {
  RomFolderScanner({
    required WindowsIo io,
    List<String> Function()? romRoots,
    String? Function()? emulatorPath,
    p.Context? pathContext,
    this.configuredRomRoot,
  }) : _io = io,
       _romRoots =
           romRoots ?? (() => defaultRomRoots(configured: configuredRomRoot)),
       _emulatorPath = emulatorPath ?? defaultEmulatorPath,
       _path = pathContext ?? WindowsPaths.context;

  final WindowsIo _io;
  final List<String> Function() _romRoots;
  final String? Function() _emulatorPath;
  final p.Context _path;

  /// Settings-persisted ROM folder when env is unset (optional).
  final String? configuredRomRoot;

  /// Extensions matched (lowercase, no dot). Exposed for tests / Settings.
  static List<String> get extensions =>
      List<String>.unmodifiable(kRomExtensions);

  /// `HOMEDECK_ROM_ROOT` first, else [configured] from Settings and (M94)
  /// the [extra] linked folders, duplicates dropped.
  static List<String> defaultRomRoots({
    String? configured,
    List<String> extra = const [],
  }) {
    final env = Platform.environment;
    final forced = env['HOMEDECK_ROM_ROOT']?.trim();
    if (forced != null && forced.isNotEmpty) {
      return [WindowsPaths.normalize(forced)];
    }
    if (storesFixtureOnly()) {
      return const [];
    }
    return [
      for (final root in romFolderList(configured, extra))
        WindowsPaths.normalize(root),
    ];
  }

  /// Optional `HOMEDECK_EMULATOR` absolute `.exe` path.
  static String? defaultEmulatorPath() {
    final forced = Platform.environment['HOMEDECK_EMULATOR']?.trim();
    if (forced == null || forced.isEmpty) {
      return null;
    }
    return WindowsPaths.normalize(forced);
  }

  Future<List<DiscoveredApp>> discover() async {
    final roots = _romRoots();
    if (roots.isEmpty) {
      return const [];
    }

    final emulator = (_emulatorPath()?.trim() ?? '');
    final normalizedEmu = emulator.isEmpty
        ? ''
        : WindowsPaths.normalize(emulator);

    final byRom = <String, DiscoveredApp>{};
    for (final root in roots) {
      if (!await _io.directoryExists(root)) {
        continue;
      }
      await _walk(root, byRom, normalizedEmu);
    }

    final list = byRom.values.toList(growable: false)
      ..sort(
        (a, b) =>
            a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase()),
      );
    return list;
  }

  Future<void> _walk(
    String directory,
    Map<String, DiscoveredApp> byRom,
    String emulator,
  ) async {
    final names = await _io.listDirectory(directory);
    final hasCue = namesHaveCue(names);
    for (final name in names) {
      if (name == '.' || name == '..') {
        continue;
      }
      final full = _path.join(directory, name);
      if (isRomFileName(name, dirHasCue: hasCue)) {
        if (await _io.fileExists(full)) {
          final romPath = WindowsPaths.normalize(full);
          final key = romPath.toLowerCase();
          byRom.putIfAbsent(
            key,
            () => DiscoveredApp(
              displayName: WindowsPaths.basenameWithoutExtension(name).trim(),
              kind: TileKind.emulated,
              target: LaunchTarget(
                platform: AppPlatform.windows,
                kind: LaunchTargetKind.windowsEmulated,
                value: emulator,
                romPath: romPath,
                argsTemplate: '{rom}',
              ),
            ),
          );
          continue;
        }
      }
      if (await _io.directoryExists(full)) {
        await _walk(full, byRom, emulator);
      }
    }
  }
}
