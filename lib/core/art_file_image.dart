import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

/// Same-path replacements must change both the Image widget's provider and
/// ResizeImage's cache key. No file IO is performed while building a frame.
class ArtFileImage extends FileImage {
  ArtFileImage(super.file) : revision = _revisions[file.path] ?? 0;
  final int revision;
  static final Map<String, int> _revisions = {};
  static void changed(String path) {
    _revisions[path] = (_revisions[path] ?? 0) + 1;
    // Includes ResizeImage keys at every surface's decode size.
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
  }

  // FileImage may retain a memory-mapped file for the codec's lifetime on
  // Windows. Read asynchronously into owned bytes so a visible image never
  // prevents its canonical override from being replaced or reset.
  Future<ui.Codec> _load(
    Future<ui.Codec> Function(ui.ImmutableBuffer) decode,
  ) async {
    final bytes = await file.readAsBytes();
    return decode(await ui.ImmutableBuffer.fromUint8List(bytes));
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
