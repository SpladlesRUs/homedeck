import 'dart:convert';
import 'dart:io';

// Synthetic transport qualification only; deliberately not wired to the app.
// Awaited writes and close establish terminal ordering without a grace delay.
Future<void> main(List<String> args) async {
  final file = File(args[0]);
  final sink = file.openWrite();
  final nonce = args[1];
  var hash = 2166136261;
  for (var seq = 1; seq <= 3; seq++) {
    final payload = 'timing frame=$seq build_us=10 raster_us=20';
    for (final b in utf8.encode('$seq|$payload\n')) {
      hash = ((hash ^ b) * 16777619) & 0xffffffff;
    }
    sink.writeln(jsonEncode({'nonce': nonce, 'seq': seq, 'payload': payload}));
    await sink.flush();
  }
  sink.writeln(jsonEncode({'nonce': nonce, 'terminal': true, 'count': 3,
    'hash': hash, 'lost': 0, 'pending': 0}));
  await sink.flush();
  await sink.close();
}
