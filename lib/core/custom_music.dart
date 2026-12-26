/// M92 Settings "Custom music" (iiSU Settings → Audio → Add Custom Music):
/// a controller file browser that picks one of the user's audio files as
/// home music. Listing runs off the UI isolate; the session is driven by
/// the D-pad (move), A (activate) and B (back) like Manage Media.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:homedeck/core/first_run.dart';
import 'package:path/path.dart' as p;

/// Audio files the browser lists (Windows Media Foundation decodes these;
/// `.ogg` / `.flac` need the codecs Windows ships on most handhelds). A
/// file that will not play falls back to the playlist.
const Set<String> kCustomMusicExtensions = {
  '.mp3',
  '.m4a',
  '.aac',
  '.wav',
  '.wma',
  '.flac',
  '.ogg',
};

/// Extra folders the browser lists first (`;`-separated). Lets a harness
/// reach a fixture music folder without walking from a drive root.
const String kMusicBrowseRootsEnv = 'HOMEDECK_MUSIC_ROOTS';

/// Most entries (folders + files) one listing shows.
const int kCustomMusicListLimit = 400;

bool isCustomMusicFile(String path) {
  final context = path.contains(r'\') ? p.windows : p.context;
  return kCustomMusicExtensions.contains(context.extension(path).toLowerCase());
}

class MusicEntry {
  const MusicEntry(this.path, {required this.folder});

  final String path;
  final bool folder;

  String get name {
    final context = path.contains(r'\') ? p.windows : p.context;
    final base = context.basename(path);
    // A drive root (`D:\`) has no basename.
    return base.isEmpty ? path : base;
  }

  @override
  bool operator ==(Object other) =>
      other is MusicEntry && other.path == path && other.folder == folder;

  @override
  int get hashCode => Object.hash(path, folder);
}

/// Starting places: [kMusicBrowseRootsEnv] entries, the user's Music and
/// Downloads folders, their home, then the drives Windows reports. Missing
/// folders are left out (drives are never probed).
List<String> musicBrowseRootsSync() {
  final env = Platform.environment;
  final home = env['USERPROFILE'] ?? env['HOME'];
  final sep = Platform.pathSeparator;
  final seen = <String>{};
  final roots = <String>[];
  void add(String path, {required bool probe}) {
    final key = Platform.isWindows ? path.toLowerCase() : path;
    if (!seen.add(key)) {
      return;
    }
    if (probe) {
      try {
        if (!Directory(path).existsSync()) {
          return;
        }
      } on FileSystemException {
        return;
      }
    }
    roots.add(path);
  }

  for (final path in (env[kMusicBrowseRootsEnv] ?? '').split(';')) {
    final trimmed = path.trim();
    if (trimmed.isNotEmpty) {
      add(trimmed, probe: true);
    }
  }
  if (home != null && home.isNotEmpty) {
    add('$home${sep}Music', probe: true);
    add('$home${sep}Downloads', probe: true);
    add(home, probe: true);
  }
  for (final drive in windowsDriveRootsSync()) {
    add(drive, probe: false);
  }
  return roots;
}

/// Visible subfolders of [path] (sorted), then its audio files (sorted),
/// at most [kCustomMusicListLimit]. Hidden / system-looking names (`.x`,
/// `$x`) are skipped; an unreadable folder lists as empty. Sync and
/// sendable.
List<MusicEntry> listMusicFolderSync(String path) {
  final folders = <String>[];
  final files = <String>[];
  try {
    for (final entity in Directory(path).listSync(followLinks: false)) {
      final name = p.basename(entity.path);
      if (name.isEmpty || name.startsWith('.') || name.startsWith(r'$')) {
        continue;
      }
      if (entity is Directory) {
        folders.add(entity.path);
      } else if (entity is File && isCustomMusicFile(entity.path)) {
        files.add(entity.path);
      }
      if (folders.length + files.length >= kCustomMusicListLimit) {
        break;
      }
    }
  } on FileSystemException {
    return const [];
  }
  int byName(String a, String b) => a.toLowerCase().compareTo(b.toLowerCase());
  folders.sort(byName);
  files.sort(byName);
  return [
    for (final folder in folders) MusicEntry(folder, folder: true),
    for (final file in files) MusicEntry(file, folder: false),
  ];
}

/// What A on a browser row asks HomeScreen to do.
sealed class MusicPickerResult {
  const MusicPickerResult();
}

/// Use [path] as the custom music file.
class MusicPicked extends MusicPickerResult {
  const MusicPicked(this.path);
  final String path;
}

/// Forget the custom music file.
class MusicRemoved extends MusicPickerResult {
  const MusicRemoved();
}

/// The browser: the starting places (with a "Stop using custom music" row
/// first while a file is set), then folders and files below them.
class MusicPickerSession extends ChangeNotifier {
  MusicPickerSession({
    this.current,
    List<String> Function()? roots,
    Future<List<MusicEntry>> Function(String path)? list,
  }) : _roots = roots ?? musicBrowseRootsSync,
       _list = list ?? _listOffThread;

  /// The custom file already set (null = none); shows the remove row.
  final String? current;
  final List<String> Function() _roots;
  final Future<List<MusicEntry>> Function(String path) _list;

  static Future<List<MusicEntry>> _listOffThread(String path) =>
      compute(listMusicFolderSync, path);

  /// Folder being listed; null = the starting places.
  String? path;
  List<MusicEntry> entries = const [];
  List<String> _rootPaths = const [];
  int selected = 0;
  bool busy = false;
  var _seq = 0;
  var _disposed = false;

  bool get hasRemoveRow => path == null && current != null;

  /// Rows on screen: the remove row (index 0 when shown), then [entries].
  int get rowCount => entries.length + (hasRemoveRow ? 1 : 0);

  /// The entry under the selection; null on the remove row or when empty.
  MusicEntry? get selectedEntry {
    final i = selected - (hasRemoveRow ? 1 : 0);
    return i >= 0 && i < entries.length ? entries[i] : null;
  }

  bool get removeSelected => hasRemoveRow && selected == 0;

  /// `custom-music-state` picker part, e.g.
  /// `picker=folder path=C:\Music focus=song.mp3 items=3`.
  String get status {
    final focus = removeSelected ? 'remove' : (selectedEntry?.name ?? 'none');
    return 'picker=${path == null ? 'roots' : 'folder'} path=${path ?? ''} '
        'focus=$focus items=${entries.length} busy=$busy';
  }

  void initialize() => unawaited(_open(null));

  Future<void> _open(String? folder, {String? select}) async {
    final seq = ++_seq;
    path = folder;
    busy = true;
    entries = const [];
    selected = 0;
    notifyListeners();
    List<MusicEntry> items;
    try {
      if (folder == null) {
        _rootPaths = _roots();
        items = [for (final root in _rootPaths) MusicEntry(root, folder: true)];
      } else {
        items = await _list(folder);
      }
    } catch (_) {
      items = const [];
    }
    if (_disposed || seq != _seq) {
      return;
    }
    entries = items;
    busy = false;
    final offset = hasRemoveRow ? 1 : 0;
    var index = -1;
    if (select != null) {
      final key = _key(select);
      index = items.indexWhere((e) => _key(e.path) == key);
    }
    if (index < 0 && folder != null) {
      // Inside a folder, land on its first audio file when there is one.
      index = items.indexWhere((e) => !e.folder);
    }
    selected = index < 0 ? 0 : index + offset;
    notifyListeners();
  }

  static String _key(String path) =>
      Platform.isWindows || path.contains(r'\') ? path.toLowerCase() : path;

  /// D-pad: up / down (and left / right) move one row; clamped.
  bool move(int delta) {
    if (busy || rowCount == 0 || delta == 0) {
      return false;
    }
    final next = (selected + delta).clamp(0, rowCount - 1);
    if (next == selected) {
      return false;
    }
    selected = next;
    notifyListeners();
    return true;
  }

  /// Select row [index] (a tap) without activating it.
  void focusRow(int index) {
    if (busy || index < 0 || index >= rowCount || index == selected) {
      return;
    }
    selected = index;
    notifyListeners();
  }

  /// A: open a folder (null result), or return the pick / removal.
  MusicPickerResult? activate() {
    if (busy) {
      return null;
    }
    if (removeSelected) {
      return const MusicRemoved();
    }
    final entry = selectedEntry;
    if (entry == null) {
      return null;
    }
    if (!entry.folder) {
      return MusicPicked(entry.path);
    }
    unawaited(_open(entry.path));
    return null;
  }

  /// B: up one folder (a starting place or a drive root goes back to the
  /// starting places). True when the browser should close (already at the
  /// starting places).
  bool back() {
    final folder = path;
    if (folder == null) {
      return true;
    }
    final key = _key(folder);
    final isRoot = _rootPaths.any((root) => _key(root) == key);
    final parent = isRoot ? null : setupParentFolder(folder);
    unawaited(_open(parent, select: folder));
    return false;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
