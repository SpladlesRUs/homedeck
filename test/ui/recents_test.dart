import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/gamepad.dart';
import 'package:homedeck/platform/windows_native_bridge.dart';
import 'package:homedeck/ui/home_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_harness.dart';

/// `_handleConfirm` debounces on the wall clock (220ms).
Future<void> _settleConfirm(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 260)),
  );
  await tester.pump();
}

Future<void> _launchTile(WidgetTester tester, String id) async {
  await tester.tap(find.byKey(ValueKey('tile-$id')));
  await tester.pump();
  await tester.pump();
  await _settleConfirm(tester);
}

void main() {
  setUp(() => HomeScreen.recentsPeerStatus = '');

  testWidgets('launches are recorded most recent first; the drawer is '
      'D-pad navigable and A launches through the same path', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness);
    await pumpHomeDeck(tester, harness);
    final homeBefore = harness.controller.home;
    await tester.pump();
    await tester.runAsync(() => harness.controller.recents.idle);
    await tester.pump();
    await tester.pump();
    expect(HomeScreen.recentsPeerStatus, 'count=0 first=');

    await _launchTile(tester, 'app-1');
    await _launchTile(tester, 'app-2');
    expect(harness.adapter.launchCount, 2);
    expect(HomeScreen.recentsPeerStatus, 'count=2 first=Tile 2');

    await tester.sendKeyEvent(LogicalKeyboardKey.keyD);
    await tester.pump();
    expect(find.byKey(const Key('recents-drawer')), findsOneWidget);
    expect(find.byKey(const Key('recents-empty')), findsNothing);
    expect(
      tester.widget<Text>(find.byKey(const Key('recents-title-0'))).data,
      'Tile 2',
    );
    expect(
      tester.widget<Text>(find.byKey(const Key('recents-title-1'))).data,
      'Tile 1',
    );

    harness.gamepad.emit(GamepadButton.dpadDown);
    await tester.pump();
    expect(
      tester
          .widget<Semantics>(find.byKey(const Key('recents-line-1')))
          .properties
          .selected,
      isTrue,
    );
    harness.gamepad.emit(GamepadButton.a);
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const Key('recents-drawer')), findsNothing);
    expect(harness.adapter.launchCount, 3);
    expect(
      harness.adapter.launched.last.value,
      harness.controller.byId('app-1')!.targets.values.first.value,
    );
    expect(HomeScreen.recentsPeerStatus, 'count=2 first=Tile 1');
    expect(harness.controller.home, homeBefore);
  });

  testWidgets('- on a Recents row opens its detail page, which shows last '
      'played from Recents', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness);
    await pumpHomeDeck(tester, harness);
    await _launchTile(tester, 'app-1');
    await _launchTile(tester, 'app-2');
    final launches = harness.adapter.launchCount;

    await tester.sendKeyEvent(LogicalKeyboardKey.keyD);
    await tester.pump();
    harness.gamepad.emit(GamepadButton.dpadDown);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.minus);
    await tester.pump();

    expect(find.byKey(const Key('recents-drawer')), findsNothing);
    expect(find.byKey(const Key('game-detail-page')), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('game-detail-title'))).data,
      'Tile 1',
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('game-detail-last-played')),
        matching: find.textContaining('Today'),
      ),
      findsOneWidget,
    );

    harness.gamepad.emit(GamepadButton.b);
    await tester.pump();
    expect(find.byKey(const Key('game-detail-page')), findsNothing);
    expect(harness.adapter.launchCount, launches);
  });

  testWidgets('Settings Clear Recents empties the list', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness);
    await pumpHomeDeck(tester, harness);
    await _launchTile(tester, 'app-1');
    expect(HomeScreen.recentsPeerStatus, 'count=1 first=Tile 1');

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.comma);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    final clear = find.byKey(const Key('settings-clear-recents'));
    await tester.ensureVisible(clear);
    await tester.pump();
    await tester.tap(clear);
    await tester.pump();
    expect(harness.controller.recents.entries, isEmpty);
    expect(HomeScreen.recentsPeerStatus, 'count=0 first=');
  });

  Future<Harness> openSettingsWithRecents(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness);
    await pumpHomeDeck(tester, harness);
    await _launchTile(tester, 'app-1');
    await _launchTile(tester, 'app-2');
    expect(HomeScreen.recentsPeerStatus, 'count=2 first=Tile 2');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.comma);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(find.byKey(const Key('settings-clear-recents')), findsOneWidget);
    return harness;
  }

  testWidgets('Settings: Down then Enter clears Recents (first D-pad stop)', (
    tester,
  ) async {
    final harness = await openSettingsWithRecents(tester);
    final launches = harness.adapter.launchCount;

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.pump();

    expect(harness.controller.recents.entries, isEmpty);
    expect(HomeScreen.recentsPeerStatus, 'count=0 first=');
    expect(find.byKey(const Key('settings-clear-recents')), findsOneWidget);
    expect(harness.adapter.launchCount, launches);
  });

  Future<Harness> recentsWithoutSettings(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness);
    await pumpHomeDeck(tester, harness);
    await _launchTile(tester, 'app-1');
    await _launchTile(tester, 'app-2');
    expect(HomeScreen.recentsPeerStatus, 'count=2 first=Tile 2');
    return harness;
  }

  Future<void> openSettingsNoPump(WidgetTester tester) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.comma);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  }

  testWidgets('Settings: Enter before its first frame never launches', (
    tester,
  ) async {
    final harness = await recentsWithoutSettings(tester);
    final launches = harness.adapter.launchCount;
    await _settleConfirm(tester);

    await openSettingsNoPump(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.pump();
    await tester.pump();

    expect(harness.adapter.launchCount, launches);
    expect(HomeScreen.recentsPeerStatus, 'count=2 first=Tile 2');
  });

  testWidgets('Settings: Down + Enter before its first frame clears', (
    tester,
  ) async {
    final harness = await recentsWithoutSettings(tester);
    final launches = harness.adapter.launchCount;
    await _settleConfirm(tester);

    await openSettingsNoPump(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.pump();
    await tester.pump();

    expect(harness.adapter.launchCount, launches);
    expect(harness.controller.recents.entries, isEmpty);
    expect(HomeScreen.recentsPeerStatus, 'count=0 first=');
    expect(find.byKey(const Key('settings-clear-recents')), findsOneWidget);
  });

  testWidgets('Settings: Enter at once, then Down + Enter stays in Settings', (
    tester,
  ) async {
    final harness = await recentsWithoutSettings(tester);
    final launches = harness.adapter.launchCount;
    await _settleConfirm(tester);

    await openSettingsNoPump(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.pump();
    await _settleConfirm(tester);
    expect(find.byKey(const Key('settings-clear-recents')), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.pump();

    expect(harness.adapter.launchCount, launches);
    expect(HomeScreen.recentsPeerStatus, 'count=0 first=');
    expect(find.byKey(const Key('settings-clear-recents')), findsOneWidget);
  });

  testWidgets('Settings with Recents empty: Enter at once, then Down + Enter '
      'stays in Settings', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness);
    await pumpHomeDeck(tester, harness);
    await _settleConfirm(tester);
    expect(harness.controller.recents.entries, isEmpty);
    final launches = harness.adapter.launchCount;

    await openSettingsNoPump(tester);
    await WindowsNativeBridge.onConfirmFocused!();
    await tester.pump();
    await tester.pump();
    await _settleConfirm(tester);
    expect(find.byKey(const Key('settings-clear-recents')), findsOneWidget);

    await WindowsNativeBridge.onNudge!('down');
    await WindowsNativeBridge.onConfirmFocused!();
    await tester.pump();
    await tester.pump();

    expect(harness.adapter.launchCount, launches);
    expect(harness.controller.recents.entries, isEmpty);
    expect(find.byKey(const Key('settings-clear-recents')), findsOneWidget);
  });

  testWidgets('Settings: runner Enter at once, then nudge Down + runner '
      'Enter stays in Settings', (tester) async {
    final harness = await recentsWithoutSettings(tester);
    final launches = harness.adapter.launchCount;
    await _settleConfirm(tester);

    await openSettingsNoPump(tester);
    await WindowsNativeBridge.onConfirmFocused!();
    await tester.pump();
    await tester.pump();
    await _settleConfirm(tester);
    expect(find.byKey(const Key('settings-clear-recents')), findsOneWidget);

    await WindowsNativeBridge.onNudge!('down');
    await WindowsNativeBridge.onConfirmFocused!();
    await tester.pump();
    await tester.pump();

    expect(harness.adapter.launchCount, launches);
    expect(HomeScreen.recentsPeerStatus, 'count=0 first=');
    expect(find.byKey(const Key('settings-clear-recents')), findsOneWidget);
  });

  testWidgets('Settings: gamepad D-pad down then A clears Recents', (
    tester,
  ) async {
    final harness = await openSettingsWithRecents(tester);

    harness.gamepad.emit(GamepadButton.dpadDown);
    await tester.pump();
    await _settleConfirm(tester);
    harness.gamepad.emit(GamepadButton.a);
    await tester.pump();
    await tester.pump();

    expect(harness.controller.recents.entries, isEmpty);
    expect(HomeScreen.recentsPeerStatus, 'count=0 first=');
    expect(find.byKey(const Key('settings-clear-recents')), findsOneWidget);
  });

  testWidgets('empty library: Recents stays inactive and the peer hidden', (
    tester,
  ) async {
    final harness = await createHarnessForWidgets(tester);
    await pumpHomeDeck(tester, harness);
    await tester.pump();
    expect(harness.controller.recents.active, isFalse);
    expect(harness.controller.recents.loaded, isFalse);
    expect(HomeScreen.recentsPeerStatus, '');
  });
}
