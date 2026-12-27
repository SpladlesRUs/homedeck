import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:homedeck/core/first_run.dart';

/// M94 Settings "ROM folders" (iiSU Settings → Library: "Add game library
/// folder"). HomeDeck scanned one ROM folder; a handheld often keeps ROMs
/// in more than one place (internal drive and microSD card). Every linked
/// folder is walked by one ROM scan; the first one is still saved as
/// `romRoot` (first-run setup and older builds read it), the rest as
/// `extraRomFolders`.

/// Most ROM folders Settings links (one primary + seven more).
const int kMaxRomFolders = 8;

/// Comparison key of a Windows-style path: separators unified, trailing
/// separators dropped, case folded (`D:\Roms\` == `d:/roms`).
String romFolderKey(String path) {
  var key = path.trim().replaceAll('/', r'\').toLowerCase();
  while (key.length > 1 && key.endsWith(r'\')) {
    key = key.substring(0, key.length - 1);
  }
  return key;
}

/// True when [path] is [folder] or lies below it.
bool isInsideRomFolder(String path, String folder) {
  final child = romFolderKey(path);
  final parent = romFolderKey(folder);
  if (parent.isEmpty) {
    return false;
  }
  return child == parent || child.startsWith('$parent\\');
}

/// [primary] then [extra], blanks dropped and duplicates (by
/// [romFolderKey]) kept once, first wins.
List<String> romFolderList(String? primary, Iterable<String> extra) {
  final seen = <String>{};
  final out = <String>[];
  for (final raw in [?primary, ...extra]) {
    final path = raw.trim();
    if (path.isEmpty || !seen.add(romFolderKey(path))) {
      continue;
    }
    out.add(path);
  }
  return List<String>.unmodifiable(out);
}

/// Why [path] can or cannot be linked next to [existing].
enum RomFolderAdd {
  /// New folder; it is linked.
  added,

  /// The same folder is already linked.
  duplicate,

  /// The folder lies inside a linked folder, whose scan already walks it.
  inside,

  /// [kMaxRomFolders] folders are linked already.
  full,
}

/// The [RomFolderAdd] outcome of linking [path] after [existing].
RomFolderAdd checkRomFolderAdd(List<String> existing, String path) {
  final key = romFolderKey(path);
  for (final folder in existing) {
    if (romFolderKey(folder) == key) {
      return RomFolderAdd.duplicate;
    }
  }
  for (final folder in existing) {
    if (isInsideRomFolder(path, folder)) {
      return RomFolderAdd.inside;
    }
  }
  if (existing.length >= kMaxRomFolders) {
    return RomFolderAdd.full;
  }
  return RomFolderAdd.added;
}

/// The linked folder whose scan already covers [path] (for the "inside"
/// message), or null.
String? coveringRomFolder(List<String> existing, String path) {
  for (final folder in existing) {
    if (isInsideRomFolder(path, folder)) {
      return folder;
    }
  }
  return null;
}

/// `settings-rom-remove` peer / button text for [folder]: armed asks for a
/// second press and names the [games] that leave the Library with it.
String romFolderRemoveLabel({required bool armed, required int games}) {
  if (!armed) {
    return 'Remove';
  }
  return games == 0
      ? 'Press again to remove'
      : 'Press again: remove + $games ${games == 1 ? 'game' : 'games'}';
}

/// Browser rows that are not folders.
const String kRomBrowseUseRow = '<use>';
const String kRomBrowseUpRow = '<up>';

/// The Settings ROM folder browser: the starting places (drives, home,
/// Documents, Downloads, [kRomBrowseRootsEnv]), then folders below them.
/// Inside a folder the first two rows are "Add this folder" and "Up".
/// Controller-only: D-pad moves, A opens / adds, B goes up (closes at the
/// starting places). Never launches anything.
class RomFolderSession extends ChangeNotifier {
  RomFolderSession({
    List<String> Function()? roots,
    Future<List<String>> Function(String path)? list,
  }) : _roots = roots ?? setupFolderRootsSync,
       _list = list ?? _listOffThread;

  final List<String> Function() _roots;
  final Future<List<String>> Function(String path) _list;

  static Future<List<String>> _listOffThread(String path) =>
      compute(listSetupSubfoldersSync, path);

  /// Folder being listed; null = the starting places.
  String? path;
  List<String> folders = const [];
  List<String> _rootPaths = const [];
  int selected = 0;
  bool busy = false;
  var _seq = 0;
  var _disposed = false;

  /// Rows on screen: inside a folder "Add this folder" and "Up" first.
  List<String> get rows => [
    if (path != null) ...[kRomBrowseUseRow, kRomBrowseUpRow],
    ...folders,
  ];

  String? get selectedRow {
    final all = rows;
    return selected >= 0 && selected < all.length ? all[selected] : null;
  }

  /// True when [folder] is one of the starting places (or a drive root):
  /// Up from it returns to the starting places.
  bool _isRoot(String folder) {
    final key = romFolderKey(folder);
    return _rootPaths.any((root) => romFolderKey(root) == key) ||
        setupParentFolder(folder) == null;
  }

  /// "Up" row text: back to the starting places from one of them.
  String get upLabel {
    final folder = path;
    return folder == null || _isRoot(folder) ? 'Back to drives' : 'Up';
  }

  /// `rom-folders-state` browser part, e.g.
  /// `browse=folder path=D:\Games focus=Roms items=3 busy=false`.
  String get status {
    final row = selectedRow;
    final focus = switch (row) {
      null => 'none',
      kRomBrowseUseRow => 'use',
      kRomBrowseUpRow => 'up',
      final folder => folder,
    };
    return 'browse=${path == null ? 'roots' : 'folder'} path=${path ?? ''} '
        'focus=$focus items=${folders.length} busy=$busy';
  }

  void initialize() => unawaited(_open(null));

  Future<void> _open(String? folder, {String? select}) async {
    final seq = ++_seq;
    path = folder;
    busy = true;
    folders = const [];
    selected = 0;
    notifyListeners();
    List<String> items;
    try {
      if (folder == null) {
        _rootPaths = _roots();
        items = _rootPaths;
      } else {
        items = await _list(folder);
      }
    } catch (_) {
      items = const [];
    }
    if (_disposed || seq != _seq) {
      return;
    }
    folders = List<String>.unmodifiable(items);
    busy = false;
    final offset = folder == null ? 0 : 2;
    var index = -1;
    if (select != null) {
      final key = romFolderKey(select);
      index = items.indexWhere((item) => romFolderKey(item) == key);
    }
    if (index >= 0) {
      selected = index + offset;
    } else {
      // Inside a folder land on its first subfolder, else "Add this
      // folder" (a leaf folder is usually the one being looked for).
      selected = folder != null && items.isNotEmpty ? offset : 0;
    }
    notifyListeners();
  }

  /// D-pad: up / down (and left / right) move one row; clamped.
  bool move(int delta) {
    final count = rows.length;
    if (busy || count == 0 || delta == 0) {
      return false;
    }
    final next = (selected + delta).clamp(0, count - 1);
    if (next == selected) {
      return false;
    }
    selected = next;
    notifyListeners();
    return true;
  }

  /// Select row [index] (a tap) without activating it.
  void focusRow(int index) {
    if (busy || index < 0 || index >= rows.length || index == selected) {
      return;
    }
    selected = index;
    notifyListeners();
  }

  /// A: open a folder or go up (null), or the folder to add ("Add this
  /// folder").
  String? activate() {
    if (busy) {
      return null;
    }
    final row = selectedRow;
    switch (row) {
      case null:
        return null;
      case kRomBrowseUseRow:
        return path;
      case kRomBrowseUpRow:
        back();
        return null;
      case final folder:
        unawaited(_open(folder));
        return null;
    }
  }

  /// B: up one folder (a starting place or a drive root goes back to the
  /// starting places). True when the browser should close (already at the
  /// starting places).
  bool back() {
    final folder = path;
    if (folder == null) {
      return true;
    }
    unawaited(
      _open(_isRoot(folder) ? null : setupParentFolder(folder), select: folder),
    );
    return false;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
