import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/notifications.dart';
import 'package:homedeck/ui/notifications_panel.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_harness.dart';

void main() {
  for (final small in [false, true]) {
    for (final factor in [1.0, 1.01, 1.4, 2.0, 2.25, 2.5]) {
      for (final panel in factor >= 2 ? [false] : [false, true]) {
        testWidgets('one app small=$small text=$factor notifications=$panel', (
          t,
        ) async {
          t.view.physicalSize = small
              ? const Size(960, 600)
              : const Size(1280, 800);
          t.view.devicePixelRatio = small ? 1.5 : 1;
          addTearDown(t.view.resetPhysicalSize);
          addTearDown(t.view.resetDevicePixelRatio);
          addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
          final local = Directory.systemTemp.createTempSync('profile-home-');
          addTearDown(() => local.deleteSync(recursive: true));
          for (final file in Directory(
            'test/fixtures/home-empty-one-app',
          ).listSync().whereType<File>()) {
            file.copySync('${local.path}/${file.uri.pathSegments.last}');
          }
          final h = await createHarnessForWidgets(
            t,
            reuseDirectory: local,
            notifications: (paths) =>
                NotificationsStore(path: paths.notificationsFile)
                  ..active = true,
          );
          await t.runAsync(() => h.controller.notifications.idle);
          await pumpHomeDeck(t, h);
          if (panel) {
            await t.sendKeyEvent(LogicalKeyboardKey.keyT);
            await t.pump();
            for (var i = 0; i < 19; i++) {
              await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
              await t.pump();
              await t.pump(const Duration(milliseconds: 400));
            }
            final p = t.widget<NotificationsPanel>(
              find.byType(NotificationsPanel),
            );
            expect(p.entries[p.focus].id, 'synthetic-scan-00');
          }
          t.platformDispatcher.textScaleFactorTestValue = factor;
          await t.pump();
          await t.pump(const Duration(milliseconds: 1400));
          expect(h.adapter.launchCount, 0);
          if (!panel) {
            final cta = find.byKey(const Key('home-empty-cta'));
            await t.tap(cta);
            t.platformDispatcher.textScaleFactorTestValue = 1;
            await t.pump();
            expect(find.byKey(const Key('home-empty')), findsNothing);
            expect(h.adapter.launchCount, 0);
          }
          // Intentionally no takeException or FlutterError interception: framework
          // failures retain full creator diagnostics and fail this test normally.
        });
      }
    }
  }
}
