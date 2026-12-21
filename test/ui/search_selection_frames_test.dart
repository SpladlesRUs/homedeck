import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/ui/search_sheet.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_harness.dart';

void main() {
  for (final mode in ['text', 'resize']) {
    testWidgets(
      'Search Down and Up reveal the selected row in the first frame after $mode',
      (t) async {
        t.view.physicalSize = const Size(1280, 800);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        final h = await createHarnessForWidgets(t);
        await addSampleAppsForWidgets(t, h, count: 30);
        await pumpHomeDeck(t, h);
        Future<void> press(LogicalKeyboardKey k) async {
          await t.sendKeyEvent(k);
          await t.pump();
          await t.pump(const Duration(milliseconds: 200));
        }

        await press(LogicalKeyboardKey.keyY);
        for (final k in [
          LogicalKeyboardKey.keyT,
          LogicalKeyboardKey.keyI,
          LogicalKeyboardKey.keyL,
          LogicalKeyboardKey.keyE,
        ]) {
          await press(k);
        }
        for (var i = 0; i < 6; i++) {
          await press(LogicalKeyboardKey.arrowDown);
        }
        GlobalSearchSheet sheet() =>
            t.widget<GlobalSearchSheet>(find.byType(GlobalSearchSheet));
        var hit = sheet().session.results[sheet().session.resultIndex];
        void visible() {
          expect(
            sheet().session.results[sheet().session.resultIndex].id,
            hit.id,
          );
          final row = find.byKey(Key('search-hit-${hit.id}'));
          final viewport = t.getRect(find.byKey(const Key('search-results')));
          expect(row, findsOneWidget);
          final bounds = t.getRect(row);
          expect(bounds.top, greaterThanOrEqualTo(viewport.top - .1));
          expect(bounds.bottom, lessThanOrEqualTo(viewport.bottom + .1));
        }

        visible();
        if (mode == 'text') {
          t.platformDispatcher.textScaleFactorTestValue = 2;
        } else {
          t.view.physicalSize = const Size(960, 600);
          t.view.devicePixelRatio = 1.5;
        }
        for (var frame = 0; frame < 35; frame++) {
          await t.pump(const Duration(milliseconds: 16));
        }
        for (final key in [
          LogicalKeyboardKey.arrowDown,
          LogicalKeyboardKey.arrowUp,
        ]) {
          for (final factor in [1.0, 2.0, 1.5, 2.0, 1.0, 2.0]) {
            t.platformDispatcher.textScaleFactorTestValue = factor;
            final previous = sheet().session.resultIndex;
            await t.sendKeyEvent(key);
            expect(
              sheet().session.resultIndex,
              previous + (key == LogicalKeyboardKey.arrowDown ? 1 : -1),
            );
            hit = sheet().session.results[sheet().session.resultIndex];
            WidgetsBinding.instance.addPostFrameCallback((_) {
              visible();
            });
            await t.pump(const Duration(milliseconds: 16));
          }
        }
        final list = find.byKey(const Key("search-results"));
        final scrollable = t.state<ScrollableState>(
          find.descendant(of: list, matching: find.byType(Scrollable)),
        );
        final position = scrollable.position;
        final beforeScroll = position.pixels;
        await t.drag(list, const Offset(0, 100));
        for (var frame = 0; frame < 40; frame++) {
          await t.pump(const Duration(milliseconds: 16));
          if (frame == 5) {
            t.element(find.byType(GlobalSearchSheet)).markNeedsBuild();
          }
          expect(position.pixels, lessThan(beforeScroll));
        }
        expect(
          position.pixels,
          lessThan(beforeScroll),
          reason: "User scrolling must not snap back to selection",
        );
        expect(h.adapter.launchCount, 0);
        expect(t.takeException(), isNull);
      },
    );
  }
}
