import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_harness.dart';

void main() {
  for (final factor in [1.0, 2.0, 2.25]) {
    testWidgets('Home actual hits and glyph bounds text=$factor', (t) async {
      t.view.physicalSize = const Size(1280, 800);
      t.view.devicePixelRatio = 1;
      t.platformDispatcher.textScaleFactorTestValue = factor;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final h = await createHarnessForWidgets(t);
      await addSampleAppsForWidgets(t, h, count: 30);
      await pumpHomeDeck(t, h);
      await t.pump(const Duration(seconds: 3));
      await t.runAsync(() => h.controller.recents.idle);
      h.controller.recents.recordLaunch('app-15', 'Tile 15');
      await t.pump();
      for (final viewport in [0, 1, 2, 0]) {
        t.view.physicalSize = viewport == 1
            ? const Size(960, 600)
            : const Size(1280, 800);
        t.view.devicePixelRatio = viewport == 0 ? 1 : 1.5;
        await t.pump();
        for (final ms in [0, 140, 290, 970]) {
          if (ms > 0) await t.pump(Duration(milliseconds: ms));
          expect(t.takeException(), isNull);
          final player = find.byKey(const Key('now-playing-tile'));
          final hint = find.text('(B) Back');
          expect(
            t.getRect(player).bottom,
            lessThanOrEqualTo(t.getRect(hint).top),
            reason: 'footer clears player',
          );
          for (final text in find.byType(RichText).evaluate()) {
            final p = text.renderObject! as RenderParagraph;
            final value = p.text.toPlainText();
            if (!['LT', 'RT', 'Tile 15', 'PC'].contains(value)) continue;
            final boxes = p.getBoxesForSelection(
              TextSelection(baseOffset: 0, extentOffset: value.length),
            );
            for (final b in boxes) {
              final clips = find.ancestor(
                of: find.byElementPredicate((e) => e == text),
                matching: find.byType(ClipRRect),
              );
              for (final clip in clips.evaluate()) {
                final box = clip.renderObject! as RenderBox;
                final glyph = b.toRect().shift(p.localToGlobal(Offset.zero));
                final bounds = box.localToGlobal(Offset.zero) & box.size;
                if (box.size.isEmpty) continue;
                expect(
                  glyph.top,
                  greaterThanOrEqualTo(bounds.top - 0.5),
                  reason: '$value ancestor top',
                );
                expect(
                  glyph.bottom,
                  lessThanOrEqualTo(bounds.bottom + 0.5),
                  reason: '$value ancestor bottom',
                );
              }
              expect(b.top, greaterThanOrEqualTo(-0.01), reason: value);
              expect(
                b.bottom,
                lessThanOrEqualTo(p.size.height + 0.01),
                reason: '$value glyph height',
              );
              expect(
                b.right,
                lessThanOrEqualTo(p.size.width + 0.5),
                reason: '$value glyph width',
              );
            }
          }
        }
      }
      final friends = find.byKey(const Key('friends-open-hit'));
      final rect = t.getRect(friends);
      for (final point in [
        for (final y in [rect.top + 1, rect.center.dy, rect.bottom - 1])
          for (double x = rect.left + 1; x < rect.right; x += 4) Offset(x, y),
      ]) {
        await t.tapAt(point);
        await t.pump();
        expect(find.byKey(const Key('friends-panel')), findsOneWidget);
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await t.pump();
        expect(find.byKey(const Key('friends-panel')), findsNothing);
      }
      expect(h.adapter.launchCount, 0);
      final card = find.byKey(const Key('jump-back-item-0'));
      final target = h.controller.byId('app-15')!.targets.values.first.value;
      await t.tapAt(t.getCenter(card));
      await t.pump();
      expect(h.adapter.launchCount, 1);
      expect(h.adapter.launched.single.value, target);
      expect(t.takeException(), isNull);
    });
  }
}
