import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/app.dart';
import 'package:homedeck/core/first_run.dart';
import 'package:homedeck/core/gamepad.dart';
import 'package:homedeck/core/models/app_platform.dart';
import 'package:homedeck/core/models/launch_target.dart';
import 'package:homedeck/platform/platform_adapter.dart';
import 'package:homedeck/ui/first_run_setup.dart';
import 'package:homedeck/ui/home_screen.dart';
import 'package:homedeck/ui/library_view.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../helpers/fake_platform_adapter.dart';
import '../helpers/test_harness.dart';

DiscoveredApp _game(String name, String uri) => DiscoveredApp(
  displayName: name,
  target: LaunchTarget(
    platform: AppPlatform.windows,
    kind: LaunchTargetKind.windowsUri,
    value: uri,
  ),
);

FakePlatformAdapter _storesAdapter() => FakePlatformAdapter(
  discoverResult: [
    _game('Portal', 'steam://rungameid/400'),
    _game('Hades', 'steam://rungameid/1145360'),
    _game('Celeste', 'steam://rungameid/504230'),
  ],
  discoverEpicResult: [
    _game('Alan Wake', 'com.epicgames.launcher://apps/alan?action=launch'),
  ],
);

Future<FirstRunStore> _store(WidgetTester tester, Harness harness) async {
  return FirstRunStore(p.join(harness.directory.path, 'setup.json'));
}

Future<void> _pumpApp(
  WidgetTester tester,
  Harness harness,
  FirstRunStore store, {
  bool showFirstRun = true,
}) async {
  tester.view.physicalSize = const Size(1280, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  HomeScreen.tickClock = false;
  FolderHero.settle = Duration.zero;
  addTearDown(() {
    HomeScreen.tickClock = true;
    FolderHero.settle = const Duration(milliseconds: 350);
  });
  await tester.pumpWidget(
    HomeDeckApp(
      controller: harness.controller,
      windowMode: harness.windowMode,
      gamepad: harness.gamepad,
      deviceStatus: harness.deviceStatus,
      music: harness.music,
      firstRun: store,
      showFirstRun: showFirstRun,
      detectStores: () async => const {},
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 200));
}

/// Lets real IO (icon PNGs, library.json, setup.json) finish.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// Settles until [done] holds; real IO is slow on loaded CI runners.
Future<void> _settleUntil(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 100 && !done(); i++) {
    await _settle(tester);
  }
}

Future<void> _key(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

void main() {
  testWidgets('first run walks every step with keys and lands on Home', (
    tester,
  ) async {
    final harness = await createHarnessForWidgets(
      tester,
      adapter: _storesAdapter(),
    );
    final store = await _store(tester, harness);
    await _pumpApp(tester, harness, store);

    expect(find.byKey(const Key('first-run-setup')), findsOneWidget);
    expect(find.byType(HomeScreen), findsNothing);
    expect(FirstRunSetup.peerStatus, 'step=welcome stores=0 pins=0');

    // Welcome focuses "Get started".
    await _key(tester, LogicalKeyboardKey.enter);
    expect(FirstRunSetup.peerStatus, startsWith('step=stores'));

    // Nothing is detected off Windows: tick Epic (row 0) and Steam (row 1).
    await _key(tester, LogicalKeyboardKey.enter);
    expect(FirstRunSetup.peerStatus, 'step=stores stores=1 pins=0');
    await _key(tester, LogicalKeyboardKey.arrowDown);
    await _key(tester, LogicalKeyboardKey.enter);
    expect(FirstRunSetup.peerStatus, 'step=stores stores=2 pins=0');
    // And untick / retick Steam.
    await _key(tester, LogicalKeyboardKey.enter);
    expect(FirstRunSetup.peerStatus, 'step=stores stores=1 pins=0');
    await _key(tester, LogicalKeyboardKey.enter);
    expect(FirstRunSetup.peerStatus, 'step=stores stores=2 pins=0');

    // B goes back a step and keeps the choices.
    await _key(tester, LogicalKeyboardKey.escape);
    expect(FirstRunSetup.peerStatus, 'step=welcome stores=2 pins=0');
    harness.gamepad.emit(GamepadButton.start);
    await tester.pump();
    expect(FirstRunSetup.peerStatus, 'step=stores stores=2 pins=0');

    // Start = Next → scan, which moves on to pins when done.
    harness.gamepad.emit(GamepadButton.start);
    await tester.pump();
    expect(FirstRunSetup.peerStatus, startsWith('step=scan'));
    await _settleUntil(
      tester,
      () => FirstRunSetup.peerStatus.startsWith('step=pins'),
    );
    expect(FirstRunSetup.peerStatus, 'step=pins stores=2 pins=0');
    expect(harness.controller.apps, hasLength(4));
    expect(harness.controller.home.slots.whereType<String>(), isEmpty);

    // Pin the first two games (A, right, A).
    harness.gamepad.emit(GamepadButton.a);
    await tester.pump();
    harness.gamepad.emit(GamepadButton.dpadRight);
    await tester.pump();
    harness.gamepad.emit(GamepadButton.a);
    await tester.pump();
    expect(FirstRunSetup.peerStatus, 'step=pins stores=2 pins=2');
    final picked = [
      harness.controller.apps[0].id,
      harness.controller.apps[1].id,
    ];

    // Autostart stays off; Finish.
    harness.gamepad.emit(GamepadButton.start);
    await tester.pump();
    expect(FirstRunSetup.peerStatus, 'step=autostart stores=2 pins=2');
    expect(find.text('Off'), findsOneWidget);
    harness.gamepad.emit(GamepadButton.start);
    await _settleUntil(
      tester,
      () => find.byType(HomeScreen).evaluate().isNotEmpty,
    );

    expect(find.byKey(const Key('first-run-setup')), findsNothing);
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(FirstRunSetup.peerStatus, isEmpty);
    expect(harness.controller.home.slots.whereType<String>(), picked);
    expect(harness.controller.state.window.startAtSignIn, isFalse);
    expect(await tester.runAsync(store.readCompleted), isTrue);
    final next = await tester.runAsync(
      () => store.shouldShow(skip: false, libraryHasApps: true),
    );
    expect(next, isFalse);

    // Settings → Run setup again → Skip keeps the pins.
    harness.gamepad.emit(GamepadButton.start);
    await tester.pump();
    await tester.tap(find.byKey(const Key('menu-settings')));
    await tester.pump();
    final runSetup = find.byKey(const Key('settings-run-setup'));
    await tester.ensureVisible(runSetup);
    await tester.pump();
    await tester.tap(runSetup);
    await _settleUntil(
      tester,
      () => find.byKey(const Key('first-run-setup')).evaluate().isNotEmpty,
    );
    expect(find.byKey(const Key('first-run-setup')), findsOneWidget);
    expect(FirstRunSetup.peerStatus, 'step=welcome stores=0 pins=0');
    expect(await tester.runAsync(store.readCompleted), isFalse);

    await tester.tap(find.byKey(const Key('setup-skip')));
    await _settleUntil(
      tester,
      () => find.byType(HomeScreen).evaluate().isNotEmpty,
    );
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(harness.controller.home.slots.whereType<String>(), picked);
    expect(await tester.runAsync(store.readCompleted), isTrue);
  });

  testWidgets('detected stores start ticked; Skip adds nothing', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final harness = await createHarnessForWidgets(
      tester,
      adapter: _storesAdapter(),
    );
    final store = await _store(tester, harness);
    var done = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: FirstRunSetup(
          controller: harness.controller,
          store: store,
          gamepad: harness.gamepad,
          detectStores: () async => {
            SetupStore.steam.name: true,
            SetupStore.startMenu.name: true,
          },
          onDone: () => done++,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(FirstRunSetup.peerStatus, 'step=welcome stores=2 pins=0');

    // Skip is reachable with the D-pad: left of "Get started".
    harness.gamepad.emit(GamepadButton.dpadLeft);
    await tester.pump();
    harness.gamepad.emit(GamepadButton.a);
    await _settleUntil(tester, () => done > 0);

    expect(done, 1);
    expect(harness.controller.apps, isEmpty);
    expect(await tester.runAsync(store.readCompleted), isTrue);
  });

  testWidgets('no stores ticked skips the scan; B walks back', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final harness = await createHarnessForWidgets(tester);
    final store = await _store(tester, harness);
    await tester.pumpWidget(
      MaterialApp(
        home: FirstRunSetup(
          controller: harness.controller,
          store: store,
          gamepad: harness.gamepad,
          detectStores: () async => const {},
          onDone: () {},
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    harness.gamepad.emit(GamepadButton.start);
    await tester.pump();
    harness.gamepad.emit(GamepadButton.start);
    await tester.pump();
    expect(FirstRunSetup.peerStatus, 'step=pins stores=0 pins=0');
    expect(find.textContaining('No games found yet'), findsOneWidget);

    harness.gamepad.emit(GamepadButton.b);
    await tester.pump();
    expect(FirstRunSetup.peerStatus, startsWith('step=stores'));
    harness.gamepad.emit(GamepadButton.b);
    await tester.pump();
    expect(FirstRunSetup.peerStatus, startsWith('step=welcome'));
    // B on the first step stays put.
    harness.gamepad.emit(GamepadButton.b);
    await tester.pump();
    expect(FirstRunSetup.peerStatus, startsWith('step=welcome'));
  });

  testWidgets('without a first-run store Home has no Run setup row', (
    tester,
  ) async {
    final harness = await createHarnessForWidgets(tester);
    await pumpHomeDeck(tester, harness);
    expect(find.byKey(const Key('first-run-setup')), findsNothing);
    harness.gamepad.emit(GamepadButton.start);
    await tester.pump();
    await tester.tap(find.byKey(const Key('menu-settings')));
    await tester.pump();
    expect(find.byKey(const Key('settings-run-setup')), findsNothing);
  });

  testWidgets('a completed profile opens straight on Home', (tester) async {
    final harness = await createHarnessForWidgets(tester);
    final store = await _store(tester, harness);
    await _pumpApp(tester, harness, store, showFirstRun: false);
    expect(find.byKey(const Key('first-run-setup')), findsNothing);
    expect(find.byType(HomeScreen), findsOneWidget);
  });
}
