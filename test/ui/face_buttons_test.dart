import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/app.dart';
import 'package:homedeck/core/first_run.dart';
import 'package:homedeck/core/gamepad.dart';
import 'package:homedeck/platform/windows_native_bridge.dart';
import 'package:homedeck/ui/home_screen.dart';
import 'package:homedeck/ui/menu_chrome.dart';
import 'package:homedeck/ui/platform_folder.dart';
import 'package:homedeck/ui/settings_stub.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../helpers/test_harness.dart';

void _setView(WidgetTester tester, {Size size = const Size(1280, 800)}) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _press(
  WidgetTester tester,
  Harness harness,
  GamepadButton button,
) async {
  harness.gamepad.emit(button);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

/// Lets launches, library.json writes and Recents settle.
Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 260)),
  );
  await tester.pump();
  await tester.pump();
}

Future<void> _openSettings(WidgetTester tester, Harness harness) async {
  await _press(tester, harness, GamepadButton.start);
  await tester.ensureVisible(find.byKey(const Key('menu-settings')));
  await tester.pump();
  await tester.tap(find.byKey(const Key('menu-settings')));
  await tester.pump();
  expect(find.byKey(const Key('settings-panel')), findsOneWidget);
}

Future<void> _tapSwapRow(WidgetTester tester) async {
  final row = find.byKey(const Key(kSettingsSwapButtonsId));
  await tester.ensureVisible(row);
  await tester.pump();
  await tester.tap(row);
  await tester.pump();
}

/// D-pad onto Tile 1 (no taps: a tap launches) and let Recents load.
/// Home opens on the now-playing card; Right is Tile 1.
Future<void> _focusFirstTile(WidgetTester tester, Harness harness) async {
  await tester.runAsync(() => harness.controller.recents.idle);
  await _press(tester, harness, GamepadButton.dpadRight);
  await _settle(tester);
  expect(HomeScreen.homeLayoutPeerStatus, contains('focus=app-1 '));
}

String _text(WidgetTester tester, String key) =>
    tester.widget<Text>(find.byKey(Key(key))).data!;

bool _switchOn(WidgetTester tester) => tester
    .widget<SwitchListTile>(
      find.descendant(
        of: find.byKey(const Key(kSettingsSwapButtonsId)),
        matching: find.byType(SwitchListTile),
      ),
    )
    .value;

String _selectedMode(WidgetTester tester) {
  for (final mode in ['console', 'store']) {
    final chip = find.byKey(Key('library-mode-$mode'));
    if (chip.evaluate().isNotEmpty &&
        tester.widget<ChoiceChip>(chip).selected) {
      return mode;
    }
  }
  return 'none';
}

String _launchedValue(Harness harness, String id) =>
    harness.controller.byId(id)!.targets.values.first.value;

void main() {
  testWidgets('default: A launches the focused tile, B does not; hints name '
      'A and B', (tester) async {
    _setView(tester);
    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness);
    await pumpHomeDeck(tester, harness);
    await _focusFirstTile(tester, harness);

    expect(harness.controller.state.swapFaceButtons, isFalse);
    expect(
      harness.controller.state.toJson().containsKey('swapFaceButtons'),
      isFalse,
    );
    expect(_text(tester, 'hint-select'), '(A) Select');
    expect(_text(tester, 'hint-back'), '(B) Back');
    expect(
      HomeScreen.faceButtonsPeerStatus,
      'swap=off select=A back=B search=Y group=X',
    );
    expect(HomeScreen.faceButtonsRowPeerName, isEmpty);

    await _press(tester, harness, GamepadButton.b);
    await _settle(tester);
    expect(harness.adapter.launchCount, 0);
    await _press(tester, harness, GamepadButton.a);
    await _settle(tester);
    expect(harness.adapter.launchCount, 1);
  });

  testWidgets('Settings row turns the swap on: physical A closes Settings, '
      'physical B launches once, hints follow', (tester) async {
    _setView(tester);
    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness);
    await pumpHomeDeck(tester, harness);
    await _focusFirstTile(tester, harness);

    await _openSettings(tester, harness);
    expect(find.byKey(const Key(kSettingsSwapButtonsId)), findsOneWidget);
    expect(_switchOn(tester), isFalse);
    expect(HomeScreen.faceButtonsRowPeerName, 'Swap A/B and X/Y: Off');

    await _tapSwapRow(tester);
    expect(harness.controller.state.swapFaceButtons, isTrue);
    expect(harness.controller.state.toJson()['swapFaceButtons'], isTrue);
    expect(_switchOn(tester), isTrue);
    expect(HomeScreen.faceButtonsRowPeerName, 'Swap A/B and X/Y: On');
    expect(
      HomeScreen.faceButtonsPeerStatus,
      'swap=on select=B back=A search=X group=Y',
    );
    // Settings stays open; nothing launched; hints already swapped.
    expect(find.byKey(const Key('settings-panel')), findsOneWidget);
    expect(_text(tester, 'hint-select'), '(B) Select');
    expect(_text(tester, 'hint-back'), '(A) Back');
    expect(harness.adapter.launchCount, 0);

    // The very next press uses the new layout: physical A is Back.
    await _press(tester, harness, GamepadButton.a);
    await _settle(tester);
    expect(find.byKey(const Key('settings-panel')), findsNothing);
    expect(HomeScreen.faceButtonsRowPeerName, isEmpty);
    expect(harness.adapter.launchCount, 0);

    // Physical A on Home never launches; physical B launches once.
    await _press(tester, harness, GamepadButton.a);
    await _settle(tester);
    expect(harness.adapter.launchCount, 0);
    await _press(tester, harness, GamepadButton.b);
    await _settle(tester);
    expect(harness.adapter.launchCount, 1);
    expect(
      harness.adapter.launched.single.value,
      _launchedValue(harness, 'app-1'),
    );

    // Turning it off again restores A = select.
    await _openSettings(tester, harness);
    await _tapSwapRow(tester);
    expect(harness.controller.state.swapFaceButtons, isFalse);
    expect(
      harness.controller.state.toJson().containsKey('swapFaceButtons'),
      isFalse,
    );
    expect(_text(tester, 'hint-select'), '(A) Select');
    await _press(tester, harness, GamepadButton.b);
    await _settle(tester);
    expect(find.byKey(const Key('settings-panel')), findsNothing);
    expect(harness.adapter.launchCount, 1);
  });

  testWidgets('swap on: physical X opens Search, physical Y switches By '
      'console / By app, badges follow', (tester) async {
    _setView(tester);
    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness);
    await tester.runAsync(() => harness.controller.setSwapFaceButtons(true));
    await pumpHomeDeck(tester, harness);
    await _focusFirstTile(tester, harness);

    // Physical Y does not open Search; physical X does.
    await _press(tester, harness, GamepadButton.y);
    await _settle(tester);
    expect(find.byKey(const Key('global-search')), findsNothing);
    await _press(tester, harness, GamepadButton.x);
    await _settle(tester);
    expect(find.byKey(const Key('global-search')), findsOneWidget);
    // Physical A closes Search (Back).
    await _press(tester, harness, GamepadButton.a);
    await _settle(tester);
    await _press(tester, harness, GamepadButton.a);
    await _settle(tester);
    expect(find.byKey(const Key('global-search')), findsNothing);
    expect(harness.adapter.launchCount, 0);

    // Library: the X badge reads Y, and physical Y switches the grouping.
    await _press(tester, harness, GamepadButton.lb);
    await _settle(tester);
    expect(find.byKey(const Key('dock-allApps')), findsOneWidget);
    expect(find.byType(FolderTile), findsWidgets);
    // The grouping badge is the only Y (the dock's Search badge reads X).
    expect(find.widgetWithText(HintBadge, 'Y'), findsOneWidget);
    final before = _selectedMode(tester);
    await _press(tester, harness, GamepadButton.x);
    await _settle(tester);
    expect(find.byKey(const Key('global-search')), findsOneWidget);
    await _press(tester, harness, GamepadButton.a);
    await _settle(tester);
    await _press(tester, harness, GamepadButton.a);
    await _settle(tester);
    expect(_selectedMode(tester), before);
    await _press(tester, harness, GamepadButton.y);
    await _settle(tester);
    expect(_selectedMode(tester), isNot(before));
    await _press(tester, harness, GamepadButton.y);
    await _settle(tester);
    expect(_selectedMode(tester), before);
    expect(harness.adapter.launchCount, 0);
  });

  testWidgets('keyboard Enter and Escape keep their meaning with the swap on', (
    tester,
  ) async {
    _setView(tester);
    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness);
    await tester.runAsync(() => harness.controller.setSwapFaceButtons(true));
    await pumpHomeDeck(tester, harness);
    await _focusFirstTile(tester, harness);

    await _openSettings(tester, harness);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await _settle(tester);
    expect(find.byKey(const Key('settings-panel')), findsNothing);
    expect(harness.adapter.launchCount, 0);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await _settle(tester);
    expect(harness.adapter.launchCount, 1);
  });

  testWidgets('the swap is saved and used on the next start', (tester) async {
    _setView(tester);
    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness);
    await pumpHomeDeck(tester, harness);
    await _focusFirstTile(tester, harness);
    await _openSettings(tester, harness);
    await _tapSwapRow(tester);
    await tester.runAsync(() => harness.controller.persist());

    final dir = harness.directory;
    await tester.pumpWidget(const SizedBox());
    final reopened = await createHarnessForWidgets(tester, reuseDirectory: dir);
    expect(reopened.controller.state.swapFaceButtons, isTrue);
    await pumpHomeDeck(tester, reopened);
    await _focusFirstTile(tester, reopened);
    expect(_text(tester, 'hint-select'), '(B) Select');
    expect(
      HomeScreen.faceButtonsPeerStatus,
      'swap=on select=B back=A search=X group=Y',
    );
    await _press(tester, reopened, GamepadButton.a);
    await _settle(tester);
    expect(reopened.adapter.launchCount, 0);
    await _press(tester, reopened, GamepadButton.b);
    await _settle(tester);
    expect(reopened.adapter.launchCount, 1);
  });

  testWidgets(
    'settings-swap-buttons peer toggles only while Settings is open',
    (tester) async {
      _setView(tester);
      final harness = await createHarnessForWidgets(tester);
      await addSampleAppsForWidgets(tester, harness);
      await pumpHomeDeck(tester, harness);
      await _focusFirstTile(tester, harness);

      final invoke = WindowsNativeBridge.onSwapButtonsPeer;
      expect(invoke, isNotNull);
      invoke!();
      await tester.pump();
      expect(harness.controller.state.swapFaceButtons, isFalse);

      await _openSettings(tester, harness);
      WindowsNativeBridge.onSwapButtonsPeer!();
      await tester.pump();
      expect(harness.controller.state.swapFaceButtons, isTrue);
      expect(_switchOn(tester), isTrue);
      expect(HomeScreen.faceButtonsRowPeerName, 'Swap A/B and X/Y: On');
      WindowsNativeBridge.onSwapButtonsPeer!();
      await tester.pump();
      expect(harness.controller.state.swapFaceButtons, isFalse);
      expect(find.byKey(const Key('settings-panel')), findsOneWidget);
      expect(harness.adapter.launchCount, 0);
    },
  );

  testWidgets('controller only: D-pad to the row, A turns it on, then B '
      '(now Select) turns it off and A (now Back) closes Settings', (
    tester,
  ) async {
    _setView(tester);
    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness);
    await pumpHomeDeck(tester, harness);
    await _focusFirstTile(tester, harness);
    await _openSettings(tester, harness);

    bool onRow() {
      final context = FocusManager.instance.primaryFocus?.context;
      if (context == null) {
        return false;
      }
      var found = false;
      context.visitAncestorElements((element) {
        if (element.widget.key == const Key(kSettingsSwapButtonsId)) {
          found = true;
          return false;
        }
        return true;
      });
      return found;
    }

    for (var i = 0; i < 40 && !onRow(); i++) {
      await _press(tester, harness, GamepadButton.dpadDown);
    }
    expect(onRow(), isTrue);
    await _press(tester, harness, GamepadButton.a);
    await _settle(tester);
    expect(harness.controller.state.swapFaceButtons, isTrue);
    expect(find.byKey(const Key('settings-panel')), findsOneWidget);

    // Physical B is Select now: it toggles the row back off.
    await _press(tester, harness, GamepadButton.b);
    await _settle(tester);
    expect(harness.controller.state.swapFaceButtons, isFalse);
    expect(find.byKey(const Key('settings-panel')), findsOneWidget);

    // On again, then physical A (Back) closes Settings.
    await _press(tester, harness, GamepadButton.a);
    await _settle(tester);
    expect(harness.controller.state.swapFaceButtons, isTrue);
    await _press(tester, harness, GamepadButton.a);
    await _settle(tester);
    expect(find.byKey(const Key('settings-panel')), findsNothing);
    expect(harness.adapter.launchCount, 0);
  });

  testWidgets('disposing Home releases its swap peer callback', (tester) async {
    _setView(tester);
    final harness = await createHarnessForWidgets(tester);
    await pumpHomeDeck(tester, harness);
    await _openSettings(tester, harness);
    final callback = WindowsNativeBridge.onSwapButtonsPeer;
    expect(callback, isNotNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(WindowsNativeBridge.onSwapButtonsPeer, isNull);
    expect(HomeScreen.faceButtonsPeerStatus, isEmpty);
    expect(HomeScreen.faceButtonsRowPeerName, isEmpty);
    callback!();
    expect(harness.controller.state.swapFaceButtons, isFalse);
  });

  testWidgets('Swap row fits a 960x600 window at 150% without overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.5;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness);
    await pumpHomeDeck(tester, harness);
    await _focusFirstTile(tester, harness);
    await _openSettings(tester, harness);
    await _tapSwapRow(tester);
    expect(tester.takeException(), isNull);
    expect(harness.controller.state.swapFaceButtons, isTrue);
    expect(harness.adapter.launchCount, 0);
  });

  testWidgets('first-run setup hints follow the swap (Run setup again)', (
    tester,
  ) async {
    _setView(tester);
    final harness = await createHarnessForWidgets(tester);
    await tester.runAsync(() => harness.controller.setSwapFaceButtons(true));
    HomeScreen.tickClock = false;
    addTearDown(() => HomeScreen.tickClock = true);
    await tester.pumpWidget(
      HomeDeckApp(
        controller: harness.controller,
        windowMode: harness.windowMode,
        gamepad: harness.gamepad,
        deviceStatus: harness.deviceStatus,
        music: harness.music,
        firstRun: FirstRunStore(p.join(harness.directory.path, 'setup.json')),
        showFirstRun: true,
        detectStores: () async => const {},
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(
      _text(tester, 'setup-hints'),
      'D-pad move  ·  B select  ·  A back  ·  Start next',
    );
  });
}
