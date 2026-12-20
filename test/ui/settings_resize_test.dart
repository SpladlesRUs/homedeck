import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/gamepad.dart';
import 'package:homedeck/core/start_page.dart';
import 'package:homedeck/ui/settings_stub.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_harness.dart';

Future<void> _openSettings(WidgetTester tester, Harness harness) async {
  harness.gamepad.emit(GamepadButton.start);
  await tester.pump();
  await tester.ensureVisible(find.byKey(const Key('menu-settings')));
  await tester.pump();
  await tester.tap(find.byKey(const Key('menu-settings')));
  await tester.pump();
  expect(find.byKey(const Key('settings-panel')), findsOneWidget);
}

bool _onStartRow() {
  final context = FocusManager.instance.primaryFocus?.context;
  return context?.findAncestorWidgetOfExactType<ListTile>()?.key ==
      const Key(kSettingsStartPageId);
}

/// The row lies wholly inside the Settings scroll viewport.
bool _rowInView(WidgetTester tester, Finder row) {
  final scrollable = find.ancestor(
    of: row,
    matching: find.byType(Scrollable),
  );
  final viewport = tester.getRect(scrollable.first);
  final rect = tester.getRect(row);
  return rect.top >= viewport.top - 0.5 && rect.bottom <= viewport.bottom + 0.5;
}

void main() {
  testWidgets('the focused Settings row stays in view when the window '
      'shrinks to 960x600 at 150%', (tester) async {
    tester.view.physicalSize = const Size(1920, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness);
    await pumpHomeDeck(tester, harness);
    await _openSettings(tester, harness);

    for (var i = 0; i < 20 && !_onStartRow(); i++) {
      await sendArrow(tester, LogicalKeyboardKey.arrowDown);
    }
    expect(_onStartRow(), isTrue);
    await tester.pump(const Duration(milliseconds: 500));
    final row = find.byKey(const Key(kSettingsStartPageId));
    expect(_rowInView(tester, row), isTrue);

    // Settings stays open while the window shrinks (Ally: 960x600 @ 144 DPI).
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.5;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.takeException(), isNull);
    expect(_onStartRow(), isTrue);
    expect(_rowInView(tester, row), isTrue);

    // The focused row still runs from the keyboard, and nothing launches.
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(harness.controller.state.startPage, kStartPageLibrary);
    expect(harness.adapter.launchCount, 0);
  });

  testWidgets('a resize with no row focused leaves Settings at the top and '
      'Enter inert', (tester) async {
    tester.view.physicalSize = const Size(1920, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final harness = await createHarnessForWidgets(tester);
    await pumpHomeDeck(tester, harness);
    await _openSettings(tester, harness);

    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.5;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.takeException(), isNull);
    final scrollable = tester.state<ScrollableState>(
      find.descendant(
        of: find.byKey(const Key('settings-panel')),
        matching: find.byType(Scrollable),
      ),
    );
    expect(scrollable.position.pixels, 0);

    // M71: Enter / A do nothing until a row is focused. With Recents empty
    // the first D-pad stop is "Show Jump back in"; it must not toggle.
    final jumpBack = harness.controller.state.showJumpBack;
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(harness.controller.state.showJumpBack, jumpBack);
    expect(find.byKey(const Key('settings-panel')), findsOneWidget);
    expect(harness.adapter.launchCount, 0);
  });
}
