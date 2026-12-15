import 'dart:async';
import 'dart:collection';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:homedeck/core/art_file_image.dart';

/// Reads one image file and returns its border colour, or null.
typedef ArtColorReader = Future<Color?> Function(String path);

/// Dynamic borders: the focused game's art colour, one file at a time.
///
/// [colorFor] never blocks: a miss queues the path and returns null. Only
/// the newest request waits, so a fast D-pad scroll samples the tile focus
/// lands on rather than every tile it passed. Results stay in a small LRU.
class BorderColorCache extends ChangeNotifier {
  BorderColorCache({ArtColorReader? reader, this.capacity = 256})
    : _reader = reader ?? sampleArtColor;

  final ArtColorReader _reader;
  final int capacity;
  final LinkedHashMap<String, Color?> _colors = LinkedHashMap();
  String? _pending;
  bool _running = false;
  Completer<void>? _idle;

  /// Completes when nothing is queued or sampling (tests).
  Future<void> get idle => _idle?.future ?? Future<void>.value();

  /// Cached colour for [path]; null while it is sampled or when the art
  /// has no usable colour. Queues the path when [schedule] is true.
  Color? colorFor(String path, {bool schedule = true}) {
    if (_colors.containsKey(path)) {
      final color = _colors.remove(path);
      _colors[path] = color;
      return color;
    }
    if (schedule && path != _pending) {
      _pending = path;
      _idle ??= Completer<void>();
      if (!_running) {
        _running = true;
        scheduleMicrotask(_drain);
      }
    }
    return null;
  }

  Future<void> _drain() async {
    try {
      while (_pending != null) {
        final path = _pending!;
        _pending = null;
        Color? color;
        try {
          color = await _reader(path);
        } catch (_) {
          color = null;
        }
        _colors[path] = color;
        while (_colors.length > capacity) {
          _colors.remove(_colors.keys.first);
        }
        notifyListeners();
      }
    } finally {
      _running = false;
      final idle = _idle;
      _idle = null;
      idle?.complete();
    }
  }
}

/// Decode width for sampling; the engine scales on its IO thread.
const _sampleSize = 16;

/// Average the saturated pixels of [path] and lift the result into a
/// readable ring colour. The file read, decode and downscale run on the
/// engine's IO / raster threads; the UI isolate only sums 16×N pixels.
///
/// M84: runs inside the shared art decode slot so sampling never adds a
/// third concurrent decode + GPU readback during a fast focus sweep.
Future<Color?> sampleArtColor(String path) =>
    ArtFileImage.withDecodeSlot(() => _sampleArtColor(path));

Future<Color?> _sampleArtColor(String path) async {
  final buffer = await ui.ImmutableBuffer.fromFilePath(path);
  ui.ImageDescriptor? descriptor;
  ui.Codec? codec;
  ui.Image? image;
  try {
    descriptor = await ui.ImageDescriptor.encoded(buffer);
    final aspect = descriptor.height / descriptor.width;
    codec = await descriptor.instantiateCodec(
      targetWidth: _sampleSize,
      targetHeight: (_sampleSize * aspect).round().clamp(1, 64),
    );
    final frame = await codec.getNextFrame();
    image = frame.image;
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (data == null) {
      return null;
    }
    return borderColorFromRgba(data.buffer.asUint8List());
  } finally {
    image?.dispose();
    codec?.dispose();
    descriptor?.dispose();
    buffer.dispose();
  }
}

/// Saturation-weighted mean of RGBA [pixels], clamped to a vivid, mid-light
/// colour so the ring reads on dark and light art alike.
@visibleForTesting
Color? borderColorFromRgba(Uint8List pixels) {
  var r = 0.0;
  var g = 0.0;
  var b = 0.0;
  var weight = 0.0;
  for (var i = 0; i + 3 < pixels.length; i += 4) {
    if (pixels[i + 3] < 128) {
      continue;
    }
    final pr = pixels[i];
    final pg = pixels[i + 1];
    final pb = pixels[i + 2];
    final hi = [pr, pg, pb].reduce((a, c) => a > c ? a : c);
    final lo = [pr, pg, pb].reduce((a, c) => a < c ? a : c);
    final w = 0.05 + (hi - lo) / 255;
    r += pr * w;
    g += pg * w;
    b += pb * w;
    weight += w;
  }
  if (weight == 0) {
    return null;
  }
  final mean = Color.fromARGB(
    255,
    (r / weight).round(),
    (g / weight).round(),
    (b / weight).round(),
  );
  final hsl = HSLColor.fromColor(mean);
  return hsl
      .withSaturation(
        hsl.saturation < 0.15
            ? hsl.saturation
            : hsl.saturation.clamp(0.55, 1.0),
      )
      .withLightness(hsl.lightness.clamp(0.5, 0.7))
      .toColor();
}
