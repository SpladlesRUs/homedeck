import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/app.dart';
import 'package:homedeck/core/gamepad.dart';
import 'package:homedeck/platform/windows_native_bridge.dart';
import 'package:homedeck/ui/home_screen.dart';
import 'package:homedeck/ui/library_view.dart';
import 'package:homedeck/ui/menu_chrome.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_harness.dart';

// Production folder page, no substitute grid/ring or harness changes.
// Measures the transformed gradient border box, excluding its glow/shadow.
void main() {
  for (final c in [
    (
      size: const Size(960, 600),
      dpr: 1.5,
      game: 1,
      how: 'peer',
    ), // top-row control
    (
      size: const Size(960, 600),
      dpr: 1.5,
      game: 4,
      how: 'peer',
    ), // middle control
    for (final game in [7, 9, 16])
      for (final how in ['peer', 'strip', 'key'])
        (size: const Size(960, 600), dpr: 1.5, game: game, how: how),
    (
      size: const Size(1280, 800),
      dpr: 1.5,
      game: 7,
      how: 'peer',
    ), // larger controls
    (size: const Size(1280, 800), dpr: 1.0, game: 7, how: 'peer'),
  ]) {
    testWidgets('painted border ${c.size} DPR=${c.dpr} Game ${c.game} ${c.how}', (
      t,
    ) async {
      t.view.physicalSize = c.size;
      t.view.devicePixelRatio = c.dpr;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      HomeScreen.tickClock = false;
      addTearDown(() => HomeScreen.tickClock = true);
      final h = await createHarnessForWidgets(t);
      await t.runAsync(() async {
        for (var i = 1; i <= 30; i++) {
          await h.controller.addRecord(
            displayName: 'Game ${i.toString().padLeft(2, '0')}',
            target: windowsTarget('${h.directory.path}/never-$i.exe'),
          );
        }
      });
      final key = GlobalKey();
      await t.pumpWidget(
        RepaintBoundary(
          key: key,
          child: HomeDeckApp(
            controller: h.controller,
            windowMode: h.windowMode,
            gamepad: h.gamepad,
            deviceStatus: h.deviceStatus,
            music: h.music,
          ),
        ),
      );
      await t.pump();
      await t.pump(const Duration(milliseconds: 200));
      await t.tap(find.byKey(const Key('tab-allApps')));
      await t.pump();
      h.gamepad.emit(GamepadButton.a);
      await t.pump();
      await t.pump();
      for (var i = 0; i < (c.game - 1) ~/ 3; i++) {
        await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await t.pump();
        await t.pump();
      }
      for (var i = 0; i < (c.game - 1) % 3; i++) {
        await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await t.pump();
        await t.pump();
      }
      await t.pump(const Duration(milliseconds: 3200));
      await t.pump();
      expect(find.byType(TabDock), findsNothing);
      final page = t
          .widget<Text>(find.byKey(const Key('folder-page-label')))
          .data;
      final tile = find.byKey(ValueKey('tile-app-${c.game}'));
      if (c.how == 'peer') {
        WindowsNativeBridge.onDockRevealPeer!();
      } else if (c.how == 'strip') {
        await t.tap(find.byKey(const Key('dock-reveal-hit')));
      } else {
        await t.sendKeyEvent(LogicalKeyboardKey.pageDown);
      }
      await t.pump();
      final losses = <double>[];
      var elapsed = 0;
      for (final at in [410, 1100, 1600]) {
        await t.pump(Duration(milliseconds: at - elapsed));
        await t.pump();
        elapsed = at;
        final root = key.currentContext!.findRenderObject()!;
        final ring = t.renderObject<RenderBox>(
          find.descendant(
            of: tile,
            matching: find.byKey(const ValueKey('tile-focus-ring')),
          ),
        );
        final painted = MatrixUtils.transformRect(
          ring.getTransformTo(root),
          Offset.zero & ring.size,
        );
        var visible = painted;
        RenderObject child = ring;
        var parent = child.parent;
        while (parent is RenderObject) {
          final clip = parent.describeApproximatePaintClip(child);
          if (clip != null) {
            visible = visible.intersect(
              MatrixUtils.transformRect(parent.getTransformTo(root), clip),
            );
          }
          if (parent == root) break;
          child = parent;
          parent = parent.parent;
        }
        final visibleHeight = math.max(0.0, visible.height);
        final lost = (painted.height - visibleHeight) * c.dpr;
        losses.add(lost);
        expect(
          painted.bottom,
          lessThanOrEqualTo(t.getRect(find.byType(TabDock)).top),
        );
        expect(
          t.widget<LibraryView>(find.byType(LibraryView)).focusedId,
          'app-${c.game}',
        );
        expect(
          t.widget<Text>(find.byKey(const Key('folder-page-label'))).data,
          page,
        );
      }
      expect(h.adapter.launchCount, 0);
      expect(t.takeException(), isNull);
      expect(
        losses.every((lost) => lost <= .25),
        isTrue,
        reason:
            'The actual scaled border must remain inside ancestor paint clips: $losses',
      );
    });
  }
}
