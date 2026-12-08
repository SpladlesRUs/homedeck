import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/autostart.dart';
import 'package:homedeck/core/gamepad.dart';
import 'package:homedeck/core/models/home_deck_state.dart';
import 'package:homedeck/ui/settings_stub.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_harness.dart';

void main() {
  group('autostart helpers', () {
    test('Run command quotes the exe path and adds the flag', () {
      expect(
        autostartCommand(r'C:\Program Files\HomeDeck\homedeck.exe'),
        r'"C:\Program Files\HomeDeck\homedeck.exe" --autostart',
      );
    });

    test('isAutostartLaunch detects the flag', () {
      expect(isAutostartLaunch(const ['--autostart']), isTrue);
      expect(isAutostartLaunch(const ['--other', '--autostart']), isTrue);
      expect(isAutostartLaunch(const []), isFalse);
      expect(isAutostartLaunch(const ['--autostartx']), isFalse);
    });
  });

  group('WindowPrefs.startAtSignIn', () {
    test('defaults off and survives a JSON round-trip', () {
      expect(const WindowPrefs().startAtSignIn, isFalse);
      expect(WindowPrefs.fromJson(const {}).startAtSignIn, isFalse);
      const on = WindowPrefs(startAtSignIn: true);
      final decoded = WindowPrefs.fromJson(
        (jsonDecode(jsonEncode(on.toJson())) as Map).cast<String, Object?>(),
      );
      expect(decoded, on);
      expect(decoded.startAtSignIn, isTrue);
    });

    test('copyWith keeps or replaces the flag', () {
      const on = WindowPrefs(startAtSignIn: true);
      expect(on.copyWith(fullscreen: true).startAtSignIn, isTrue);
      expect(on.copyWith(startAtSignIn: false).startAtSignIn, isFalse);
    });
  });

  testWidgets('Settings autostart toggle persists and has a stable id', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = await createHarnessForWidgets(tester);
    await pumpHomeDeck(tester, harness);

    harness.gamepad.emit(GamepadButton.start);
    await tester.pump();
    await tester.tap(find.byKey(const Key('menu-settings')));
    await tester.pump();

    final toggle = find.byKey(const Key(kSettingsAutostartId));
    expect(toggle, findsOneWidget);
    expect(find.text(kSettingsAutostartLabel), findsOneWidget);
    expect(
      find.descendant(
        of: toggle,
        matching: find.byWidgetPredicate(
          (w) =>
              w is Semantics && w.properties.identifier == kSettingsAutostartId,
        ),
      ),
      findsOneWidget,
    );
    expect(harness.controller.state.window.startAtSignIn, isFalse);

    // M76 added a Settings row above, so the toggle may sit below the fold.
    await tester.ensureVisible(toggle);
    await tester.pump();
    await tester.tap(toggle);
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });
    await tester.pump();
    expect(harness.controller.state.window.startAtSignIn, isTrue);

    // Other chrome changes must not reset the flag.
    await tester.sendKeyEvent(LogicalKeyboardKey.f11);
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });
    await tester.pump();
    expect(harness.controller.state.window.startAtSignIn, isTrue);

    await tester.tap(toggle);
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });
    await tester.pump();
    expect(harness.controller.state.window.startAtSignIn, isFalse);
  });

  testWidgets('autostart toggle is keyboard reachable in Settings', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = await createHarnessForWidgets(tester);
    await pumpHomeDeck(tester, harness);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.comma);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(find.byKey(const Key(kSettingsAutostartId)), findsOneWidget);

    final tile = tester.widget<SwitchListTile>(
      find.descendant(
        of: find.byKey(const Key(kSettingsAutostartId)),
        matching: find.byType(SwitchListTile),
      ),
    );
    expect(tile.onChanged, isNotNull);
    final focusable = find.descendant(
      of: find.byKey(const Key(kSettingsAutostartId)),
      matching: find.byWidgetPredicate(
        (w) => w is Focus && w.canRequestFocus != false,
      ),
    );
    expect(focusable, findsWidgets);
  });

  testWidgets('--autostart launch opens fullscreen on Home', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = await createHarnessForWidgets(tester);
    expect(harness.controller.state.window.fullscreen, isFalse);
    await pumpHomeDeck(tester, harness, autostart: true);
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });
    await tester.pump();

    expect(harness.windowMode.isFullscreen, isTrue);
    expect(find.byKey(const Key('home-empty')), findsOneWidget);
  });

  testWidgets('normal launch keeps saved windowed chrome', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = await createHarnessForWidgets(tester);
    await pumpHomeDeck(tester, harness);
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });
    await tester.pump();

    expect(harness.windowMode.isFullscreen, isFalse);
  });
}
