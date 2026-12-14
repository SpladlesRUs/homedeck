import 'package:flutter/widgets.dart';
import 'package:homedeck/core/collections.dart';
import 'package:homedeck/core/global_search.dart';

/// The open "name this collection" sheet (M73): the text and the
/// on-screen keyboard cursor (same layout as Global Search,
/// [SearchKeys.rows]). The cursor starts on Done, so A right away keeps
/// [placeholder] (new) or the current name (rename).
class CollectionNameEntry {
  CollectionNameEntry({
    required this.placeholder,
    this.renameId,
    this.gameId,
    String text = '',
  }) : _text = text;

  /// Shown, and used, when the text is left empty.
  final String placeholder;

  /// Collection being renamed; null creates a new one.
  final String? renameId;

  /// Game the new collection starts with (Add to collection → New).
  final String? gameId;

  String _text;
  int _keyRow = SearchKeys.actionRow;
  int _keyCol = SearchKeys.rows[SearchKeys.actionRow].indexOf(SearchKeys.done);

  String get text => _text;
  int get keyRow => _keyRow;
  int get keyCol => _keyCol;
  String get focusedKey => SearchKeys.rows[_keyRow][_keyCol];

  /// The name a confirm saves.
  String get result {
    final name = normalizeCollectionName(_text);
    return name.isEmpty ? placeholder : name;
  }

  /// `key=<k> text="<t>"` for `collections-state`.
  String get status => 'key=$focusedKey text=${quoteCollectionName(_text)}';

  /// Letters start a word in upper case ("racing games" → "Racing Games").
  void type(String raw) {
    if (raw.isEmpty || _text.length >= collectionNameMaxLength) {
      return;
    }
    final startsWord = _text.isEmpty || _text.endsWith(' ');
    if (raw == ' ' && startsWord) {
      return;
    }
    _text += startsWord ? raw.toUpperCase() : raw.toLowerCase();
  }

  void backspace() {
    if (_text.isNotEmpty) {
      _text = _text.substring(0, _text.length - 1);
    }
  }

  void clear() => _text = '';

  /// Moves the keyboard cursor; false at an edge.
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
    return true;
  }

  /// Presses the key under the cursor; true when it was Done (save).
  bool pressKey() {
    switch (focusedKey) {
      case SearchKeys.space:
        type(' ');
      case SearchKeys.backspace:
        backspace();
      case SearchKeys.clear:
        clear();
      case SearchKeys.done:
        return true;
      case final key:
        type(key);
    }
    return false;
  }

  /// Pointer tap on a key; true when it was Done.
  bool pressAt(int row, int col) {
    if (row < 0 ||
        row >= SearchKeys.rows.length ||
        col < 0 ||
        col >= SearchKeys.rows[row].length) {
      return false;
    }
    _keyRow = row;
    _keyCol = col;
    return pressKey();
  }
}
