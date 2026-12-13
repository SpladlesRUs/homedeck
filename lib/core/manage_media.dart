import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:homedeck/core/game_art.dart';
import 'package:homedeck/core/off_thread.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;

const mediaExtensions = {'.png', '.jpg', '.jpeg', '.webp'};

class MediaEntry {
  const MediaEntry(this.path, {this.folder = false});
  final String path;
  final bool folder;
  String get name => p.basename(path);
}

/// All listing, decoding, resizing, encoding and persistence runs in a worker.
/// Closures are constructed by static helpers to avoid capturing the session.
class MediaSession extends ChangeNotifier {
  MediaSession({
    required this.gameId,
    required this.title,
    required this.root,
    required this.onChanged,
    this.offThread = runInIsolate,
    List<String>? folders,
  }) : folders = folders ?? defaultMediaFolders();
  final String gameId;
  final String title;
  final String root;
  final Future<void> Function() onChanged;
  final OffThreadRunner offThread;
  List<String> folders;
  List<MediaEntry> entries = [];
  ArtSlot slot = ArtSlot.cover;
  int row = 0;
  int column = 0;
  int focus = 0;
  int folderIndex = 0;
  String path = '';
  String message = '';
  bool browser = false;
  bool busy = false;
  bool _saving = false;
  bool _disposed = false;
  int _listing = 0;
  String get _recentPath => p.join(p.dirname(root), 'media_folders.json');
  String get directory => p.join(root, artSlugFor(title));
  MediaEntry? get selected =>
      entries.isEmpty ? null : entries[focus.clamp(0, entries.length - 1)];

  Future<void> initialize() async {
    final recent = await offThread(_readRecent(_recentPath));
    if (_disposed) return;
    folders = {...folders, ...recent}.toList();
    notifyListeners();
  }

  Future<void> choose(ArtSlot value) async {
    if (busy) return;
    slot = value;
    row = value.index;
    browser = true;
    message = '';
    await list(folders.isEmpty ? p.current : folders[folderIndex]);
  }

  Future<void> list(String value) async {
    final request = ++_listing;
    path = value;
    busy = true;
    entries = [];
    focus = 0;
    notifyListeners();
    try {
      final found = await offThread(_list(value));
      if (_disposed || request != _listing) return;
      entries = found;
      message = found.any((entry) => !entry.folder)
          ? ''
          : 'No images in this folder. Choose a subfolder or use LB/RB.';
    } catch (_) {
      if (_disposed || request != _listing) return;
      message = 'Could not read this folder. Try another folder.';
    } finally {
      if (!_disposed && request == _listing) {
        busy = false;
        notifyListeners();
      }
    }
  }

  void move(int dx, int dy) {
    if (busy) return;
    if (browser) {
      focus = (focus + dx + dy * 4).clamp(
        0,
        entries.isEmpty ? 0 : entries.length - 1,
      );
    } else {
      row = (row + dy).clamp(0, 4);
      column = (column + dx).clamp(0, 1);
      if (row < 4) slot = ArtSlot.values[row];
    }
    notifyListeners();
  }

  void shiftFolder(int delta) {
    if (!browser || busy || folders.isEmpty) return;
    folderIndex = (folderIndex + delta) % folders.length;
    list(folders[folderIndex]);
  }

  Future<void> confirm() async {
    if (busy) return;
    if (!browser) {
      if (row < 4) {
        if (column == 0) {
          await choose(slot);
        } else {
          await reset(slot);
        }
      }
      return;
    }
    final entry = selected;
    if (entry == null) return;
    if (entry.folder) {
      await list(entry.path);
    } else {
      await import(entry.path);
    }
  }

  Future<void> import(String source) async {
    if (busy) return;
    _saving = true;
    busy = true;
    message = 'Saving ${slot.name}…';
    notifyListeners();
    try {
      await offThread(_import(source, directory, slot));
      if (_disposed) return;
      // Notify even if remembering the folder fails: artwork is already saved.
      await onChanged();
      final folder = p.dirname(source);
      folders = [folder, ...folders.where((value) => value != folder)];
      try {
        await offThread(_saveRecent(_recentPath, folders));
      } catch (_) {
        /* Art remains saved. */
      }
      browser = false;
      message = '${slot.name} updated.';
    } catch (_) {
      message = 'Could not use this image. Choose a valid PNG, JPEG or WebP.';
    } finally {
      _saving = false;
      if (!_disposed) {
        busy = false;
        notifyListeners();
      }
    }
  }

  Future<void> reset(ArtSlot value) async {
    if (busy) return;
    slot = value;
    row = value.index;
    _saving = true;
    busy = true;
    notifyListeners();
    try {
      await offThread(_reset(directory, value));
      if (_disposed) return;
      await onChanged();
      message = '${value.name} reset to default.';
    } catch (_) {
      message = 'Could not reset ${value.name}. Try again.';
    } finally {
      _saving = false;
      if (!_disposed) {
        busy = false;
        notifyListeners();
      }
    }
  }

  /// B cancels browsing, never mutates art. Saving cannot be dismissed midway.
  bool back() {
    if (_saving) return false;
    if (browser) {
      browser = false;
      ++_listing;
      busy = false;
      notifyListeners();
      return false;
    }
    return true;
  }

  @override
  void dispose() {
    _disposed = true;
    ++_listing;
    super.dispose();
  }

  static List<MediaEntry> Function() _list(String dir) => () {
    final found = Directory(dir).listSync(followLinks: false);
    final folders =
        found
            .whereType<Directory>()
            .map((d) => MediaEntry(d.path, folder: true))
            .toList()
          ..sort(
            (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
          );
    final files =
        found
            .whereType<File>()
            .where(
              (f) =>
                  mediaExtensions.contains(p.extension(f.path).toLowerCase()),
            )
            .map((f) => MediaEntry(f.path))
            .toList()
          ..sort(
            (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
          );
    return [
      if (p.dirname(dir) != dir) MediaEntry(p.dirname(dir), folder: true),
      ...folders,
      ...files,
    ];
  };

  static void Function() _import(
    String source,
    String dir,
    ArtSlot slot,
  ) => () {
    final file = File(source);
    if (!mediaExtensions.contains(p.extension(source).toLowerCase()) ||
        file.lengthSync() > 128 * 1024 * 1024) {
      throw const FormatException('Unsupported image');
    }
    final decoded = img.decodeImage(file.readAsBytesSync());
    if (decoded == null) throw const FormatException('Invalid image');
    final maxSize = slot == ArtSlot.hero
        ? 1920
        : slot == ArtSlot.icon
        ? 512
        : 1200;
    final oriented = img.bakeOrientation(decoded);
    final resized = oriented.width > maxSize || oriented.height > maxSize
        ? img.copyResize(
            oriented,
            width: oriented.width >= oriented.height ? maxSize : null,
            height: oriented.height > oriented.width ? maxSize : null,
          )
        : oriented;
    final bytes = img.encodePng(resized);
    Directory(dir).createSync(recursive: true);
    final destination = p.join(dir, '${slot.name}.png');
    // Atomic same-name replace: the complete PNG is made durable under a
    // unique name, then MoveFileEx swaps it in. Readers see either the old
    // or the new file, never a truncated one, and a leftover temp from an
    // earlier failure can never be renamed over the override.
    final temp = File(
      p.join(
        dir,
        '.${slot.name}.$pid.${DateTime.now().microsecondsSinceEpoch}.tmp',
      ),
    );
    try {
      temp.writeAsBytesSync(bytes, flush: true);
      _changeFile(() => temp.renameSync(destination));
    } finally {
      if (temp.existsSync()) {
        try {
          temp.deleteSync();
        } on FileSystemException {
          /* Best effort; never a canonical name. */
        }
      }
    }
    // Delete alternative extensions only after a valid replacement is durable.
    _removeAlternates(dir, slot, keep: destination);
  };

  static void _removeAlternates(String dir, ArtSlot slot, {String? keep}) {
    if (!Directory(dir).existsSync()) return;
    final stems = switch (slot) {
      ArtSlot.cover => {'cover', 'box', 'grid'},
      ArtSlot.hero => {'hero', 'background'},
      _ => {slot.name},
    };
    for (final file in Directory(
      dir,
    ).listSync(followLinks: false).whereType<File>()) {
      if (file.path != keep &&
          stems.contains(p.basenameWithoutExtension(file.path).toLowerCase()) &&
          mediaExtensions.contains(p.extension(file.path).toLowerCase())) {
        _changeFile(file.deleteSync);
      }
    }
  }

  /// Windows image decoding may briefly hold a file without delete sharing.
  /// Retry that transient lock on the worker, leaving the window responsive.
  static void _changeFile(void Function() action) {
    for (var attempt = 0; ; attempt++) {
      try {
        action();
        return;
      } on FileSystemException catch (error) {
        if (!Platform.isWindows ||
            attempt >= 20 ||
            !{5, 32, 33}.contains(error.osError?.errorCode)) {
          rethrow;
        }
        sleep(const Duration(milliseconds: 25));
      }
    }
  }

  static void Function() _reset(String dir, ArtSlot slot) =>
      () => _removeAlternates(dir, slot);
  static List<String> Function() _readRecent(String path) => () {
    try {
      return (jsonDecode(File(path).readAsStringSync()) as List)
          .whereType<String>()
          .take(12)
          .toList();
    } catch (_) {
      return [];
    }
  };
  static void Function() _saveRecent(String path, List<String> folders) => () {
    final file = File(path);
    file.parent.createSync(recursive: true);
    final temp = File('$path.tmp');
    temp.writeAsStringSync(jsonEncode(folders.take(12).toList()), flush: true);
    temp.renameSync(path);
  };
}

List<String> defaultMediaFolders() {
  final env = Platform.environment;
  final home = env['USERPROFILE'] ?? env['HOME'] ?? p.current;
  return {
    if (env['HOMEDECK_MEDIA_ROOTS'] case final String roots)
      ...roots.split(Platform.isWindows ? ';' : ':').where((s) => s.isNotEmpty),
    p.join(home, 'Pictures'),
    p.join(home, 'Downloads'),
  }.toList();
}
