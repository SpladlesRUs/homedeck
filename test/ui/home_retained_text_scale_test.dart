import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/ui/search_sheet.dart';
import 'package:homedeck/ui/home_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_harness.dart';

void main() {
  for (final small in [false, true]) {
    for (final factor in [1.0, 2.0, 2.25, 2.5]) {
      for (final route in ['home', 'home-seeded', 'escape', 'activate']) {
        testWidgets('Home scale=$factor small=$small route=$route', (t) async {
          t.view.physicalSize = small
              ? const Size(960, 600)
              : const Size(1280, 800);
          t.view.devicePixelRatio = small ? 1.5 : 1;
          addTearDown(t.view.resetPhysicalSize);
          addTearDown(t.view.resetDevicePixelRatio);
          addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
          final errors = <FlutterErrorDetails>[];
          final original = FlutterError.onError;
          FlutterError.onError = errors.add;
          addTearDown(() => FlutterError.onError = original);
          void dump(String phase) {
            // Search rendering belongs to its separate accessibility milestone.
            if (phase == 'home-final') {
              FlutterError.onError = original;
              expect(
                errors,
                isEmpty,
                reason: 'Home must not overflow: $route $small $factor',
              );
            }
            errors.clear();
          }

          final h = await createHarnessForWidgets(t);
          await addSampleAppsForWidgets(t, h, count: 30);
          await pumpHomeDeck(t, h);
          await t.pump(const Duration(milliseconds: 500));
          dump('baseline');
          Future<void> press(LogicalKeyboardKey k) async {
            await t.sendKeyEvent(k);
            await t.pump();
            await t.pump(const Duration(milliseconds: 200));
          }

          if (route == 'home-seeded') {
            await t.runAsync(() => h.controller.recents.idle);
            h.controller.recents.recordLaunch('app-15', 'Tile 15');
            await t.pump();
            dump('seeded-baseline');
          }
          String? expected;
          if (!route.startsWith('home')) {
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
            final sheet = t.widget<GlobalSearchSheet>(
              find.byType(GlobalSearchSheet),
            );
            expected = h.controller
                .byId(sheet.session.results[sheet.session.resultIndex].id)!
                .targets
                .values
                .first
                .value;
            dump('search-before-scale');
          }
          t.platformDispatcher.textScaleFactorTestValue = factor;
          await t.pump();
          await t.pump(const Duration(milliseconds: 500));
          if (!route.startsWith('home')) {
            dump('search-scaled');
            await press(
              route == 'escape'
                  ? LogicalKeyboardKey.escape
                  : LogicalKeyboardKey.enter,
            );
            await t.runAsync(() => Future<void>.delayed(Duration.zero));
            await t.pump();
          }
          expect(find.byType(GlobalSearchSheet), findsNothing);
          if (!route.startsWith('home')) {
            final focus = FocusManager.instance.primaryFocus;
            expect(focus, isNotNull);
            expect(
              focus!.context?.findAncestorWidgetOfExactType<HomeScreen>(),
              isNotNull,
              reason: 'keyboard focus returned to Home',
            );
          }
          expect(h.adapter.launchCount, route == 'activate' ? 1 : 0);
          if (route == 'activate') {
            expect(h.adapter.launched.single.value, expected);
          }
          dump('home-final');
          if (route == 'home-seeded') {
            final card = find.byKey(const Key('jump-back-item-0'));
            expect(t.widget<Semantics>(card).properties.label, 'Tile 15');
            final target = h.controller
                .byId('app-15')!
                .targets
                .values
                .first
                .value;
            await t.tap(card);
            await t.pump();
            expect(h.adapter.launchCount, 1);
            expect(h.adapter.launched.single.value, target);
          }
        });
      }
    }
  }
}
