// Ally #127 @ 1c4e559 MO5: on Standard Home with "Jump back in" shown (the
// home-standard fixture has Recents), D-pad page turns moved focus to page 2
// and back but motion-state stayed played=0. Page 1 wraps the grid under the
// strip, page 2 had the bare grid, so the PageMotion state was rebuilt on
// every turn and never saw a page change.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/gamepad.dart';
import 'package:homedeck/core/motion.dart';
import 'package:homedeck/ui/home_screen.dart';
import 'package:homedeck/ui/page_motion.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_harness.dart';

Iterable<RenderPageMotion> _motions(WidgetTester t) =>
    t.renderObjectList<RenderPageMotion>(
      find.byWidgetPredicate((w) => w.runtimeType.toString() == '_PaintMotion'),
    );

Future<void> _settle(WidgetTester t) async {
  await t.pump(kPageTransitionDuration);
  for (var i = 0; i < 4; i++) {
    await t.pump();
  }
}

Future<Harness> _home(
  WidgetTester t, {
  required Size size,
  required double dpr,
  required String style,
  bool jumpBack = true,
  String layout = 'standard',
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = dpr;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  final h = await createHarnessForWidgets(t);
  // 24 pins: Home page 1 (Now playing + 15) and page 2, like home-standard.
  await addSampleAppsForWidgets(t, h, count: 24);
  await t.runAsync(() async {
    await h.controller.setPageTransition(style);
    if (layout != 'standard') {
      await h.controller.setLayoutSelection(layout);
    }
  });
  await pumpHomeDeck(t, h);
  if (jumpBack) {
    await t.runAsync(() => h.controller.recents.idle);
    h.controller.recents.recordLaunch('app-2', 'Tile 2');
    h.controller.recents.recordLaunch('app-1', 'Tile 1');
    await t.pump();
    await t.pump();
  }
  return h;
}

/// Raw arrows (as the Ally run sends them) until motion-state counts
/// [played] transitions, at most [max] presses.
Future<void> _arrowUntil(
  WidgetTester t,
  LogicalKeyboardKey key,
  int played, {
  int max = 12,
}) async {
  for (
    var i = 0;
    i < max && !HomeScreen.motionPeerStatus.contains('played=$played ');
    i++
  ) {
    await sendArrow(t, key);
    await _settle(t);
  }
}

void main() {
  for (final (size, dpr) in [
    (const Size(1280, 800), 1.0),
    (const Size(1440, 900), 1.5),
  ]) {
    final label = '${size.width ~/ dpr}x${size.height ~/ dpr}@$dpr';
    for (final jumpBack in [true, false]) {
      final strip = jumpBack ? 'with Jump back in' : 'no Recents';
      testWidgets('Standard Home: D-pad Right / Left page turns play Slide and '
          'report home page=P/N ($strip, $label)', (t) async {
        final h = await _home(
          t,
          size: size,
          dpr: dpr,
          style: kPageTransitionSlide,
          jumpBack: jumpBack,
        );
        expect(HomeScreen.motionPeerStatus, endsWith('played=0 last=none'));
        // Down from the strip (if any) onto the grid, then Right to the
        // page edge and over it.
        await sendArrow(t, LogicalKeyboardKey.arrowDown);
        await _arrowUntil(t, LogicalKeyboardKey.arrowRight, 1);
        expect(
          HomeScreen.motionPeerStatus,
          'transition=slide heroes=on settle=standard played=1 '
          'last=home page=2/2 style=slide',
        );
        await _arrowUntil(t, LogicalKeyboardKey.arrowLeft, 2);
        expect(
          HomeScreen.motionPeerStatus,
          'transition=slide heroes=on settle=standard played=2 '
          'last=home page=1/2 style=slide',
        );
        // The gamepad D-pad and the right stick take the same path.
        h.gamepad.emit(GamepadButton.rsRight);
        await t.pump();
        expect(_motions(t).any((m) => m.moving), isTrue);
        await _settle(t);
        expect(HomeScreen.motionPeerStatus, contains('played=3 '));
        expect(
          HomeScreen.motionPeerStatus,
          endsWith('last=home page=2/2 style=slide'),
        );
        expect(h.adapter.launchCount, 0);
      });
    }

    testWidgets('Standard Home: Pop on page turns by the page peek ($label)', (
      t,
    ) async {
      final h = await _home(t, size: size, dpr: dpr, style: kPageTransitionPop);
      await t.tap(find.byKey(const Key('home-peek-next')));
      await _settle(t);
      expect(
        HomeScreen.motionPeerStatus,
        endsWith('played=1 last=home page=2/2 style=pop'),
      );
      await t.tap(find.byKey(const Key('home-peek-prev')));
      await _settle(t);
      expect(
        HomeScreen.motionPeerStatus,
        endsWith('played=2 last=home page=1/2 style=pop'),
      );
      expect(h.adapter.launchCount, 0);
    });
  }

  for (final layout in ['carousel', 'xmb']) {
    testWidgets('$layout Home has no pages: moving through it never plays a '
        'page transition', (t) async {
      final h = await _home(
        t,
        size: const Size(1280, 800),
        dpr: 1,
        style: kPageTransitionPop,
        layout: layout,
      );
      for (var i = 0; i < 8; i++) {
        await sendArrow(t, LogicalKeyboardKey.arrowRight);
      }
      h.gamepad.emit(GamepadButton.rsRight);
      await _settle(t);
      expect(_motions(t), isEmpty);
      expect(HomeScreen.motionPeerStatus, endsWith('played=0 last=none'));
      expect(h.adapter.launchCount, 0);
    });
  }
}
