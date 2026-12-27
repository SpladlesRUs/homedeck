/// M97 optional RetroAchievements sign-in: credentials, cached progress
/// and the Settings / Trophies / game detail model.
///
/// Off by default. While signed out the service makes no request, reads no
/// cache and changes nothing outside the Settings row: every entry point
/// returns before touching the client. Signed in, it reads as little as it
/// can: the profile once at sign-in, each console's hash list at most once
/// a week (only consoles the user has ROMs for), and the completion
/// progress plus recent unlocks at most every 10 minutes, only when the
/// Trophies tab or a ROM game's detail page asks. Everything runs off the
/// UI thread (hashing in an isolate, requests as async IO) and never waits
/// on or blocks a launch. Sign-out deletes the saved credential and every
/// cached RetroAchievements file and value.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:homedeck/core/models/app_record.dart';
import 'package:homedeck/core/models/launch_target.dart';
import 'package:homedeck/core/off_thread.dart';
import 'package:homedeck/core/retro_achievements.dart';
import 'package:homedeck/core/retro_hash.dart';
import 'package:homedeck/core/scan_trace.dart';
import 'package:homedeck/core/steam_achievements.dart';
import 'package:homedeck/platform/retro_credentials.dart';
import 'package:path/path.dart' as p;

/// How long a console's hash list is reused before it is read again.
const Duration kRetroHashListMaxAge = Duration(days: 7);

/// How long completion progress and recent unlocks are reused.
const Duration kRetroProgressMaxAge = Duration(minutes: 10);

/// Description under the Settings "RetroAchievements" heading (the same
/// signed in or out, so signing in never changes the row's height).
const String kRetroSettingsHint =
    'Optional, off by default. Shows RetroAchievements progress for ROM '
    'games. Needs a network connection while signed in; HomeDeck works '
    'offline without it.';

/// Where a ROM game stands on RetroAchievements.
enum RetroGameState {
  /// Not a ROM HomeDeck can hash (disc image, archive, other console).
  unsupported,

  /// Hash or progress not read yet.
  loading,

  /// RetroAchievements has no game for this ROM's hash.
  noMatch,

  /// Matched: [RetroGameProgress.awarded] of [RetroGameProgress.total].
  ready,

  /// Not read, and the last attempt failed (offline, rate limited, ...).
  unavailable,
}

@immutable
class RetroGameProgress {
  const RetroGameProgress(
    this.state, {
    this.gameId,
    this.title,
    this.awarded = 0,
    this.total = 0,
    this.lastUnlock,
    this.stale = false,
  });

  final RetroGameState state;
  final int? gameId;
  final String? title;
  final int awarded;
  final int total;
  final DateTime? lastUnlock;

  /// Shown from the cache after a failed refresh.
  final bool stale;

  int get percent => total == 0 ? 0 : (awarded * 100 / total).round();
}

/// The game detail line for [progress] (null hides it).
String? retroDetailLine(RetroGameProgress progress) => switch (progress.state) {
  RetroGameState.unsupported => null,
  RetroGameState.loading => 'Reading progress…',
  RetroGameState.noMatch => 'No RetroAchievements set for this ROM',
  RetroGameState.unavailable =>
    'Offline: progress will show when RetroAchievements can be reached',
  RetroGameState.ready =>
    '${progress.awarded} / ${progress.total} unlocked  ·  '
        '${progress.percent}%${progress.stale ? '  ·  saved' : ''}',
};

/// ROM path of [app], or null when it is not a ROM tile.
String? retroRomPathOf(AppRecord app) {
  for (final target in app.targets.values) {
    if (target.kind == LaunchTargetKind.windowsEmulated) {
      final rom = target.romPath?.trim();
      if (rom != null && rom.isNotEmpty) {
        return rom;
      }
    }
  }
  return null;
}

class RetroService extends ChangeNotifier {
  RetroService({
    required RetroCredentialStore store,
    RetroClient? client,
    this.cacheDirectory,
    OffThreadRunner? offThread,
    DateTime Function()? clock,
  }) : _store = store,
       client = client ?? RetroClient(),
       _offThread = offThread ?? runInline,
       _clock = clock ?? DateTime.now;

  /// Production: Credential Manager, dart:io, `<support>/retroachievements`
  /// (set by `main` in [defaultCacheDirectory]), hashing in an isolate.
  /// `HOMEDECK_RA_BASE_URL` may point the client at a loopback fake (CI /
  /// device smoke). Under `flutter test` the store is in memory and the
  /// transport refuses every request.
  static RetroService Function() create = _createDefault;

  /// `<support>/retroachievements`, set by `main`.
  static String? defaultCacheDirectory;

  static RetroService _createDefault() {
    final testing = Platform.environment.containsKey('FLUTTER_TEST');
    final windows = Platform.isWindows && !testing;
    return RetroService(
      store: windows
          ? WindowsRetroCredentialStore()
          : MemoryRetroCredentialStore(),
      client: RetroClient(
        transport: windows
            ? IoRetroTransport()
            : const NoNetworkRetroTransport(),
        origin: retroLoopbackOrigin(
          Platform.environment['HOMEDECK_RA_BASE_URL'],
        ),
      ),
      cacheDirectory: windows ? defaultCacheDirectory : null,
      offThread: windows ? runInIsolate : runInline,
    );
  }

  final RetroCredentialStore _store;
  final RetroClient client;

  /// Cached RetroAchievements data (hash lists, progress, ROM hashes);
  /// deleted on sign-out. Null keeps the cache in memory only.
  final String? cacheDirectory;
  final OffThreadRunner _offThread;
  final DateTime Function() _clock;

  RetroCredentials? _credentials;
  bool _loaded = false;
  bool _busy = false;
  bool _disposed = false;
  int _generation = 0;

  /// `ok`, `none` or a [RetroFailure.code]; also `store_failed`,
  /// `wipe_failed` (sign-out could not delete something).
  String _last = 'none';

  final Map<String, RetroRomHash> _romHashes = {};
  final Set<String> _checkedThisRun = {};
  final Map<int, Map<String, RetroGame>> _hashIndex = {};
  final Map<int, DateTime> _hashFetched = {};
  Map<int, RetroCompletion> _completion = {};
  List<RetroUnlock> _recent = const [];
  DateTime? _progressFetched;
  bool _diskLoaded = false;
  bool _refreshing = false;
  List<AppRecord>? _queued;
  bool _lastRefreshFailed = false;

  /// The saved sign-in has been read.
  bool get loaded => _loaded;
  bool get signedIn => _credentials != null;

  /// For the Settings row only (never traced, logged or put in a UIA Name).
  String? get userName => _credentials?.user;

  /// A sign-in check is running.
  bool get busy => _busy;

  /// A refresh is running.
  bool get refreshing => _refreshing;
  String get last => _last;

  /// Requests made this run.
  int get requests => client.requestCount;

  /// `retro-state` Name: no user name or key, ever.
  String status({String sheet = 'closed', String extra = ''}) {
    final matched = _romHashes.values
        .where((h) => h.md5 != null && _gameForHash(h.md5!) != null)
        .length;
    return 'signed_in=${signedIn ? 'yes' : 'no'} '
        'busy=${_busy || _refreshing ? 'yes' : 'no'} '
        'requests=$requests last=$_last matched=$matched '
        'sheet=$sheet${extra.isEmpty ? '' : ' $extra'}';
  }

  void _notify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  /// Reads the saved sign-in (Credential Manager; no network).
  Future<void> load() async {
    if (_loaded) {
      return;
    }
    RetroCredentials? saved;
    try {
      saved = await _store.read();
    } catch (_) {
      saved = null;
    }
    if (_disposed) {
      return;
    }
    _loaded = true;
    _credentials ??= saved;
    _notify();
  }

  /// Checks [user] / [apiKey] with RetroAchievements (one profile read)
  /// and saves them. Null on success, else the message to show.
  Future<String?> signIn(String user, String apiKey) async {
    final name = user.trim();
    final key = apiKey.trim();
    if (!isRetroUserName(name)) {
      return 'Enter your RetroAchievements user name (letters and digits).';
    }
    if (!isRetroApiKey(key)) {
      return 'Enter the Web API key from your RetroAchievements settings '
          '(32 letters and digits).';
    }
    if (_busy) {
      return null;
    }
    _busy = true;
    final generation = ++_generation;
    _notify();
    try {
      client.resetBackoff();
      final RetroProfile profile;
      try {
        profile = await client.profile(
          RetroCredentials(user: name, apiKey: key),
        );
      } on RetroFailure catch (failure) {
        _last = failure.code;
        ScanTrace.write('retro_signin result=${failure.code}');
        return failure.message;
      }
      if (generation != _generation || _disposed) {
        return null;
      }
      final credentials = RetroCredentials(
        user: profile.user,
        apiKey: key,
        ulid: profile.ulid,
      );
      try {
        await _store.write(credentials);
      } catch (_) {
        _last = 'store_failed';
        ScanTrace.write('retro_signin result=store_failed');
        return 'HomeDeck could not save the sign-in in Windows Credential '
            'Manager.';
      }
      // A different account must not see the previous one's cache.
      await _wipeCache();
      _credentials = credentials;
      _last = 'ok';
      ScanTrace.write('retro_signin result=ok');
      return null;
    } finally {
      _busy = false;
      _notify();
    }
  }

  /// Deletes the saved credential and every cached RetroAchievements value
  /// and file. True when both deletions succeeded.
  Future<bool> signOut() async {
    _generation++;
    _credentials = null;
    _busy = false;
    _queued = null;
    client.resetBackoff();
    var ok = true;
    final saving = _saving;
    if (saving != null) {
      try {
        await saving;
      } catch (_) {
        // Wiped below either way.
      }
    }
    try {
      await _store.remove();
    } catch (_) {
      ok = false;
      _last = 'store_failed';
    }
    if (!await _wipeCache()) {
      ok = false;
      _last = 'wipe_failed';
    }
    if (ok) {
      _last = 'signed_out';
    }
    ScanTrace.write('retro_signout ok=$ok');
    _notify();
    return ok;
  }

  Future<bool> _wipeCache() async {
    _romHashes.clear();
    _checkedThisRun.clear();
    _hashIndex.clear();
    _hashFetched.clear();
    _completion = {};
    _recent = const [];
    _progressFetched = null;
    _diskLoaded = false;
    _lastRefreshFailed = false;
    final dir = cacheDirectory;
    if (dir == null) {
      return true;
    }
    try {
      final directory = Directory(dir);
      if (await directory.exists()) {
        await directory.delete(recursive: true);
      }
      return !await directory.exists();
    } catch (_) {
      return false;
    }
  }

  RetroGame? _gameForHash(String md5) {
    for (final index in _hashIndex.values) {
      final game = index[md5];
      if (game != null) {
        return game;
      }
    }
    return null;
  }

  /// Progress for [app]. Signed out: always [RetroGameState.unsupported]
  /// (nothing is shown).
  RetroGameProgress progressFor(AppRecord app) {
    if (!signedIn) {
      return const RetroGameProgress(RetroGameState.unsupported);
    }
    final path = retroRomPathOf(app);
    final console = path == null ? null : retroConsoleForPath(path);
    if (path == null || console == null) {
      return const RetroGameProgress(RetroGameState.unsupported);
    }
    final hash = _romHashes[path];
    if (hash == null) {
      return RetroGameProgress(
        _lastRefreshFailed && !_refreshing
            ? RetroGameState.unavailable
            : RetroGameState.loading,
      );
    }
    final md5 = hash.md5;
    if (md5 == null) {
      return const RetroGameProgress(RetroGameState.noMatch);
    }
    final index = _hashIndex[console];
    if (index == null) {
      return RetroGameProgress(
        _lastRefreshFailed && !_refreshing
            ? RetroGameState.unavailable
            : RetroGameState.loading,
      );
    }
    final game = index[md5];
    if (game == null) {
      return const RetroGameProgress(RetroGameState.noMatch);
    }
    if (_progressFetched == null) {
      return RetroGameProgress(
        _lastRefreshFailed && !_refreshing
            ? RetroGameState.unavailable
            : RetroGameState.loading,
        gameId: game.id,
        title: game.title,
      );
    }
    final done = _completion[game.id];
    return RetroGameProgress(
      RetroGameState.ready,
      gameId: game.id,
      title: game.title,
      awarded: done?.awarded ?? 0,
      total: done == null || done.total == 0 ? game.achievements : done.total,
      lastUnlock: done?.lastUnlock,
      stale: _lastRefreshFailed,
    );
  }

  /// Trophies tab rows for matched ROM games (`ra:<game id>`), with that
  /// game's recent unlocks. Empty while signed out.
  List<AchievementsGameRow> trophyRows(Iterable<AppRecord> apps) {
    if (!signedIn) {
      return const [];
    }
    final rows = <AchievementsGameRow>[];
    final seen = <int>{};
    for (final app in apps) {
      final progress = progressFor(app);
      final id = progress.gameId;
      if (progress.state != RetroGameState.ready ||
          id == null ||
          progress.total == 0 ||
          !seen.add(id)) {
        continue;
      }
      final items = <Achievement>[
        for (final unlock in _recent)
          if (unlock.gameId == id)
            Achievement(
              id: 'ra-${unlock.achievementId}',
              name: unlock.title,
              description: unlock.description,
              hidden: false,
              unlocked: true,
              unlockedAt: unlock.at.toLocal(),
            ),
      ];
      rows.add((
        app: app,
        appId: 'ra:$id',
        data: GameAchievements(
          appId: 'ra:$id',
          items: items,
          lastPlayed: progress.lastUnlock?.toLocal(),
          unlockedCount: progress.awarded,
          totalCount: progress.total,
          sourceLabel: 'RetroAchievements',
        ),
      ));
    }
    return rows;
  }

  /// Reads what [apps]' ROM games need, if signed in. Never blocks: the
  /// work runs in the background and [notifyListeners] reports it. Calls
  /// while one runs are merged and run once it finishes.
  void refresh(Iterable<AppRecord> apps, {bool force = false}) {
    if (!signedIn) {
      // M97: signed out means no request, no cache read, no hashing.
      return;
    }
    final list = apps.toList(growable: false);
    if (_refreshing) {
      // Merged: a detail page's one game never drops the tab's list.
      _queued = [...?_queued, ...list];
      return;
    }
    unawaited(_refresh(list, force: force));
  }

  Future<void> _refresh(List<AppRecord> apps, {required bool force}) async {
    final credentials = _credentials;
    if (credentials == null) {
      return;
    }
    final generation = _generation;
    bool current() =>
        !_disposed && generation == _generation && _credentials != null;
    _refreshing = true;
    _notify();
    var failed = false;
    try {
      final files = <RetroRomFile>[];
      final seenPaths = <String>{};
      for (final app in apps) {
        final path = retroRomPathOf(app);
        final console = path == null ? null : retroConsoleForPath(path);
        if (path != null && console != null && seenPaths.add(path)) {
          files.add((path: path, console: console));
        }
      }
      if (files.isEmpty) {
        return;
      }
      if (!_diskLoaded) {
        await _loadDisk();
        if (!current()) {
          return;
        }
      }
      // Files checked this run are not stat'ed again unless forced (a
      // Trophies visit with nothing new spawns no isolate).
      final pending = force
          ? files
          : [
              for (final file in files)
                if (!_checkedThisRun.contains(file.path)) file,
            ];
      if (pending.isNotEmpty) {
        final hashes = await _hashOffThread(
          _offThread,
          pending,
          Map<String, RetroRomHash>.of(_romHashes),
        );
        if (!current()) {
          return;
        }
        _romHashes.addAll(hashes);
        _checkedThisRun.addAll(pending.map((f) => f.path));
      }
      final hashes = {
        for (final file in files) file.path: ?_romHashes[file.path],
      };
      final now = _clock();
      final consoles = <int>{
        for (final file in files)
          if (hashes[file.path]?.md5 != null) file.console,
      }.toList()..sort();
      for (final console in consoles) {
        final fetched = _hashFetched[console];
        if (_hashIndex.containsKey(console) &&
            fetched != null &&
            now.difference(fetched) < kRetroHashListMaxAge) {
          continue;
        }
        try {
          final index = await client.hashIndex(credentials, console);
          if (!current()) {
            return;
          }
          _hashIndex[console] = index;
          _hashFetched[console] = _clock();
          _last = 'ok';
        } on RetroFailure catch (failure) {
          if (!current()) {
            return;
          }
          _noteFailure(failure);
          failed = true;
          break;
        }
      }
      final anyMatch = _romHashes.values.any(
        (h) => h.md5 != null && _gameForHash(h.md5!) != null,
      );
      final fetched = _progressFetched;
      final fresh =
          fetched != null && now.difference(fetched) < kRetroProgressMaxAge;
      if (!failed && anyMatch && (force || !fresh)) {
        try {
          final completion = await client.completion(credentials);
          if (!current()) {
            return;
          }
          final recent = await client.recent(credentials);
          if (!current()) {
            return;
          }
          _completion = completion;
          _recent = recent;
          _progressFetched = _clock();
          _last = 'ok';
        } on RetroFailure catch (failure) {
          if (!current()) {
            return;
          }
          _noteFailure(failure);
          failed = true;
        }
      }
      if (current() && _saving == null) {
        await _saveDisk();
      }
    } catch (_) {
      // Hashing / cache IO failed: report it like a failed read, never as
      // an unhandled error.
      failed = true;
      ScanTrace.write('retro_refresh failed=error');
    } finally {
      _refreshing = false;
      if (generation == _generation) {
        _lastRefreshFailed = failed;
      }
      final queued = _queued;
      _queued = null;
      _notify();
      if (queued != null && signedIn && !_disposed) {
        unawaited(_refresh(queued, force: false));
      }
    }
  }

  void _noteFailure(RetroFailure failure) {
    _last = failure.code;
    ScanTrace.write(
      'retro_refresh failed=${failure.code} backoff=${failure.backoff}',
    );
  }

  /// Reads the cache files (off the UI isolate). A missing or corrupt
  /// file is an empty cache.
  Future<void> _loadDisk() async {
    _diskLoaded = true;
    final dir = cacheDirectory;
    if (dir == null) {
      return;
    }
    final generation = _generation;
    final data = await _readOffThread(_offThread, dir);
    if (generation != _generation || _disposed) {
      return;
    }
    _romHashes.addAll(data.romHashes);
    data.hashIndex.forEach((console, index) {
      _hashIndex.putIfAbsent(console, () => index);
    });
    data.hashFetched.forEach((console, at) {
      _hashFetched.putIfAbsent(console, () => at);
    });
    if (_progressFetched == null && data.progressFetched != null) {
      _completion = data.completion;
      _recent = data.recent;
      _progressFetched = data.progressFetched;
    }
  }

  Future<void> _saveDisk() async {
    final dir = cacheDirectory;
    if (dir == null) {
      return;
    }
    final snapshot = _CacheData(
      romHashes: Map.of(_romHashes),
      hashIndex: Map.of(_hashIndex),
      hashFetched: Map.of(_hashFetched),
      completion: Map.of(_completion),
      recent: List.of(_recent),
      progressFetched: _progressFetched,
    );
    final write = _writeOffThread(_offThread, dir, snapshot);
    _saving = write;
    try {
      await write;
    } catch (_) {
      // A cache write failure only costs a later re-read.
    } finally {
      if (identical(_saving, write)) {
        _saving = null;
      }
    }
  }

  /// A cache write in flight; sign-out waits for it before deleting the
  /// folder, so the folder cannot come back after the wipe.
  Future<void>? _saving;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

// Off-thread entry points are top-level so each closure captures only its
// sendable arguments (a closure made inside a RetroService method would
// carry the service, its listeners and the widget tree into the isolate
// message and fail).
Future<Map<String, RetroRomHash>> _hashOffThread(
  OffThreadRunner run,
  List<RetroRomFile> files,
  Map<String, RetroRomHash> known,
) => run(() => retroHashFilesSync(files, known: known));

Future<_CacheData> _readOffThread(OffThreadRunner run, String dir) =>
    run(() => _readCacheSync(dir));

Future<void> _writeOffThread(
  OffThreadRunner run,
  String dir,
  _CacheData data,
) => run(() => _writeCacheSync(dir, data));

/// Parsed values only: no response body, user name or key is ever written.
class _CacheData {
  const _CacheData({
    required this.romHashes,
    required this.hashIndex,
    required this.hashFetched,
    required this.completion,
    required this.recent,
    required this.progressFetched,
  });

  final Map<String, RetroRomHash> romHashes;
  final Map<int, Map<String, RetroGame>> hashIndex;
  final Map<int, DateTime> hashFetched;
  final Map<int, RetroCompletion> completion;
  final List<RetroUnlock> recent;
  final DateTime? progressFetched;

  static const empty = _CacheData(
    romHashes: {},
    hashIndex: {},
    hashFetched: {},
    completion: {},
    recent: [],
    progressFetched: null,
  );
}

Object? _readJson(String path) {
  final file = File(path);
  if (!file.existsSync()) {
    return null;
  }
  try {
    return jsonDecode(file.readAsStringSync());
  } catch (_) {
    return null;
  }
}

_CacheData _readCacheSync(String dir) {
  if (!Directory(dir).existsSync()) {
    return _CacheData.empty;
  }
  final romHashes = <String, RetroRomHash>{};
  final roms = _readJson(p.join(dir, 'rom_hashes.json'));
  if (roms is Map) {
    roms.forEach((path, value) {
      if (path is String && value is List && value.length == 3) {
        final md5 = value[0];
        final size = value[1];
        final modified = value[2];
        if ((md5 == null || md5 is String) && size is int && modified is int) {
          romHashes[path] = (
            md5: md5 as String?,
            size: size,
            modifiedMs: modified,
          );
        }
      }
    });
  }
  final hashIndex = <int, Map<String, RetroGame>>{};
  final hashFetched = <int, DateTime>{};
  for (final entity in Directory(dir).listSync()) {
    final name = p.basename(entity.path);
    final match = RegExp(r'^hashes_(\d+)\.json$').firstMatch(name);
    if (match == null) {
      continue;
    }
    final console = int.parse(match.group(1)!);
    final json = _readJson(entity.path);
    if (json is! Map) {
      continue;
    }
    final fetched = DateTime.tryParse('${json['fetched']}');
    final games = json['games'];
    if (fetched == null || games is! Map) {
      continue;
    }
    final index = <String, RetroGame>{};
    final byId = <int, RetroGame>{};
    games.forEach((md5, value) {
      if (md5 is String && value is List && value.length == 3) {
        final id = value[0];
        final title = value[1];
        final count = value[2];
        if (id is int && title is String && count is int) {
          index[md5] = byId.putIfAbsent(
            id,
            () => RetroGame(
              id: id,
              title: title,
              console: console,
              achievements: count,
            ),
          );
        }
      }
    });
    hashIndex[console] = index;
    hashFetched[console] = fetched;
  }
  final completion = <int, RetroCompletion>{};
  final recent = <RetroUnlock>[];
  DateTime? progressFetched;
  final progress = _readJson(p.join(dir, 'progress.json'));
  if (progress is Map) {
    progressFetched = DateTime.tryParse('${progress['fetched']}');
    final games = progress['games'];
    if (games is List) {
      for (final row in games) {
        if (row is List && row.length == 5) {
          final id = row[0];
          final title = row[1];
          final awarded = row[2];
          final total = row[3];
          final last = row[4];
          if (id is int && title is String && awarded is int && total is int) {
            completion[id] = RetroCompletion(
              gameId: id,
              title: title,
              awarded: awarded,
              total: total,
              lastUnlock: last is String ? DateTime.tryParse(last) : null,
            );
          }
        }
      }
    }
    final unlocks = progress['recent'];
    if (unlocks is List) {
      for (final row in unlocks) {
        if (row is List && row.length == 7) {
          final at = row[5] is String ? DateTime.tryParse(row[5]) : null;
          if (row[0] is int &&
              row[1] is int &&
              row[2] is String &&
              row[3] is String &&
              row[4] is int &&
              at != null) {
            recent.add(
              RetroUnlock(
                achievementId: row[0] as int,
                gameId: row[1] as int,
                title: row[2] as String,
                description: row[3] as String,
                points: row[4] as int,
                at: at,
                hardcore: row[6] == true,
              ),
            );
          }
        }
      }
    }
  }
  return _CacheData(
    romHashes: romHashes,
    hashIndex: hashIndex,
    hashFetched: hashFetched,
    completion: completion,
    recent: recent,
    progressFetched: progressFetched,
  );
}

void _writeAtomic(String path, String text) {
  final temp = File('$path.tmp');
  temp.writeAsStringSync(text, flush: true);
  temp.renameSync(path);
}

void _writeCacheSync(String dir, _CacheData data) {
  Directory(dir).createSync(recursive: true);
  _writeAtomic(
    p.join(dir, 'rom_hashes.json'),
    jsonEncode({
      for (final entry in data.romHashes.entries)
        entry.key: [entry.value.md5, entry.value.size, entry.value.modifiedMs],
    }),
  );
  for (final entry in data.hashIndex.entries) {
    final fetched = data.hashFetched[entry.key];
    if (fetched == null) {
      continue;
    }
    _writeAtomic(
      p.join(dir, 'hashes_${entry.key}.json'),
      jsonEncode({
        'fetched': fetched.toUtc().toIso8601String(),
        'games': {
          for (final game in entry.value.entries)
            game.key: [
              game.value.id,
              game.value.title,
              game.value.achievements,
            ],
        },
      }),
    );
  }
  final fetched = data.progressFetched;
  if (fetched != null) {
    _writeAtomic(
      p.join(dir, 'progress.json'),
      jsonEncode({
        'fetched': fetched.toUtc().toIso8601String(),
        'games': [
          for (final game in data.completion.values)
            [
              game.gameId,
              game.title,
              game.awarded,
              game.total,
              game.lastUnlock?.toUtc().toIso8601String(),
            ],
        ],
        'recent': [
          for (final unlock in data.recent)
            [
              unlock.achievementId,
              unlock.gameId,
              unlock.title,
              unlock.description,
              unlock.points,
              unlock.at.toUtc().toIso8601String(),
              unlock.hardcore,
            ],
        ],
      }),
    );
  }
}
