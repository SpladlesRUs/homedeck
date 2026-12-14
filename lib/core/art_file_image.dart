import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

/// Largest decoded side any art surface may request (M84). Every surface
/// draws far below this; it only stops an odd-shaped user image (a 600×30000
/// banner) from becoming a texture near the D3D11 16384 px limit.
const maxArtDecodeSide = 4096;

/// Bounded art provider for every surface (M84): [file] decoded on the
/// engine's decode thread to fit inside [width]×[height] (aspect kept, never
/// upscaled). [height] defaults to twice [width] so tall art is bounded too —
/// a width-only ResizeImage leaves the height unbounded.
///
/// Surfaces that show the same file at similar sizes pass the same bounds so
/// they share one decode and one GPU texture (cache key = file, revision,
/// width, height, policy).
ImageProvider<Object> artImage(File file, {required int width, int? height}) {
  final w = width.clamp(1, maxArtDecodeSide);
  final h = (height ?? width * 2).clamp(1, maxArtDecodeSide);
  return ResizeImage(
    ArtFileImage(file),
    width: w,
    height: h,
    policy: ResizeImagePolicy.fit,
  );
}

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

  /// M84: at most this many art files are read + decoded (+ uploaded as a
  /// texture) at once. A fast D-pad sweep over a page of covers used to
  /// start a decode for every tile, hero and backdrop it passed, all landing
  /// on the GPU in the same few frames as the hero crossfade.
  static int maxConcurrentDecodes = 2;
  static int _decoding = 0;
  static final Queue<Completer<void>> _waiting = Queue();

  /// Decodes running or queued (tests / diagnostics).
  @visibleForTesting
  static int get decodesInFlight => _decoding + _waiting.length;

  static Future<void> _acquire() {
    if (_decoding < maxConcurrentDecodes) {
      _decoding++;
      return Future<void>.value();
    }
    final waiter = Completer<void>();
    _waiting.add(waiter);
    return waiter.future;
  }

  /// Newest request first: during a sweep the tile focus landed on (and its
  /// hero) is what the user is looking at; skipped-over tiles follow.
  static void _release() {
    if (_waiting.isNotEmpty) {
      _waiting.removeLast().complete();
    } else {
      _decoding--;
    }
  }

  // FileImage may retain a memory-mapped file for the codec's lifetime on
  // Windows. Read asynchronously into owned bytes so a visible image never
  // prevents its canonical override from being replaced or reset.
  //
  // M84: the first frame is decoded here, inside the decode slot, and the
  // codec is released before the image is handed to the cache. Art is
  // single-frame; nothing keeps a codec (or a second frame decode) alive
  // behind an image that is already on screen.
  Future<ImageInfo> _loadFrame(ImageDecoderCallback decode) =>
      withDecodeSlot(() async {
        final bytes = await _read();
        final codec = await decode(
          await ui.ImmutableBuffer.fromUint8List(bytes),
        );
        try {
          final frame = await codec.getNextFrame();
          return ImageInfo(
            image: frame.image,
            scale: scale,
            debugLabel: file.path,
          );
        } finally {
          codec.dispose();
        }
      });

  /// Runs [work] (an art decode) inside one of the shared decode slots.
  /// Other art readers (dynamic-border sampling) use it too.
  static Future<T> withDecodeSlot<T>(Future<T> Function() work) async {
    await _acquire();
    try {
      return await work();
    } finally {
      _release();
    }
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
      OneFrameImageStreamCompleter(_loadFrame(decode));

  @override
  bool operator ==(Object other) =>
      other is ArtFileImage &&
      other.file.path == file.path &&
      other.revision == revision;
  @override
  int get hashCode => Object.hash(file.path, revision);
}
