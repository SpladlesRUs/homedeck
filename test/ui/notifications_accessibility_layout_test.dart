import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/notifications.dart';
import 'package:homedeck/ui/branding.dart';
import 'package:homedeck/ui/notifications_panel.dart';
import 'package:material_ui/material_ui.dart';

// Isolate Notifications geometry from the separate enlarged Home layout work.
// The chronological records match the inert one-app device fixture.
void main() {
  for (final delivery in ['atomic', 'size first', 'DPR first']) {
    testWidgets('Notifications painted selection through $delivery metrics', (
      t,
    ) async {
      t.view.physicalSize = const Size(960, 600);
      t.view.devicePixelRatio = 1.5;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final entries = [
        for (var i = 19; i >= 0; i--)
          HomeDeckNotification(
            id: 'synthetic-scan-${i.toString().padLeft(2, '0')}',
            kind: NotificationKind.scanError,
            at: DateTime.utc(2026, 1, 1, 0, 0, i),
            title: 'Synthetic $i',
            detail: 'Offline fixture detail $i',
          ),
      ];
      var focus = 19;
      var activations = 0;
      var dismissals = 0;
      var clears = 0;
      var closes = 0;
      late StateSetter update;
      await t.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, setState) {
              update = setState;
              return NotificationsPanel(
                scale: HomeDeckMetrics.of(MediaQuery.sizeOf(context)).scale,
                entries: entries,
                focus: focus,
                now: DateTime.utc(2026, 1, 1, 0, 1),
                onActivate: (_) => activations++,
                onDismiss: (_) => dismissals++,
                onClear: () => clears++,
                onClose: () => closes++,
              );
            },
          ),
        ),
      );
      await t.pump();

      Rect clippedBounds(RenderObject object) {
        var bounds =
            Offset.zero & (t.view.physicalSize / t.view.devicePixelRatio);
        var child = object;
        while (child.parent != null) {
          final parent = child.parent!;
          final clip = parent.describeApproximatePaintClip(child);
          if (clip != null) {
            bounds = bounds.intersect(
              MatrixUtils.transformRect(parent.getTransformTo(null), clip),
            );
          }
          child = parent;
        }
        return bounds;
      }

      void visible([String identity = 'synthetic-scan-00']) {
        final panel = t.widget<NotificationsPanel>(
          find.byType(NotificationsPanel),
        );
        expect(panel.entries[panel.focus].id, identity);
        final row = find.byKey(Key('notification-row-$focus'));
        expect(t.widget<Semantics>(row).properties.selected, isTrue);
        final object = t.renderObject<RenderBox>(row);
        final clip = clippedBounds(object);
        final border = t.getRect(find.byKey(const Key('notification-focus')));
        // Includes both horizontal selection edges, not just identity or center.
        expect(border.top, greaterThanOrEqualTo(clip.top - .1));
        expect(border.bottom, lessThanOrEqualTo(clip.bottom + .1));
        expect(border.left, greaterThanOrEqualTo(clip.left - .1));
        expect(border.right, lessThanOrEqualTo(clip.right + .1));
        expect(row.hitTestable(), findsOneWidget);
        for (final part in ['title', 'detail', 'time']) {
          final text = find.byKey(Key('notification-$part-$focus'));
          final rich = find.descendant(
            of: text,
            matching: find.byType(RichText),
          );
          final paragraph = t.renderObject<RenderParagraph>(rich);
          expect(paragraph.didExceedMaxLines, isFalse);
          final paintClip = clippedBounds(paragraph);
          final content = paragraph.text.toPlainText();
          final boxes = paragraph.getBoxesForSelection(
            TextSelection(baseOffset: 0, extentOffset: content.length),
          );
          expect(boxes, isNotEmpty);
          for (final box in boxes) {
            final painted = MatrixUtils.transformRect(
              paragraph.getTransformTo(null),
              box.toRect(),
            );
            expect(painted.top, greaterThanOrEqualTo(paintClip.top - .1));
            expect(painted.bottom, lessThanOrEqualTo(paintClip.bottom + .1));
            expect(painted.left, greaterThanOrEqualTo(paintClip.left - .1));
            expect(painted.right, lessThanOrEqualTo(paintClip.right + .1));
          }
          expect(
            paragraph.textScaler.scale(10) / 10,
            t.platformDispatcher.textScaleFactor,
          );
        }
        expect(activations, 0);
        expect(t.takeException(), isNull);
      }

      Future<void> frames() async {
        await t.pump();
        visible();
        // Every rendered frame in the animation, plus delayed corrections.
        for (var i = 0; i < 30; i++) {
          await t.pump(const Duration(milliseconds: 16));
          visible();
        }
        await t.pump(const Duration(milliseconds: 940));
        visible();
      }

      for (final factor in [2.50, 2.25, 1.0, 1.4, 2.0, 2.50, 1.0, 2.25]) {
        t.platformDispatcher.textScaleFactorTestValue = factor;
        await frames();
        for (final target in [
          (const Size(1280, 800), 1.0),
          (const Size(1280, 800), 1.5),
          (const Size(960, 600), 1.5),
        ]) {
          if (delivery == 'DPR first') {
            t.view.devicePixelRatio = target.$2;
            await frames();
          }
          t.view.physicalSize = target.$1;
          if (delivery == 'size first') await frames();
          t.view.devicePixelRatio = target.$2;
          await frames();
        }
      }
      // Retention leaves stable-dimension pointer scrolling free.
      final scrollable = find.byType(Scrollable);
      final position = t.state<ScrollableState>(scrollable).position;
      final before = position.pixels;
      await t.drag(scrollable, const Offset(0, 100));
      await t.pumpAndSettle();
      expect(position.pixels, lessThan(before));
      update(() => focus = 18);
      await t.pump();
      await t.pump();
      visible('synthetic-scan-01');
      await t.tap(find.byKey(const Key('notification-dismiss-18')));
      expect(dismissals, 1);
      expect(activations, 0);
      update(() => focus = entries.length);
      await t.pumpAndSettle();
      final clear = find.byKey(const Key('notifications-clear'));
      expect(t.widget<Semantics>(clear).properties.selected, isTrue);
      await t.tap(clear);
      expect(clears, 1);
      await t.tap(find.byKey(const Key('notifications-close')));
      expect(closes, 1);
      expect(activations, 0);
    });
  }
}
