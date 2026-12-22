import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:homedeck/core/gamepad.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/models/game_source.dart';
import 'package:homedeck/ui/search_sheet.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_harness.dart';

void main() {
  for (final viewport in [
    (const Size(960, 600), 1.5),
    (const Size(1280, 800), 1.5),
    (const Size(1280, 800), 1.0),
  ]) {
    testWidgets('Search keyboard labels fit at retained 225% $viewport', (
      t,
    ) async {
      t.view.physicalSize = viewport.$1;
      t.view.devicePixelRatio = viewport.$2;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final originalError = FlutterError.onError;
      FlutterError.onError = (details) {
        final context = details.toDiagnosticsNode().toStringDeep();
        // Known unchanged Home header issue, separately owned by #116.
        // Keep every Search error and every other framework error fatal.
        if (details.exception.toString().contains(
              'overflowed by 20 pixels on the right',
            ) &&
            context.contains('menu_chrome.dart:399')) {
          return;
        }
        originalError?.call(details);
      };
      addTearDown(() => FlutterError.onError = originalError);
      final h = await createHarnessForWidgets(t);
      await addSampleAppsForWidgets(t, h);
      await pumpHomeDeck(t, h);
      Future<void> key(LogicalKeyboardKey k) async {
        await t.sendKeyEvent(k);
        await t.pump();
        await t.pump(const Duration(milliseconds: 200));
      }

      await key(LogicalKeyboardKey.keyY);
      await key(LogicalKeyboardKey.keyT);
      t.platformDispatcher.textScaleFactorTestValue = 2.25;
      await t.pump();
      await t.pump(const Duration(milliseconds: 200));
      void labels(Finder scope) {
        for (final element
            in find
                .descendant(of: scope, matching: find.byType(Text))
                .evaluate()) {
          final p = element.renderObject! as RenderParagraph;
          final text = p.text.toPlainText();
          expect(p.didExceedMaxLines, isFalse, reason: text);
          for (final box in p.getBoxesForSelection(
            TextSelection(baseOffset: 0, extentOffset: text.length),
          )) {
            final rect = box.toRect();
            expect(rect.top, greaterThanOrEqualTo(-.1), reason: text);
            expect(
              rect.bottom,
              lessThanOrEqualTo(p.size.height + .1),
              reason: text,
            );
            final glyph = MatrixUtils.transformRect(
              p.getTransformTo(null),
              rect,
            );
            RenderObject child = p;
            while (child.parent is RenderObject) {
              final parent = child.parent!;
              final clip = parent.describeApproximatePaintClip(child);
              if (clip != null) {
                final bounds = MatrixUtils.transformRect(
                  parent.getTransformTo(null),
                  clip,
                );
                expect(
                  glyph.top,
                  greaterThanOrEqualTo(bounds.top - .1),
                  reason: text,
                );
                expect(
                  glyph.bottom,
                  lessThanOrEqualTo(bounds.bottom + .1),
                  reason: text,
                );
              }
              child = parent;
            }
          }
        }
      }

      final sheet = find.byType(GlobalSearchSheet);
      void checkLabels() {
        final session = t.widget<GlobalSearchSheet>(sheet).session;
        for (final name in [
          'search-query',
          'search-chips',
          'search-hints',
          'search-results-heading',
          'search-keyboard',
          'search-hit-${session.results[session.resultIndex].id}',
        ]) {
          final scope = find.byKey(Key(name));
          if (name == 'search-query' ||
              name == 'search-hints' ||
              name == 'search-results-heading') {
            labels(
              find.ancestor(of: scope, matching: find.byType(SizedBox)).first,
            );
          } else {
            labels(scope);
          }
        }
      }

      h.gamepad.emit(GamepadButton.y);
      await t.pump();

      checkLabels();
      // Exercise focused action labels through the keyboard route.
      for (var i = 0; i < 3; i++) {
        await key(LogicalKeyboardKey.arrowDown);
      }
      checkLabels();
      for (var i = 0; i < 4; i++) {
        await key(LogicalKeyboardKey.arrowRight);
        checkLabels();
      }
      await t.tap(find.byKey(const Key('search-key-t')));
      await t.pump();
      checkLabels();
      expect(t.widget<GlobalSearchSheet>(sheet).session.query, 'tt');
      expect(h.adapter.launchCount, 0);
      expect(t.takeException(), isNull);
    });
  }
  testWidgets(
    'Search painted query, caret and filter labels fit retained text sizes',
    (t) async {
      t.view.physicalSize = const Size(960, 600);
      t.view.devicePixelRatio = 1.5;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final originalError = FlutterError.onError;
      FlutterError.onError = (details) {
        final context = details.toDiagnosticsNode().toStringDeep();
        // Known unchanged Home header issue, separately owned by #116.
        // Keep every Search error and every other framework error fatal.
        if (details.exception.toString().contains(
              'overflowed by 20 pixels on the right',
            ) &&
            context.contains('menu_chrome.dart:399')) {
          return;
        }
        originalError?.call(details);
      };
      addTearDown(() => FlutterError.onError = originalError);
      final h = await createHarnessForWidgets(t);
      await addSampleAppsForWidgets(t, h, count: 30);
      await t.runAsync(
        () => h.controller.addRecord(
          displayName: 'Tile Steam',
          target: windowsTarget('${h.directory.path}/synthetic.exe'),
          store: Storefront.steam,
        ),
      );
      await pumpHomeDeck(t, h);
      Future<void> key(LogicalKeyboardKey k) async {
        await t.sendKeyEvent(k);
        await t.pump();
        await t.pump(const Duration(milliseconds: 200));
      }

      await key(LogicalKeyboardKey.keyY);
      for (final k in [
        LogicalKeyboardKey.keyT,
        LogicalKeyboardKey.keyI,
        LogicalKeyboardKey.keyL,
        LogicalKeyboardKey.keyE,
      ]) {
        await key(k);
      }
      for (var i = 0; i < 6; i++) {
        await key(LogicalKeyboardKey.arrowDown);
      }
      GlobalSearchSheet sheet() => t.widget(find.byType(GlobalSearchSheet));
      final selectedId =
          sheet().session.results[sheet().session.resultIndex].id;
      var expectedFactor = 1.0;
      void painted(Finder f, {bool caret = false}) {
        final p = t.renderObject<RenderParagraph>(f);
        final text = p.text.toPlainText();
        final boxes = p.getBoxesForSelection(
          TextSelection(
            baseOffset: caret ? text.length - 1 : 0,
            extentOffset: text.length,
          ),
        );
        expect(boxes, isNotEmpty);
        for (final box in boxes) {
          final local = box.toRect();
          expect(
            local.bottom,
            lessThanOrEqualTo(p.size.height + .1),
            reason: text,
          );
          final glyph = MatrixUtils.transformRect(
            p.getTransformTo(null),
            local,
          );
          expect(
            glyph.height,
            closeTo(local.height, .1),
            reason: 'No scaling suppression',
          );
          RenderObject child = p;
          while (child.parent is RenderObject) {
            final parent = child.parent!;
            final clip = parent.describeApproximatePaintClip(child);
            if (clip != null) {
              final bounds = MatrixUtils.transformRect(
                parent.getTransformTo(null),
                clip,
              );
              expect(
                glyph.top,
                greaterThanOrEqualTo(bounds.top - .1),
                reason: text,
              );
              expect(
                glyph.bottom,
                lessThanOrEqualTo(bounds.bottom + .1),
                reason: text,
              );
              if (caret) {
                expect(glyph.left, greaterThanOrEqualTo(bounds.left - .1));
                expect(glyph.right, lessThanOrEqualTo(bounds.right + .1));
              }
            }
            child = parent;
          }
        }
        expect(p.textScaler.scale(18), closeTo(18 * expectedFactor, .1));
      }

      for (final factor in [2.0, 1.0, 1.5, 2.25, 2.0]) {
        expectedFactor = factor;
        t.platformDispatcher.textScaleFactorTestValue = factor;
        for (final size in [
          const Size(960, 600),
          const Size(1280, 800),
          const Size(960, 600),
        ]) {
          t.view.physicalSize = size;
          await t.pump();
          await t.pump(const Duration(milliseconds: 200));
          for (var keyboard = 0; keyboard < 2; keyboard++) {
            if (sheet().session.keyboardVisible != (keyboard == 0)) {
              h.gamepad.emit(keyboard == 0 ? GamepadButton.y : GamepadButton.b);
              await t.pump();
              await t.pump(const Duration(milliseconds: 200));
            }
            painted(find.byKey(const Key('search-query')), caret: true);
            final chip = find.byKey(const Key('search-chip-0'));
            painted(find.descendant(of: chip, matching: find.byType(Text)));
            final hit = sheet().session.results[sheet().session.resultIndex];
            expect(hit.id, selectedId);
            final row = t.getRect(find.byKey(Key('search-hit-${hit.id}')));
            final viewport = t.getRect(find.byKey(const Key('search-results')));
            expect(row.top, greaterThanOrEqualTo(viewport.top - .1));
            expect(row.bottom, lessThanOrEqualTo(viewport.bottom + .1));
          }
        }
      }
      await t.tap(find.byKey(const Key('search-chip-1')));
      await t.pump();
      expect(sheet().session.filter?.label, 'Steam');
      painted(
        find.descendant(
          of: find.byKey(const Key('search-chip-1')),
          matching: find.byType(Text),
        ),
      );
      await t.tap(find.byKey(const Key('search-filter-pill')));
      await t.pump();
      expect(sheet().session.filter, isNull);
      await key(LogicalKeyboardKey.arrowUp);
      await key(LogicalKeyboardKey.arrowRight);
      await key(LogicalKeyboardKey.arrowRight);
      final otherChip = find.byKey(const Key('search-chip-2'));
      painted(find.descendant(of: otherChip, matching: find.byType(Text)));
      final otherBounds = t.getRect(otherChip);
      final chipViewport = t.getRect(find.byKey(const Key('search-chips')));
      expect(otherBounds.left, greaterThanOrEqualTo(chipViewport.left - .1));
      expect(otherBounds.right, lessThanOrEqualTo(chipViewport.right + .1));
      await key(LogicalKeyboardKey.arrowLeft);
      await key(LogicalKeyboardKey.enter);
      expect(sheet().session.filter?.label, 'Steam');
      painted(
        find.descendant(
          of: find.byKey(const Key('search-filter-pill')),
          matching: find.byType(Text),
        ),
      );
      await t.tap(find.byKey(const Key('search-filter-pill')));
      await t.pump();
      h.gamepad.emit(GamepadButton.y);
      await t.pump();
      await t.tap(find.byKey(const Key('search-key-t')));
      await t.pump();
      expect(sheet().session.query, 'tilet');
      await key(LogicalKeyboardKey.backspace);
      expect(sheet().session.query, 'tile');
      for (var i = 0; i < 45; i++) {
        await key(LogicalKeyboardKey.keyT);
      }
      painted(find.byKey(const Key('search-query')), caret: true);
      await key(LogicalKeyboardKey.backspace);
      expect(sheet().session.query.length, 48);
      expect(h.adapter.launchCount, 0);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'Search filter glyphs fit the actual ancestor clip at 200 percent',
    (t) async {
      t.view.physicalSize = const Size(960, 600);
      t.view.devicePixelRatio = 1.5;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final h = await createHarnessForWidgets(t);
      await addSampleAppsForWidgets(t, h);
      await pumpHomeDeck(t, h);
      await t.sendKeyEvent(LogicalKeyboardKey.keyY);
      await t.pump();
      t.platformDispatcher.textScaleFactorTestValue = 2;
      await t.pump();
      await t.pump(const Duration(milliseconds: 200));
      final p = t.renderObject<RenderParagraph>(
        find.descendant(
          of: find.byKey(const Key('search-chip-0')),
          matching: find.byType(Text),
        ),
      );
      final clip = t.getRect(find.byKey(const Key('search-chips')));
      for (final box in p.getBoxesForSelection(
        TextSelection(baseOffset: 0, extentOffset: p.text.toPlainText().length),
      )) {
        final glyph = MatrixUtils.transformRect(
          p.getTransformTo(null),
          box.toRect(),
        );
        expect(glyph.top, greaterThanOrEqualTo(clip.top - .1));
        expect(glyph.bottom, lessThanOrEqualTo(clip.bottom + .1));
      }
      expect(h.adapter.launchCount, 0);
      expect(t.takeException(), isNull);
    },
  );
}
