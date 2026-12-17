import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:homedeck/core/game_art.dart';
import 'package:homedeck/core/off_thread.dart';
import 'package:homedeck/core/scan_trace.dart';
import 'package:homedeck/platform/steam_library.dart';
import 'package:homedeck/platform/store_fixtures.dart';
import 'package:path/path.dart' as p;

/// Per-game art lookups for tiles, the folder hero and the Home backdrop.
///
/// [lookup] never does IO on the caller's isolate: a miss queues the game and
/// returns null (pending), and queued games are resolved in batches via
/// [offThread]. Nothing runs while [active] is false: the app keeps it false
/// while the library is empty or any scan is busy, so art never competes
/// with a scan, its commits, or the empty-rescan chain (M60).
///
/// The first drain of a session does everything in one off-thread hop: find
/// the Steam / GOG roots (registry via `reg query` run synchronously in the
/// worker), read the disk index and resolve the first batch. Results live in
/// memory and in a small JSON index; each game is still re-resolved once per
/// session (stale-while-revalidate).
class GameArtCache extends ChangeNotifier {
  GameArtCache({
    this.indexPath,
    this.customRoot,
    OffThreadRunner offThread = runInline,
    ArtRoots Function()? discoverRoots,
    bool active = true,
  }) : enabled = true,
       _active = active,
       _offThread = offThread,
       _discoverRoots = discoverRoots;

  /// No lookups, no IO: every game shows the placeholder. Default for tests
  /// and hosts without a support directory.
  GameArtCache.disabled()
    : enabled = false,
      indexPath = null,
      customRoot = null,
      _active = false,
      _offThread = runInline,
      _discoverRoots = null;

  /// Games per off-thread hop.
  static const batchSize = 32;

  final bool enabled;

  /// `<support>/art_index.json`, or null for memory only.
  final String? indexPath;

  /// `<support>/art` user overrides.
  final String? customRoot;

  final OffThreadRunner _offThread;

  /// Sync root discovery for tests; runs inside the off-thread hop.
  final ArtRoots Function()? _discoverRoots;

  final Map<String, _Entry> _memory = {};
  final Set<String> _resolvedThisSession = {};
  final LinkedHashMap<String, ArtQuery> _queue = LinkedHashMap();
  ArtRoots? _roots;
  bool _active;
  bool _draining = false;
  bool _dirty = false;
  Completer<void>? _idle;

  /// Completes when nothing is queued or resolving (tests / proof). While
  /// inactive with work queued it waits for [active].
  Future<void> get idle => _idle?.future ?? Future<void>.value();

  bool get active => _active;

  /// A user edit queues a new resolution; the existing scan/busy gate still
  /// owns when IO may start. In-flight stale batches cannot mark it resolved.
  void invalidate(String id) {
    _resolvedThisSession.remove(id);
    _memory.remove(id);
    _generations[id] = (_generations[id] ?? 0) + 1;
    notifyListeners();
  }

  final Map<String, int> _generations = {};

  /// Gate for all art IO. Turning it on starts any queued work.
  set active(bool value) {
    if (_active == value) {
      return;
    }
    _active = value;
    ScanTrace.write('art_active $value queued=${_queue.length}');
    if (value && _queue.isNotEmpty) {
      _startDrain();
    }
  }

  /// Art for [query]: the known result (possibly from the disk index), or
  /// null while it is first being resolved.
  GameArt? lookup(ArtQuery query) {
    if (!enabled) {
      return GameArt.placeholder;
    }
    final entry = _memory[query.id];
    final known = entry != null && entry.fingerprint == query.fingerprint;
    if (!known || !_resolvedThisSession.contains(query.id)) {
      _queue[query.id] = query;
      _idle ??= Completer<void>();
      if (_active) {
        _startDrain();
      }
    }
    return known ? entry.art : null;
  }

  void _startDrain() {
    if (_draining) {
      return;
    }
    _draining = true;
    scheduleMicrotask(_drain);
  }

  Future<void> _drain() async {
    try {
      while (_queue.isNotEmpty && _active) {
        final batch = _queue.values.take(batchSize).toList(growable: false);
        final generations = {
          for (final q in batch) q.id: _generations[q.id] ?? 0,
        };
        ScanTrace.write(
          'art_hop_begin n=${batch.length} first=${_roots == null}',
        );
        for (final query in batch) {
          _queue.remove(query.id);
        }
        Map<String, GameArt> results;
        try {
          final roots = _roots;
          if (roots == null) {
            final first = await _offThread(
              _firstHopTask(
                batch,
                indexPath,
                customRoot,
                _discoverRoots,
              ),
            );
            _roots = first.roots;
            first.index.forEach((id, value) {
              // Never paint indexed custom art before validating reset markers.
              // Store defaults retain their existing stale-while-revalidate path.
              if (value.art.source != ArtSource.custom &&
                  value.art.overrides.isEmpty) {
                _memory.putIfAbsent(id, () => _Entry(value.fingerprint, value.art));
              }
            });
            results = first.results;
          } else {
            results = await _offThread(_resolveTask(batch, roots));
          }
        } catch (_) {
          _roots ??= ArtRoots(customRoot: customRoot);
          results = {for (final query in batch) query.id: GameArt.placeholder};
        }
        var changed = false;
        for (final query in batch) {
          if (generations[query.id] != (_generations[query.id] ?? 0)) {
            _queue[query.id] = query;
            continue;
          }
          final art = results[query.id] ?? GameArt.placeholder;
          final prior = _memory[query.id];
          _resolvedThisSession.add(query.id);
          if (prior == null ||
              prior.fingerprint != query.fingerprint ||
              prior.art != art) {
            _memory[query.id] = _Entry(query.fingerprint, art);
            _dirty = true;
          }
          changed = true;
        }
        if (changed) {
          // Always notify after a batch: a game that was pending (looked up
          // before resolving) must refresh even if its art equals a cached
          // entry from the disk index.
          ScanTrace.write('art_hop_end n=${batch.length} queued=${_queue.length}');
          notifyListeners();
        }
      }
      if (_queue.isEmpty) {
        unawaited(_saveIndex());
      }
    } finally {
      _draining = false;
      if (_queue.isNotEmpty && _active) {
        _startDrain();
      } else if (_queue.isEmpty) {
        final idle = _idle;
        _idle = null;
        idle?.complete();
      }
    }
  }

  Future<void> _saveIndex() async {
    final path = indexPath;
    if (path == null || !_dirty) {
      return;
    }
    _dirty = false;
    final json = jsonEncode({
      'version': 1,
      'entries': {
        for (final entry in _memory.entries)
          entry.key: {'fp': entry.value.fingerprint, ...entry.value.art.toJson()},
      },
    });
    try {
      await _offThread(_writeIndexTask(path, json));
    } catch (_) {
      // Memory cache still serves this session.
    }
  }

  static _FirstHop Function() _firstHopTask(
    List<ArtQuery> batch,
    String? indexPath,
    String? customRoot,
    ArtRoots Function()? discoverRoots,
  ) =>
      () {
        final roots = discoverRoots != null
            ? discoverRoots()
            : defaultArtRootsSync(customRoot: customRoot);
        Map<String, ({String fingerprint, GameArt art})> index = const {};
        if (indexPath != null) {
          try {
            index = _readIndexSync(indexPath);
          } catch (_) {
            // Corrupt / unreadable index: resolve from scratch.
          }
        }
        return _FirstHop(roots, index, resolveGameArtBatchSync(batch, roots));
      };

  static Map<String, GameArt> Function() _resolveTask(
    List<ArtQuery> batch,
    ArtRoots roots,
  ) =>
      () => resolveGameArtBatchSync(batch, roots);

  static void Function() _writeIndexTask(String path, String json) =>
      () {
        final file = File(path);
        file.parent.createSync(recursive: true);
        final temp = File('$path.tmp');
        temp.writeAsStringSync(json, flush: true);
        temp.renameSync(path);
      };
}

class _FirstHop {
  const _FirstHop(this.roots, this.index, this.results);

  final ArtRoots roots;
  final Map<String, ({String fingerprint, GameArt art})> index;
  final Map<String, GameArt> results;
}

/// Steam roots (`HOMEDECK_STEAM_ROOT`, Program Files guesses, then the
/// registry only when no guess has a librarycache) and the GOG Galaxy
/// webcache. Blocking IO and a blocking `reg query` — run off the UI isolate.
ArtRoots defaultArtRootsSync({String? customRoot}) {
  final steam = <String>[...SteamLibraryScanner.defaultCandidateRoots()];
  final programData = Platform.environment['ProgramData'];
  final gog = <String>[
    if (programData != null && programData.isNotEmpty)
      p.join(programData, 'GOG.com', 'Galaxy', 'webcache'),
  ];
  var roots = discoverArtRootsSync(
    steamRoots: steam,
    gogWebcacheRoots: gog,
    customRoot: customRoot,
  );
  if (roots.steamLibraryCaches.isEmpty &&
      Platform.isWindows &&
      !storesFixtureOnly()) {
    final registry = _registrySteamPathSync();
    if (registry != null) {
      roots = discoverArtRootsSync(
        steamRoots: [registry],
        gogWebcacheRoots: gog,
        customRoot: customRoot,
      );
    }
  }
  return roots;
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

Map<String, ({String fingerprint, GameArt art})> _readIndexSync(String path) {
  final file = File(path);
  if (!file.existsSync()) {
    return const {};
  }
  final decoded = jsonDecode(file.readAsStringSync());
  final out = <String, ({String fingerprint, GameArt art})>{};
  if (decoded is! Map || decoded['version'] != 1) {
    return out;
  }
  final entries = decoded['entries'];
  if (entries is! Map) {
    return out;
  }
  entries.forEach((id, value) {
    if (value is Map) {
      final json = value.map((k, v) => MapEntry('$k', v));
      final fp = json['fp'];
      if (fp is String) {
        out['$id'] = (fingerprint: fp, art: GameArt.fromJson(json));
      }
    }
  });
  return out;
}

class _Entry {
  const _Entry(this.fingerprint, this.art);

  final String fingerprint;
  final GameArt art;
}
