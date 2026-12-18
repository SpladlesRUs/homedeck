import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/art_file_image.dart';
import 'package:image/image.dart' as img;

import '../helpers/art_decodes.dart';

class _DelayedArtFile extends Fake implements File {
  _DelayedArtFile(this.path, this.bytes);
  @override
  final String path;
  final Uint8List bytes;
  var reads = 0;
  var completed = 0;

  @override
  Future<Uint8List> readAsBytes() async {
    if (reads++ == 0) {
      if (Platform.isWindows) {
        // Execute the real ArtFileImage sharing-retry path on Windows.
        throw FileSystemException(
          'synthetic sharing violation',
          path,
          const OSError('sharing', 32),
        );
      }
      // Portable control: the same 25 ms fake-time wait and decode-slot
      // lifetime, without pretending a Mac filesystem has Windows errors.
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
    completed++;
    return bytes;
  }
}

void main() {
  testWidgets(
    'unmounted art drains active retries and queued decodes before cleanup',
    (tester) async {
      expect(ArtFileImage.decodesInFlight, 0);
      final limit = ArtFileImage.maxConcurrentDecodes;
      final bytes = Uint8List.fromList(
        img.encodePng(img.Image(width: 8, height: 8)),
      );
      final files = List.generate(
        limit + 2,
        (i) => _DelayedArtFile('synthetic-art-$i.png', bytes),
      );
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Row(
            children: [
              for (final file in files)
                Image(image: artImage(file, width: 8), width: 8, height: 8),
            ],
          ),
        ),
      );
      expect(files.where((file) => file.reads > 0).length, limit);
      expect(ArtFileImage.decodesInFlight, files.length);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      // The previous zero-time teardown is a negative control: nothing has
      // advanced its timers and the queue is still alive after unmounting.
      expect(ArtFileImage.decodesInFlight, files.length);
      await drainArtDecodes(tester);
      expect(files.every((file) => file.completed == 1), isTrue);
      expect(
        files.every((file) => file.reads == (Platform.isWindows ? 2 : 1)),
        isTrue,
      );
      expect(ArtFileImage.maxConcurrentDecodes, limit);
      expect(tester.takeException(), isNull);
    },
  );
}
