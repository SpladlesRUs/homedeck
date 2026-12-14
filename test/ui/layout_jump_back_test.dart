import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/app.dart';
import 'package:homedeck/core/gamepad.dart';
import 'package:homedeck/platform/windows_native_bridge.dart';
import 'package:homedeck/ui/carousel_home.dart';
import 'package:homedeck/ui/home_screen.dart';
import 'package:homedeck/ui/xmb_home.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_harness.dart';

/// M75 × M76: how the "Jump back in" strip shows in each Home layout, and
/// that an M74 resume keeps focus on a strip card.

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 260)),
  );
  await tester.pump();
  await tester.pump();
}

Future<void> _press(
  WidgetTester tester,
  Harness harness,
  GamepadButton b,
) async {
  harness.gamepad.emit(b);
  await tester.pump();
  await tester.pump();
}

/// Home with 4 pins; Tile 1 then Tile 2 launched (strip: Tile 2, Tile 1),
/// then [layout] picked.
Future<Harness> _played(WidgetTester tester, String layout) async {
  tester.view.physicalSize = const Size(1280, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  HomeDeckApp.isForeground = () async => true;
  addTearDown(
    () => HomeDeckApp.isForeground = WindowsNativeBridge.isForeground,
  );
  HomeDeckApp.powerStatus = '';
  final harness = await createHarnessForWidgets(tester);
  await addSampleAppsForWidgets(tester, harness, count: 4);
  await pumpHomeDeck(tester, harness);
  await tester.pump();
  await tester.runAsync(() => harness.controller.recents.idle);
  await tester.pump();
  for (final id in ['app-1', 'app-2']) {
    await tester.tap(find.byKey(ValueKey('tile-$id')));
    await tester.pump();
    await tester.pump();
    await _settle(tester);
  }
  expect(HomeScreen.jumpBackPeerStatus, startsWith('count=2 focus=none '));
  await tester.runAsync(
    () => harness.controller.updateAppearance(
      (s) => s.copyWith(layoutSelection: layout),
    ),
  );
  await _settle(tester);
  return harness;
}

Future<void> _suspendResume(WidgetTester tester) async {
  WindowsNativeBridge.onPowerSuspend!('apm');
  await tester.pump();
  // The display went off: the focus ring is lost.
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pump();
  WindowsNativeBridge.onPowerResume!(
    PowerResumeEvent(src: 'automatic', front: true, game: false),
  );
  await tester.pump();
  await tester.pump();
}

void main() {
  setUp(() {
    HomeScreen.jumpBackPeerStatus = '';
    HomeScreen.homeLayoutPeerStatus = '';
  });

  testWidgets('Carousel shows the strip above the row: Up enters, Left / '
      'Right move, A relaunches once, Down and B return to the row', (
    tester,
  ) async {
    final harness = await _played(tester, 'carousel');
    expect(find.byType(CarouselHome), findsOneWidget);
    expect(find.byKey(const Key('jump-back-strip')), findsOneWidget);
    // The switch kept the tile tapped last (Tile 2) focused.
    expect(
      HomeScreen.homeLayoutPeerStatus,
      startsWith('layout=carousel focus=app-2 index=2/4'),
    );
    await _press(tester, harness, GamepadButton.dpadRight);
    final row = HomeScreen.homeLayoutPeerStatus;
    expect(row, startsWith('layout=carousel focus=app-3 index=3/4'));

    await _press(tester, harness, GamepadButton.dpadUp);
    expect(HomeScreen.jumpBackPeerStatus, startsWith('count=2 focus=app-2 '));
    expect(find.byKey(const Key('jump-back-focus-ring')), findsOneWidget);
    expect(find.byKey(const Key('tile-focus-ring')), findsNothing);
    // The row keeps its place while a card has focus.
    expect(HomeScreen.homeLayoutPeerStatus, row);
    await _press(tester, harness, GamepadButton.dpadRight);
    expect(HomeScreen.jumpBackPeerStatus, startsWith('count=2 focus=app-1 '));

    final launches = harness.adapter.launchCount;
    await _press(tester, harness, GamepadButton.a);
    await _settle(tester);
    expect(harness.adapter.launchCount, launches + 1);
    expect(
      harness.adapter.launched.last.value,
      harness.controller.byId('app-1')!.targets.values.first.value,
    );
    // Relaunch moves Tile 1 to the front; the card stays focused.
    expect(
      HomeScreen.jumpBackPeerStatus,
      'count=2 focus=app-1 order=Tile 1|Tile 2',
    );

    await _press(tester, harness, GamepadButton.dpadDown);
    expect(HomeScreen.jumpBackPeerStatus, startsWith('count=2 focus=none '));
    await _settle(tester);
    expect(HomeScreen.homeLayoutPeerStatus, row);
    expect(find.byKey(const Key('tile-focus-ring')), findsOneWidget);

    await _press(tester, harness, GamepadButton.dpadUp);
    await _press(tester, harness, GamepadButton.b);
    expect(HomeScreen.jumpBackPeerStatus, startsWith('count=2 focus=none '));
    await _settle(tester);
    expect(HomeScreen.homeLayoutPeerStatus, row);
  });

  testWidgets('XMB has no strip: the Recents column lists the same games', (
    tester,
  ) async {
    final harness = await _played(tester, 'xmb');
    expect(find.byType(XmbHome), findsOneWidget);
    expect(find.byKey(const Key('jump-back-strip')), findsNothing);
    expect(HomeScreen.jumpBackPeerStatus, isEmpty);
    // Up at the top of a column stays in XMB.
    await _press(tester, harness, GamepadButton.dpadUp);
    expect(
      HomeScreen.homeLayoutPeerStatus,
      startsWith('layout=xmb category=home focus=app-1 index=1/4'),
    );
    await _press(tester, harness, GamepadButton.dpadRight);
    expect(
      HomeScreen.homeLayoutPeerStatus,
      startsWith('layout=xmb category=recents focus=app-2 index=1/2'),
    );
  });

  for (final layout in ['standard', 'carousel']) {
    testWidgets('$layout: resume keeps focus on a strip card', (tester) async {
      final harness = await _played(tester, layout);
      if (layout == 'standard') {
        // Focus a top-row pin first.
        await _press(tester, harness, GamepadButton.dpadRight);
      }
      await _press(tester, harness, GamepadButton.dpadUp);
      await _press(tester, harness, GamepadButton.dpadRight);
      expect(HomeScreen.jumpBackPeerStatus, startsWith('count=2 focus=app-1 '));
      final row = HomeScreen.homeLayoutPeerStatus;

      await _suspendResume(tester);
      await _settle(tester);
      expect(HomeScreen.jumpBackPeerStatus, startsWith('count=2 focus=app-1 '));
      expect(find.byKey(const Key('jump-back-focus-ring')), findsOneWidget);
      expect(HomeScreen.homeLayoutPeerStatus, row);
      expect(HomeDeckApp.powerStatus, contains('heal=ok'));
    });
  }

  testWidgets('carousel: resume keeps focus on the row tile', (tester) async {
    final harness = await _played(tester, 'carousel');
    await _press(tester, harness, GamepadButton.dpadRight);
    final row = HomeScreen.homeLayoutPeerStatus;
    expect(row, contains('index=3/4'));
    await _suspendResume(tester);
    await _settle(tester);
    expect(HomeScreen.homeLayoutPeerStatus, row);
    expect(HomeScreen.jumpBackPeerStatus, startsWith('count=2 focus=none '));
    expect(HomeDeckApp.powerStatus, contains('heal=ok'));
  });
}
