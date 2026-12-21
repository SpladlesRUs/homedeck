import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/ui/notifications_panel.dart';
import 'package:homedeck/core/notifications.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_harness.dart';

void main() {
  for (final split in [false, true]) {
    for (final text in [1.0, 1.4]) {
      testWidgets(
        'chronological last notification metrics split=$split text=$text',
        (t) async {
          t.view.physicalSize = const Size(960, 600);
          t.view.devicePixelRatio = 1.5;
          t.platformDispatcher.textScaleFactorTestValue = text;
          addTearDown(t.view.resetPhysicalSize);
          addTearDown(t.view.resetDevicePixelRatio);
          addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
          final h = await createHarnessForWidgets(
            t,
            notifications: (paths) {
              File(paths.notificationsFile).writeAsStringSync(
                jsonEncode({
                  'version': 1,
                  'notifications': [
                    for (var i = 19; i >= 0; i--)
                      {
                        'id': 'synthetic-scan-${i.toString().padLeft(2, "0")}',
                        'kind': 'scan-error',
                        'at':
                            '2026-01-01T00:00:${i.toString().padLeft(2, "0")}Z',
                        'title': 'Synthetic $i',
                        'detail': 'Offline fixture detail $i',
                        'read': false,
                      },
                  ],
                }),
              );
              return NotificationsStore(path: paths.notificationsFile)
                ..active = true;
            },
          );
          await addSampleAppsForWidgets(t, h, count: 1);
          await t.runAsync(() => h.controller.notifications.idle);
          await pumpHomeDeck(t, h);
          await t.pump();
          expect(h.controller.notifications.entries.length, 20);
          Future<void> press(LogicalKeyboardKey key) async {
            await t.sendKeyEvent(key);
            await t.pump();
            await t.pump(const Duration(milliseconds: 400));
          }

          await press(LogicalKeyboardKey.keyT);
          for (var i = 0; i < 19; i++) {
            await press(LogicalKeyboardKey.arrowDown);
          }
          void visible([String identity = 'synthetic-scan-00']) {
            final p = t.widget<NotificationsPanel>(
              find.byType(NotificationsPanel),
            );
            expect(p.entries[p.focus].id, identity);
            expect(
              t
                  .widget<Semantics>(
                    find.byKey(Key('notification-row-${p.focus}')),
                  )
                  .properties
                  .selected,
              isTrue,
            );
            final row = find.byKey(Key('notification-row-${p.focus}'));
            final viewport = t.getRect(
              find.ancestor(of: row, matching: find.byType(Scrollable)).first,
            );
            final rect = t.getRect(row);
            expect(rect.top, greaterThanOrEqualTo(viewport.top - .1));
            expect(rect.bottom, lessThanOrEqualTo(viewport.bottom + .1));
            expect(
              t
                  .hitTestOnBinding(rect.center)
                  .path
                  .any((e) => e.target == t.renderObject(row)),
              isTrue,
            );
            expect(h.adapter.launchCount, 0);
            expect(t.takeException(), isNull);
          }

          visible();
          Future<void> frames() async {
            await t.pump();
            visible();
            for (var i = 0; i < 10; i++) {
              await t.pump(const Duration(milliseconds: 140));
              visible();
            }
          }

          for (final target in [
            (const Size(1280, 800), 1.0),
            (const Size(1280, 800), 1.5),
            (const Size(960, 600), 1.5),
          ]) {
            t.view.physicalSize = target.$1;
            if (split) {
              await frames();
            }
            t.view.devicePixelRatio = target.$2;
            await frames();
          }
          t.platformDispatcher.textScaleFactorTestValue = text == 1 ? 1.4 : 1;
          await frames();
          // Dimension retention must leave ordinary pointer scrolling usable.
          final scrollable = find.descendant(
            of: find.byType(NotificationsPanel),
            matching: find.byType(Scrollable),
          );
          final position = t.state<ScrollableState>(scrollable).position;
          final beforeDrag = position.pixels;
          await t.drag(scrollable, const Offset(0, 180));
          await t.pump(const Duration(milliseconds: 500));
          await t.pump();
          expect(position.pixels, lessThan(beforeDrag));
          await press(LogicalKeyboardKey.arrowUp);
          visible('synthetic-scan-01');
          await press(LogicalKeyboardKey.arrowDown);
          visible();
          await press(LogicalKeyboardKey.keyX);
          expect(
            h.controller.notifications.entries.any(
              (e) => e.id == 'synthetic-scan-00',
            ),
            isFalse,
          );
          expect(
            find.byKey(const Key('notifications-clear-focus')),
            findsOneWidget,
          );
          await press(LogicalKeyboardKey.arrowUp);
          visible('synthetic-scan-01');
          await press(LogicalKeyboardKey.escape);
          expect(find.byType(NotificationsPanel), findsNothing);
        },
      );
    }
  }
}
