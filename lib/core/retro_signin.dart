/// M97 Settings "RetroAchievements" → Sign in: the controller-friendly
/// entry of the user name and Web API key (the shared on-screen keyboard
/// with a Shift key; both values are case-sensitive letters and digits).
library;

import 'package:flutter/foundation.dart';
import 'package:homedeck/core/global_search.dart' show SearchKeys;

enum RetroSignInField { user, key }

/// What A on the selected key asks the host to do.
enum RetroSignInAction { none, submit }

class RetroSignInSession extends ChangeNotifier {
  RetroSignInSession();

  static const shift = 'shift';
  static const field = 'field';
  static const back = SearchKeys.backspace;
  static const clear = SearchKeys.clear;
  static const done = SearchKeys.done;

  static const maxUser = 32;
  static const maxKey = 64;

  static const _letters = <List<String>>[
    ['1', '2', '3', '4', '5', '6', '7', '8', '9', '0'],
    ['q', 'w', 'e', 'r', 't', 'y', 'u', 'i', 'o', 'p'],
    ['a', 's', 'd', 'f', 'g', 'h', 'j', 'k', 'l'],
    ['z', 'x', 'c', 'v', 'b', 'n', 'm'],
  ];

  /// Row of Shift / ⌫ / Clear / field switch / Next-or-Sign in.
  static const actionRow = 4;

  RetroSignInField active = RetroSignInField.user;
  String _user = '';
  String _key = '';
  bool upper = false;
  int row = 1;
  int col = 0;
  bool busy = false;

  /// The last sign-in failure (no user name or key in it).
  String? message;

  String get user => _user;
  String get apiKey => _key;
  int get userLength => _user.length;
  int get keyLength => _key.length;

  /// The key as shown: one dot per character.
  String get maskedKey => '•' * _key.length;

  List<List<String>> get rows => [
    for (final letters in _letters)
      [for (final k in letters) upper ? k.toUpperCase() : k],
    const [shift, back, clear, field, done],
  ];

  String get selectedKey => rows[row][col];

  static bool isWideKey(String key) => key == shift || key == field;

  String? labelFor(String key) => switch (key) {
    shift => upper ? 'abc' : 'ABC',
    field => active == RetroSignInField.user ? 'API key' : 'User name',
    done => active == RetroSignInField.user ? 'Next' : 'Sign in',
    back => '⌫',
    clear => 'Clear',
    _ => key,
  };

  /// D-pad on the keyboard; true when the selection moved.
  bool move(int dx, int dy) {
    if (busy) {
      return false;
    }
    final r = (row + dy).clamp(0, rows.length - 1);
    final c = (col + dx).clamp(0, rows[r].length - 1);
    if (r == row && c == col) {
      return false;
    }
    row = r;
    col = c;
    notifyListeners();
    return true;
  }

  static bool _typeable(String ch) => RegExp(r'^[A-Za-z0-9]$').hasMatch(ch);

  /// Types one character (hardware keyboard or the selected key) into the
  /// active field. Anything but a letter or digit is ignored.
  void type(String ch) {
    if (busy || !_typeable(ch)) {
      return;
    }
    if (active == RetroSignInField.user) {
      if (_user.length < maxUser) {
        _user += ch;
      }
    } else if (_key.length < maxKey) {
      _key += ch;
    }
    message = null;
    notifyListeners();
  }

  void backspace() {
    if (busy) {
      return;
    }
    if (active == RetroSignInField.user) {
      if (_user.isNotEmpty) {
        _user = _user.substring(0, _user.length - 1);
      }
    } else if (_key.isNotEmpty) {
      _key = _key.substring(0, _key.length - 1);
    }
    notifyListeners();
  }

  void clearField() {
    if (busy) {
      return;
    }
    if (active == RetroSignInField.user) {
      _user = '';
    } else {
      _key = '';
    }
    notifyListeners();
  }

  void switchField() {
    if (busy) {
      return;
    }
    active = active == RetroSignInField.user
        ? RetroSignInField.key
        : RetroSignInField.user;
    notifyListeners();
  }

  /// A on the key at [r], [c] (or the selected key).
  RetroSignInAction press([int? r, int? c]) {
    if (busy) {
      return RetroSignInAction.none;
    }
    if (r != null && c != null) {
      row = r.clamp(0, rows.length - 1);
      col = c.clamp(0, rows[row].length - 1);
    }
    final key = selectedKey;
    switch (key) {
      case shift:
        upper = !upper;
        notifyListeners();
      case back:
        backspace();
      case clear:
        clearField();
      case field:
        switchField();
      case done:
        if (active == RetroSignInField.user) {
          switchField();
        } else {
          return RetroSignInAction.submit;
        }
      default:
        type(key);
    }
    return RetroSignInAction.none;
  }

  /// Forget both drafts (cancel, success, or dispose).
  void wipe() {
    _user = '';
    _key = '';
    message = null;
  }

  /// After a refused key: keep the user name, clear the key.
  void failed(String text) {
    busy = false;
    _key = '';
    message = text;
    notifyListeners();
  }

  /// Part of the `retro-state` Name: lengths and selection only.
  String get status =>
      'field=${active.name} user_len=$userLength key_len=$keyLength '
      'kb=$row,$col shift=${upper ? 'on' : 'off'}';

  @override
  void dispose() {
    wipe();
    super.dispose();
  }
}
