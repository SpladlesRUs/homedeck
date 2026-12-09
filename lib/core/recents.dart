import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:homedeck/core/off_thread.dart';
import 'package:homedeck/core/scan_trace.dart';

/// One recently launched game (M67). [id] is the library [AppRecord.id];
/// [name] is kept so the file stays readable after the game is removed.
@immutable
class RecentEntry {
  const RecentEntry({
    required this.id,
    required this.name,
    required this.launchedAt,
    this.endedAt,
    this.launches = 1,
  });

  final String id;
  final String name;

  /// Last successful launch.
  final DateTime launchedAt;

  /// When the tracked process of the last launch exited. Null while it is
  /// running, and always null for store URIs (`steam://`), which are never
  /// waited on.
  final DateTime? endedAt;

  /// Successful launches recorded for this game.
  final int launches;

  RecentEntry copyWith({DateTime? endedAt}) => RecentEntry(
    id: id,
    name: name,
    launchedAt: launchedAt,
    endedAt: endedAt ?? this.endedAt,
    launches: launches,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'launchedAt': launchedAt.toUtc().toIso8601String(),
    if (endedAt != null) 'endedAt': endedAt!.toUtc().toIso8601String(),
    'launches': launches,
  };

  static RecentEntry? fromJson(Object? raw) {
    if (raw is! Map) {
      return null;
    }
    final id = raw['id'];
    final name = raw['name'];
    final launchedAt = DateTime.tryParse('${raw['launchedAt']}');
    if (id is! String || id.isEmpty || launchedAt == null) {
      return null;
    }
    final launches = raw['launches'];
    return RecentEntry(
      id: id,
      name: name is String ? name : id,
      launchedAt: launchedAt,
      endedAt: raw['endedAt'] is String
          ? DateTime.tryParse(raw['endedAt'] as String)
          : null,
      launches: launches is int && launches > 0 ? launches : 1,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is RecentEntry &&
      other.id == id &&
      other.name == name &&
      other.launchedAt == launchedAt &&
      other.endedAt == endedAt &&
      other.launches == launches;

  @override
  int get hashCode => Object.hash(id, name, launchedAt, endedAt, launches);
}

/// Recently launched games, most recent first, capped at [capacity].
///
/// Persisted in `<support>/recents.json` next to `library.json`, written
/// atomically (temp file + rename) through [offThread]. Nothing touches the
/// disk while [active] is false: the app keeps it false while the library is
/// empty or any scan is busy (the same gate as game art), so Recents never
/// runs on the scan / commit path or during the M60 empty rescan. The file
/// is first read when the store turns active. Launches recorded before that
/// are kept in memory and merged after the read.
class RecentsStore extends ChangeNotifier {
  RecentsStore({
    this.path,
    OffThreadRunner offThread = runInline,
    DateTime Function()? clock,
    Set<String> Function()? libraryIds,
  }) : _offThread = offThread,
       _clock = clock ?? DateTime.now,
       _libraryIds = libraryIds;

  static const int capacity = 20;

  /// `<support>/recents.json`, or null for memory only.
  final String? path;
  final OffThreadRunner _offThread;
  final DateTime Function() _clock;
  Set<String> Function()? _libraryIds;

  List<RecentEntry> _entries = const [];
  final List<_Event> _pending = [];
  bool _active = false;
  bool _loaded = false;
  bool _loading = false;
  bool _saveWanted = false;
  bool _pruneWanted = true;
  bool _saveQueued = false;
  String? _sessionId;
  bool _sessionEnded = false;
  Future<void> _work = Future<void>.value();

  /// Ids still in the library; entries for any other id are dropped when
  /// the store prunes (on first activation and after [requestPrune]).
  set libraryIds(Set<String> Function()? value) => _libraryIds = value;

  bool get active => _active;
  bool get loaded => _loaded;

  /// Most recent first. Empty until [loaded].
  List<RecentEntry> get entries => _entries;

  /// In-memory session state, including before the lazy file read finishes.
  /// A launch's audio work may still be awaiting when its process exits.
  bool get currentSessionEnded => _sessionId != null && _sessionEnded;

  /// Completes when the read and every queued write have finished (tests).
  Future<void> get idle async {
    var seen = _work;
    await seen;
    while (!identical(seen, _work)) {
      seen = _work;
      await seen;
    }
  }

  set active(bool value) {
    if (_active == value) {
      return;
    }
    _active = value;
    if (value) {
      scheduleMicrotask(_wake);
    }
  }

  /// Record a successful launch of library game [id] ([name] is its title).
  void recordLaunch(String id, String name) {
    _sessionEnded = false;
    ScanTrace.write('recents_launch id=$id');
    _apply(_Event.launch(id, name, _clock()));
  }

  /// The tracked process of the latest launch exited.
  void endSession() {
    ScanTrace.write('recents_end id=${_sessionId ?? 'none'}');
    if (_sessionId == null) {
      return;
    }
    _sessionEnded = true;
    _apply(_Event.end(_sessionId!, _clock()));
  }

  /// Settings → Clear Recents.
  void clear() {
    _apply(const _Event.clear());
  }

  /// The game left the library (Library → Remove).
  void forget(String id) {
    _apply(_Event.forget(id));
  }

  /// M74 suspend: write recents.json now (off the UI isolate) when the
  /// store is active and read; otherwise nothing touches the disk.
  void flush() {
    if (_active && _loaded) {
      _queueSave();
    }
  }

  /// Drop entries whose game no longer exists, the next time the store is
  /// active (after a Rescan all has finished and committed).
  void requestPrune() {
    _pruneWanted = true;
    if (_active) {
      scheduleMicrotask(_wake);
    }
  }

  void _apply(_Event event) {
    if (!_loaded) {
      _pending.add(event);
      if (event.kind == _EventKind.launch) {
        _sessionId = event.id;
      }
      return;
    }
    final next = _reduce(_entries, event);
    if (event.kind == _EventKind.launch) {
      _sessionId = event.id;
    }
    if (listEquals(next, _entries)) {
      return;
    }
    _entries = next;
    notifyListeners();
    _saveWanted = true;
    if (_active) {
      _queueSave();
    }
  }

  static List<RecentEntry> _reduce(List<RecentEntry> entries, _Event event) {
    switch (event.kind) {
      case _EventKind.launch:
        final prior = entries.where((e) => e.id == event.id).firstOrNull;
        final entry = RecentEntry(
          id: event.id!,
          name: event.name!,
          launchedAt: event.at!,
          launches: (prior?.launches ?? 0) + 1,
        );
        return List<RecentEntry>.unmodifiable(
          [entry, ...entries.where((e) => e.id != event.id)].take(capacity),
        );
      case _EventKind.end:
        if (entries.isEmpty || entries.first.id != event.id) {
          return entries;
        }
        return List<RecentEntry>.unmodifiable([
          entries.first.copyWith(endedAt: event.at),
          ...entries.skip(1),
        ]);
      case _EventKind.clear:
        return const [];
      case _EventKind.forget:
        return List<RecentEntry>.unmodifiable(
          entries.where((e) => e.id != event.id),
        );
    }
  }

  void _wake() {
    if (!_active) {
      return;
    }
    if (!_loaded) {
      _startLoad();
      return;
    }
    if (_pruneWanted) {
      _prune();
    }
    if (_saveWanted) {
      _queueSave();
    }
  }

  void _startLoad() {
    if (_loading) {
      return;
    }
    _loading = true;
    final file = path;
    _work = _work.then((_) async {
      var loaded = const <RecentEntry>[];
      if (file != null) {
        try {
          final raw = await _offThread(_readTask(file));
          loaded = raw
              .map(RecentEntry.fromJson)
              .whereType<RecentEntry>()
              .take(capacity)
              .toList(growable: false);
        } catch (_) {
          // Missing / corrupt file: start empty.
        }
      }
      var next = List<RecentEntry>.unmodifiable(loaded);
      for (final event in _pending) {
        next = _reduce(next, event);
      }
      if (_pending.isNotEmpty) {
        _saveWanted = true;
      }
      _pending.clear();
      _entries = next;
      _loaded = true;
      _loading = false;
      ScanTrace.write('recents_loaded n=${next.length}');
      notifyListeners();
      _wake();
    });
  }

  void _prune() {
    _pruneWanted = false;
    final ids = _libraryIds?.call();
    if (ids == null || ids.isEmpty) {
      return;
    }
    final kept = _entries.where((e) => ids.contains(e.id)).toList();
    if (kept.length == _entries.length) {
      return;
    }
    _entries = List<RecentEntry>.unmodifiable(kept);
    notifyListeners();
    _saveWanted = true;
  }

  void _queueSave() {
    final file = path;
    _saveWanted = false;
    if (file == null || _saveQueued) {
      return;
    }
    _saveQueued = true;
    _work = _work.then((_) async {
      _saveQueued = false;
      final json = jsonEncode({
        'version': 1,
        'entries': [for (final entry in _entries) entry.toJson()],
      });
      try {
        // Windows readers (including UIA harness Get-Content) may omit
        // FILE_SHARE_DELETE. Keep atomic replacement, but retry its short
        // sharing/access-denied collision without blocking the UI isolate.
        for (var attempt = 0; ; attempt++) {
          try {
            await _offThread(_writeTask(file, json));
            break;
          } on FileSystemException catch (error) {
            final code = error.osError?.errorCode;
            if ((code != 5 && code != 32) || attempt == 4) {
              rethrow;
            }
            ScanTrace.write('recents_save_retry code=$code attempt=$attempt');
            await Future<void>.delayed(Duration(milliseconds: 10 << attempt));
          }
        }
        ScanTrace.write('recents_saved entries=${_entries.length}');
      } catch (error) {
        _saveWanted = true;
        ScanTrace.write('recents_save_failed error=$error');
        // Memory still serves this session; the next change retries.
      }
    });
  }

  static List<Object?> Function() _readTask(String path) => () {
    final file = File(path);
    if (!file.existsSync()) {
      return const [];
    }
    final decoded = jsonDecode(file.readAsStringSync());
    if (decoded is! Map || decoded['version'] != 1) {
      return const [];
    }
    final entries = decoded['entries'];
    return entries is List ? entries : const [];
  };

  static void Function() _writeTask(String path, String json) => () {
    final file = File(path);
    file.parent.createSync(recursive: true);
    final temp = File('$path.tmp');
    temp.writeAsStringSync(json, flush: true);
    temp.renameSync(path);
  };
}

enum _EventKind { launch, end, clear, forget }

class _Event {
  const _Event._(this.kind, {this.id, this.name, this.at});

  const _Event.launch(String id, String name, DateTime at)
    : this._(_EventKind.launch, id: id, name: name, at: at);

  const _Event.end(String id, DateTime at)
    : this._(_EventKind.end, id: id, at: at);

  const _Event.clear() : this._(_EventKind.clear);

  const _Event.forget(String id) : this._(_EventKind.forget, id: id);

  final _EventKind kind;
  final String? id;
  final String? name;
  final DateTime? at;
}
