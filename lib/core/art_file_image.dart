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

  @override
  bool operator ==(Object other) =>
      other is ArtFileImage &&
      other.file.path == file.path &&
      other.revision == revision;
  @override
  int get hashCode => Object.hash(file.path, revision);
}
