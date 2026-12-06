import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:homedeck/core/game_art.dart';
import 'package:homedeck/core/models/app_record.dart';
import 'package:homedeck/core/off_thread.dart';
import 'package:homedeck/core/scan_trace.dart';
import 'package:homedeck/platform/steam_library.dart';
import 'package:path/path.dart' as p;

/// Facts for the M68 game detail page that library.json does not hold.
/// Every field is null when unknown.
@immutable
class GameDetailInfo {
  const GameDetailInfo({this.installPath, this.lastPlayed, this.playTime});

  static const empty = GameDetailInfo();

  /// Install folder (Steam `steamapps/common/<installdir>`).
  final String? installPath;

  /// Last time the store saw the game running.
  final DateTime? lastPlayed;

  /// Total play time the store recorded.
  final Duration? playTime;

  @override
  bool operator ==(Object other) =>
      other is GameDetailInfo &&
      other.installPath == installPath &&
      other.lastPlayed == lastPlayed &&
      other.playTime == playTime;

  @override
  int get hashCode => Object.hash(installPath, lastPlayed, playTime);
}

/// Loads [GameDetailInfo] for the game whose detail page is open.
///
/// Only [request] starts work, and the app only calls it when a detail page
/// opens (never on the scan / commit path, never while the library is empty
/// or a scan is busy). Reads run through [offThread]; results are kept in
/// memory for the session.
class GameDetailInfoLoader extends ChangeNotifier {
  GameDetailInfoLoader({OffThreadRunner? offThread, this.steamRoots})
    : _offThread = offThread ?? defaultOffThread;

  /// Production default; widget tests swap in [runInline].
  static OffThreadRunner defaultOffThread = runInIsolate;

  /// Steam roots to search, or null for [SteamLibraryScanner]'s candidates
  /// plus the registry (resolved off-thread).
  final List<String>? steamRoots;

  final OffThreadRunner _offThread;
  final Map<String, GameDetailInfo> _cache = {};
  final Set<String> _loading = {};

  /// Known info for [id], or null while it has not been loaded.
  GameDetailInfo? infoFor(String id) => _cache[id];

  /// Start loading [app]'s info once per session. Games without a store
  /// source resolve immediately to [GameDetailInfo.empty].
  void request(AppRecord app) {
    if (_cache.containsKey(app.id) || !_loading.add(app.id)) {
      return;
    }
    final target = app.targets.values.isEmpty ? null : app.targets.values.first;
    final appId = steamAppIdFor(target?.value);
    if (appId == null) {
      _loading.remove(app.id);
      _cache[app.id] = GameDetailInfo.empty;
      return;
    }
    ScanTrace.write('detail_info_start steam=$appId');
    _loadSteam(_offThread, appId, steamRoots).then(
      (info) => _finish(app.id, info),
      onError: (Object _) => _finish(app.id, GameDetailInfo.empty),
    );
  }

  void _finish(String id, GameDetailInfo info) {
    _loading.remove(id);
    _cache[id] = info;
    ScanTrace.write(
      'detail_info_done install=${info.installPath != null} '
      'last=${info.lastPlayed != null} time=${info.playTime != null}',
    );
    notifyListeners();
  }

  // Static so the isolate closure captures only sendable values.
  static Future<GameDetailInfo> _loadSteam(
    OffThreadRunner run,
    String appId,
    List<String>? roots,
  ) => run(() => readSteamDetailSync(appId, roots: roots));
}

/// Install folder, last played and total play time for Steam [appId].
/// Blocking IO (and a `reg query` when no candidate root has the game) —
/// run off the UI isolate.
GameDetailInfo readSteamDetailSync(String appId, {List<String>? roots}) {
  var info = _readSteamRoots(
    appId,
    roots ?? SteamLibraryScanner.defaultCandidateRoots(),
  );
  if (roots == null &&
      info.installPath == null &&
      info.lastPlayed == null &&
      Platform.isWindows) {
    final registry = _registrySteamPathSync();
    if (registry != null) {
      info = _readSteamRoots(appId, [registry]);
    }
  }
  return info;
}

GameDetailInfo _readSteamRoots(String appId, List<String> roots) {
  String? install;
  DateTime? lastPlayed;
  Duration? playTime;
  final seen = <String>{};
  for (final root in roots) {
    if (root.trim().isEmpty || !seen.add(root.toLowerCase())) {
      continue;
    }
    if (!Directory(root).existsSync()) {
      continue;
    }
    install ??= _installPath(root, appId);
    for (final user in _listDirs(p.join(root, 'userdata'))) {
      final stats = _localConfigStats(
        p.join(user, 'config', 'localconfig.vdf'),
        appId,
      );
      if (stats == null) {
        continue;
      }
      if (stats.lastPlayed != null &&
          (lastPlayed == null || stats.lastPlayed!.isAfter(lastPlayed))) {
        lastPlayed = stats.lastPlayed;
      }
      if (stats.playTime != null &&
          (playTime == null || stats.playTime! > playTime)) {
        playTime = stats.playTime;
      }
    }
  }
  return GameDetailInfo(
    installPath: install,
    lastPlayed: lastPlayed,
    playTime: playTime,
  );
}

/// `<library>/steamapps/common/<installdir>` from the app manifest in
/// [root] or any library listed in its `libraryfolders.vdf`.
String? _installPath(String root, String appId) {
  final libraries = <String>[root];
  final vdf = File(p.join(root, 'steamapps', 'libraryfolders.vdf'));
  if (vdf.existsSync()) {
    try {
      libraries.addAll(parseLibraryFolderPaths(vdf.readAsStringSync()));
    } catch (_) {
      // Unreadable VDF: the root's own manifests still count.
    }
  }
  for (final library in libraries) {
    final steamapps = p.join(library, 'steamapps');
    final manifest = File(p.join(steamapps, 'appmanifest_$appId.acf'));
    if (!manifest.existsSync()) {
      continue;
    }
    try {
      final tree = parseVdf(manifest.readAsStringSync());
      final state = _child(tree, 'AppState') ?? tree;
      final dir = state?['installdir'];
      if (dir is String && dir.trim().isNotEmpty) {
        return p.join(steamapps, 'common', dir.trim());
      }
    } catch (_) {
      // Try the next library.
    }
  }
  return null;
}

/// `LastPlayed` (unix seconds) and `Playtime` (minutes) for [appId] in a
/// `userdata/<user>/config/localconfig.vdf`.
({DateTime? lastPlayed, Duration? playTime})? _localConfigStats(
  String path,
  String appId,
) {
  final file = File(path);
  if (!file.existsSync()) {
    return null;
  }
  Map<String, Object?>? app;
  try {
    var node = parseVdf(file.readAsStringSync());
    node = _child(node, 'UserLocalConfigStore') ?? node;
    for (final key in const ['Software', 'Valve', 'Steam', 'apps']) {
      node = _child(node, key);
    }
    app = _child(node, appId);
  } catch (_) {
    return null;
  }
  if (app == null) {
    return null;
  }
  final last = int.tryParse('${_value(app, 'LastPlayed') ?? ''}');
  final minutes = int.tryParse('${_value(app, 'Playtime') ?? ''}');
  return (
    lastPlayed: last == null || last <= 0
        ? null
        : DateTime.fromMillisecondsSinceEpoch(last * 1000, isUtc: true),
    playTime: minutes == null || minutes <= 0
        ? null
        : Duration(minutes: minutes),
  );
}

/// VDF keys are case-insensitive (`apps` / `Apps`).
Object? _value(Map<String, Object?>? map, String key) {
  if (map == null) {
    return null;
  }
  final lower = key.toLowerCase();
  for (final entry in map.entries) {
    if (entry.key.toLowerCase() == lower) {
      return entry.value;
    }
  }
  return null;
}

Map<String, Object?>? _child(Map<String, Object?>? map, String key) {
  final value = _value(map, key);
  return value is Map<String, Object?> ? value : null;
}

List<String> _listDirs(String path) {
  final dir = Directory(path);
  if (!dir.existsSync()) {
    return const [];
  }
  try {
    return [
      for (final entry in dir.listSync(followLinks: false))
        if (entry is Directory) entry.path,
    ];
  } catch (_) {
    return const [];
  }
}

String? _registrySteamPathSync() {
  const queries = <List<String>>[
    ['query', r'HKCU\Software\Valve\Steam', '/v', 'SteamPath'],
    ['query', r'HKLM\SOFTWARE\WOW6432Node\Valve\Steam', '/v', 'InstallPath'],
  ];
  for (final args in queries) {
    try {
      final result = Process.runSync('reg', args);
      if (result.exitCode != 0) {
        continue;
      }
      final parsed = SteamLibraryScanner.parseRegQuerySteamPath(
        '${result.stdout}',
      );
      if (parsed != null) {
        return parsed;
      }
    } catch (_) {
      // Missing reg.exe / access denied.
    }
  }
  return null;
}
