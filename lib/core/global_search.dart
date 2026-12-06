import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:homedeck/core/library_groups.dart';
import 'package:homedeck/core/models/app_record.dart';

class SearchHit {
  const SearchHit({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.isFolder,
    this.key = '',
    this.app,
  });

  final String id;
  final String title;
  final String subtitle;
  final bool isFolder;
  final AppRecord? app;

  /// [searchKeyOf] the title, filled in by [buildSearchIndex].
  final String key;
}

final _notLetterOrDigit = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

/// Lowercase letters and digits only: "half life" finds "Half-Life" and
/// "assassins" finds "Assassin's Creed".
String searchKeyOf(String text) =>
    text.toLowerCase().replaceAll(_notLetterOrDigit, '');

/// Every folder (with its game count) followed by its games, in Library
/// order. Built once per Search session, not per keystroke.
List<SearchHit> buildSearchIndex(List<LibrarySection> sections) {
  final hits = <SearchHit>[];
  final seen = <String>{};
  for (final section in sections) {
    hits.add(
      SearchHit(
        id: folderFocusId(section.title),
        title: section.title,
        subtitle: 'Folder · ${section.apps.length}',
        isFolder: true,
        key: searchKeyOf(section.title),
      ),
    );
    for (final app in section.apps) {
      if (!seen.add(app.id)) {
        continue;
      }
      hits.add(
        SearchHit(
          id: app.id,
          title: app.displayName,
          subtitle: section.title,
          isFolder: false,
          key: searchKeyOf(app.displayName),
          app: app,
        ),
      );
    }
  }
  return hits;
}

/// Hits whose title contains [query] (see [searchKeyOf]); titles that start
/// with it come first, otherwise Library order is kept.
List<SearchHit> filterSearchIndex(List<SearchHit> index, String query) {
  final needle = searchKeyOf(query);
  if (needle.isEmpty) {
    return List<SearchHit>.unmodifiable(index);
  }
  final starts = <SearchHit>[];
  final contains = <SearchHit>[];
  for (final hit in index) {
    if (hit.key.startsWith(needle)) {
      starts.add(hit);
    } else if (hit.key.contains(needle)) {
      contains.add(hit);
    }
  }
  return List<SearchHit>.unmodifiable([...starts, ...contains]);
}

/// On-screen keyboard keys. Single characters type themselves.
abstract final class SearchKeys {
  static const space = 'space';
  static const backspace = 'back';
  static const clear = 'clear';
  static const done = 'done';

  static const rows = <List<String>>[
    ['1', '2', '3', '4', '5', '6', '7', '8', '9', '0'],
    ['q', 'w', 'e', 'r', 't', 'y', 'u', 'i', 'o', 'p'],
    ['a', 's', 'd', 'f', 'g', 'h', 'j', 'k', 'l'],
    ['z', 'x', 'c', 'v', 'b', 'n', 'm'],
    [space, backspace, clear, done],
  ];

  static String label(String key) => switch (key) {
    space => 'Space',
    backspace => '⌫',
    clear => 'Clear',
    done => 'Done',
    _ => key.toUpperCase(),
  };
}

final _typeable = RegExp(r'^[a-z0-9 ]$');

/// True for characters Search accepts from a physical keyboard.
bool isSearchTypeable(String? character) =>
    character != null && _typeable.hasMatch(character.toLowerCase());

/// One open Global Search: the query, the results (filtered off the
/// keystroke after [debounce]), the focused result and the on-screen
/// keyboard cursor.
///
/// Controller layout: while the keyboard shows, the D-pad moves the key
/// cursor and A presses the key; LB / RB always move the focused result.
/// With the keyboard hidden the D-pad moves the focused result.
class SearchSession extends ChangeNotifier {
  SearchSession({
    required List<SearchHit> Function() buildIndex,
    bool keyboardVisible = false,
    Duration? debounce,
  }) : _buildIndex = buildIndex,
       _keyboardVisible = keyboardVisible,
       _debounce = debounce ?? defaultDebounce {
    _index = _buildIndex();
    _results = filterSearchIndex(_index, '');
  }

  /// Quiet time after the last keystroke before the results are filtered.
  static Duration defaultDebounce = const Duration(milliseconds: 120);

  final List<SearchHit> Function() _buildIndex;
  final Duration _debounce;
  late List<SearchHit> _index;
  late List<SearchHit> _results;
  String _query = '';
  int _resultIndex = 0;
  bool _keyboardVisible;
  int _keyRow = 1;
  int _keyCol = 0;
  Timer? _filterTimer;
  bool _disposed = false;

  String get query => _query;
  List<SearchHit> get results => _results;
  int get resultIndex => _resultIndex;
  bool get keyboardVisible => _keyboardVisible;
  int get keyRow => _keyRow;
  int get keyCol => _keyCol;
  String get focusedKey => SearchKeys.rows[_keyRow][_keyCol];

  /// True while [results] are still for an older query.
  bool get filterPending => _filterTimer != null;

  SearchHit? get focusedHit => _results.isEmpty ? null : _results[_resultIndex];

  /// UIA `search-state` Name, e.g.
  /// `query=moon results=2 focused=Moon Kart keyboard=on key=m`.
  String get status {
    final buffer = StringBuffer()
      ..write('query=$_query results=${_results.length} ')
      ..write('focused=${focusedHit?.title ?? ''} ')
      ..write('keyboard=${_keyboardVisible ? 'on' : 'off'}');
    if (_keyboardVisible) {
      buffer.write(' key=$focusedKey');
    }
    return buffer.toString();
  }

  void type(String text) {
    final add = text.toLowerCase();
    if (add.isEmpty) {
      return;
    }
    _setQuery(_query + add);
  }

  void backspace() {
    if (_query.isEmpty) {
      return;
    }
    _setQuery(_query.substring(0, _query.length - 1));
  }

  void clear() => _setQuery('');

  void showKeyboard() {
    if (_keyboardVisible) {
      return;
    }
    _keyboardVisible = true;
    _notify();
  }

  /// B / Done: the D-pad goes back to the results.
  void hideKeyboard() {
    if (!_keyboardVisible) {
      return;
    }
    _keyboardVisible = false;
    _notify();
  }

  /// Moves the keyboard cursor; returns false at an edge.
  bool moveKey(TraversalDirection direction) {
    final rows = SearchKeys.rows;
    var row = _keyRow;
    var col = _keyCol;
    switch (direction) {
      case TraversalDirection.left:
        col--;
      case TraversalDirection.right:
        col++;
      case TraversalDirection.up:
        row--;
      case TraversalDirection.down:
        row++;
    }
    if (row < 0 || row >= rows.length) {
      return false;
    }
    if (row != _keyRow) {
      col = col.clamp(0, rows[row].length - 1);
    } else if (col < 0 || col >= rows[row].length) {
      return false;
    }
    _keyRow = row;
    _keyCol = col;
    _notify();
    return true;
  }

  /// Presses the key under the cursor.
  void pressKey() {
    switch (focusedKey) {
      case SearchKeys.space:
        type(' ');
      case SearchKeys.backspace:
        backspace();
      case SearchKeys.clear:
        clear();
      case SearchKeys.done:
        hideKeyboard();
      case final key:
        type(key);
    }
  }

  /// Pointer tap on a key: moves the cursor there and presses it.
  void pressAt(int row, int col) {
    if (row < 0 ||
        row >= SearchKeys.rows.length ||
        col < 0 ||
        col >= SearchKeys.rows[row].length) {
      return;
    }
    _keyRow = row;
    _keyCol = col;
    pressKey();
    _notify();
  }

  /// Moves the focused result by [delta]; returns false at an end.
  bool moveResult(int delta) {
    flush();
    if (_results.isEmpty) {
      return false;
    }
    final next = (_resultIndex + delta).clamp(0, _results.length - 1);
    if (next == _resultIndex) {
      return false;
    }
    _resultIndex = next;
    _notify();
    return true;
  }

  /// Focuses result [index] (pointer tap).
  void focusResult(int index) {
    if (index < 0 || index >= _results.length || index == _resultIndex) {
      return;
    }
    _resultIndex = index;
    _notify();
  }

  /// Runs a pending filter now (A right after typing acts on the new list).
  void flush() {
    if (_filterTimer == null) {
      return;
    }
    _filterTimer!.cancel();
    _filterTimer = null;
    _refilter();
  }

  /// The library changed under an open Search.
  void reindex() {
    _index = _buildIndex();
    _filterTimer?.cancel();
    _filterTimer = null;
    _refilter(keepFocus: true);
  }

  void _setQuery(String next) {
    if (next == _query) {
      return;
    }
    _query = next;
    _filterTimer?.cancel();
    _filterTimer = Timer(_debounce, () {
      _filterTimer = null;
      _refilter();
    });
    _notify();
  }

  void _refilter({bool keepFocus = false}) {
    final focusedId = keepFocus ? focusedHit?.id : null;
    _results = filterSearchIndex(_index, _query);
    var index = 0;
    if (focusedId != null) {
      index = _results.indexWhere((hit) => hit.id == focusedId);
      if (index < 0) {
        index = 0;
      }
    }
    _resultIndex = index;
    _notify();
  }

  void _notify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _filterTimer?.cancel();
    _filterTimer = null;
    super.dispose();
  }
}
