import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:homedeck/core/app_paths.dart';
import 'package:homedeck/core/off_thread.dart';
import 'package:homedeck/core/placeholder_png.dart';
import 'package:path/path.dart' as p;

/// PNG tiles stored under the support directory and referenced relatively.
class IconCache {
  IconCache(
    this.paths, {
    Future<bool> Function(String path, Uint8List bytes)? nativeWrite,
    this.offThread = runInline,
  }) : _nativeWrite = nativeWrite;

  final AppPaths paths;

  /// Where scan-time PNG writes run ([runInIsolate] in the app).
  final OffThreadRunner offThread;

  /// Optional Win32 CreateFile write (set on Windows). Best-effort only —
  /// never awaited on the add critical path (Ally saw ready-marker via
  /// dart:io; tile writes must use that same helper, not block on the channel).
  final Future<bool> Function(String path, Uint8List bytes)? _nativeWrite;

  static const readyProbeName = '_homedeck_ready.png';

  Future<Directory> ensureReady() async {
    final dir = paths.iconsDir();
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    final probe = fileInIconsDir(readyProbeName);
    if (!probe.existsSync() || probe.lengthSync() <= 0) {
      writeBytesSync(probe, placeholderPng);
    }
    return dir;
  }

  /// Writes [bytes] to `icons/<appId>.png` beside [_homedeck_ready.png].
  ///
  /// Ready seed and tile adds share [writeBytesSync] so they cannot diverge
  /// on path join or flush semantics (Ally 43e9da7: ready PASS, zero tiles
  /// was an entry-point bug; this keeps IO identical either way).
  Future<String> writePng(String appId, Uint8List bytes) async {
    if (bytes.isEmpty) {
      throw ArgumentError.value(bytes, 'bytes', 'icon PNG bytes must be non-empty');
    }
    await ensureReady();
    final relative = paths.iconRelativeRef(appId);
    final file = fileInIconsDir(p.posix.basename(relative));
    writeBytesSync(file, bytes);
    if (!file.existsSync() || file.lengthSync() <= 0) {
      throw FileSystemException(
        'icon PNG was not present after write',
        file.path,
      );
    }
    return relative;
  }

  /// Absolute file under the live icons directory (same join as the ready probe).
  File fileInIconsDir(String fileName) {
    return File(p.join(paths.iconsDirectory, fileName));
  }

  /// Single durable write used by ready seed and every tile PNG.
  ///
  /// [flush] false skips FlushFileBuffers (the bytes are still complete for
  /// readers) for regenerable placeholders written on the UI isolate.
  void writeBytesSync(File file, Uint8List bytes, {bool flush = true}) {
    final payload = Uint8List.fromList(bytes);
    writeBytesToPathSync(file.path, payload, flush: flush);
    _kickNativeWrite(file.path, payload);
  }

  /// Same durable write as [writeBytesSync] for `icons/<appId>.png`, run via
  /// [offThread] so library scans never flush PNGs on the UI isolate.
  /// Returns the relative icon ref. Skips the native channel write (it runs
  /// on the platform thread, which is the UI thread).
  Future<String> writePngOffThread(String appId, Uint8List bytes) async {
    if (bytes.isEmpty) {
      throw ArgumentError.value(bytes, 'bytes', 'icon PNG bytes must be non-empty');
    }
    final relative = paths.iconRelativeRef(appId);
    await writePngsOffThread({appId: bytes});
    return relative;
  }

  /// Batch form of [writePngOffThread]: one off-thread hop for many tiles.
  Future<void> writePngsOffThread(Map<String, Uint8List> byAppId) {
    final files = <String, Uint8List>{
      for (final entry in byAppId.entries)
        fileInIconsDir(p.posix.basename(paths.iconRelativeRef(entry.key)))
            .path: entry.value,
    };
    final probe = fileInIconsDir(readyProbeName).path;
    return offThread(_writeAllTask(files, probe));
  }

  static void Function() _writeAllTask(
    Map<String, Uint8List> files,
    String readyProbe,
  ) =>
      () => _writeAllSync(files, readyProbe);

  static void _writeAllSync(Map<String, Uint8List> files, String readyProbe) {
    final probe = File(readyProbe);
    if (!probe.existsSync() || probe.lengthSync() <= 0) {
      writeBytesToPathSync(readyProbe, placeholderPng);
    }
    for (final entry in files.entries) {
      writeBytesToPathSync(entry.key, entry.value);
      final file = File(entry.key);
      if (!file.existsSync() || file.lengthSync() <= 0) {
        throw FileSystemException('icon PNG was not present after write', entry.key);
      }
    }
  }

  /// Temp + copy + final flushed overwrite. Isolate-safe (no instance state).
  static void writeBytesToPathSync(
    String path,
    Uint8List payload, {
    bool flush = true,
  }) {
    final file = File(path);
    file.parent.createSync(recursive: true);
    final temp = File('$path.tmp');
    temp.writeAsBytesSync(payload, flush: flush);
    try {
      temp.copySync(file.path);
    } on FileSystemException {
      file.writeAsBytesSync(payload, flush: flush);
    }
    if (temp.existsSync()) {
      try {
        temp.deleteSync();
      } on FileSystemException {
        // Best-effort.
      }
    }
    file.writeAsBytesSync(payload, flush: flush);
  }

  void _kickNativeWrite(String absolutePath, Uint8List bytes) {
    final native = _nativeWrite;
    if (native == null) {
      return;
    }
    // Fire-and-forget — awaiting MethodChannel after a successful dart:io
    // write stalled addRecord on Ally without helping the ready marker.
    unawaited(native(absolutePath, bytes).catchError((_) => false));
  }

  Future<Uint8List?> read(String relativeRef) async {
    final name = p.posix.basename(relativeRef);
    final file = fileInIconsDir(name);
    if (!file.existsSync()) {
      return null;
    }
    return file.readAsBytesSync();
  }

  /// Absolute path for [relativeRef] without touching the disk.
  String? pathFor(String? relativeRef) {
    if (relativeRef == null || relativeRef.isEmpty) {
      return null;
    }
    final name = p.posix.basename(relativeRef);
    if (name.isEmpty || name == '.' || name == '..') {
      return null;
    }
    return fileInIconsDir(name).path;
  }

  /// Tile PNGs already seen on disk. HomeDeck never deletes them, so a
  /// positive answer is final.
  final _present = <String>{};

  /// The tile PNG for [relativeRef], or null when it is not on disk.
  ///
  /// Called from widget builds (every Home / Library / layout tile). Dart's
  /// Windows existsSync opens the file, and a CI capture caught the window
  /// thread in that NtCreateFile for 3.2s under a tile rebuild (layout smoke
  /// hung probe). Only the first sighting touches the disk; misses are
  /// re-checked so a PNG written later is still found.
  File? absoluteFile(String? relativeRef) {
    if (relativeRef == null || relativeRef.isEmpty) {
      return null;
    }
    final name = p.posix.basename(relativeRef);
    if (name.isEmpty || name == '.' || name == '..') {
      return null;
    }
    final file = fileInIconsDir(name);
    if (_present.contains(file.path)) {
      return file;
    }
    if (!file.existsSync()) {
      return null;
    }
    _present.add(file.path);
    return file;
  }
}
