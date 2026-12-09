import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/appearance.dart';
import 'package:homedeck/core/gamepad.dart';
import 'package:homedeck/core/icon_cache.dart';
import 'package:homedeck/core/library_controller.dart';
import 'package:homedeck/core/preferences_repository.dart';
import 'package:homedeck/ui/carousel_home.dart';
import 'package:homedeck/ui/home_grid.dart';
import 'package:homedeck/ui/home_screen.dart';
import 'package:homedeck/ui/xmb_home.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../helpers/test_harness.dart';

void _desktop(WidgetTester tester) {
  tester.view.physicalSize = const Size(1280, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

/// Lets post-frame focus fixes and async commits run.
Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 260)),
  );
  await tester.pump();
  await tester.pump();
}

String get _state => HomeScreen.homeLayoutPeerStatus;

Future<void> _press(WidgetTester tester, GamepadButton button) async {
  final harness = _harness!;
  harness.gamepad.emit(button);
  await tester.pump();
  await tester.pump();
}

Harness? _harness;

Future<Harness> _setUp(
  WidgetTester tester, {
  required String layout,
  int pins = 8,
  int unpinned = 0,
}) async {
  _desktop(tester);
  final harness = await createHarnessForWidgets(tester);
  _harness = harness;
  await addSampleAppsForWidgets(tester, harness, count: pins);
  await tester.runAsync(() async {
    for (var i = 0; i < unpinned; i++) {
      final name = 'Loose ${i + 1}';
      await harness.controller.addRecord(
        displayName: name,
        target: windowsTarget(p.join(harness.directory.path, '$name.exe')),
        pinToHome: false,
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

Future<void> _switchLayout(WidgetTester tester, String layout) async {
  await tester.runAsync(
    () => _harness!.controller.updateAppearance(
      (s) => applyAppearancePeer(s, 'layout-$layout')!,
    ),
  );
  await _settle(tester);
}

/// XMB: Right to the Library column, then Up / Down to a game that is not
/// pinned. Returns its id.
Future<String> _focusLooseLibraryGame(WidgetTester tester) async {
  String focused() => RegExp(r'focus=(\S+)').firstMatch(_state)!.group(1)!;
  if (!_state.contains('category=library:')) {
    await sendArrow(tester, LogicalKeyboardKey.arrowRight);
  }
  expect(_state, contains('category=library:'));
  for (final key in [
    ...List.filled(6, LogicalKeyboardKey.arrowUp),
    ...List.filled(6, LogicalKeyboardKey.arrowDown),
  ]) {
    if (!_harness!.controller.isOnHome(focused())) {
      break;
    }
    await sendArrow(tester, key);
  }
  return focused();
}

void main() {
  setUp(() => HomeScreen.homeLayoutPeerStatus = '');

  testWidgets('Carousel: D-pad moves, LB/RB jump a page and stop at the '
      'ends, A launches, - opens the detail page', (tester) async {
    final harness = await _setUp(tester, layout: 'carousel');
    expect(find.byType(CarouselHome), findsOneWidget);
    expect(find.byType(HomePagedView), findsNothing);
    expect(_state, 'layout=carousel focus=app-1 index=1/8 game=Tile 1');
    expect(find.text('Tile 1'), findsWidgets);

    // Left at the first tile stays (no wrap).
    await sendArrow(tester, LogicalKeyboardKey.arrowLeft);
    expect(_state, startsWith('layout=carousel focus=app-1 index=1/8'));
    await sendArrow(tester, LogicalKeyboardKey.arrowRight);
    expect(_state, startsWith('layout=carousel focus=app-2 index=2/8'));
    await _press(tester, GamepadButton.dpadRight);
    expect(_state, startsWith('layout=carousel focus=app-3 index=3/8'));
    // Up / Down do nothing on the single row.
    await sendArrow(tester, LogicalKeyboardKey.arrowDown);
    expect(_state, contains('index=3/8'));

    // RB jumps five tiles, then stops at the last one.
    await _press(tester, GamepadButton.rb);
    expect(_state, startsWith('layout=carousel focus=app-8 index=8/8'));
    await _press(tester, GamepadButton.lb);
    expect(_state, startsWith('layout=carousel focus=app-3 index=3/8'));
    await _press(tester, GamepadButton.lb);
    expect(_state, startsWith('layout=carousel focus=app-1 index=1/8'));
    // LB at the first tile hands over to the dock: the tab switches.
    await _press(tester, GamepadButton.lb);
    await tester.pump(const Duration(milliseconds: 300));
    await _settle(tester);
    expect(_state, isEmpty);
    await _press(tester, GamepadButton.rb);
    await _settle(tester);
    expect(_state, startsWith('layout=carousel focus=app-1 index=1/8'));

    await sendArrow(tester, LogicalKeyboardKey.arrowRight);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 260)),
    );
    await _press(tester, GamepadButton.a);
    await _settle(tester);
    expect(harness.adapter.launchCount, 1);
    expect(
      harness.adapter.launched.single.value,
      harness.controller.byId('app-2')!.targets.values.first.value,
    );

    await _press(tester, GamepadButton.back);
    await _settle(tester);
    expect(HomeScreen.gameDetailPeerStatus, contains('Tile 2'));
    await _press(tester, GamepadButton.b);
    await _settle(tester);
    expect(HomeScreen.gameDetailPeerStatus, isEmpty);
    expect(_state, startsWith('layout=carousel focus=app-2 index=2/8'));
  });

  testWidgets('XMB: Left/Right change category, Up/Down move in the list, '
      'A launches or opens, B backs out', (tester) async {
    final harness = await _setUp(tester, layout: 'xmb', pins: 3, unpinned: 2);
    expect(find.byType(XmbHome), findsOneWidget);
    expect(
      _state,
      'layout=xmb category=home focus=app-1 index=1/3 game=Tile 1',
    );

    await sendArrow(tester, LogicalKeyboardKey.arrowDown);
    await sendArrow(tester, LogicalKeyboardKey.arrowDown);
    expect(
      _state,
      startsWith('layout=xmb category=home focus=app-3 index=3/3'),
    );
    await sendArrow(tester, LogicalKeyboardKey.arrowDown);
    expect(_state, contains('index=3/3'));
    await sendArrow(tester, LogicalKeyboardKey.arrowLeft);
    expect(_state, contains('category=home '));

    // No Recents yet, so Right is the Library folder.
    await sendArrow(tester, LogicalKeyboardKey.arrowRight);
    expect(_state, startsWith('layout=xmb category=library:'));
    expect(_state, contains('index=1/5'));
    await sendArrow(tester, LogicalKeyboardKey.arrowDown);
    expect(_state, contains('index=2/5'));

    // Right to Settings; A on Layout opens the Layout panel.
    await sendArrow(tester, LogicalKeyboardKey.arrowRight);
    expect(
      _state,
      startsWith('layout=xmb category=settings focus=xmb-action:settings'),
    );
    await sendArrow(tester, LogicalKeyboardKey.arrowRight);
    expect(_state, contains('category=settings '));
    await sendArrow(tester, LogicalKeyboardKey.arrowDown);
    expect(_state, contains('focus=xmb-action:layout index=2/5'));
    await _press(tester, GamepadButton.a);
    await _settle(tester);
    expect(find.byKey(const Key('layout-selection-panel')), findsOneWidget);
    expect(harness.adapter.launchCount, 0);
    await _press(tester, GamepadButton.b);
    await _settle(tester);
    expect(find.byKey(const Key('layout-selection-panel')), findsNothing);

    // B: top of the list, then the first category.
    await _press(tester, GamepadButton.b);
    expect(_state, contains('category=settings focus=xmb-action:settings'));
    await _press(tester, GamepadButton.b);
    expect(
      _state,
      startsWith('layout=xmb category=home focus=app-3 index=3/3'),
    );
    await _press(tester, GamepadButton.b);
    expect(
      _state,
      startsWith('layout=xmb category=home focus=app-1 index=1/3'),
    );

    // The Library column remembers its row; A launches it.
    await sendArrow(tester, LogicalKeyboardKey.arrowRight);
    expect(_state, contains('index=2/5'));
    final id = RegExp(r'focus=(\S+)').firstMatch(_state)!.group(1)!;
    await _press(tester, GamepadButton.a);
    await _settle(tester);
    expect(harness.adapter.launchCount, 1);
    expect(
      harness.adapter.launched.single.value,
      harness.controller.byId(id)!.targets.values.first.value,
    );
    // Recents now has a column after Home.
    await tester.runAsync(() => harness.controller.recents.idle);
    await _settle(tester);
    await _press(tester, GamepadButton.b);
    await _press(tester, GamepadButton.b);
    await sendArrow(tester, LogicalKeyboardKey.arrowRight);
    expect(_state, startsWith('layout=xmb category=recents focus=$id '));

    // - opens the detail page for the focused game.
    await _press(tester, GamepadButton.back);
    await _settle(tester);
    expect(HomeScreen.gameDetailPeerStatus, isNotEmpty);
  });

  testWidgets('switching layout keeps the focused game when the new layout '
      'has it', (tester) async {
    await _setUp(tester, layout: 'carousel', pins: 4, unpinned: 2);
    await sendArrow(tester, LogicalKeyboardKey.arrowRight);
    await sendArrow(tester, LogicalKeyboardKey.arrowRight);
    expect(_state, startsWith('layout=carousel focus=app-3 '));

    await _switchLayout(tester, 'xmb');
    expect(find.byType(XmbHome), findsOneWidget);
    expect(
      _state,
      startsWith('layout=xmb category=home focus=app-3 index=3/4'),
    );

    await _switchLayout(tester, 'standard');
    expect(find.byType(HomePagedView), findsOneWidget);
    expect(_state, startsWith('layout=standard focus=app-3 index=3/4'));

    await _switchLayout(tester, 'xmb');
    expect(_state, contains('focus=app-3 '));
    // A Library-only game is not in Carousel: focus falls back to a pin.
    final loose = await _focusLooseLibraryGame(tester);
    expect(_harness!.controller.isOnHome(loose), isFalse);
    await _switchLayout(tester, 'carousel');
    expect(
      _state,
      matches(RegExp(r'^layout=carousel focus=app-\d index=\d/4')),
    );
    // And into Standard it lands on a visible tile, not the Library game.
    await _switchLayout(tester, 'xmb');
    await _focusLooseLibraryGame(tester);
    await _switchLayout(tester, 'standard');
    expect(_state, startsWith('layout=standard focus=now-playing index=0/4'));
  });

  testWidgets('switching from the Appearance > Layout panel applies live', (
    tester,
  ) async {
    final harness = await _setUp(tester, layout: 'standard', pins: 3);
    expect(_state, startsWith('layout=standard '));
    harness.gamepad.emit(GamepadButton.start);
    await tester.pump();
    final item = find.byKey(const Key('menu-layout-selection'));
    await tester.ensureVisible(item);
    await tester.tap(item);
    await tester.pump();
    // Standard, Carousel, XMB: Down twice + A picks XMB.
    await _press(tester, GamepadButton.dpadDown);
    await _press(tester, GamepadButton.dpadDown);
    await _press(tester, GamepadButton.a);
    await _settle(tester);
    expect(harness.controller.state.layoutSelection, 'xmb');
    expect(find.byType(XmbHome), findsOneWidget);
    await _press(tester, GamepadButton.b);
    await _settle(tester);
    expect(_state, startsWith('layout=xmb category=home focus=app-1 '));
  });

  test('the layout survives a relaunch', () async {
    final harness = await createHarness();
    for (final layout in ['carousel', 'xmb']) {
      await harness.controller.updateAppearance(
        (s) => applyAppearancePeer(s, 'layout-$layout')!,
      );
      final relaunched = LibraryController(
        adapter: harness.adapter,
        preferences: PreferencesRepository(harness.paths),
        icons: IconCache(harness.paths),
      );
      await relaunched.load();
      expect(relaunched.state.layoutSelection, layout);
    }
  });
}
