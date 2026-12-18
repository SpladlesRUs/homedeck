import 'dart:convert';
import 'dart:io';

import 'package:homedeck/core/steamgriddb.dart';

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
    SteamGridDb? onlineService,
  }) : onlineService = onlineService ?? SteamGridDb(),
       folders = folders ?? defaultMediaFolders();
  final SteamGridDb onlineService;
  bool online = false;
  bool enteringKey = false;
  String _keyDraft = '';
  int keyFocus = 0;
  static const keyRows = <List<String>>[
    ['0', '1', '2', '3', '4', '5', '6', '7'],
    ['8', '9', 'a', 'b', 'c', 'd', 'e', 'f'],
    ['Delete', 'Clear', 'Save'],
  ];
  String get maskedKey => '•' * _keyDraft.length;
  int onlineRow = 0;
  List<CoverChoice> onlineChoices = [];
  bool choosingCovers = false;
  Uint8List? preview;
  CoverChoice? previewChoice;
  bool get closeSelected => !online && !browser && row == 4;

  void openOnline() {
    if (busy) return;
    online = true;
    onlineRow = 0;
    message = '';
    notifyListeners();
  }

  void editKey() {
    if (busy) return;
    enteringKey = true;
    _keyDraft = '';
    keyFocus = 0;
    notifyListeners();
  }

  void typeKey(String value) {
    if (!enteringKey || busy) return;
    if (value == 'Delete') {
      if (_keyDraft.isNotEmpty) {
        _keyDraft = _keyDraft.substring(0, _keyDraft.length - 1);
      }
    } else if (value == 'Clear') {
      _keyDraft = '';
    } else if (RegExp(r'^[a-fA-F0-9]$').hasMatch(value) &&
        _keyDraft.length < 32) {
      _keyDraft += value;
    }
    notifyListeners();
  }

  Future<void> pressKey(int r, int c) async {
    keyFocus = r * 8 + c;
    final key = keyRows[r][c];
    if (key == 'Save') {
      if (_keyDraft.length != 32) {
        message = 'Enter all 32 hexadecimal characters before saving.';
        notifyListeners();
        return;
      }
      await _onlineWrite(() async {
        await onlineService.credentials.write(_keyDraft);
        _keyDraft = '';
        enteringKey = false;
        message = 'API key saved for this Windows user.';
      });
    } else {
      typeKey(key);
    }
  }

  Future<void> removeKey() => _onlineWrite(() async {
    await onlineService.credentials.remove();
    _keyDraft = '';
    message =
        'API key removed. Downloaded and local artwork remains available.';
  });
  Future<void> searchOnline() =>
      _onlineLookup(() => onlineService.search(title), (choices) {
        onlineChoices = choices;
        choosingCovers = false;
        preview = null;
        previewChoice = null;
        onlineRow = choices.isEmpty ? 1 : 4;
        message = choices.isEmpty
            ? 'No matching games. Local artwork is still available.'
            : 'Choose the matching game.';
      });

  Future<void> selectOnline(int index) async {
    if (index < 0 || index >= onlineChoices.length) return;
    final choice = onlineChoices[index];
    if (!choosingCovers) {
      await _onlineLookup(() => onlineService.covers(choice.id), (choices) {
        onlineChoices = choices;
        choosingCovers = true;
        onlineRow = choices.isEmpty ? 1 : 4;
        preview = null;
        previewChoice = null;
        message = choices.isEmpty
            ? 'No static portrait covers found.'
            : 'Choose a cover to preview. Saving is a separate action.';
      });
    } else {
      await _onlineLookup(
        () async {
          final bytes = await onlineService.download(choice);
          return offThread(_normalizeCover(bytes));
        },
        (normalized) {
          preview = normalized;
          previewChoice = choice;
          onlineRow = 0;
          message =
              'Preview ready. Select Save cover to replace the cover override.';
        },
      );
    }
  }

  int _onlineGeneration = 0;
  bool get canGoBack => !_saving;

  /// Read-only requests may be abandoned or superseded. Only the current
  /// generation may publish data, errors or busy state; writes keep their
  /// separate dismissal guard until persistence and refresh finish.
  Future<void> _onlineLookup<T>(
    Future<T> Function() lookup,
    void Function(T) apply,
  ) async {
    if (_saving || _disposed || !online) return;
    final generation = ++_onlineGeneration;
    bool current() => !_disposed && online && generation == _onlineGeneration;
    busy = true;
    notifyListeners();
    try {
      final result = await lookup();
      if (current()) apply(result);
    } on CoverFailure catch (error) {
      if (current()) message = error.message;
    } catch (_) {
      if (current()) {
        message = 'Could not complete this action. Check the key, connection or file permissions and retry.';
      }
    } finally {
      if (current()) {
        busy = false;
        notifyListeners();
      }
    }
  }

  Future<void> saveOnline() => _onlineWrite(() async {
    final bytes = preview;
    if (bytes == null) {
      message = 'Choose a cover to preview first.';
      return;
    }
    await offThread(_writeCover(directory, bytes));
    if (_disposed) return;
    await onChanged();
    message =
        'Cover saved. Available offline; Reset cover removes this override.';
  });
  Future<void> _onlineWrite(Future<void> Function() action) async {
    if (busy) return;
    ++_onlineGeneration;
    busy = true;
    _saving = true;
    notifyListeners();
    try {
      await action();
    } on CoverFailure catch (error) {
      message = error.message;
    } catch (_) {
      message = 'Could not complete this action. Check the key, connection or file permissions and retry.';
    } finally {
      _saving = false;
      if (!_disposed) {
        busy = false;
        notifyListeners();
      }
    }
  }

  static Uint8List Function() _normalizeCover(Uint8List bytes) =>
      () => normalizeOnlineCover(bytes);
  static void Function() _writeCover(String dir, Uint8List bytes) =>
      () => _persistPng(dir, ArtSlot.cover, bytes);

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
  String get directory => gameArtDirectory(root, gameId);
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
    if (online) {
      if (enteringKey) {
        var r = keyFocus ~/ 8;
        var c = keyFocus % 8;
        r = (r + dy).clamp(0, keyRows.length - 1);
        c = (c + dx).clamp(0, keyRows[r].length - 1);
        keyFocus = r * 8 + c;
      } else {
        onlineRow = (onlineRow + dy).clamp(0, 3 + onlineChoices.length);
      }
    } else if (browser) {
      focus = (focus + dx + dy * 4).clamp(
        0,
        entries.isEmpty ? 0 : entries.length - 1,
      );
    } else {
      row = (row + dy).clamp(0, 5);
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
    if (online) {
      if (enteringKey) {
        await pressKey(keyFocus ~/ 8, keyFocus % 8);
        return;
      }
      switch (onlineRow) {
        case 0:
          await saveOnline();
        case 1:
          await searchOnline();
        case 2:
          editKey();
        case 3:
          await removeKey();
        default:
          if (onlineRow - 4 < onlineChoices.length) {
            await selectOnline(onlineRow - 4);
          }
      }
      return;
    }
    if (!browser) {
      if (row == 5) {
        openOnline();
        return;
      }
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
    if (online) {
      ++_onlineGeneration;
      busy = false;
      if (enteringKey) {
        enteringKey = false;
        _keyDraft = '';
      } else {
        online = false;
        preview = null;
        previewChoice = null;
        onlineChoices = [];
        choosingCovers = false;
        message = '';
      }
      notifyListeners();
      return false;
    }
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
    _keyDraft = '';
    preview = null;
    _disposed = true;
    ++_onlineGeneration;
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

  static void Function() _import(String source, String dir, ArtSlot slot) =>
      () {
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
        _persistPng(dir, slot, bytes);
      };

  static void _persistPng(String dir, ArtSlot slot, List<int> bytes) {
    final destination = p.join(dir, '${slot.name}.png');
    _writeAtomic(destination, bytes);
    // Delete alternatives only after a valid replacement is durable.
    _removeAlternates(dir, slot, keep: destination);
  }

  static void _writeAtomic(String destination, List<int> bytes) {
    final dir = p.dirname(destination);
    Directory(dir).createSync(recursive: true);
    // Atomic same-name replace: the complete payload is made durable under a
    // unique name, then MoveFileEx swaps it in. Readers see either the old
    // or the new file, never a truncated one, and a leftover temp from an
    // earlier failure can never be renamed over the override.
    final temp = File(
      p.join(
        dir,
        '.${p.basename(destination)}.$pid.${DateTime.now().microsecondsSinceEpoch}.tmp',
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
  }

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

  static void Function() _reset(String dir, ArtSlot slot) => () {
    // Record the reset before removing owned art. A failed write leaves the
    // image intact; a completed reset can never fall back to shared legacy art.
    _writeAtomic(gameArtResetPath(dir, slot), utf8.encode('reset-v1\n'));
    _removeAlternates(dir, slot);
  };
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
