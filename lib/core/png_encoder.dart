import 'dart:io';
import 'dart:typed_data';

/// Minimal RGBA8 → PNG encoder (filter 0, zlib) that runs in any isolate.
///
/// Icon extraction encodes off the UI isolate (M63); `dart:ui` image codecs
/// are only available on the root isolate.
Uint8List encodePngRgba(Uint8List rgba, int width, int height) {
  final stride = width * 4;
  if (rgba.length != stride * height) {
    throw ArgumentError.value(rgba.length, 'rgba', 'expected ${stride * height} bytes');
  }
  final raw = Uint8List(height * (stride + 1));
  for (var y = 0; y < height; y++) {
    final dst = y * (stride + 1);
    raw[dst] = 0;
    raw.setRange(dst + 1, dst + 1 + stride, rgba, y * stride);
  }
  final ihdr = ByteData(13)
    ..setUint32(0, width)
    ..setUint32(4, height)
    ..setUint8(8, 8) // bit depth
    ..setUint8(9, 6) // colour type RGBA
    ..setUint8(10, 0)
    ..setUint8(11, 0)
    ..setUint8(12, 0);
  final out = BytesBuilder(copy: false)
    ..add(const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
  _chunk(out, 'IHDR', ihdr.buffer.asUint8List());
  _chunk(out, 'IDAT', Uint8List.fromList(ZLibEncoder(level: 6).convert(raw)));
  _chunk(out, 'IEND', Uint8List(0));
  return out.takeBytes();
}

void _chunk(BytesBuilder out, String type, Uint8List data) {
  final typeBytes = Uint8List.fromList(type.codeUnits);
  final len = ByteData(4)..setUint32(0, data.length);
  out
    ..add(len.buffer.asUint8List())
    ..add(typeBytes)
    ..add(data);
  var crc = 0xFFFFFFFF;
  crc = _crcUpdate(crc, typeBytes);
  crc = _crcUpdate(crc, data);
  final crcBytes = ByteData(4)..setUint32(0, crc ^ 0xFFFFFFFF);
  out.add(crcBytes.buffer.asUint8List());
}

final Uint32List _crcTable = () {
  final table = Uint32List(256);
  for (var n = 0; n < 256; n++) {
    var c = n;
    for (var k = 0; k < 8; k++) {
      c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
    }
    table[n] = c;
  }
  return table;
}();

int _crcUpdate(int crc, Uint8List bytes) {
  var c = crc;
  for (final b in bytes) {
    c = _crcTable[(c ^ b) & 0xFF] ^ (c >> 8);
  }
  return c;
}
