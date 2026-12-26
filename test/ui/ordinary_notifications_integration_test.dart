import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/notifications.dart';
import 'package:homedeck/ui/notifications_panel.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_harness.dart';

// Ordinary-route regression over the inert one-app fixture (one app, empty
// targets, zero pins, 20 chronological scan-error records). The selected
// oldest record must stay fully visible, selected, reachable and
// non-launching while an explicit text scaler is delivered and the window
// then grows, changes DPR and shrinks. Delivery 0 changes size and DPR
// atomically, 1 renders the size-only frame first, 2 the DPR-only frame first.
void main() {
  for (final factor in [2.25, 2.5]) {
    for (final delivery in [0, 1, 2]) {
      testWidgets('inert Notifications explicit=$factor delivery=$delivery', (
        t,
      ) async {
        t.view.physicalSize = const Size(960, 600);
        t.view.devicePixelRatio = 1.5;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        final local = Directory.systemTemp.createTempSync('notifications225-');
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
              NotificationsStore(path: paths.notificationsFile)..active = true,
        );
        await t.runAsync(() => h.controller.notifications.idle);
        await pumpHomeDeck(t, h);

        Future<void> press(LogicalKeyboardKey key) async {
          await t.sendKeyEvent(key);
          await t.pump();
          await t.pump(const Duration(milliseconds: 400));
        }

        await press(LogicalKeyboardKey.keyT);
        for (var i = 0; i < 19; i++) {
          await press(LogicalKeyboardKey.arrowDown);
        }

        Rect clips(RenderObject object, Rect initial) {
          var result = initial;
          var child = object;
          while (child.parent is RenderObject) {
            final parent = child.parent!;
            final clip = parent.describeApproximatePaintClip(child);
            if (clip != null) {
              result = result.intersect(
                MatrixUtils.transformRect(parent.getTransformTo(null), clip),
              );
            }
            child = parent;
          }
          return result;
        }

        void within(Rect inner, Rect outer, String reason) {
          expect(
            inner.top,
            greaterThanOrEqualTo(outer.top - .1),
            reason: reason,
          );
          expect(
            inner.bottom,
            lessThanOrEqualTo(outer.bottom + .1),
            reason: reason,
          );
          expect(
            inner.left,
            greaterThanOrEqualTo(outer.left - .1),
            reason: reason,
          );
          expect(
            inner.right,
            lessThanOrEqualTo(outer.right + .1),
            reason: reason,
          );
        }

        var phase = 'setup';
        void sample(int ms) {
          final at = '$phase @${ms}ms';
          final p = t.widget<NotificationsPanel>(
            find.byType(NotificationsPanel),
          );
          expect(p.entries.length, 20, reason: at);
          expect(p.entries[p.focus].id, 'synthetic-scan-00', reason: at);
          final row = find.byKey(Key('notification-row-${p.focus}'));
          final viewport = t.getRect(
            find.ancestor(of: row, matching: find.byType(Scrollable)).first,
          );
          final clip = clips(t.renderObject(row), viewport);
          final border = t.getRect(find.byKey(const Key('notification-focus')));
          within(border, clip, 'border $at');
          expect(t.widget<Semantics>(row).properties.selected, isTrue);
          expect(row.hitTestable(), findsOneWidget, reason: at);
          final paragraphs = find.descendant(
            of: row,
            matching: find.byType(RichText),
          );
          for (final element in paragraphs.evaluate()) {
            final para = element.renderObject! as RenderParagraph;
            final content = para.text.toPlainText();
            Rect? paint;
            for (final box in para.getBoxesForSelection(
              TextSelection(baseOffset: 0, extentOffset: content.length),
            )) {
              final b = MatrixUtils.transformRect(
                para.getTransformTo(null),
                box.toRect(),
              );
              paint = paint == null ? b : paint.expandToInclude(b);
            }
            if (paint == null) continue;
            within(paint, clips(para, viewport), '"$content" $at');
            expect(para.didExceedMaxLines, isFalse, reason: '"$content" $at');
            // Title and detail carry the delivered scaler; icon glyphs keep
            // their ordinary unscaled rendering.
            if (content.startsWith('Synthetic') ||
                content.startsWith('Offline')) {
              expect(para.textScaler.scale(10) / 10, factor, reason: at);
            }
          }
          expect(h.adapter.launchCount, 0, reason: at);
        }

        Future<void> frames() async {
          await t.pump();
          sample(0);
          for (var i = 1; i <= 30; i++) {
            await t.pump(const Duration(milliseconds: 16));
            sample(i * 16);
          }
          await t.pump(const Duration(milliseconds: 940));
          sample(1420);
        }

        phase = 'scale-$factor';
        t.platformDispatcher.textScaleFactorTestValue = factor;
        await frames();
        for (final (size, dpr) in [
          (const Size(1280, 800), 1.0),
          (const Size(1280, 800), 1.5),
          (const Size(960, 600), 1.5),
        ]) {
          phase = 'size-$size-dpr-$dpr';
          if (delivery == 2) {
            t.view.devicePixelRatio = dpr;
            await frames();
          }
          t.view.physicalSize = size;
          if (delivery == 1) await frames();
          t.view.devicePixelRatio = dpr;
          await frames();
        }
      });
    }
  }
}
