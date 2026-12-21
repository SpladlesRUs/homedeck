import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/ui/search_sheet.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_harness.dart';

void main() {
  for (final mode in ['text', 'resize']) {
    testWidgets(
      'Search preserves selected identity and scaled result content after $mode',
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
        final hit = sheet().session.results[sheet().session.resultIndex];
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
        await t.pump();
        await t.pump(const Duration(milliseconds: 500));
        expect(h.adapter.launchCount, 0);
        expect(t.takeException(), isNull);
        visible();
        for (final factor in [1.0, 1.5, 2.0, 1.0]) {
          t.platformDispatcher.textScaleFactorTestValue = factor;
          await t.pump();
          await t.pump(const Duration(milliseconds: 200));
          visible();
          expect(t.takeException(), isNull);
        }
        await press(LogicalKeyboardKey.arrowDown);
        final next = sheet().session.results[sheet().session.resultIndex].id;
        expect(next, isNot(hit.id));
        t.platformDispatcher.textScaleFactorTestValue = 2;
        await t.pump();
        await press(LogicalKeyboardKey.arrowUp);
        visible();
        expect(t.takeException(), isNull);
        expect(h.adapter.launchCount, 0);
        await press(LogicalKeyboardKey.escape);
        expect(find.byType(GlobalSearchSheet), findsNothing);
      },
    );
  }
}
