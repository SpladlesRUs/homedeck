import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/ui/notifications_panel.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_harness.dart';

void main() {
  testWidgets(
    'ordinary Notifications preserves visible identity through text changes',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final harness = await createHarnessForWidgets(tester);
      await pumpHomeDeck(tester, harness);
      for (var i = 0; i < 20; i++) {
        harness.controller.notifications.scanError(
          'Synthetic $i',
          'Offline fixture detail $i',
        );
      }
      await tester.pump();

      NotificationsPanel panel() =>
          tester.widget<NotificationsPanel>(find.byType(NotificationsPanel));
      Future<void> press(LogicalKeyboardKey key) async {
        await tester.sendKeyEvent(key);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pump(const Duration(milliseconds: 200));
      }

      void visible(String identity) {
        final current = panel();
        expect(current.entries[current.focus].id, identity);
        final row = find.byKey(Key('notification-row-${current.focus}'));
        final viewport = tester.getRect(
          find.ancestor(of: row, matching: find.byType(Scrollable)).first,
        );
        final bounds = tester.getRect(row);
        expect(bounds.top, greaterThanOrEqualTo(viewport.top - 0.1));
        expect(bounds.bottom, lessThanOrEqualTo(viewport.bottom + 0.1));
        expect(tester.widget<Semantics>(row).properties.selected, isTrue);
        expect(harness.adapter.launchCount, 0);
        expect(tester.takeException(), isNull);
      }

      await press(LogicalKeyboardKey.keyT);
      for (var i = 0; i < 6; i++) {
        await press(LogicalKeyboardKey.arrowDown);
      }
      expect(panel().focus, 6);
      final identity = panel().entries[6].id;
      visible(identity);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      visible(identity);

      // Consecutive frames, without settling old reveal animations.
      for (final factor in [1.0, 2.0, 1.4, 2.0, 1.0, 2.0]) {
        tester.platformDispatcher.textScaleFactorTestValue = factor;
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
      }
      await tester.pump(const Duration(milliseconds: 500));
      final latest = panel().entries[panel().focus].id;
      visible(latest);

      await press(LogicalKeyboardKey.keyX);
      expect(panel().entries.any((entry) => entry.id == latest), isFalse);
      final replacement = panel().entries[panel().focus].id;
      visible(replacement);
      await press(LogicalKeyboardKey.escape);
      expect(find.byType(NotificationsPanel), findsNothing);
      tester.platformDispatcher.textScaleFactorTestValue = 1;
      await tester.pump();
      await press(LogicalKeyboardKey.keyT);
      final reopened = panel().entries[panel().focus].id;
      visible(reopened);
      await press(LogicalKeyboardKey.arrowDown);
      final next = panel().entries[panel().focus].id;
      expect(next, isNot(reopened));
      visible(next);
    },
  );
}
