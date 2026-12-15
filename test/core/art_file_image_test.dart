import 'dart:async';
import 'dart:io';

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/art_file_image.dart';
import 'package:homedeck/core/renderer_choice.dart';

void main() {
  group('artImage', () {
    test('bounds both sides, keeps aspect and never upscales', () {
      final provider =
          artImage(File('cover.png'), width: 360) as ResizeImage;
      expect(provider.width, 360);
      expect(provider.height, 720);
      expect(provider.policy, ResizeImagePolicy.fit);
      expect(provider.allowUpscaling, isFalse);
      expect(provider.imageProvider, ArtFileImage(File('cover.png')));
    });

    test('caps any request at maxArtDecodeSide', () {
      final provider =
          artImage(File('hero.png'), width: 9000, height: 20000)
              as ResizeImage;
      expect(provider.width, maxArtDecodeSide);
      expect(provider.height, maxArtDecodeSide);
    });

    test('surfaces with the same bounds share one cache key', () async {
      final a = artImage(File('x.png'), width: 360);
      final b = artImage(File('x.png'), width: 360);
      expect(
        await a.obtainKey(ImageConfiguration.empty),
        await b.obtainKey(ImageConfiguration.empty),
      );
    });
  });

  group('decode slots', () {
    test('at most maxConcurrentDecodes run; newest queued runs first', () async {
      expect(ArtFileImage.decodesInFlight, 0);
      final running = <int>[];
      final order = <int>[];
      var peak = 0;
      final gates = List.generate(6, (_) => Completer<void>());
      final done = <Future<void>>[];
      for (var i = 0; i < 6; i++) {
        done.add(
          ArtFileImage.withDecodeSlot(() async {
            running.add(i);
            order.add(i);
            if (running.length > peak) {
              peak = running.length;
            }
            await gates[i].future;
            running.remove(i);
          }),
        );
      }
      await Future<void>.delayed(Duration.zero);
      expect(order, [0, 1]);
      expect(ArtFileImage.decodesInFlight, 6);
      gates[0].complete();
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(order, [0, 1, 5]);
      for (final gate in gates) {
        if (!gate.isCompleted) {
          gate.complete();
        }
      }
      await Future.wait(done);
      expect(peak, ArtFileImage.maxConcurrentDecodes);
      expect(order.toSet(), {0, 1, 2, 3, 4, 5});
      expect(ArtFileImage.decodesInFlight, 0);
    });

    test('a failing decode releases its slot', () async {
      await expectLater(
        ArtFileImage.withDecodeSlot<void>(() async => throw StateError('x')),
        throwsStateError,
      );
      expect(ArtFileImage.decodesInFlight, 0);
    });
  });

  group('rendererChoice', () {
    test('flag wins over env; unknown keeps the engine default', () {
      expect(rendererChoice(const [], const {}), RendererChoice.engineDefault);
      expect(
        rendererChoice(const [], const {'HOMEDECK_RENDERER': 'Skia'}),
        RendererChoice.skia,
      );
      expect(
        rendererChoice(const ['--renderer=impeller'], const {
          'HOMEDECK_RENDERER': 'skia',
        }),
        RendererChoice.impeller,
      );
      expect(
        rendererChoice(const ['--renderer=warp'], const {}),
        RendererChoice.engineDefault,
      );
    });
  });
}
