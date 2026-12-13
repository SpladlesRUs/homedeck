import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

/// Same-path replacements must change both the Image widget's provider and
/// ResizeImage's cache key. No file IO is performed while building a frame.
class ArtFileImage extends FileImage {
  ArtFileImage(super.file) : revision = _revisions[file.path] ?? 0;
  final int revision;
  static final Map<String, int> _revisions = {};

  /// Called after a canonical override at [path] was atomically replaced.
  ///
  /// Only the revision changes: every surface's provider (and therefore its
  /// ResizeImage key at any decode size) becomes a new cache entry, while
  /// images still painted keep their own handles until their widgets rebuild.
  /// Ally FAIL @ 4cbb04d (0xc0000005 at a null address right after a
  /// same-name cover replace): this used to call `imageCache.clear()` and
  /// `clearLiveImages()` once per slot, disposing every cached and live image
  /// in the app — including in-flight decodes and the images on screen —
  /// while the next focus move was already rebuilding the panel. Stale
  /// revisions now simply age out of the LRU cache.
  static void changed(String path) {
    _revisions[path] = (_revisions[path] ?? 0) + 1;
  }

  // FileImage may retain a memory-mapped file for the codec's lifetime on
  // Windows. Read asynchronously into owned bytes so a visible image never
  // prevents its canonical override from being replaced or reset.
  Future<ui.Codec> _load(
    Future<ui.Codec> Function(ui.ImmutableBuffer) decode,
  ) async {
    final bytes = await _read();
    return decode(await ui.ImmutableBuffer.fromUint8List(bytes));
  }

  /// The replace worker briefly holds the destination during MoveFileEx;
  /// retry that transient sharing violation instead of showing a broken tile.
  Future<Uint8List> _read() async {
    for (var attempt = 0; ; attempt++) {
      try {
        return await file.readAsBytes();
      } on FileSystemException catch (error) {
        if (!Platform.isWindows ||
            attempt >= 8 ||
            !{5, 32, 33}.contains(error.osError?.errorCode)) {
          rethrow;
        }
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
    }
  }

  @override
  ImageStreamCompleter loadImage(FileImage key, ImageDecoderCallback decode) =>
      MultiFrameImageStreamCompleter(
        codec: _load(decode),
        scale: scale,
        debugLabel: file.path,
      );

  @override
  bool operator ==(Object other) =>
      other is ArtFileImage &&
      other.file.path == file.path &&
      other.revision == revision;
  @override
  int get hashCode => Object.hash(file.path, revision);
}
