import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/app.dart';
import 'package:homedeck/core/collections.dart';
import 'package:homedeck/core/gamepad.dart';
import 'package:homedeck/platform/windows_native_bridge.dart';
import 'package:homedeck/ui/home_screen.dart';
import 'package:homedeck/ui/jump_back_strip.dart';
import 'package:homedeck/ui/tile_menu.dart';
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

Future<void> _press(
  WidgetTester tester,
  Harness harness,
  GamepadButton b,
) async {
  harness.gamepad.emit(b);
  await tester.pump();
  await tester.pump();
}

String _title(WidgetTester tester, int index) =>
    tester.widget<Text>(find.byKey(Key('jump-back-title-$index'))).data!;

Future<Harness> _home(
  WidgetTester tester, {
  int apps = 3,
  bool collections = false,
}) async {
  tester.view.physicalSize = const Size(1280, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final harness = await createHarnessForWidgets(
    tester,
    collections: collections
        ? (paths) => CollectionsStore(path: paths.collectionsFile)
        : null,
  );
  await addSampleAppsForWidgets(tester, harness, count: apps);
  await pumpHomeDeck(tester, harness);
  await tester.pump();
  await tester.runAsync(() => harness.controller.recents.idle);
  await tester.pump();
  await tester.pump();
  return harness;
}

/// Launch Tile 1 then Tile 2 (strip: Tile 2, Tile 1), and leave focus on
/// the Tile 2 grid tile (top row).
Future<Harness> _twoPlayed(
  WidgetTester tester, {
  bool collections = false,
}) async {
  final harness = await _home(tester, collections: collections);
  await _launchTile(tester, 'app-1');
  await _launchTile(tester, 'app-2');
  expect(
    HomeScreen.jumpBackPeerStatus,
    'count=2 focus=none order=Tile 2|Tile 1',
  );
  return harness;
}

void main() {
  setUp(() => HomeScreen.jumpBackPeerStatus = '');

  testWidgets('M73 x M76: Start on a strip card adds that card (not the '
      'grid tile behind it) to a collection, and focus stays on the card', (
    tester,
  ) async {
    final harness = await _twoPlayed(tester, collections: true);
    await tester.pump();
    expect(harness.controller.collections.loaded, isTrue);
    harness.controller.collections.create('Racing');
    await tester.pump();
    expect(focusOn(tester, const ValueKey('tile-app-2')), isTrue);

    await _press(tester, harness, GamepadButton.dpadUp);
    await _press(tester, harness, GamepadButton.dpadRight);
    expect(HomeScreen.jumpBackPeerStatus, startsWith('count=2 focus=app-1 '));

    await _press(tester, harness, GamepadButton.start);
    await tester.pump(const Duration(milliseconds: 60));
    final rows = tester.widget<TileMenu>(find.byType(TileMenu)).entries;
    final target = [for (final row in rows) row.id]
        .indexOf('menu-add-to-collection');
    expect(target, greaterThanOrEqualTo(0));
    for (var i = 0; i <= target; i++) {
      await _press(tester, harness, GamepadButton.dpadDown);
    }
    await _settleConfirm(tester);
    await _press(tester, harness, GamepadButton.a);
    expect(find.byKey(const Key('collection-picker')), findsOneWidget);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 500)),
    );
    await _press(tester, harness, GamepadButton.dpadDown);
    await _press(tester, harness, GamepadButton.a);
    expect(harness.controller.collections.collections.single.gameIds, [
      'app-1',
    ]);
    expect(harness.adapter.launchCount, 2);

    // The pick closes the picker and focus is still on the same card; B
    // then returns to the grid tile the strip was entered from.
    expect(find.byKey(const Key('collection-picker')), findsNothing);
    expect(HomeScreen.jumpBackPeerStatus, startsWith('count=2 focus=app-1 '));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 500)),
    );
    await _press(tester, harness, GamepadButton.b);
    expect(HomeScreen.jumpBackPeerStatus, startsWith('count=2 focus=none '));
    // Exactly the grid tile the strip was entered from, with its ring.
    expect(focusOn(tester, const ValueKey('tile-app-2')), isTrue);
    expect(find.byKey(const Key('tile-focus-ring')), findsOneWidget);
    expect(find.byKey(const Key('jump-back-focus-ring')), findsNothing);
  });

  testWidgets('M74 x M76: suspend / resume keeps focus on the focused strip '
      'card (heal=ok), and Down still returns to the grid tile', (
    tester,
  ) async {
    HomeDeckApp.isForeground = () async => true;
    addTearDown(
      () => HomeDeckApp.isForeground = WindowsNativeBridge.isForeground,
    );
    HomeDeckApp.powerStatus = '';
    final harness = await _twoPlayed(tester);
    await _press(tester, harness, GamepadButton.dpadUp);
    await _press(tester, harness, GamepadButton.dpadRight);
    expect(HomeScreen.jumpBackPeerStatus, startsWith('count=2 focus=app-1 '));

    for (var cycle = 1; cycle <= 2; cycle++) {
      WindowsNativeBridge.onPowerSuspend!('apm');
      await tester.pump();
      await tester.pump();
      // The display went off: Flutter focus is lost.
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      WindowsNativeBridge.onPowerResume!(
        const PowerResumeEvent(src: 'automatic', front: true, game: false),
      );
      await tester.pump();
      await tester.pump();
      expect(
        HomeScreen.jumpBackPeerStatus,
        startsWith('count=2 focus=app-1 '),
      );
      expect(HomeDeckApp.powerStatus, contains('heal=ok'));
      expect(find.byKey(const Key('jump-back-focus-ring')), findsOneWidget);
      expect(find.byKey(const Key('tile-focus-ring')), findsNothing);
    }

    await _press(tester, harness, GamepadButton.dpadDown);
    expect(HomeScreen.jumpBackPeerStatus, startsWith('count=2 focus=none '));
    expect(focusOn(tester, const ValueKey('tile-app-2')), isTrue);
    expect(harness.adapter.launchCount, 2);
  });

  testWidgets('hidden while Recents is empty; most recent first, capped at '
      'five, with last-played text', (tester) async {
    final harness = await _home(tester, apps: 7);
    expect(find.byKey(const Key('jump-back-strip')), findsNothing);
    expect(HomeScreen.jumpBackPeerStatus, 'count=0 focus=none order=');

    await _launchTile(tester, 'app-1');
    await _launchTile(tester, 'app-2');
    expect(find.byKey(const Key('jump-back-strip')), findsOneWidget);
    expect(_title(tester, 0), 'Tile 2');
    expect(_title(tester, 1), 'Tile 1');
    expect(
      tester.widget<Text>(find.byKey(const Key('jump-back-played-0'))).data,
      'Just now',
    );

    for (final id in ['app-3', 'app-4', 'app-5', 'app-6']) {
      await _launchTile(tester, id);
    }
    expect(harness.controller.recents.entries, hasLength(6));
    expect(find.byKey(const Key('jump-back-item-4')), findsOneWidget);
    expect(find.byKey(const Key('jump-back-item-5')), findsNothing);
    expect(_title(tester, 0), 'Tile 6');
    expect(_title(tester, 4), 'Tile 2');
    expect(
      HomeScreen.jumpBackPeerStatus,
      'count=5 focus=none order=Tile 6|Tile 5|Tile 4|Tile 3|Tile 2',
    );
  });

  testWidgets('Up from the top row enters the strip; Left/Right move; Down '
      'and B return to the same grid tile', (tester) async {
    final harness = await _twoPlayed(tester);
    final launches = harness.adapter.launchCount;
    expect(focusOn(tester, const ValueKey('tile-app-2')), isTrue);

    await _press(tester, harness, GamepadButton.dpadUp);
    expect(HomeScreen.jumpBackPeerStatus, startsWith('count=2 focus=app-2 '));
    expect(find.byKey(const Key('jump-back-focus-ring')), findsOneWidget);
    expect(find.byKey(const Key('tile-focus-ring')), findsNothing);

    await _press(tester, harness, GamepadButton.dpadRight);
    expect(HomeScreen.jumpBackPeerStatus, startsWith('count=2 focus=app-1 '));
    await _press(tester, harness, GamepadButton.dpadRight);
    expect(HomeScreen.jumpBackPeerStatus, startsWith('count=2 focus=app-1 '));
    // M79: Up from the strip moves onto the Home chrome (pencil); Down
    // from there returns to the grid tile the strip was entered from.
    await _press(tester, harness, GamepadButton.dpadUp);
    expect(HomeScreen.jumpBackPeerStatus, startsWith('count=2 focus=none '));
    expect(HomeScreen.homeEditPeerStatus, contains('focus=pencil'));

    await _press(tester, harness, GamepadButton.dpadDown);
    expect(HomeScreen.jumpBackPeerStatus, startsWith('count=2 focus=none '));
    expect(focusOn(tester, const ValueKey('tile-app-2')), isTrue);
    expect(find.byKey(const Key('jump-back-focus-ring')), findsNothing);

    await _press(tester, harness, GamepadButton.dpadUp);
    await _press(tester, harness, GamepadButton.dpadLeft);
    expect(HomeScreen.jumpBackPeerStatus, startsWith('count=2 focus=app-2 '));
    await _press(tester, harness, GamepadButton.b);
    expect(HomeScreen.jumpBackPeerStatus, startsWith('count=2 focus=none '));
    expect(focusOn(tester, const ValueKey('tile-app-2')), isTrue);
    expect(harness.adapter.launchCount, launches);
  });

  testWidgets('Up from Now Playing enters the strip too', (tester) async {
    final harness = await _twoPlayed(tester);
    await _press(tester, harness, GamepadButton.dpadLeft);
    await _press(tester, harness, GamepadButton.dpadLeft);
    await _press(tester, harness, GamepadButton.dpadUp);
    expect(HomeScreen.jumpBackPeerStatus, startsWith('count=2 focus=app-2 '));
  });

  testWidgets('A relaunches the focused card once and the order updates', (
    tester,
  ) async {
    final harness = await _twoPlayed(tester);
    final homeBefore = harness.controller.home;
    final launches = harness.adapter.launchCount;
    await _press(tester, harness, GamepadButton.dpadUp);
    await _press(tester, harness, GamepadButton.dpadRight);

    await _press(tester, harness, GamepadButton.a);
    await _settleConfirm(tester);
    expect(harness.adapter.launchCount, launches + 1);
    expect(
      harness.adapter.launched.last.value,
      harness.controller.byId('app-1')!.targets.values.first.value,
    );
    // Focus follows the game to the front.
    expect(
      HomeScreen.jumpBackPeerStatus,
      'count=2 focus=app-1 order=Tile 1|Tile 2',
    );
    expect(_title(tester, 0), 'Tile 1');
    expect(harness.controller.home, homeBefore);
  });

  testWidgets('- opens the card game detail page; B goes back to the card', (
    tester,
  ) async {
    final harness = await _twoPlayed(tester);
    final launches = harness.adapter.launchCount;
    await _press(tester, harness, GamepadButton.dpadUp);
    await _press(tester, harness, GamepadButton.dpadRight);
    await tester.sendKeyEvent(LogicalKeyboardKey.minus);
    await tester.pump();
    expect(find.byKey(const Key('game-detail-page')), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('game-detail-title'))).data,
      'Tile 1',
    );
    expect(HomeScreen.jumpBackPeerStatus, isEmpty);

    await _press(tester, harness, GamepadButton.b);
    expect(find.byKey(const Key('game-detail-page')), findsNothing);
    expect(HomeScreen.jumpBackPeerStatus, startsWith('count=2 focus=app-1 '));
    expect(harness.adapter.launchCount, launches);
  });

  testWidgets('Clear Recents hides the strip and returns focus to the grid', (
    tester,
  ) async {
    final harness = await _twoPlayed(tester);
    await _press(tester, harness, GamepadButton.dpadUp);
    harness.controller.recents.clear();
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const Key('jump-back-strip')), findsNothing);
    expect(HomeScreen.jumpBackPeerStatus, 'count=0 focus=none order=');
    expect(focusOn(tester, const ValueKey('tile-app-2')), isTrue);
    // Up from the top row now has nowhere to go.
    await _press(tester, harness, GamepadButton.dpadUp);
    expect(HomeScreen.jumpBackPeerStatus, 'count=0 focus=none order=');
  });

  testWidgets('games removed from the library drop out', (tester) async {
    final harness = await _twoPlayed(tester);
    await tester.runAsync(() => harness.controller.remove('app-1'));
    await tester.pump();
    await tester.pump();
    expect(HomeScreen.jumpBackPeerStatus, 'count=1 focus=none order=Tile 2');
    expect(find.byKey(const Key('jump-back-item-1')), findsNothing);
  });

  testWidgets('Settings "Show Jump back in" off hides the strip and persists', (
    tester,
  ) async {
    final harness = await _twoPlayed(tester);
    expect(harness.controller.state.showJumpBack, isTrue);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.comma);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    final toggle = find.byKey(const Key('settings-show-jump-back'));
    await tester.ensureVisible(toggle);
    await tester.pump();
    await tester.tap(toggle);
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    expect(harness.controller.state.showJumpBack, isFalse);
    expect(harness.controller.state.toJson()['showJumpBack'], isFalse);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const Key('jump-back-strip')), findsNothing);
    expect(HomeScreen.jumpBackPeerStatus, 'count=0 focus=none order=');
    await _press(tester, harness, GamepadButton.dpadUp);
    expect(HomeScreen.jumpBackPeerStatus, 'count=0 focus=none order=');
  });

  test('jumpBackApps caps at five; status lists the order', () {
    expect(kJumpBackCapacity, 5);
    expect(jumpBackStatus(const [], null), 'count=0 focus=none order=');
  });

  test('formatJumpBackPlayed', () {
    final now = DateTime(2026, 12, 7, 15, 0);
    expect(formatJumpBackPlayed(now, now), 'Just now');
    expect(
      formatJumpBackPlayed(now.subtract(const Duration(minutes: 5)), now),
      '5 min ago',
    );
    expect(formatJumpBackPlayed(DateTime(2026, 12, 7, 11), now), '4 h ago');
    expect(formatJumpBackPlayed(DateTime(2026, 12, 6, 23), now), 'Yesterday');
    expect(formatJumpBackPlayed(DateTime(2026, 12, 3, 9), now), '4 days ago');
    expect(formatJumpBackPlayed(DateTime(2026, 11, 2, 9), now), '2 Nov');
  });
}
