import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/ui/recents_panel.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_harness.dart';

void main() {
  testWidgets('ordinary Recents bottom resize and reopen reset', (t) async {
    t.view.physicalSize = const Size(1280, 560);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final h = await createHarnessForWidgets(t);
    await addSampleAppsForWidgets(t, h, count: 20);
    await pumpHomeDeck(t, h);
    await t.runAsync(() => h.controller.recents.idle);
    for (var i = 20; i >= 1; i--) {
      h.controller.recents.recordLaunch('app-$i', 'Tile $i');
    }
    await t.pump();
    Future<void> press(LogicalKeyboardKey k) async {
      await t.sendKeyEvent(k);
      await t.pump();
      await t.pump(const Duration(milliseconds: 200));
    }

    await press(LogicalKeyboardKey.keyD);
    for (var i = 0; i < 19; i++) {
      await press(LogicalKeyboardKey.arrowDown);
    }
    RecentsPanel panel() => t.widget<RecentsPanel>(find.byType(RecentsPanel));
    expect(panel().selected, 19);
    final id = panel().apps[19].id;
    for (var cycle = 0; cycle < 7; cycle++) {
      for (final height in [680.0, 800.0, 680.0, 560.0]) {
        t.view.physicalSize = Size(1280, height);
        for (var frame = 0; frame < 70; frame++) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            expect(panel().apps[panel().selected].id, id);
            final row = t.getRect(find.byKey(const Key('recents-line-19')));
            final view = t.getRect(find.byType(SingleChildScrollView));
            expect(row.top, greaterThanOrEqualTo(view.top - .1));
            expect(row.bottom, lessThanOrEqualTo(view.bottom + .1));
          });
          WidgetsBinding.instance.scheduleFrame();
          await t.pump(const Duration(milliseconds: 16));
        }
      }
    }
    await press(LogicalKeyboardKey.escape);
    expect(find.byType(RecentsPanel), findsNothing);
    await t.sendKeyEvent(LogicalKeyboardKey.keyD);
    await t.pump();
    expect(panel().selected, 0);
    expect(panel().apps.first.id, 'app-1');
    final row = t.getRect(find.byKey(const Key('recents-line-0')));
    final view = t.getRect(find.byType(SingleChildScrollView));
    expect(row.top, greaterThanOrEqualTo(view.top - .1));
    expect(row.bottom, lessThanOrEqualTo(view.bottom + .1));
    expect(h.adapter.launchCount, 0);
    expect(t.takeException(), isNull);
  });
}
