import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/gamepad.dart';
import 'package:homedeck/ui/app_tile.dart';
import 'package:homedeck/ui/home_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../helpers/test_harness.dart';

/// Ally FAIL @ 8db7074 (PR #83): Home layout focus must come back exactly
/// as left (XMB Back, a Library round trip, a switch from XMB Settings),
/// and Move is a Standard-only menu row.

String get _state => HomeScreen.homeLayoutPeerStatus;

int _index() =>
    int.parse(RegExp(r' index=(\d+)/').firstMatch(_state)!.group(1)!);

void _expectTileFocus(WidgetTester tester, String layout, String id) {
  final tile = tester.widget<AppTile>(find.byKey(ValueKey('$layout-tile-$id')));
  expect(tile.focused, isTrue);
  expect(tile.focusNode!.hasPrimaryFocus, isTrue);
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 260)),
  );
  await tester.pump();
  await tester.pump();
}

/// 23 pinned games (Game 01 … Game 23) plus 3 Library-only games.
Future<Harness> _setUp(WidgetTester tester, String layout) async {
  tester.view.physicalSize = const Size(1280, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final harness = await createHarnessForWidgets(tester);
  await tester.runAsync(() async {
    for (var i = 1; i <= 26; i++) {
      // Pin 9 sorts first in its Library folder, as "Access" did on the
      // Ally: the Library column starts on a game the Home list also shows.
      final name = i == 9
          ? 'AAA Access'
          : 'Game ${i.toString().padLeft(2, '0')}';
      await harness.controller.addRecord(
        displayName: name,
        target: windowsTarget(p.join(harness.directory.path, '$name.exe')),
        pinToHome: i <= 23,
      );
    }
    await harness.controller.updateAppearance(
      (s) => s.copyWith(layoutSelection: layout),
    );
  });
  await pumpHomeDeck(tester, harness);
  await _settle(tester);
  return harness;
}

Future<void> _key(WidgetTester tester, LogicalKeyboardKey key) async {
  await sendArrow(tester, key);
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

void main() {
  setUp(() => HomeScreen.homeLayoutPeerStatus = '');

  testWidgets('XMB: B back from another category restores the exact Home '
      'row, after the row was reached from below', (tester) async {
    final harness = await _setUp(tester, 'xmb');
    // Down to row 9, then Up to row 7 (rows 8 and 9 were focused before).
    for (var i = 0; i < 8; i++) {
      await _key(tester, LogicalKeyboardKey.arrowDown);
    }
    expect(_index(), 9);
    await _key(tester, LogicalKeyboardKey.arrowUp);
    await _key(tester, LogicalKeyboardKey.arrowUp);
    expect(_state, contains('category=home focus=app-7 index=7/23'));

    await _key(tester, LogicalKeyboardKey.arrowRight);
    expect(_state, contains('category=library:'));
    await _key(tester, LogicalKeyboardKey.arrowDown);
    await _key(tester, LogicalKeyboardKey.arrowDown);
    await _settle(tester);
    // B: top of the Library column, then back to Home on row 7.
    await _press(tester, harness, GamepadButton.b);
    await _settle(tester);
    expect(_state, contains('category=library:'));
    expect(_index(), 1);
    await _press(tester, harness, GamepadButton.b);
    await _settle(tester);
    expect(_state, contains('category=home focus=app-7 index=7/23'));

    // Right onto the Library column's first row (AAA Access, also Home row
    // 9), then Esc straight back: Home row 7, not row 9.
    await _key(tester, LogicalKeyboardKey.arrowRight);
    await _settle(tester);
    expect(_state, contains('category=library:'));
    expect(_state, contains('focus=app-9 index=1/'));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await _settle(tester);
    expect(_state, contains('category=home focus=app-7 index=7/23'));
    // Settings (index 0) → Esc → Home row 7 again.
    for (var i = 0; i < 6; i++) {
      await _key(tester, LogicalKeyboardKey.arrowRight);
    }
    expect(_state, contains('category=settings'));
    await _settle(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await _settle(tester);
    expect(_state, contains('category=home focus=app-7 index=7/23'));
    _expectTileFocus(tester, 'xmb', 'app-7');
    await _press(tester, harness, GamepadButton.a);
    await _settle(tester);
    expect(harness.adapter.launchCount, 1);
    expect(
      harness.adapter.launched.single.value,
      harness.controller.byId('app-7')!.targets.values.first.value,
    );
  });

  for (final layout in ['carousel', 'xmb']) {
    testWidgets('$layout: Home → Library (a game focused in a folder) → '
        'Home keeps the Home focus exactly', (tester) async {
      final harness = await _setUp(tester, layout);
      final key = layout == 'carousel'
          ? LogicalKeyboardKey.arrowRight
          : LogicalKeyboardKey.arrowDown;
      final steps = layout == 'carousel' ? 1 : 13;
      for (var i = 0; i < steps; i++) {
        await _key(tester, key);
      }
      final left = _state;
      expect(_index(), steps + 1);

      // Library tab, open the folder and focus another pinned game there.
      // (RB would page-jump on Carousel: use the dock.)
      await tester.tap(find.byKey(const Key('tab-allApps')));
      await _settle(tester);
      expect(_state, isEmpty);
      await tester.tap(find.byKey(const Key('folder-native')));
      await _settle(tester);
      for (var i = 0; i < 4; i++) {
        await _key(tester, LogicalKeyboardKey.arrowDown);
      }
      await _settle(tester);

      // Back to Home through the dock (RB wraps Library → Home).
      await _press(tester, harness, GamepadButton.rb);
      await _press(tester, harness, GamepadButton.rb);
      await _settle(tester);
      expect(_state, left);
      _expectTileFocus(tester, layout, 'app-${steps + 1}');
      await _press(tester, harness, GamepadButton.a);
      await _settle(tester);
      expect(harness.adapter.launchCount, 1);
      expect(
        harness.adapter.launched.single.value,
        harness.controller.byId('app-${steps + 1}')!.targets.values.first.value,
      );
    });
  }

  testWidgets('XMB Settings → Layout → Standard keeps the last focused game', (
    tester,
  ) async {
    final harness = await _setUp(tester, 'xmb');
    for (var i = 0; i < 4; i++) {
      await _key(tester, LogicalKeyboardKey.arrowDown);
    }
    expect(_state, contains('focus=app-5 index=5/23'));
    // Right to Settings, Down to Layout, A.
    for (var i = 0; i < 6; i++) {
      await _key(tester, LogicalKeyboardKey.arrowRight);
    }
    expect(_state, contains('category=settings'));
    await _key(tester, LogicalKeyboardKey.arrowDown);
    expect(_state, contains('focus=xmb-action:layout'));
    await _settle(tester);
    await _press(tester, harness, GamepadButton.a);
    await _settle(tester);
    expect(find.byKey(const Key('layout-selection-panel')), findsOneWidget);
    // The panel opens on Standard (row 0): A picks it.
    await _press(tester, harness, GamepadButton.a);
    await _settle(tester);
    expect(harness.controller.state.layoutSelection, 'standard');
    await _press(tester, harness, GamepadButton.b);
    await _settle(tester);
    expect(_state, startsWith('layout=standard focus=app-5 index=5/23'));

    // And back to XMB from Standard keeps it too.
    await tester.runAsync(
      () => harness.controller.updateAppearance(
        (s) => s.copyWith(layoutSelection: 'xmb'),
      ),
    );
    await _settle(tester);
    expect(_state, contains('category=home focus=app-5 index=5/23'));
  });

  for (final layout in ['carousel', 'xmb']) {
    testWidgets('$layout: the tile menu has no Move row', (tester) async {
      final harness = await _setUp(tester, layout);
      harness.gamepad.emit(GamepadButton.start);
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsOneWidget);
      expect(find.byKey(const Key('menu-move')), findsNothing);
      expect(find.byKey(const Key('menu-reorder')), findsNothing);
    });
  }

  testWidgets('standard: the tile menu still has Move on a pin', (
    tester,
  ) async {
    final harness = await _setUp(tester, 'standard');
    await _key(tester, LogicalKeyboardKey.arrowRight);
    harness.gamepad.emit(GamepadButton.start);
    await tester.pump();
    expect(find.byKey(const Key('menu-move')), findsOneWidget);
  });
}
