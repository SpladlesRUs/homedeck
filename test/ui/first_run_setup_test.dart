import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/app.dart';
import 'package:homedeck/core/appearance.dart';
import 'package:homedeck/core/first_run.dart';
import 'package:homedeck/core/start_page.dart';
import 'package:homedeck/core/gamepad.dart';
import 'package:homedeck/core/models/app_platform.dart';
import 'package:homedeck/core/models/tile_kind.dart';
import 'package:homedeck/core/preferences_repository.dart';
import 'package:homedeck/core/models/launch_target.dart';
import 'package:homedeck/platform/platform_adapter.dart';
import 'package:homedeck/platform/windows_native_bridge.dart';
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
  Map<String, bool> detected = const {},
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
      detectStores: () async => detected,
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

/// The `setup-state` Name with today's defaults after `pins=`.
String _st(
  String step,
  int stores,
  int pins, {
  String theme = 'homedeck',
  String layout = 'standard',
  String rom = 'roms=0 rom=none',
}) => 'step=$step stores=$stores pins=$pins theme=$theme layout=$layout $rom';

/// Next (Start) on a step whose Next writes a preference first.
Future<void> _nextTo(WidgetTester tester, Harness harness, String step) async {
  harness.gamepad.emit(GamepadButton.start);
  await tester.pump();
  await _settleUntil(
    tester,
    () => FirstRunSetup.peerStatus.startsWith('step=$step '),
  );
  await tester.pump();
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
    expect(FirstRunSetup.peerStatus, _st('welcome', 0, 0));

    // Welcome focuses "Get started"; look & layout starts on Next, so A
    // keeps the defaults.
    await _key(tester, LogicalKeyboardKey.enter);
    expect(FirstRunSetup.peerStatus, _st('look', 0, 0));
    await _key(tester, LogicalKeyboardKey.enter);
    await _settleUntil(
      tester,
      () => FirstRunSetup.peerStatus.startsWith('step=stores'),
    );
    expect(FirstRunSetup.peerStatus, startsWith('step=stores'));
    expect(harness.controller.state.appearance.preset, 'homedeck');
    expect(harness.controller.state.layoutSelection, 'standard');

    // Stores opens on Next; Up reaches Epic (row 0). Nothing is detected
    // off Windows: tick Epic and Steam (row 1).
    await _key(tester, LogicalKeyboardKey.arrowUp);
    await _key(tester, LogicalKeyboardKey.enter);
    expect(FirstRunSetup.peerStatus, _st('stores', 1, 0));
    await _key(tester, LogicalKeyboardKey.arrowDown);
    await _key(tester, LogicalKeyboardKey.enter);
    expect(FirstRunSetup.peerStatus, _st('stores', 2, 0));
    // And untick / retick Steam.
    await _key(tester, LogicalKeyboardKey.enter);
    expect(FirstRunSetup.peerStatus, _st('stores', 1, 0));
    await _key(tester, LogicalKeyboardKey.enter);
    expect(FirstRunSetup.peerStatus, _st('stores', 2, 0));

    // B goes back a step and keeps the choices.
    await _key(tester, LogicalKeyboardKey.escape);
    expect(FirstRunSetup.peerStatus, _st('look', 2, 0));
    await _nextTo(tester, harness, 'stores');
    expect(FirstRunSetup.peerStatus, _st('stores', 2, 0));

    // Next → ROM folder (skipped by default) → scan, which moves on to
    // pins when done.
    harness.gamepad.emit(GamepadButton.start);
    await tester.pump();
    expect(FirstRunSetup.peerStatus, _st('rom', 2, 0));
    expect(find.text('Scan'), findsOneWidget);
    harness.gamepad.emit(GamepadButton.start);
    await _settleUntil(
      tester,
      () => FirstRunSetup.peerStatus.startsWith('step=pins'),
    );
    expect(FirstRunSetup.peerStatus, _st('pins', 2, 0));
    expect(harness.controller.state.romRoot, isNull);
    expect(harness.controller.apps, hasLength(4));
    expect(harness.controller.home.slots.whereType<String>(), isEmpty);

    // Pins opens on Next; Up, then pin the first two games (A, right, A).
    harness.gamepad.emit(GamepadButton.dpadUp);
    await tester.pump();
    harness.gamepad.emit(GamepadButton.a);
    await tester.pump();
    harness.gamepad.emit(GamepadButton.dpadRight);
    await tester.pump();
    harness.gamepad.emit(GamepadButton.a);
    await tester.pump();
    expect(FirstRunSetup.peerStatus, _st('pins', 2, 2));
    final picked = [
      harness.controller.apps[0].id,
      harness.controller.apps[1].id,
    ];

    // Autostart stays off; Finish.
    harness.gamepad.emit(GamepadButton.start);
    await tester.pump();
    expect(FirstRunSetup.peerStatus, _st('autostart', 2, 2));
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
    expect(FirstRunSetup.peerStatus, _st('welcome', 0, 0));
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
    expect(FirstRunSetup.peerStatus, _st('welcome', 2, 0));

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
    await _nextTo(tester, harness, 'stores');
    harness.gamepad.emit(GamepadButton.start);
    await tester.pump();
    expect(find.text('Next'), findsOneWidget);
    await _nextTo(tester, harness, 'pins');
    expect(FirstRunSetup.peerStatus, _st('pins', 0, 0));
    expect(find.textContaining('No games found yet'), findsOneWidget);

    for (final step in ['rom', 'stores', 'look', 'welcome']) {
      harness.gamepad.emit(GamepadButton.b);
      await tester.pump();
      expect(FirstRunSetup.peerStatus, startsWith('step=$step '));
    }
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

  testWidgets(
    'initial setup ends on Home and preserves Library for next launch',
    (tester) async {
      final harness = await createHarnessForWidgets(tester);
      await tester.runAsync(
        () => harness.controller.setStartPage(kStartPageLibrary),
      );
      final store = await _store(tester, harness);
      await _pumpApp(tester, harness, store);
      expect(find.byKey(const Key('first-run-setup')), findsOneWidget);
      expect(find.byType(HomeScreen), findsNothing);

      for (
        var i = 0;
        i < 12 && find.byType(HomeScreen).evaluate().isEmpty;
        i++
      ) {
        await _key(tester, LogicalKeyboardKey.enter);
        await _settle(tester);
      }
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(HomeScreen.startPagePeerStatus, 'start=library tab=home');
      expect(harness.controller.state.startPage, kStartPageLibrary);
      expect(harness.adapter.launchCount, 0);

      // A fresh app/controller reads the saved preference on a normal start.
      await tester.pumpWidget(const SizedBox.shrink());
      final reopened = await createHarnessForWidgets(
        tester,
        reuseDirectory: harness.directory,
      );
      await _pumpApp(tester, reopened, store, showFirstRun: false);
      expect(find.byKey(const Key('first-run-setup')), findsNothing);
      expect(HomeScreen.startPagePeerStatus, 'start=library tab=library');
      expect(reopened.controller.state.startPage, kStartPageLibrary);
      expect(reopened.adapter.launchCount, 0);
    },
  );

  testWidgets('Start on Library opens a completed profile on Library; '
      'Run setup again lands on Home', (tester) async {
    final harness = await createHarnessForWidgets(
      tester,
      adapter: _storesAdapter(),
    );
    await tester.runAsync(
      () => harness.controller.setStartPage(kStartPageLibrary),
    );
    final store = await _store(tester, harness);
    await _pumpApp(
      tester,
      harness,
      store,
      showFirstRun: false,
      detected: {SetupStore.steam.name: true},
    );
    await tester.pump();
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(HomeScreen.startPagePeerStatus, 'start=library tab=library');

    // Settings "Run setup again" (same callback as the row and the peer).
    WindowsNativeBridge.onRunSetup!();
    await tester.pump();
    await _settle(tester);
    expect(find.byKey(const Key('first-run-setup')), findsOneWidget);
    expect(WindowsNativeBridge.onStartPagePeer, isNull);
    for (var i = 0;
        i < 12 && find.byType(HomeScreen).evaluate().isEmpty;
        i++) {
      await _key(tester, LogicalKeyboardKey.enter);
      await _settle(tester);
    }
    expect(find.byType(HomeScreen), findsOneWidget);
    await tester.pump();
    // The saved page is kept for the next start, but setup ends on Home.
    expect(harness.controller.state.startPage, kStartPageLibrary);
    expect(HomeScreen.startPagePeerStatus, 'start=library tab=home');
    expect(harness.adapter.launchCount, 0);
  });

  testWidgets('look & layout: defaults, live preview, back/next, saved', (
    tester,
  ) async {
    final harness = await createHarnessForWidgets(
      tester,
      adapter: _storesAdapter(),
    );
    final store = await _store(tester, harness);
    await _pumpApp(tester, harness, store);

    harness.gamepad.emit(GamepadButton.start);
    await tester.pump();
    expect(FirstRunSetup.peerStatus, _st('look', 0, 0));
    expect(find.byKey(const Key('setup-layout-preview-standard')), findsOne);
    final before = tester
        .widget<Scaffold>(find.byKey(const Key('first-run-setup')))
        .backgroundColor;

    // Up reaches the theme row; right / left step it and the screen
    // previews it at once (nothing saved yet).
    harness.gamepad.emit(GamepadButton.dpadUp);
    await tester.pump();
    harness.gamepad.emit(GamepadButton.dpadRight);
    await tester.pump();
    harness.gamepad.emit(GamepadButton.dpadRight);
    await tester.pump();
    harness.gamepad.emit(GamepadButton.dpadLeft);
    await tester.pump();
    expect(FirstRunSetup.peerStatus, _st('look', 0, 0, theme: 'sunset'));
    expect(find.text('Sunset'), findsOneWidget);
    final sunset = kThemePresets.firstWhere((p) => p.id == 'sunset');
    final previewed = tester
        .widget<Scaffold>(find.byKey(const Key('first-run-setup')))
        .backgroundColor;
    expect(previewed, Color(sunset.background));
    expect(previewed, isNot(before));
    expect(harness.controller.state.appearance.preset, 'homedeck');

    // Down to layout; A steps it too.
    harness.gamepad.emit(GamepadButton.dpadDown);
    await tester.pump();
    harness.gamepad.emit(GamepadButton.a);
    await tester.pump();
    expect(
      FirstRunSetup.peerStatus,
      _st('look', 0, 0, theme: 'sunset', layout: 'carousel'),
    );
    expect(find.byKey(const Key('setup-layout-preview-carousel')), findsOne);
    expect(harness.controller.state.layoutSelection, 'standard');

    // B and Next again keep the pending picks.
    harness.gamepad.emit(GamepadButton.b);
    await tester.pump();
    expect(FirstRunSetup.peerStatus, startsWith('step=welcome '));
    harness.gamepad.emit(GamepadButton.start);
    await tester.pump();
    expect(
      FirstRunSetup.peerStatus,
      _st('look', 0, 0, theme: 'sunset', layout: 'carousel'),
    );

    // Next saves them, the same values Appearance edits.
    await _nextTo(tester, harness, 'stores');
    final state = harness.controller.state;
    expect(state.appearance.preset, 'sunset');
    expect(state.appearance.accent, sunset.accent);
    expect(state.appearance.background, sunset.background);
    expect(state.appearance.text, sunset.text);
    expect(state.layoutSelection, 'carousel');
    final saved = await tester.runAsync(
      () => PreferencesRepository(harness.paths).load(),
    );
    expect(saved!.appearance.preset, 'sunset');
    expect(saved.layoutSelection, 'carousel');

    // Skip from here keeps them; Home opens in Carousel.
    await tester.tap(find.byKey(const Key('setup-skip')));
    await _settleUntil(
      tester,
      () => find.byType(HomeScreen).evaluate().isNotEmpty,
    );
    await tester.pump();
    expect(HomeScreen.homeLayoutPeerStatus, startsWith('layout=carousel'));
    expect(HomeScreen.appearancePeerStatus, contains('preset=sunset'));
    expect(harness.controller.state.appearance.preset, 'sunset');

    // Run setup again shows the saved picks on the look step.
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
    harness.gamepad.emit(GamepadButton.start);
    await tester.pump();
    expect(
      FirstRunSetup.peerStatus,
      startsWith('step=look stores=0 pins=0 theme=sunset layout=carousel '),
    );
  });

  testWidgets('look & layout: Skip before Next leaves the theme alone', (
    tester,
  ) async {
    final harness = await createHarnessForWidgets(tester);
    final store = await _store(tester, harness);
    var done = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: FirstRunSetup(
          controller: harness.controller,
          store: store,
          gamepad: harness.gamepad,
          detectStores: () async => const {},
          onDone: () => done++,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    harness.gamepad.emit(GamepadButton.start);
    await tester.pump();
    harness.gamepad.emit(GamepadButton.dpadUp);
    await tester.pump();
    harness.gamepad.emit(GamepadButton.dpadRight);
    await tester.pump();
    harness.gamepad.emit(GamepadButton.dpadDown);
    await tester.pump();
    harness.gamepad.emit(GamepadButton.dpadRight);
    await tester.pump();
    expect(
      FirstRunSetup.peerStatus,
      _st('look', 0, 0, theme: 'sunset', layout: 'carousel'),
    );
    await tester.tap(find.byKey(const Key('setup-skip')));
    await _settleUntil(tester, () => done > 0);
    expect(done, 1);
    expect(harness.controller.state.appearance.preset, 'homedeck');
    expect(harness.controller.state.layoutSelection, 'standard');
  });

  group('ROM folder step', () {
    const root = r'D:\Fixtures';
    const roms = r'D:\Fixtures\Roms';
    const other = r'D:\Fixtures\Other';
    late List<String> listed;
    late List<String> dialog;
    Completer<String?>? dialogOpened;

    Future<Harness> pumpRom(WidgetTester tester, {String? romRoot}) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      listed = [];
      dialog = [];
      dialogOpened = null;
      final harness = await createHarnessForWidgets(
        tester,
        adapter: FakePlatformAdapter(
          discoverRomsResult: [
            DiscoveredApp(
              displayName: 'Rom Quest',
              kind: TileKind.emulated,
              target: const LaunchTarget(
                platform: AppPlatform.windows,
                kind: LaunchTargetKind.windowsEmulated,
                value: '',
                romPath: r'D:\Fixtures\Roms\Rom Quest.gba',
                argsTemplate: '{rom}',
              ),
            ),
          ],
        ),
      );
      if (romRoot != null) {
        await tester.runAsync(() => harness.controller.setRomRoot(romRoot));
      }
      final store = await _store(tester, harness);
      await tester.pumpWidget(
        MaterialApp(
          home: FirstRunSetup(
            controller: harness.controller,
            store: store,
            gamepad: harness.gamepad,
            detectStores: () async => const {},
            folderRoots: () async => const [root, r'C:\'],
            listFolders: (path) async {
              listed.add(path);
              return switch (path) {
                root => const [roms, other],
                _ => const <String>[],
              };
            },
            countRoms: (path) async => path == roms ? 3 : 0,
            pickFolder: () async {
              final pending = dialogOpened;
              if (pending != null) {
                return pending.future;
              }
              return dialog.isEmpty ? null : dialog.first;
            },
            onDone: () {},
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      // Welcome → look → stores → ROM folder.
      harness.gamepad.emit(GamepadButton.start);
      await tester.pump();
      await _nextTo(tester, harness, 'stores');
      harness.gamepad.emit(GamepadButton.start);
      await tester.pump();
      return harness;
    }

    Future<void> press(WidgetTester tester, Harness h, GamepadButton b) async {
      h.gamepad.emit(b);
      await tester.pump();
      await tester.pump();
    }

    testWidgets('defaults to skip; Next goes straight on', (tester) async {
      final harness = await pumpRom(tester);
      expect(FirstRunSetup.peerStatus, _st('rom', 0, 0));
      expect(find.textContaining('ROMs are skipped'), findsOneWidget);
      expect(FirstRunSetup.browseStatus, isEmpty);
      await _nextTo(tester, harness, 'pins');
      expect(harness.controller.state.romRoot, isNull);
      expect(harness.controller.apps, isEmpty);
    });

    testWidgets('browse with the D-pad, count, scan includes the folder', (
      tester,
    ) async {
      final harness = await pumpRom(tester);
      // Up → "No", Down → "Yes", A opens the browser at the drives.
      await press(tester, harness, GamepadButton.dpadUp);
      await press(tester, harness, GamepadButton.dpadDown);
      await press(tester, harness, GamepadButton.a);
      expect(
        FirstRunSetup.browseStatus,
        'busy=0 items=2 path=roots focus=$root',
      );
      // A opens the fixture root: focus lands on its first subfolder.
      await press(tester, harness, GamepadButton.a);
      expect(
        FirstRunSetup.browseStatus,
        'busy=0 items=2 path=$root focus=$roms',
      );
      // B goes up to the drives, A back in.
      await press(tester, harness, GamepadButton.b);
      expect(
        FirstRunSetup.browseStatus,
        startsWith('busy=0 items=2 path=roots'),
      );
      expect(FirstRunSetup.peerStatus, startsWith('step=rom '));
      await press(tester, harness, GamepadButton.a);
      // Open Roms (empty), whose first row is "Use this folder".
      await press(tester, harness, GamepadButton.a);
      expect(FirstRunSetup.browseStatus, 'busy=0 items=0 path=$roms focus=use');
      await press(tester, harness, GamepadButton.a);
      expect(FirstRunSetup.browseStatus, isEmpty);
      expect(
        FirstRunSetup.peerStatus,
        _st('rom', 1, 0, rom: 'roms=3 rom=$roms'),
      );
      expect(find.textContaining('3 ROM files found'), findsOneWidget);
      expect(find.text('Scan'), findsOneWidget);
      expect(listed, [root, root, roms]);

      // Next saves it and the scan imports the ROMs.
      await _nextTo(tester, harness, 'pins');
      expect(harness.controller.state.romRoot, roms);
      expect(
        harness.controller.apps.map((a) => a.displayName),
        contains('Rom Quest'),
      );
    });

    testWidgets('No unticks ROMs; the Windows dialog row picks a folder', (
      tester,
    ) async {
      final harness = await pumpRom(tester);
      dialog.add(roms);
      await press(tester, harness, GamepadButton.dpadUp);
      await press(tester, harness, GamepadButton.dpadDown);
      await press(tester, harness, GamepadButton.dpadDown);
      await press(tester, harness, GamepadButton.a);
      await tester.pump();
      expect(
        FirstRunSetup.peerStatus,
        _st('rom', 1, 0, rom: 'roms=3 rom=$roms'),
      );
      // "No" turns ROMs back off for this scan.
      await press(tester, harness, GamepadButton.dpadUp);
      await press(tester, harness, GamepadButton.a);
      expect(FirstRunSetup.peerStatus, _st('rom', 0, 0));
      await _nextTo(tester, harness, 'pins');
      expect(harness.controller.state.romRoot, isNull);
    });

    testWidgets(
      'the Windows folder dialog locks setup input until it returns',
      (tester) async {
        final harness = await pumpRom(tester);
        final dialogDone = Completer<String?>();
        dialogOpened = dialogDone;
        await press(tester, harness, GamepadButton.dpadUp);
        await press(tester, harness, GamepadButton.dpadDown);
        await press(tester, harness, GamepadButton.dpadDown);
        await press(tester, harness, GamepadButton.a);
        final before = FirstRunSetup.peerStatus;
        // Esc / B / Start / D-pad while the dialog is up do nothing.
        await _key(tester, LogicalKeyboardKey.escape);
        await press(tester, harness, GamepadButton.b);
        await press(tester, harness, GamepadButton.start);
        await press(tester, harness, GamepadButton.dpadUp);
        await press(tester, harness, GamepadButton.a);
        expect(FirstRunSetup.peerStatus, before);
        expect(FirstRunSetup.peerStatus, startsWith('step=rom '));
        dialogDone.complete(roms);
        await tester.pump();
        await tester.pump();
        expect(
          FirstRunSetup.peerStatus,
          _st('rom', 1, 0, rom: 'roms=3 rom=$roms'),
        );
        // Input works again.
        await press(tester, harness, GamepadButton.b);
        expect(FirstRunSetup.peerStatus, startsWith('step=stores '));
      },
    );

    testWidgets('Run setup again starts from the saved ROM folder', (
      tester,
    ) async {
      final harness = await pumpRom(tester, romRoot: roms);
      await tester.pump();
      expect(
        FirstRunSetup.peerStatus,
        _st('rom', 0, 0, rom: 'roms=3 rom=$roms'),
      );
      expect(find.textContaining('Yes: $roms'), findsOneWidget);
      // B back to stores and Next again keep it.
      await press(tester, harness, GamepadButton.b);
      expect(FirstRunSetup.peerStatus, startsWith('step=stores '));
      await press(tester, harness, GamepadButton.start);
      expect(FirstRunSetup.peerStatus, endsWith('roms=3 rom=$roms'));
    });
  });

  testWidgets('Enter alone walks every step on its defaults (Ally gate 8)', (
    tester,
  ) async {
    final harness = await createHarnessForWidgets(
      tester,
      adapter: _storesAdapter(),
    );
    final store = await _store(tester, harness);
    await _pumpApp(
      tester,
      harness,
      store,
      detected: {SetupStore.steam.name: true},
    );
    await _settle(tester);
    expect(FirstRunSetup.peerStatus, _st('welcome', 1, 0));

    Future<void> enterTo(String step) async {
      await _key(tester, LogicalKeyboardKey.enter);
      await _settleUntil(
        tester,
        () => FirstRunSetup.peerStatus.startsWith('step=$step '),
      );
      await tester.pump();
    }

    await enterTo('look');
    expect(FirstRunSetup.peerStatus, _st('look', 1, 0));
    await enterTo('stores');
    // A bare Enter on Stores advances; it does not untick Steam / tick Epic.
    expect(FirstRunSetup.peerStatus, _st('stores', 1, 0));
    await enterTo('rom');
    expect(FirstRunSetup.peerStatus, _st('rom', 1, 0));
    await enterTo('pins');
    expect(FirstRunSetup.peerStatus, _st('pins', 1, 0));
    expect(harness.controller.apps, hasLength(3));
    // Enter on Pins advances without pinning the first game.
    await enterTo('autostart');
    expect(FirstRunSetup.peerStatus, _st('autostart', 1, 0));
    expect(find.text('Off'), findsOneWidget);
    // Enter on Autostart finishes with it off.
    await _key(tester, LogicalKeyboardKey.enter);
    await _settleUntil(
      tester,
      () => find.byType(HomeScreen).evaluate().isNotEmpty,
    );
    expect(find.byType(HomeScreen), findsOneWidget);
    final state = harness.controller.state;
    expect(harness.controller.home.slots.whereType<String>(), isEmpty);
    expect(state.window.startAtSignIn, isFalse);
    expect(state.appearance.preset, 'homedeck');
    expect(state.layoutSelection, 'standard');
    expect(state.romRoot, isNull);
  });

  testWidgets('every step opens on Next; Up reaches its rows', (tester) async {
    final harness = await createHarnessForWidgets(
      tester,
      adapter: _storesAdapter(),
    );
    final store = await _store(tester, harness);
    await _pumpApp(
      tester,
      harness,
      store,
      detected: {SetupStore.steam.name: true},
    );
    harness.gamepad.emit(GamepadButton.start);
    await tester.pump();
    await _nextTo(tester, harness, 'stores');
    // Up then A toggles Epic (row 0).
    harness.gamepad.emit(GamepadButton.dpadUp);
    await tester.pump();
    harness.gamepad.emit(GamepadButton.a);
    await tester.pump();
    expect(FirstRunSetup.peerStatus, _st('stores', 2, 0));
    harness.gamepad.emit(GamepadButton.start);
    await tester.pump();
    await _nextTo(tester, harness, 'pins');
    harness.gamepad.emit(GamepadButton.a);
    await tester.pump();
    expect(FirstRunSetup.peerStatus, startsWith('step=autostart '));
    harness.gamepad.emit(GamepadButton.dpadUp);
    await tester.pump();
    harness.gamepad.emit(GamepadButton.a);
    await tester.pump();
    expect(find.text('On'), findsOneWidget);
  });
}
