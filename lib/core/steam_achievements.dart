import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:homedeck/core/achievement_notify.dart';
import 'package:homedeck/core/game_art.dart';
import 'package:homedeck/core/models/app_record.dart';
import 'package:homedeck/core/off_thread.dart';
import 'package:homedeck/core/scan_trace.dart';
import 'package:homedeck/platform/steam_library.dart';
import 'package:homedeck/platform/store_fixtures.dart';
import 'package:path/path.dart' as p;

// M78: real Steam achievements, read offline from the local Steam install.
//
// Steam keeps, per game the signed-in user has run:
// - `appcache/stats/UserGameStatsSchema_<appid>.bin`: the achievement
//   schema (api name, display name / description per language, hidden flag,
//   icon file names), binary KeyValues.
// - `appcache/stats/UserGameStats_<accountid>_<appid>.bin`: that account's
//   unlock bits and unlock times, binary KeyValues.
// - `appcache/librarycache/<appid>/<icon>` (when Steam has cached it): the
//   achievement icon named in the schema.
// No network and no API key. Nothing is written.

/// Binary KeyValues value types (Valve `KeyValues::types_t`).
const int _kvNone = 0x00; // nested map
const int _kvString = 0x01;
const int _kvInt32 = 0x02;
const int _kvFloat32 = 0x03;
const int _kvPointer = 0x04;
const int _kvWideString = 0x05;
const int _kvColor = 0x06;
const int _kvUint64 = 0x07;
const int _kvEnd = 0x08;
const int _kvInt64 = 0x0A;
const int _kvEndAlt = 0x0B;

/// Parses Valve binary KeyValues ([bytes]) into nested string-keyed maps.
/// Values are [String], [int], [double] or `Map<String, Object?>`.
/// Throws [FormatException] on truncated or unknown data.
Map<String, Object?> parseBinaryKeyValues(Uint8List bytes) {
  final data = ByteData.sublistView(bytes);
  var offset = 0;

  int byte() {
    if (offset >= bytes.length) {
      throw const FormatException('binary KeyValues: truncated');
    }
    return bytes[offset++];
  }

  String cString() {
    final start = offset;
    while (offset < bytes.length && bytes[offset] != 0) {
      offset++;
    }
    if (offset >= bytes.length) {
      throw const FormatException('binary KeyValues: unterminated string');
    }
    final value = utf8.decode(
      bytes.sublist(start, offset),
      allowMalformed: true,
    );
    offset++; // NUL
    return value;
  }

  void need(int count) {
    if (offset + count > bytes.length) {
      throw const FormatException('binary KeyValues: truncated value');
    }
  }

  Map<String, Object?> readMap(int depth, {required bool topLevel}) {
    if (depth > 32) {
      throw const FormatException('binary KeyValues: nested too deep');
    }
    final map = <String, Object?>{};
    while (true) {
      if (topLevel && offset >= bytes.length) {
        return map;
      }
      final type = byte();
      if (type == _kvEnd || type == _kvEndAlt) {
        return map;
      }
      final key = cString();
      switch (type) {
        case _kvNone:
          map[key] = readMap(depth + 1, topLevel: false);
        case _kvString:
          map[key] = cString();
        case _kvInt32 || _kvPointer || _kvColor:
          need(4);
          map[key] = data.getInt32(offset, Endian.little);
          offset += 4;
        case _kvFloat32:
          need(4);
          map[key] = data.getFloat32(offset, Endian.little);
          offset += 4;
        case _kvUint64 || _kvInt64:
          need(8);
          map[key] = data.getInt64(offset, Endian.little);
          offset += 8;
        case _kvWideString:
          // UTF-16LE, NUL-terminated (never seen in stats caches).
          final units = <int>[];
          while (true) {
            need(2);
            final unit = data.getUint16(offset, Endian.little);
            offset += 2;
            if (unit == 0) {
              break;
            }
            units.add(unit);
          }
          map[key] = String.fromCharCodes(units);
        default:
          throw FormatException('binary KeyValues: unknown type $type');
      }
    }
  }

  return readMap(0, topLevel: true);
}

/// One achievement in a game's schema.
@immutable
class SteamAchievementDef {
  const SteamAchievementDef({
    required this.apiName,
    required this.statId,
    required this.bit,
    required this.name,
    required this.description,
    required this.hidden,
    this.icon,
    this.iconGray,
  });

  final String apiName;
  final String statId;
  final int bit;
  final String name;
  final String description;
  final bool hidden;

  /// Icon file names from the schema (e.g. `<sha1>.jpg`), not paths.
  final String? icon;
  final String? iconGray;
}

/// The unlocks one account has for one game.
@immutable
class SteamAchievementProgress {
  const SteamAchievementProgress(this.bits, this.times);

  static const empty = SteamAchievementProgress({}, {});

  /// Stat id → unlock bitfield.
  final Map<String, int> bits;

  /// `<statId>/<bit>` → unlock unix seconds.
  final Map<String, int> times;

  bool unlocked(String statId, int bit) =>
      ((bits[statId] ?? 0) >> bit) & 1 == 1;

  DateTime? unlockedAt(String statId, int bit) {
    final seconds = times['$statId/$bit'];
    if (seconds == null || seconds <= 0) {
      return null;
    }
    return DateTime.fromMillisecondsSinceEpoch(seconds * 1000, isUtc: true);
  }
}

Object? _ci(Map<String, Object?>? map, String key) {
  if (map == null) {
    return null;
  }
  final direct = map[key];
  if (direct != null) {
    return direct;
  }
  final lower = key.toLowerCase();
  for (final entry in map.entries) {
    if (entry.key.toLowerCase() == lower) {
      return entry.value;
    }
  }
  return null;
}

Map<String, Object?>? _map(Object? value) =>
    value is Map<String, Object?> ? value : null;

int? _int(Object? value) => switch (value) {
  final int v => v,
  final double v => v.toInt(),
  final String v => int.tryParse(v.trim()),
  _ => null,
};

/// Localised display string: [language], then English, then the first
/// non-token value. Plain strings are returned as they are.
String _localized(Object? value, String language) {
  if (value is String) {
    return value;
  }
  final map = _map(value);
  if (map == null) {
    return '';
  }
  for (final key in [language, 'english']) {
    final text = _ci(map, key);
    if (text is String && text.trim().isNotEmpty) {
      return text;
    }
  }
  for (final entry in map.entries) {
    if (entry.key.toLowerCase() != 'token' &&
        entry.value is String &&
        (entry.value as String).trim().isNotEmpty) {
      return entry.value as String;
    }
  }
  return '';
}

/// Achievement definitions from a parsed `UserGameStatsSchema_<appid>.bin`,
/// in schema order. Stats that are not achievement bitfields are skipped.
List<SteamAchievementDef> parseAchievementSchema(
  Map<String, Object?> tree, {
  String language = 'english',
}) {
  // Top level is `"<appid>" { gamename, version, stats { ... } }`.
  var root = tree;
  if (_ci(root, 'stats') == null && root.length == 1) {
    root = _map(root.values.first) ?? root;
  }
  final stats = _map(_ci(root, 'stats'));
  if (stats == null) {
    return const [];
  }
  final out = <SteamAchievementDef>[];
  for (final statEntry in stats.entries) {
    final stat = _map(statEntry.value);
    final bits = _map(_ci(stat, 'bits'));
    if (stat == null || bits == null) {
      continue;
    }
    final type = _ci(stat, 'type');
    final typeInt = _int(type) ?? _int(_ci(stat, 'type_int'));
    final typeName = type is String ? type.toUpperCase() : '';
    final isAchievements =
        typeInt == 4 ||
        typeInt == 5 ||
        typeName == 'ACHIEVEMENTS' ||
        typeName == 'GROUPACHIEVEMENTS';
    if (!isAchievements) {
      continue;
    }
    final statId = '${_int(_ci(stat, 'id')) ?? statEntry.key}';
    for (final bitEntry in bits.entries) {
      final def = _map(bitEntry.value);
      if (def == null) {
        continue;
      }
      final bit = _int(_ci(def, 'bit')) ?? int.tryParse(bitEntry.key);
      final apiName = _ci(def, 'name');
      if (bit == null || bit < 0 || bit > 31 || apiName is! String) {
        continue;
      }
      final display = _map(_ci(def, 'display'));
      final name = _localized(_ci(display, 'name'), language);
      final hidden = _int(_ci(display, 'hidden')) ?? 0;
      String? file(String key) {
        final value = _ci(display, key);
        return value is String && value.trim().isNotEmpty ? value.trim() : null;
      }

      out.add(
        SteamAchievementDef(
          apiName: apiName,
          statId: statId,
          bit: bit,
          name: name.trim().isEmpty ? apiName : name.trim(),
          description: _localized(_ci(display, 'desc'), language).trim(),
          hidden: hidden != 0,
          icon: file('icon'),
          iconGray: file('icon_gray'),
        ),
      );
    }
  }
  return out;
}

/// Unlock bits and times from a parsed `UserGameStats_<account>_<appid>.bin`
/// (`"cache" { "<statId>" { "data" <bits> "AchievementTimes" { ... } } }`).
SteamAchievementProgress parseAchievementProgress(Map<String, Object?> tree) {
  final cache = _map(_ci(tree, 'cache')) ?? tree;
  final bits = <String, int>{};
  final times = <String, int>{};
  for (final entry in cache.entries) {
    final stat = _map(entry.value);
    if (stat == null || int.tryParse(entry.key) == null) {
      continue;
    }
    final data = _int(_ci(stat, 'data'));
    if (data != null) {
      bits[entry.key] = data & 0xFFFFFFFF;
    }
    final unlockTimes = _map(_ci(stat, 'AchievementTimes'));
    if (unlockTimes == null) {
      continue;
    }
    for (final time in unlockTimes.entries) {
      final bit = int.tryParse(time.key);
      final seconds = _int(time.value);
      if (bit != null && seconds != null && seconds > 0) {
        times['${entry.key}/$bit'] = seconds & 0xFFFFFFFF;
      }
    }
  }
  return SteamAchievementProgress(bits, times);
}

/// One achievement as shown in HomeDeck.
@immutable
class Achievement {
  const Achievement({
    required this.id,
    required this.name,
    required this.description,
    required this.hidden,
    required this.unlocked,
    this.unlockedAt,
    this.iconPath,
  });

  /// Steam api name (e.g. `ACH_WIN_ONE_GAME`).
  final String id;
  final String name;
  final String description;
  final bool hidden;
  final bool unlocked;
  final DateTime? unlockedAt;

  /// Local icon file (colour when unlocked, grey when locked and Steam has
  /// a grey one), or null when Steam has not cached it.
  final String? iconPath;

  /// Locked hidden achievements keep their secret.
  bool get secret => hidden && !unlocked;
  String get shownName => secret ? 'Hidden achievement' : name;
  String get shownDescription =>
      secret ? 'Keep playing to reveal it' : description;
}

/// A Steam game's achievements. [items] is empty when Steam has no schema
/// for the game ("No achievement data").
@immutable
class GameAchievements {
  const GameAchievements({
    required this.appId,
    required this.items,
    this.lastPlayed,
    this.diagnostics = '',
    this.unlockedCount,
    this.totalCount,
    this.sourceLabel,
  });

  /// M97: counts reported by the source when [items] holds only some of
  /// the achievements (RetroAchievements rows carry recent unlocks only).
  final int? unlockedCount;
  final int? totalCount;

  /// M97: shown after the progress on the Trophies tab row (e.g.
  /// `RetroAchievements`); null for Steam.
  final String? sourceLabel;

  /// Where unlock times and icons came from, for the scan trace, e.g.
  /// `times_json=3 times_bin=5 time_diff=3 library_cache=8 icons=0`.
  final String diagnostics;

  final String appId;
  final List<Achievement> items;

  /// Steam's last played time (localconfig.vdf), when known.
  final DateTime? lastPlayed;

  bool get hasData => total > 0;
  int get total => totalCount ?? items.length;
  int get unlocked =>
      unlockedCount ?? items.where((a) => a.unlocked).length;

  /// Rounded to nearest like the Steam client (6 / 34 = 17.6 → 18).
  int get percent => total == 0 ? 0 : (unlocked * 100 / total).round();

  /// Unlocked achievements, newest first (no time sorts last).
  List<Achievement> get recent {
    final list = [
      for (final a in items)
        if (a.unlocked) a,
    ];
    list.sort(_byUnlockDesc);
    return list;
  }

  /// Detail order: unlocks newest first, then locked (visible before
  /// hidden), schema order inside each group.
  List<Achievement> get ordered {
    final locked = [
      for (final a in items)
        if (!a.unlocked && !a.hidden) a,
      for (final a in items)
        if (!a.unlocked && a.hidden) a,
    ];
    return [...recent, ...locked];
  }
}

int _byUnlockDesc(Achievement a, Achievement b) {
  final ta = a.unlockedAt;
  final tb = b.unlockedAt;
  if (ta == null && tb == null) {
    return 0;
  }
  if (ta == null) {
    return 1;
  }
  if (tb == null) {
    return -1;
  }
  return tb.compareTo(ta);
}

/// Steam app id of [app] (`steam://rungameid/<id>`), or null for games from
/// any other store.
String? steamAppIdOf(AppRecord app) {
  for (final target in app.targets.values) {
    final id = steamAppIdFor(target.value);
    if (id != null) {
      return id;
    }
  }
  return null;
}

/// Reads achievements for [appIds] from the Steam install. Blocking IO —
/// run off the UI isolate. Games with no schema map to an empty
/// [GameAchievements]; unreadable or corrupt files count as no data.
/// [roots] null means [SteamLibraryScanner]'s candidates, then the
/// registry's Steam path on Windows.
Map<String, GameAchievements> readSteamAchievementsSync(
  List<String> appIds, {
  List<String>? roots,
  String language = 'english',
}) {
  var steam = _steamRootWithStats(
    roots ?? SteamLibraryScanner.defaultCandidateRoots(),
  );
  if (steam == null &&
      roots == null &&
      Platform.isWindows &&
      !storesFixtureOnly()) {
    final registry = _registrySteamPathSync();
    if (registry != null) {
      steam = _steamRootWithStats([registry]);
    }
  }
  final out = <String, GameAchievements>{};
  if (steam == null) {
    for (final id in appIds) {
      out[id] = GameAchievements(appId: id, items: const []);
    }
    return out;
  }
  final statsDir = p.join(steam, 'appcache', 'stats');
  final userStats = _newestUserStats(statsDir);
  final lastPlayed = _lastPlayedByApp(steam, appIds.toSet());
  for (final id in appIds) {
    final game = _readGame(steam, statsDir, id, userStats[id], language);
    out[id] = GameAchievements(
      appId: id,
      items: game.items,
      lastPlayed: lastPlayed[id],
      diagnostics: game.diagnostics,
    );
  }
  return out;
}

/// Unlock time / image for one achievement from the Steam library cache.
typedef LibraryCacheAchievement = ({int unlockedAt, String? image});

/// Achievements in a Steam library cache file,
/// `userdata/<account>/config/librarycache/<appid>.json` (the data the
/// Steam client's own library page shows). The file is a JSON list of
/// `[key, {data: ...}]` pairs; every object under the `achievements` entry
/// with a `strID` is collected, so the exact nesting (`vecHighlight`,
/// `vecUnachieved`, ...) does not matter. `rtUnlocked` is unix seconds (0 =
/// locked). Returns api name → time / image; empty on any parse problem.
Map<String, LibraryCacheAchievement> parseLibraryCacheAchievements(
  String text,
) {
  final out = <String, LibraryCacheAchievement>{};
  Object? root;
  try {
    root = jsonDecode(text);
  } catch (_) {
    return out;
  }
  void walk(Object? node, int depth) {
    if (depth > 12) {
      return;
    }
    if (node is List) {
      for (final child in node) {
        walk(child, depth + 1);
      }
    } else if (node is Map) {
      final id = node['strID'];
      if (id is String && id.isNotEmpty) {
        final rt = _int(node['rtUnlocked']) ?? 0;
        final image = node['strImage'];
        final prior = out[id];
        if (prior == null || rt > prior.unlockedAt) {
          out[id] = (
            unlockedAt: rt,
            image: image is String && image.isNotEmpty ? image : null,
          );
        }
      }
      for (final child in node.values) {
        walk(child, depth + 1);
      }
    }
  }

  if (root is List) {
    for (final pair in root) {
      if (pair is List && pair.length >= 2 && pair[0] == 'achievements') {
        walk(pair[1], 0);
      }
    }
  } else if (root is Map && root['achievements'] != null) {
    walk(root['achievements'], 0);
  }
  return out;
}

/// Seconds two unlock times may differ before the trace counts a mismatch.
const int _kTimeSlackSeconds = 120;

({List<Achievement> items, String diagnostics}) _readGame(
  String steam,
  String statsDir,
  String appId,
  String? userStatsPath,
  String language,
) {
  final List<SteamAchievementDef> defs;
  try {
    final file = File(p.join(statsDir, 'UserGameStatsSchema_$appId.bin'));
    if (!file.existsSync()) {
      return (items: const <Achievement>[], diagnostics: 'schema=none');
    }
    defs = parseAchievementSchema(
      parseBinaryKeyValues(file.readAsBytesSync()),
      language: language,
    );
  } catch (_) {
    // Corrupt / locked schema: no data, never an error.
    return (items: const <Achievement>[], diagnostics: 'schema=corrupt');
  }
  var progress = SteamAchievementProgress.empty;
  var library = const <String, LibraryCacheAchievement>{};
  if (userStatsPath != null) {
    try {
      progress = parseAchievementProgress(
        parseBinaryKeyValues(File(userStatsPath).readAsBytesSync()),
      );
    } catch (_) {
      // Corrupt stats: show everything locked rather than nothing.
    }
    final account = RegExp(
      r'^UserGameStats_(\d+)_',
      caseSensitive: false,
    ).firstMatch(p.basename(userStatsPath))?.group(1);
    if (account != null) {
      final json = File(
        p.join(
          steam,
          'userdata',
          account,
          'config',
          'librarycache',
          '$appId.json',
        ),
      );
      try {
        if (json.existsSync()) {
          library = parseLibraryCacheAchievements(json.readAsStringSync());
        }
      } catch (_) {
        // Unreadable library cache: the stats file's times stand.
      }
    }
  }
  final icons = _IconFinder(steam, appId);
  var fromJson = 0;
  var fromBin = 0;
  var diff = 0;
  var iconCount = 0;
  final items = <Achievement>[];
  for (final def in defs) {
    final unlocked = progress.unlocked(def.statId, def.bit);
    DateTime? when;
    if (unlocked) {
      // The Steam client shows the library cache's time; the stats file's
      // per-bit time is the fallback (it can differ, Ally @ 8e4d26f).
      final bin = progress.unlockedAt(def.statId, def.bit);
      final rt = library[def.apiName]?.unlockedAt ?? 0;
      if (rt > 0) {
        when = DateTime.fromMillisecondsSinceEpoch(rt * 1000, isUtc: true);
        fromJson++;
        if (bin != null &&
            bin.difference(when).inSeconds.abs() > _kTimeSlackSeconds) {
          diff++;
        }
      } else if (bin != null) {
        when = bin;
        fromBin++;
      }
    }
    final image = library[def.apiName]?.image;
    final imageName = image?.split(RegExp(r'[/\\]')).last;
    final iconPath = unlocked
        ? icons.find(def.icon) ?? icons.find(imageName)
        : icons.find(def.iconGray) ??
              icons.find(def.icon) ??
              icons.find(imageName);
    if (iconPath != null) {
      iconCount++;
    }
    items.add(
      Achievement(
        id: def.apiName,
        name: def.name,
        description: def.description,
        hidden: def.hidden,
        unlocked: unlocked,
        unlockedAt: when,
        iconPath: iconPath,
      ),
    );
  }
  return (
    items: items,
    diagnostics:
        'times_json=$fromJson times_bin=$fromBin time_diff=$diff '
        'library_cache=${library.length} icons=$iconCount',
  );
}

/// Finds a schema icon file name in Steam's local caches. Steam usually
/// does not keep achievement icons on disk (it loads them from its CDN
/// into the web-view cache), so a trophy glyph is the normal fallback.
/// Searched: `appcache/librarycache/<appid>/` and its subfolders (two
/// levels), the flat `appcache/librarycache/`, and `appcache/stats/`.
class _IconFinder {
  _IconFinder(String steam, this.appId)
    : _cache = p.join(steam, 'appcache', 'librarycache'),
      _stats = p.join(steam, 'appcache', 'stats');

  final String appId;
  final String _cache;
  final String _stats;
  Map<String, String>? _appFiles;

  /// Lower-case basename → path for every file under the app's
  /// librarycache folder (two levels deep), listed once.
  Map<String, String> get _files {
    final cached = _appFiles;
    if (cached != null) {
      return cached;
    }
    final out = <String, String>{};
    void list(String dir, int depth) {
      List<FileSystemEntity> entries;
      try {
        entries = Directory(dir).listSync(followLinks: false);
      } catch (_) {
        return;
      }
      for (final entry in entries) {
        if (entry is File) {
          out.putIfAbsent(
            p.basename(entry.path).toLowerCase(),
            () => entry.path,
          );
        } else if (entry is Directory && depth < 2) {
          list(entry.path, depth + 1);
        }
      }
    }

    list(p.join(_cache, appId), 0);
    return _appFiles = out;
  }

  String? find(String? name) {
    if (name == null ||
        name.isEmpty ||
        name.contains('/') ||
        name.contains(r'\') ||
        name.contains('..')) {
      return null;
    }
    final inApp = _files[name.toLowerCase()];
    if (inApp != null) {
      return inApp;
    }
    for (final candidate in [p.join(_cache, name), p.join(_stats, name)]) {
      if (File(candidate).existsSync()) {
        return candidate;
      }
    }
    return null;
  }
}

String? _steamRootWithStats(List<String> roots) {
  final seen = <String>{};
  for (final root in roots) {
    final trimmed = root.trim();
    if (trimmed.isEmpty || !seen.add(trimmed.toLowerCase())) {
      continue;
    }
    try {
      if (Directory(p.join(trimmed, 'appcache', 'stats')).existsSync()) {
        return trimmed;
      }
    } catch (_) {
      // Unreadable candidate; try the next.
    }
  }
  return null;
}

/// App id → newest `UserGameStats_<account>_<appid>.bin` (several accounts
/// may have played on this PC; the most recently written one wins).
Map<String, String> _newestUserStats(String statsDir) {
  final out = <String, String>{};
  final stamps = <String, DateTime>{};
  final pattern = RegExp(
    r'^UserGameStats_(\d+)_(\d+)\.bin$',
    caseSensitive: false,
  );
  List<FileSystemEntity> entries;
  try {
    entries = Directory(statsDir).listSync(followLinks: false);
  } catch (_) {
    return out;
  }
  for (final entry in entries) {
    if (entry is! File) {
      continue;
    }
    final match = pattern.firstMatch(p.basename(entry.path));
    if (match == null) {
      continue;
    }
    final appId = match.group(2)!;
    DateTime stamp;
    try {
      stamp = entry.lastModifiedSync();
    } catch (_) {
      continue;
    }
    final prior = stamps[appId];
    if (prior == null || stamp.isAfter(prior)) {
      stamps[appId] = stamp;
      out[appId] = entry.path;
    }
  }
  return out;
}

/// Newest `LastPlayed` per app across every `userdata/*/config/
/// localconfig.vdf` under [steam].
Map<String, DateTime> _lastPlayedByApp(String steam, Set<String> appIds) {
  final out = <String, DateTime>{};
  List<FileSystemEntity> users;
  try {
    users = Directory(p.join(steam, 'userdata')).listSync(followLinks: false);
  } catch (_) {
    return out;
  }
  for (final user in users) {
    if (user is! Directory) {
      continue;
    }
    final file = File(p.join(user.path, 'config', 'localconfig.vdf'));
    Map<String, Object?>? apps;
    try {
      if (!file.existsSync()) {
        continue;
      }
      Map<String, Object?>? node = parseVdf(file.readAsStringSync());
      node = _map(_ci(node, 'UserLocalConfigStore')) ?? node;
      for (final key in const ['Software', 'Valve', 'Steam', 'apps']) {
        node = _map(_ci(node, key));
      }
      apps = node;
    } catch (_) {
      continue;
    }
    if (apps == null) {
      continue;
    }
    for (final id in appIds) {
      final seconds = _int(_ci(_map(_ci(apps, id)), 'LastPlayed'));
      if (seconds == null || seconds <= 0) {
        continue;
      }
      final time = DateTime.fromMillisecondsSinceEpoch(
        seconds * 1000,
        isUtc: true,
      );
      final prior = out[id];
      if (prior == null || time.isAfter(prior)) {
        out[id] = time;
      }
    }
  }
  return out;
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

/// Loads and caches [GameAchievements] for Steam games (M78).
///
/// [refresh] reads every Steam game in one off-thread batch (Achievements
/// tab open, after a rescan, after a game exits); [request] reads a single
/// game the first time its detail page opens. Results stay in memory for
/// the session; a refresh replaces them. Never runs on the UI isolate.
///
/// M85: with a [snapshotPath], every batch also diffs against the persisted
/// unlock snapshot inside the same off-thread job and hands the result to
/// [onBatch] with the refresh's reason. Single-game reads never touch the
/// snapshot.
class AchievementsLoader extends ChangeNotifier {
  AchievementsLoader({
    OffThreadRunner? offThread,
    List<String>? steamRoots,
    String? snapshotPath,
    String? overlayPath,
    this.onBatch,
  }) : _offThread = offThread ?? defaultOffThread,
       _steamRoots = steamRoots ?? defaultSteamRoots,
       _snapshotPath = snapshotPath ?? defaultSnapshotPath,
       _overlayPath = overlayPath ?? defaultOverlayPath;

  /// M85 `<support>/achievement_snapshot.json`, set by `main`; null (tests,
  /// by default) means no snapshot and no notifications.
  static String? defaultSnapshotPath;

  /// M85 test hook `HOMEDECK_ACHIEVEMENTS_UNLOCKS` (see
  /// [applyUnlockOverlayFile]).
  static String? defaultOverlayPath;

  final String? _snapshotPath;
  final String? _overlayPath;

  /// A batch finished (current generation): its snapshot comparison and
  /// the `why` its [refresh] was asked with.
  void Function(AchievementsBatch batch, String why)? onBatch;

  /// Production default; widget tests swap in [runInline].
  static OffThreadRunner defaultOffThread = runInIsolate;

  /// Steam roots to read, or null for the scanner's candidates plus the
  /// registry. Tests point it at a fixture.
  static List<String>? defaultSteamRoots;

  final OffThreadRunner _offThread;
  final List<String>? _steamRoots;
  final Map<String, GameAchievements> _byAppId = {};
  final Set<String> _single = {};
  bool _disposed = false;
  int _generation = 0;
  bool _busy = false;
  List<String>? _queued;
  String _queuedWhy = 'tab';
  bool _loadedAll = false;

  /// A batch read is running.
  bool get busy => _busy;

  /// A batch read has finished at least once.
  bool get loadedAll => _loadedAll;

  /// Cached data for Steam [appId], or null while it has not been read.
  GameAchievements? forAppId(String appId) => _byAppId[appId];

  /// Cached data for [app], or null (not Steam, or not read yet).
  GameAchievements? forApp(AppRecord app) {
    final id = steamAppIdOf(app);
    return id == null ? null : _byAppId[id];
  }

  /// Re-read every Steam game in [apps] in one batch. A call while a batch
  /// runs is queued (latest wins) and starts when it finishes.
  ///
  /// [why] (`tab`, `rescan`, `resume`, `game_exit`, ...) is passed back to
  /// [onBatch]. A queued refresh keeps a notifying reason over `tab`.
  void refresh(Iterable<AppRecord> apps, {String why = 'tab'}) {
    final ids = <String>{for (final app in apps) ?steamAppIdOf(app)}.toList()
      ..sort();
    if (_busy) {
      if (_queued == null || _queuedWhy == 'tab') {
        _queuedWhy = why;
      }
      _queued = ids;
      return;
    }
    _start(ids, why);
  }

  /// Read [app] once if it is a Steam game with nothing cached yet.
  void request(AppRecord app) {
    final id = steamAppIdOf(app);
    if (id == null || _byAppId.containsKey(id) || _busy || !_single.add(id)) {
      return;
    }
    final generation = _generation;
    ScanTrace.write('achievements_read_start count=1 single=1');
    _read(_offThread, [id], _steamRoots, null, _overlayPath).then(
      (batch) {
        final result = batch.games;
        _single.remove(id);
        if (_disposed || generation != _generation) {
          return;
        }
        _byAppId.addAll(result);
        _traceDone(result);
        notifyListeners();
      },
      onError: (Object _) {
        _single.remove(id);
        if (_disposed || generation != _generation) {
          return;
        }
        _byAppId[id] = GameAchievements(appId: id, items: const []);
        notifyListeners();
      },
    );
  }

  void _start(List<String> ids, String why) {
    _busy = true;
    final generation = ++_generation;
    ScanTrace.write('achievements_read_start count=${ids.length}');
    if (!_disposed) {
      notifyListeners();
    }
    _read(_offThread, ids, _steamRoots, _snapshotPath, _overlayPath).then(
      (batch) => _finish(generation, ids, batch, why),
      onError: (Object _) => _finish(
        generation,
        ids,
        AchievementsBatch(
          games: {
            for (final id in ids)
              id: GameAchievements(appId: id, items: const []),
          },
          saved: false,
        ),
        why,
      ),
    );
  }

  void _finish(
    int generation,
    List<String> ids,
    AchievementsBatch batch,
    String why,
  ) {
    if (_disposed) {
      return;
    }
    _busy = false;
    final result = batch.games;
    if (generation == _generation) {
      _byAppId
        ..removeWhere((id, _) => !ids.contains(id))
        ..addAll(result);
      _loadedAll = true;
      _traceDone(result);
      onBatch?.call(batch, why);
    }
    final queued = _queued;
    _queued = null;
    if (queued != null) {
      final queuedWhy = _queuedWhy;
      _queuedWhy = 'tab';
      _start(queued, queuedWhy);
      return;
    }
    notifyListeners();
  }

  void _traceDone(Map<String, GameAchievements> result) {
    final withData = result.values.where((g) => g.hasData).length;
    ScanTrace.write(
      'achievements_read_done games=${result.length} with_data=$withData',
    );
    for (final game in result.values) {
      if (game.hasData) {
        ScanTrace.write(
          'achievements_game app=${game.appId} unlocked=${game.unlocked} '
          'total=${game.total} ${game.diagnostics}',
        );
      }
    }
  }

  // Static so the isolate closure captures only sendable values.
  static Future<AchievementsBatch> _read(
    OffThreadRunner run,
    List<String> ids,
    List<String>? roots,
    String? snapshotPath,
    String? overlayPath,
  ) => run(
    () => readAchievementsBatchSync(
      ids,
      roots: roots,
      snapshotPath: snapshotPath,
      overlayPath: overlayPath,
    ),
  );

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// One game row on the Achievements tab.
typedef AchievementsGameRow = ({
  AppRecord app,
  String appId,
  GameAchievements data,
});

/// One unlock in the tab's "Recent unlocks" column.
typedef AchievementsRecentRow = ({
  AppRecord app,
  String appId,
  Achievement achievement,
});

/// What the Achievements tab shows: Steam games most recently played first
/// (then by name), and the newest unlocks across them.
@immutable
class AchievementsOverview {
  const AchievementsOverview({required this.games, required this.recent});

  static const empty = AchievementsOverview(games: [], recent: []);

  final List<AchievementsGameRow> games;
  final List<AchievementsRecentRow> recent;
}

/// Builds the tab model from the library and the loaded data. Games not
/// read yet are left out. [lastPlayed] adds HomeDeck's own Recents time.
/// M97: [extraGames] (signed-in RetroAchievements progress for ROM games,
/// app ids `ra:<game id>`) join the Steam rows and the recent unlocks.
AchievementsOverview buildAchievementsOverview(
  Iterable<AppRecord> apps,
  GameAchievements? Function(String appId) dataFor, {
  DateTime? Function(AppRecord app)? lastPlayed,
  int recentLimit = 8,
  List<AchievementsGameRow> extraGames = const [],
}) {
  final games = <AchievementsGameRow>[];
  final seen = <String>{};
  final played = <String, DateTime?>{};
  for (final app in apps) {
    final id = steamAppIdOf(app);
    if (id == null || !seen.add(id)) {
      continue;
    }
    final data = dataFor(id);
    if (data == null) {
      continue;
    }
    games.add((app: app, appId: id, data: data));
    final own = lastPlayed?.call(app);
    final steam = data.lastPlayed;
    played[id] = own == null
        ? steam
        : steam == null || own.isAfter(steam)
        ? own
        : steam;
  }
  for (final row in extraGames) {
    if (!seen.add(row.appId)) {
      continue;
    }
    games.add(row);
    final own = lastPlayed?.call(row.app);
    final theirs = row.data.lastPlayed;
    played[row.appId] = own == null
        ? theirs
        : theirs == null || own.isAfter(theirs)
        ? own
        : theirs;
  }
  games.sort((a, b) {
    final ta = played[a.appId];
    final tb = played[b.appId];
    if (ta != null || tb != null) {
      if (ta == null) {
        return 1;
      }
      if (tb == null) {
        return -1;
      }
      final byTime = tb.compareTo(ta);
      if (byTime != 0) {
        return byTime;
      }
    }
    return a.app.displayName.toLowerCase().compareTo(
      b.app.displayName.toLowerCase(),
    );
  });
  final recent = <AchievementsRecentRow>[
    for (final game in games)
      for (final achievement in game.data.recent)
        (app: game.app, appId: game.appId, achievement: achievement),
  ]..sort((a, b) => _byUnlockDesc(a.achievement, b.achievement));
  return AchievementsOverview(
    games: games,
    recent: recent.take(recentLimit).toList(growable: false),
  );
}

/// `achievements-state` UIA Name, e.g.
/// `tab=open games=2 recent=3 focus=290340 col=games state=ready`.
String achievementsStatus(
  AchievementsOverview overview, {
  required String? focusAppId,
  required bool recentColumn,
  required bool loading,
}) =>
    'tab=open games=${overview.games.length} '
    'recent=${overview.recent.length} focus=${focusAppId ?? 'none'} '
    'col=${recentColumn ? 'recent' : 'games'} '
    'state=${loading ? 'loading' : 'ready'}';

/// `game-achievements-state` UIA Name, e.g.
/// `game=290340 unlocked=3 total=5 state=ready section=open`
/// (state is `loading`, `none` or `ready`).
String gameAchievementsStatus(
  String appId,
  GameAchievements? data, {
  required bool sectionOpen,
}) {
  final state = data == null
      ? 'loading'
      : data.hasData
      ? 'ready'
      : 'none';
  return 'game=$appId unlocked=${data?.unlocked ?? 0} '
      'total=${data?.total ?? 0} state=$state '
      'section=${sectionOpen ? 'open' : 'closed'}';
}
