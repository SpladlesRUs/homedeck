import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:homedeck/core/game_art.dart';
import 'package:homedeck/core/off_thread.dart';
import 'package:homedeck/platform/steam_library.dart';
import 'package:path/path.dart' as p;

/// Per-game art lookups for tiles, the folder hero and the Home backdrop.
///
/// [lookup] never does IO on the caller's isolate: a miss queues the game and
/// returns null (placeholder), and batches of queued games are resolved via
/// [offThread]. Results live in memory and in a small JSON index on disk so a
/// cold start paints known art at once; every game is still re-resolved once
/// per session in the background (stale-while-revalidate), so art that
/// appears or disappears on disk is picked up without a rescan.
class GameArtCache extends ChangeNotifier {
  GameArtCache({
    this.indexPath,
    this.customRoot,
    OffThreadRunner offThread = runInline,
    Future<ArtRoots> Function()? discoverRoots,
  }) : enabled = true,
       _offThread = offThread,
       _discoverRoots = discoverRoots;

  /// No lookups, no IO: every game shows the placeholder. Default for tests
  /// and hosts without a support directory.
  GameArtCache.disabled()
    : enabled = false,
      indexPath = null,
      customRoot = null,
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
  final Future<ArtRoots> Function()? _discoverRoots;

  final Map<String, _Entry> _memory = {};
  final Set<String> _resolvedThisSession = {};
  final LinkedHashMap<String, ArtQuery> _queue = LinkedHashMap();
  Future<ArtRoots>? _roots;
  bool _draining = false;
  bool _dirty = false;
  Completer<void>? _idle;

  /// Completes when nothing is queued or resolving (tests / proof).
  Future<void> get idle => _idle?.future ?? Future<void>.value();

  /// Art for [query]: the known result (possibly from the disk index), or
  /// null while it is first being resolved.
  GameArt? lookup(ArtQuery query) {
    if (!enabled) {
      return GameArt.placeholder;
    }
    final entry = _memory[query.id];
    final known = entry != null && entry.fingerprint == query.fingerprint;
    if (!known || !_resolvedThisSession.contains(query.id)) {
      _enqueue(query);
    }
    return known ? entry.art : null;
  }

  /// Reads the disk index off the caller's isolate.
  Future<void> loadIndex() async {
    final path = indexPath;
    if (!enabled || path == null) {
      return;
    }
    try {
      final raw = await _offThread(_readIndexTask(path));
      raw.forEach((id, value) {
        _memory.putIfAbsent(
          id,
          () => _Entry(value.fingerprint, value.art),
        );
      });
    } catch (_) {
      // Corrupt / unreadable index: resolve from scratch.
    }
  }

  void _enqueue(ArtQuery query) {
    _queue[query.id] = query;
    if (_draining) {
      return;
    }
    _draining = true;
    _idle ??= Completer<void>();
    scheduleMicrotask(_drain);
  }

  Future<void> _drain() async {
    try {
      final roots = await (_roots ??= _loadRoots());
      while (_queue.isNotEmpty) {
        final batch = _queue.values.take(batchSize).toList(growable: false);
        for (final query in batch) {
          _queue.remove(query.id);
        }
        Map<String, GameArt> results;
        try {
          results = await _offThread(_resolveTask(batch, roots));
        } catch (_) {
          results = {for (final query in batch) query.id: GameArt.placeholder};
        }
        var changed = false;
        for (final query in batch) {
          final art = results[query.id] ?? GameArt.placeholder;
          final prior = _memory[query.id];
          _resolvedThisSession.add(query.id);
          if (prior == null ||
              prior.fingerprint != query.fingerprint ||
              prior.art != art) {
            _memory[query.id] = _Entry(query.fingerprint, art);
            changed = true;
          }
        }
        if (changed) {
          _dirty = true;
          notifyListeners();
        }
      }
      await _saveIndex();
    } finally {
      _draining = false;
      if (_queue.isNotEmpty) {
        _enqueue(_queue.values.first);
      } else {
        final idle = _idle;
        _idle = null;
        idle?.complete();
      }
    }
  }

  Future<ArtRoots> _loadRoots() async {
    try {
      final discover = _discoverRoots;
      if (discover != null) {
        return await discover();
      }
      return await defaultArtRoots(customRoot: customRoot, offThread: _offThread);
    } catch (_) {
      return ArtRoots(customRoot: customRoot);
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

  static Map<String, GameArt> Function() _resolveTask(
    List<ArtQuery> batch,
    ArtRoots roots,
  ) =>
      () => resolveGameArtBatchSync(batch, roots);

  static Map<String, ({String fingerprint, GameArt art})> Function()
  _readIndexTask(String path) =>
      () => _readIndexSync(path);

  static void Function() _writeIndexTask(String path, String json) =>
      () {
        final file = File(path);
        file.parent.createSync(recursive: true);
        final temp = File('$path.tmp');
        temp.writeAsStringSync(json, flush: true);
        temp.renameSync(path);
      };
}

/// Steam roots (`HOMEDECK_STEAM_ROOT`, registry, Program Files guesses) and
/// the GOG Galaxy webcache, listed off the caller's isolate.
Future<ArtRoots> defaultArtRoots({
  String? customRoot,
  OffThreadRunner offThread = runInline,
}) async {
  final steam = <String>[...SteamLibraryScanner.defaultCandidateRoots()];
  final registry = await SteamLibraryScanner.querySteamPathFromRegistry();
  if (registry != null) {
    steam.add(registry);
  }
  final programData = Platform.environment['ProgramData'];
  final gog = <String>[
    if (programData != null && programData.isNotEmpty)
      p.join(programData, 'GOG.com', 'Galaxy', 'webcache'),
  ];
  return offThread(_discoverTask(steam, gog, customRoot));
}

ArtRoots Function() _discoverTask(
  List<String> steam,
  List<String> gog,
  String? customRoot,
) =>
    () => discoverArtRootsSync(
      steamRoots: steam,
      gogWebcacheRoots: gog,
      customRoot: customRoot,
    );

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
