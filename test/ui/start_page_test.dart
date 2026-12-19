import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/gamepad.dart';
import 'package:homedeck/core/start_page.dart';
import 'package:homedeck/platform/windows_native_bridge.dart';
import 'package:flutter/rendering.dart';
import 'package:homedeck/ui/home_screen.dart';
import 'package:homedeck/ui/settings_stub.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_harness.dart';

void _setView(WidgetTester tester, {Size size = const Size(1280, 800)}) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _openSettings(WidgetTester tester, Harness harness) async {
  harness.gamepad.emit(GamepadButton.start);
  await tester.pump();
  await tester.ensureVisible(find.byKey(const Key('menu-settings')));
  await tester.pump();
  await tester.tap(find.byKey(const Key('menu-settings')));
  await tester.pump();
  expect(find.byKey(const Key('settings-panel')), findsOneWidget);
}

String _rowValue(WidgetTester tester) => tester
    .widget<Text>(find.byKey(const Key('settings-start-page-value')))
    .data!;

void main() {
  testWidgets('default start page is Home', (tester) async {
    _setView(tester);
    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness);
    await pumpHomeDeck(tester, harness);

    expect(harness.controller.state.startPage, kStartPageHome);
    expect(harness.controller.state.toJson().containsKey('startPage'), isFalse);
    expect(find.byKey(const Key('dock-home')), findsOneWidget);
    expect(HomeScreen.startPagePeerStatus, 'start=home tab=home');
    // Settings is closed: the row peer is hidden.
    expect(HomeScreen.startPageRowPeerName, isEmpty);
    expect(harness.adapter.launchCount, 0);
  });

  testWidgets('Start on Library opens the Library root on the first folder '
      'and never launches', (tester) async {
    _setView(tester);
    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness);
    await tester.runAsync(
      () => harness.controller.setStartPage(kStartPageLibrary),
    );
    await pumpHomeDeck(tester, harness);
    await tester.pump();

    expect(find.byKey(const Key('dock-allApps')), findsOneWidget);
    expect(find.byKey(const Key('folder-interior')), findsNothing);
    expect(focusOn(tester, const Key('folder-native')), isTrue);
    expect(HomeScreen.startPagePeerStatus, 'start=library tab=library');
    expect(harness.adapter.launchCount, 0);

    // LB goes to the tab before Library and RB wraps to Home, as usual.
    harness.gamepad.emit(GamepadButton.rb);
    await tester.pump();
    expect(find.byKey(const Key('dock-home')), findsOneWidget);
    expect(HomeScreen.startPagePeerStatus, 'start=library tab=home');
    expect(harness.adapter.launchCount, 0);
  });

  testWidgets('Start on Library with an empty library shows the Rescan view',
      (tester) async {
    _setView(tester);
    final harness = await createHarnessForWidgets(tester);
    await tester.runAsync(
      () => harness.controller.setStartPage(kStartPageLibrary),
    );
    await pumpHomeDeck(tester, harness);
    await tester.pump();

    expect(find.byKey(const Key('dock-allApps')), findsOneWidget);
    expect(find.byKey(const Key('library-empty-rescan')), findsOneWidget);
    expect(HomeScreen.startPagePeerStatus, 'start=library tab=library');
    expect(harness.adapter.launchCount, 0);
  });

  testWidgets('Settings row switches the saved page without changing tabs, '
      'and the next start uses it', (tester) async {
    _setView(tester);
    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness);
    await pumpHomeDeck(tester, harness);

    await _openSettings(tester, harness);
    final row = find.byKey(const Key(kSettingsStartPageId));
    expect(row, findsOneWidget);
    expect(_rowValue(tester), 'Home');
    expect(HomeScreen.startPageRowPeerName, 'Start on: Home');

    await tester.ensureVisible(row);
    await tester.pump();
    await tester.tap(row);
    await tester.pump();
    expect(harness.controller.state.startPage, kStartPageLibrary);
    expect(harness.controller.state.toJson()['startPage'], 'library');
    expect(_rowValue(tester), 'Library');
    expect(HomeScreen.startPageRowPeerName, 'Start on: Library');
    // Settings stays open on the same tab.
    expect(find.byKey(const Key('settings-panel')), findsOneWidget);
    expect(HomeScreen.startPagePeerStatus, 'start=library tab=home');

    // Escape closes Settings; Home is still the current tab.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('settings-panel')), findsNothing);
    expect(HomeScreen.startPageRowPeerName, isEmpty);
    expect(find.byKey(const Key('dock-home')), findsOneWidget);

    // "Restart": a fresh controller over the same profile opens on Library.
    final dir = harness.directory;
    await tester.pumpWidget(const SizedBox());
    final reopened = await createHarnessForWidgets(
      tester,
      reuseDirectory: dir,
    );
    expect(reopened.controller.state.startPage, kStartPageLibrary);
    await pumpHomeDeck(tester, reopened);
    await tester.pump();
    expect(find.byKey(const Key('dock-allApps')), findsOneWidget);
    expect(focusOn(tester, const Key('folder-native')), isTrue);
    expect(reopened.adapter.launchCount, 0);
    expect(harness.adapter.launchCount, 0);
  });

  testWidgets('Settings row works from the keyboard after a row is focused',
      (tester) async {
    _setView(tester);
    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness);
    await pumpHomeDeck(tester, harness);
    await _openSettings(tester, harness);

    // Owner rule: Enter does nothing until a row is focused.
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(harness.controller.state.startPage, kStartPageHome);
    expect(harness.adapter.launchCount, 0);

    // Walk down to the row and press Enter.
    bool onRow() {
      final context = FocusManager.instance.primaryFocus?.context;
      return context?.findAncestorWidgetOfExactType<ListTile>()?.key ==
          const Key(kSettingsStartPageId);
    }

    for (var i = 0; i < 20 && !onRow(); i++) {
      await sendArrow(tester, LogicalKeyboardKey.arrowDown);
    }
    expect(onRow(), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(harness.controller.state.startPage, kStartPageLibrary);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(harness.controller.state.startPage, kStartPageHome);
    expect(find.byKey(const Key('settings-panel')), findsOneWidget);
    expect(harness.adapter.launchCount, 0);
  });

  testWidgets('settings-start-page peer cycles only while Settings is open',
      (tester) async {
    _setView(tester);
    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness);
    await pumpHomeDeck(tester, harness);

    final invoke = WindowsNativeBridge.onStartPagePeer;
    expect(invoke, isNotNull);
    // Closed: a stale Invoke is ignored.
    invoke!();
    await tester.pump();
    expect(harness.controller.state.startPage, kStartPageHome);

    await _openSettings(tester, harness);
    WindowsNativeBridge.onStartPagePeer!();
    await tester.pump();
    expect(harness.controller.state.startPage, kStartPageLibrary);
    expect(_rowValue(tester), 'Library');
    expect(HomeScreen.startPageRowPeerName, 'Start on: Library');
    expect(HomeScreen.startPagePeerStatus, 'start=library tab=home');
    WindowsNativeBridge.onStartPagePeer!();
    await tester.pump();
    expect(harness.controller.state.startPage, kStartPageHome);
    expect(harness.adapter.launchCount, 0);
  });

  testWidgets('disposing Home releases its Start page callback', (
    tester,
  ) async {
    _setView(tester);
    final harness = await createHarnessForWidgets(tester);
    await pumpHomeDeck(tester, harness);
    await _openSettings(tester, harness);
    final callback = WindowsNativeBridge.onStartPagePeer;
    expect(callback, isNotNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(find.byType(HomeScreen), findsNothing);
    expect(WindowsNativeBridge.onStartPagePeer, isNull);
    expect(HomeScreen.startPagePeerStatus, isEmpty);
    expect(HomeScreen.startPageRowPeerName, isEmpty);
    // An already queued Invoke cannot write after its owner is disposed.
    callback!();
    expect(harness.controller.state.startPage, kStartPageHome);
    expect(harness.adapter.launchCount, 0);
  });

  testWidgets('disposing Home preserves a replacement Start page callback', (
    tester,
  ) async {
    _setView(tester);
    final harness = await createHarnessForWidgets(tester);
    await pumpHomeDeck(tester, harness);
    final original = WindowsNativeBridge.onStartPagePeer;
    var replacementCalls = 0;
    void replacement() => replacementCalls++;
    WindowsNativeBridge.onStartPagePeer = replacement;
    addTearDown(() {
      if (WindowsNativeBridge.onStartPagePeer == replacement) {
        WindowsNativeBridge.onStartPagePeer = null;
      }
    });

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(WindowsNativeBridge.onStartPagePeer, same(replacement));
    original!();
    expect(replacementCalls, 0);
    WindowsNativeBridge.onStartPagePeer!();
    expect(replacementCalls, 1);
    expect(harness.controller.state.startPage, kStartPageHome);
    expect(harness.adapter.launchCount, 0);
  });

  testWidgets('Start on row fits a 960x600 window at 150% without overflow',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.5;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness);
    await pumpHomeDeck(tester, harness);
    await _openSettings(tester, harness);

    final row = find.byKey(const Key(kSettingsStartPageId));
    await tester.ensureVisible(row);
    await tester.pump();
    expect(tester.takeException(), isNull);
    final value = find.byKey(const Key('settings-start-page-value'));
    // The value is short: it never ellipsizes at this size.
    final paragraph = tester.renderObject<RenderParagraph>(value);
    expect(paragraph.didExceedMaxLines, isFalse);
    expect(_rowValue(tester), 'Home');
  });
}
