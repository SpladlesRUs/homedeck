import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/ui/app_tile.dart';
import 'package:homedeck/ui/branding.dart';
import 'package:homedeck/ui/jump_back_strip.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_harness.dart';

// Windows CI uses actual installed Segoe bytes; Mac uses bundled proportional
// Nunito. This is explicit font coverage, not a WinRT/platform-scale reading.
void main() {
  for (final factor in [2.25, 2.5]) {
    for (final scenario in [
      (0.0, 40 / 1.5),
      (1 / 3, 40 / 1.5),
      (2 / 3, 40 / 1.5),
      (0.0, 30.0),
      (1 / 3, 30.0),
      (2 / 3, 30.0),
    ]) {
      final phase = scenario.$1;
      final cellHeight = scenario.$2;
      testWidgets(
        'Home raster text=$factor pixel phase=$phase height=$cellHeight',
        (t) async {
          await t.runAsync(() async {
            final loader = FontLoader('HomePaintProbe');
            if (Platform.isWindows) {
              for (final name in ['segoeui.ttf', 'segoeuib.ttf']) {
                loader.addFont(
                  File('${Platform.environment['WINDIR']}\\Fonts\\$name')
                      .readAsBytes()
                      .then((b) => ByteData.sublistView(b)),
                );
              }
            } else {
              for (final name in [
                'Nunito-Regular.ttf',
                'Nunito-ExtraBold.ttf',
              ]) {
                loader.addFont(rootBundle.load('assets/fonts/$name'));
              }
            }
            await loader.load();
          });
          t.view.physicalSize = const Size(960, 600);
          t.view.devicePixelRatio = 1.5;
          addTearDown(t.view.resetPhysicalSize);
          addTearDown(t.view.resetDevicePixelRatio);
          addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
          final h = await createHarnessForWidgets(t);
          await addSampleAppsForWidgets(t, h, count: 15);
          h.controller.recents.recordLaunch('app-15', 'Tile 15');
          final app = h.controller.byId('app-15')!;
          const scene = Key('paint-scene');
          final metrics = HomeDeckMetrics.of(const Size(640, 400));
          await t.pumpWidget(
            MaterialApp(
              theme: homeDeckTheme().copyWith(
                textTheme: homeDeckTheme().textTheme.apply(
                  fontFamily: 'HomePaintProbe',
                ),
              ),
              home: Scaffold(
                body: RepaintBoundary(
                  key: scene,
                  child: Stack(
                    children: [
                      Positioned(
                        left: 20 + phase,
                        top: 20 + phase,
                        width: 62,
                        height: cellHeight,
                        child: AppTile(
                          app: app,
                          metrics: metrics,
                          homeBadge: true,
                          focused: false,
                          hovered: false,
                          moveMode: false,
                          onActivate: () {},
                          onFocus: () {},
                          onHover: (_) {},
                        ),
                      ),
                      Positioned(
                        left: 20 + phase,
                        top: 100 + phase,
                        width: 546,
                        child: JumpBackStrip(
                          apps: [app],
                          entries: h.controller.recents.entries,
                          scale: metrics.scale,
                          now: DateTime(2026, 12, 23),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
          // Same delivered scale reached through distinct transition histories.
          var step = 0;
          for (final scale in [1.0, factor, 1.0, 2.5, factor]) {
            step++;
            t.platformDispatcher.textScaleFactorTestValue = scale;
            await t.pump();
            expect(t.takeException(), isNull);
            final boundary = t.renderObject<RenderRepaintBoundary>(
              find.byKey(scene),
            );
            final actual = (await t.runAsync(
              () => boundary.toImage(pixelRatio: 1.5),
            ))!;
            final recorder = ui.PictureRecorder();
            final canvas = Canvas(recorder)..scale(1.5);
            var paragraphs = 0;
            for (final e in find.byType(RichText).evaluate()) {
              final p = e.renderObject! as RenderParagraph;
              if (!['PC', 'Tile 15'].contains(p.text.toPlainText())) continue;
              paragraphs++;
              expect((p.text as TextSpan).style?.fontFamily, 'HomePaintProbe');
              final painter = TextPainter(
                text: p.text,
                textDirection: p.textDirection,
                textScaler: p.textScaler,
                maxLines: p.maxLines,
                ellipsis: p.overflow == TextOverflow.ellipsis ? '…' : null,
              )..layout(maxWidth: p.size.width);
              canvas.save();
              canvas.transform(p.getTransformTo(boundary).storage);
              painter.paint(canvas, Offset.zero);
              canvas.restore();
              painter.dispose();
            }
            expect(paragraphs, 2);
            final picture = recorder.endRecording();
            final reference = (await t.runAsync(
              () => picture.toImage(actual.width, actual.height),
            ))!;
            final a = (await t.runAsync(() => actual.toByteData()))!.buffer
                .asUint8List();
            final r = (await t.runAsync(() => reference.toByteData()))!.buffer
                .asUint8List();
            // Permit one physical pixel of phase quantization; geometry tests
            // independently require glyph boxes within both horizontal clips.
            var expected = 0;
            var missing = 0;
            final rows = <int, int>{};
            for (var i = 0; i < r.length; i += 4) {
              if (r[i + 3] < 245 ||
                  r[i] < 240 ||
                  r[i + 1] < 240 ||
                  r[i + 2] < 240) {
                continue;
              }
              expected++;
              if (a[i] < 200 || a[i + 1] < 200 || a[i + 2] < 200) {
                final x = (i ~/ 4) % actual.width;
                final y = (i ~/ 4) ~/ actual.width;
                var present = false;
                for (var dy = -1; dy <= 1; dy++) {
                  for (var dx = -1; dx <= 1; dx++) {
                    if (x + dx < 0 ||
                        x + dx >= actual.width ||
                        y + dy < 0 ||
                        y + dy >= actual.height) {
                      continue;
                    }
                    final j = ((y + dy) * actual.width + x + dx) * 4;
                    if (a[j] >= 200 && a[j + 1] >= 200 && a[j + 2] >= 200) {
                      present = true;
                    }
                  }
                }
                if (!present) {
                  missing++;
                  rows[y] = (rows[y] ?? 0) + 1;
                }
              }
            }
            if (Platform.isWindows) {
              final png = await t.runAsync(
                () => actual.toByteData(format: ui.ImageByteFormat.png),
              );
              await t.runAsync(() async {
                final f = File(
                  'build/home-paint-evidence/step-$step-delivered-$scale-scale-$factor-phase-$phase-height-$cellHeight.png',
                );
                await f.parent.create(recursive: true);
                await f.writeAsBytes(png!.buffer.asUint8List());
              });
            }
            actual.dispose();
            reference.dispose();
            picture.dispose();
            debugPrint(
              'PIXELS text=$scale phase=$phase height=$cellHeight expected=$expected missing=$missing rows=$rows',
            );
            expect(expected, greaterThan(30));
            expect(
              missing,
              0,
              reason:
                  'unclipped reference glyph pixels missing from actual paint',
            );
          }
        },
      );
    }
  }
}
