import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:homedeck/core/global_search.dart';
import 'package:homedeck/core/off_thread.dart';
import 'package:homedeck/core/scan_trace.dart';

/// Recent Global Search queries (M80): the last [capacity] queries that led
/// to a launch, an opened folder or a detail page, most recent first.
///
/// Persisted in `<support>/search_history.json`, written atomically (temp
/// file + rename) through [offThread]. Like [RecentsStore], nothing touches
/// the disk while [active] is false (the app keeps it false while the
/// library is empty or a scan is busy), so it never runs on the scan /
/// commit path or during the M60 empty rescan. Changes made before the
/// first read are kept in memory and applied after it.
class SearchHistoryStore extends ChangeNotifier {
  SearchHistoryStore({this.path, OffThreadRunner offThread = runInline})
    : _offThread = offThread;

  static const int capacity = 8;

  /// Longest query kept.
  static const int maxLength = 64;

  /// `<support>/search_history.json`, or null for memory only.
  final String? path;
  final OffThreadRunner _offThread;

  List<String> _entries = const [];
  final List<List<String> Function(List<String>)> _pending = [];
  bool _active = false;
  bool _loaded = false;
  bool _loading = false;
  bool _saveWanted = false;
  bool _saveQueued = false;
  Future<void> _work = Future<void>.value();

  bool get active => _active;
  bool get loaded => _loaded || path == null;

  /// Most recent first. A memory-only store is loaded from the start.
  List<String> get entries => _entries;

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

  /// Puts [query] first (a query that only differs in case, spacing or
  /// accents replaces the older one).
  void record(String query) {
    final text = normalizeSearchQuery(query);
    if (text.isEmpty) {
      return;
    }
    ScanTrace.write('search_history_record');
    _apply((entries) {
      final key = searchKeyOf(text);
      return [
        text,
        ...entries.where((entry) => searchKeyOf(entry) != key),
      ].take(capacity).toList();
    });
  }

  /// X on a recent row.
  void remove(String query) {
    _apply((entries) => entries.where((entry) => entry != query).toList());
  }

  /// Settings → Clear recent searches.
  void clear() => _apply((_) => const []);

  void _apply(List<String> Function(List<String>) change) {
    if (!_loaded && path != null) {
      _pending.add(change);
      // Show it now; the file's entries are merged in after the read.
      _entries = List<String>.unmodifiable(change(_entries));
      notifyListeners();
      return;
    }
    final next = List<String>.unmodifiable(change(_entries));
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

  void _wake() {
    if (!_active || path == null) {
      return;
    }
    if (!_loaded) {
      _startLoad();
      return;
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
    final file = path!;
    _work = _work.then((_) async {
      var next = const <String>[];
      try {
        final raw = await _offThread(_readTask(file));
        next = [
          for (final entry in raw)
            if (entry is String && normalizeSearchQuery(entry).isNotEmpty)
              normalizeSearchQuery(entry),
        ].take(capacity).toList();
      } catch (_) {
        // Missing / corrupt file: start empty.
      }
      for (final change in _pending) {
        next = change(next);
      }
      if (_pending.isNotEmpty) {
        _saveWanted = true;
      }
      _pending.clear();
      _entries = List<String>.unmodifiable(next);
      _loaded = true;
      _loading = false;
      ScanTrace.write('search_history_loaded n=${_entries.length}');
      notifyListeners();
      _wake();
    });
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
      final json = jsonEncode({'version': 1, 'queries': _entries});
      try {
        for (var attempt = 0; ; attempt++) {
          try {
            await _offThread(_writeTask(file, json));
            break;
          } on FileSystemException catch (error) {
            final code = error.osError?.errorCode;
            if ((code != 5 && code != 32) || attempt == 4) {
              rethrow;
            }
            await Future<void>.delayed(Duration(milliseconds: 10 << attempt));
          }
        }
        ScanTrace.write('search_history_saved n=${_entries.length}');
      } catch (error) {
        _saveWanted = true;
        ScanTrace.write('search_history_save_failed error=$error');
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
    final queries = decoded['queries'];
    return queries is List ? queries : const [];
  };

  static void Function() _writeTask(String path, String json) => () {
    final file = File(path);
    file.parent.createSync(recursive: true);
    final temp = File('$path.tmp');
    temp.writeAsStringSync(json, flush: true);
    temp.renameSync(path);
  };
}

/// Trimmed, single-spaced, at most [SearchHistoryStore.maxLength] long.
String normalizeSearchQuery(String query) {
  final text = query.trim().replaceAll(RegExp(r'\s+'), ' ');
  return text.length <= SearchHistoryStore.maxLength
      ? text
      : text.substring(0, SearchHistoryStore.maxLength).trim();
}
