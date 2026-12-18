import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/game_art.dart';
import 'package:homedeck/core/game_art_cache.dart';
import 'package:homedeck/core/gamepad.dart';
import 'package:homedeck/core/icon_cache.dart';
import 'package:homedeck/core/library_controller.dart';
import 'package:homedeck/core/off_thread.dart';
import 'package:homedeck/core/preferences_repository.dart';
import 'package:homedeck/platform/windows_native_bridge.dart';
import 'package:homedeck/ui/home_screen.dart';
import 'package:homedeck/ui/jump_back_strip.dart';
import 'package:homedeck/ui/tile_menu.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../helpers/fake_platform_adapter.dart';
import '../helpers/test_harness.dart';

/// Waits past `_handleConfirm`'s 220 ms debounce and edit mode's 450 ms
/// toggle echo guard (both on the wall clock).
Future<void> _settle(WidgetTester tester, [int ms = 480]) async {
  await tester.runAsync(() => Future<void>.delayed(Duration(milliseconds: ms)));
  await tester.pump();
}

Future<void> _press(
  WidgetTester tester,
  Harness harness,
  GamepadButton button,
) async {
  harness.gamepad.emit(button);
  await tester.pump();
  await tester.pump();
}

Future<void> _confirm(WidgetTester tester, Harness harness) async {
  await _settle(tester);
  await _press(tester, harness, GamepadButton.a);
}

String get _state => HomeScreen.homeEditPeerStatus;

Future<Harness> _home(
  WidgetTester tester, {
  int apps = 3,
  GameArtCache? art,
}) async {
  tester.view.physicalSize = const Size(1280, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final harness = await createHarnessForWidgets(tester, art: art);
  await addSampleAppsForWidgets(tester, harness, count: apps);
  await pumpHomeDeck(tester, harness);
  await tester.pump();
  await tester.runAsync(() => harness.controller.recents.idle);
  await tester.pump();
  await tester.pump();
  return harness;
}

/// From Now Playing: Up onto the pencil, A enters edit mode (focus goes
/// back to Now Playing), Right onto Tile 1.
Future<void> _enterEditOnTile1(WidgetTester tester, Harness harness) async {
  await _press(tester, harness, GamepadButton.dpadUp);
  expect(_state, contains('focus=pencil'));
  await _confirm(tester, harness);
  expect(_state, startsWith('edit=on '));
  await _press(tester, harness, GamepadButton.dpadRight);
  expect(_state, contains('focus=app-1'));
}

void main() {
  setUp(() => HomeScreen.homeEditPeerStatus = '');

  testWidgets('M79: the D-pad reaches the pencil and bell; A enters and the '
      'pencil again leaves edit mode', (tester) async {
    final harness = await _home(tester);
    expect(find.byKey(const Key('home-edit-button')), findsOneWidget);
    expect(_state, startsWith('edit=off picked=none focus=__homedeck_'));

    // Top row tile: Up (no Jump back in yet) goes onto the pencil.
    await _press(tester, harness, GamepadButton.dpadRight);
    expect(_state, contains('focus=app-1'));
    await _press(tester, harness, GamepadButton.dpadUp);
    expect(_state, contains('focus=pencil'));
    expect(find.byKey(const Key('home-edit-button-focus')), findsOneWidget);
    expect(find.byKey(const Key('tile-focus-ring')), findsNothing);

    await _press(tester, harness, GamepadButton.dpadRight);
    expect(_state, contains('focus=bell'));
    expect(find.byKey(const Key('notifications-chrome-focus')), findsOneWidget);
    await _press(tester, harness, GamepadButton.dpadLeft);
    expect(_state, contains('focus=pencil'));

    // Down back to the same tile; Up again; A turns edit mode on.
    await _press(tester, harness, GamepadButton.dpadDown);
    expect(_state, contains('focus=app-1'));
    expect(focusOn(tester, const ValueKey('tile-app-1')), isTrue);
    await _press(tester, harness, GamepadButton.dpadUp);
    await _confirm(tester, harness);
    expect(_state, startsWith('edit=on picked=none focus=app-1'));
    expect(find.byKey(const Key('home-edit-banner')), findsOneWidget);
    expect(find.byKey(const Key('tile-edit-outline')), findsNWidgets(3));

    // Up: edit bar, Up: pencil, A: edit mode off (focus stays on pencil).
    await _press(tester, harness, GamepadButton.dpadUp);
    expect(_state, contains('focus=bar:done'));
    await _press(tester, harness, GamepadButton.dpadUp);
    expect(_state, contains('focus=pencil'));
    await _confirm(tester, harness);
    expect(_state, startsWith('edit=off '));
    expect(find.byKey(const Key('home-edit-bar')), findsNothing);
    expect(harness.adapter.launchCount, 0);
  });

  testWidgets('M79: pick up with A, move within a page and across pages, '
      'drop with A; it persists', (tester) async {
    final harness = await _home(tester);
    await _enterEditOnTile1(tester, harness);
    await _confirm(tester, harness);
    expect(_state, contains('picked=app-1'));
    expect(find.byKey(const Key('move-mode-hint')), findsOneWidget);
    expect(find.byKey(const Key('tile-picked')), findsOneWidget);

    // Right x4 walks the page-1 row (5 columns), the 5th crosses to page 2.
    for (var i = 0; i < 5; i++) {
      await _press(tester, harness, GamepadButton.dpadRight);
    }
    final home = harness.controller.home;
    expect(home[15], 'app-1');
    expect(home[0], 'app-2');
    expect(home[1], 'app-3');
    expect(_state, contains('page=1'));
    expect(_state, contains('focus=app-1'));

    // LB carries it back to the same row / column on page 1, RB again.
    await _press(tester, harness, GamepadButton.lb);
    expect(harness.controller.home[0], 'app-1');
    expect(harness.controller.home[15], 'app-2');
    await _press(tester, harness, GamepadButton.rb);
    expect(harness.controller.home[15], 'app-1');
    expect(harness.controller.home[0], 'app-2');

    await _confirm(tester, harness);
    expect(_state, contains('picked=none'));
    expect(_state, startsWith('edit=on '));
    expect(_state, contains('home=0:app-2|1:app-3|15:app-1'));

    // Persisted immediately: a fresh controller reads the same slots.
    final reloaded = await tester.runAsync(() async {
      final c = LibraryController(
        adapter: FakePlatformAdapter(),
        preferences: PreferencesRepository(harness.paths),
        icons: IconCache(harness.paths),
      );
      await c.load();
      return c;
    });
    expect(reloaded!.home[15], 'app-1');
    expect(reloaded.home[0], 'app-2');
    expect(harness.adapter.launchCount, 0);
  });

  testWidgets('M79: B cancels the move, then B leaves edit mode', (
    tester,
  ) async {
    final harness = await _home(tester);
    await _enterEditOnTile1(tester, harness);
    await _confirm(tester, harness);
    await _press(tester, harness, GamepadButton.dpadRight);
    await _press(tester, harness, GamepadButton.dpadDown);
    expect(harness.controller.home[6], 'app-1');
    await _press(tester, harness, GamepadButton.b);
    expect(harness.controller.home[0], 'app-1');
    expect(harness.controller.home[1], 'app-2');
    expect(harness.controller.home[6], isNull);
    expect(_state, startsWith('edit=on picked=none focus=app-1'));
    await _press(tester, harness, GamepadButton.b);
    expect(_state, startsWith('edit=off '));
    expect(harness.adapter.launchCount, 0);
  });

  testWidgets('M79: X and the bar Remove take tiles off Home; the games stay '
      'in the Library', (tester) async {
    final harness = await _home(tester);
    await _enterEditOnTile1(tester, harness);
    await _press(tester, harness, GamepadButton.x);
    expect(harness.controller.isOnHome('app-1'), isFalse);
    expect(harness.controller.byId('app-1'), isNotNull);
    expect(_state, contains('focus=__homedeck_empty_0'));

    await _press(tester, harness, GamepadButton.dpadRight);
    expect(_state, contains('focus=app-2'));
    await tester.tap(find.byKey(const Key('home-edit-remove')));
    await tester.pump();
    expect(harness.controller.isOnHome('app-2'), isFalse);
    expect(harness.controller.apps, hasLength(3));

    // Delete also removes in edit mode (runner REMOVE path).
    await _press(tester, harness, GamepadButton.dpadRight);
    expect(_state, contains('focus=app-3'));
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pump();
    expect(harness.controller.isOnHome('app-3'), isFalse);
    // Last pin gone: empty Home, edit mode ends, pencil hides.
    await tester.pump();
    expect(_state, isEmpty);
    expect(find.byKey(const Key('home-edit-button')), findsNothing);
    expect(harness.adapter.launchCount, 0);
  });

  testWidgets('M79: add a page and remove an empty page; extra pages persist', (
    tester,
  ) async {
    final harness = await _home(tester);
    await _enterEditOnTile1(tester, harness);
    expect(_state, contains('pages=2'));
    expect(HomeScreen.homeEditPagePeersVisible, isTrue);
    await tester.tap(find.byKey(const Key('home-edit-add-page')));
    await tester.pump();
    await tester.pump();
    expect(_state, contains('page=2 pages=3'));
    expect(harness.controller.home.extraPages, 1);

    final json = await tester.runAsync(
      () => File(harness.paths.libraryJsonFile().path).readAsString(),
    );
    expect(json, matches(RegExp(r'"extraPages": ?1')));

    // Page 1 (index 0) and a page with a tile cannot go.
    await tester.tap(find.byKey(const Key('home-edit-remove-page')));
    await tester.pump();
    await tester.pump();
    expect(_state, contains('page=1 pages=2'));
    expect(harness.controller.home.extraPages, 0);
    await tester.tap(find.byKey(const Key('home-edit-remove-page')));
    await tester.pump();
    expect(_state, contains('pages=2'));
    expect(find.byKey(const Key('home-edit-message')), findsOneWidget);

    // A middle empty page between two used ones shifts later pins back.
    await harness.controller.pinToHome('app-3', at: 15 + 21);
    await tester.pump();
    await tester.pump();
    expect(_state, contains('pages=3'));
    // LB / RB (nothing picked) change page in edit mode: go to page 2.
    for (var i = 0; i < 3 && !_state.contains('page=1 '); i++) {
      await _press(
        tester,
        harness,
        _state.contains('page=2 ') ? GamepadButton.lb : GamepadButton.rb,
      );
    }
    expect(_state, contains('page=1 pages=3'));
    await tester.tap(find.byKey(const Key('home-edit-remove-page')));
    await tester.pump();
    await tester.pump();
    expect(_state, contains('pages=2'));
    expect(harness.controller.home[15], 'app-3');
    expect(harness.adapter.launchCount, 0);
  });

  testWidgets('M79: Y / Search is blocked in edit mode (opens neither Search '
      'nor Media); the bar Media opens Manage Media; B returns to edit mode', (
    tester,
  ) async {
    final temp = Directory.systemTemp.createTempSync('home-edit-media-');
    final root = p.join(temp.path, 'art');
    HomeScreen.mediaRunner = runInIsolate;
    HomeScreen.mediaFolders = [temp.path];
    addTearDown(() {
      HomeScreen.mediaFolders = null;
      try {
        temp.deleteSync(recursive: true);
      } on FileSystemException {
        /* Windows image handle. */
      }
    });
    final cache = GameArtCache(
      customRoot: root,
      discoverRoots: () => ArtRoots(customRoot: root),
    );
    final harness = await _home(tester, art: cache);
    await _enterEditOnTile1(tester, harness);
    await _press(tester, harness, GamepadButton.y);
    expect(find.byKey(const Key('game-media-panel')), findsNothing);
    expect(find.byKey(const Key('global-search')), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyY);
    await tester.pump();
    expect(find.byKey(const Key('game-media-panel')), findsNothing);
    expect(find.byKey(const Key('global-search')), findsNothing);
    expect(_state, startsWith('edit=on '));
    expect(find.text('Media (Y)'), findsNothing);

    await tester.tap(find.byKey(const Key('home-edit-media')));
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const Key('game-media-panel')), findsOneWidget);
    expect(HomeScreen.mediaPeerStatus, contains('app-1'));
    await _settle(tester);
    await _press(tester, harness, GamepadButton.b);
    await tester.pump();
    expect(find.byKey(const Key('game-media-panel')), findsNothing);
    expect(_state, startsWith('edit=on '));

    // Outside edit mode Y opens Search as before.
    await _press(tester, harness, GamepadButton.b);
    expect(_state, startsWith('edit=off '));
    await _press(tester, harness, GamepadButton.y);
    expect(find.byKey(const Key('global-search')), findsOneWidget);
    expect(harness.adapter.launchCount, 0);
  });

  for (final layout in ['standard', 'carousel']) {
    testWidgets('M79: the Jump back in strip is hidden while editing '
        '($layout) and back after', (tester) async {
      final harness = await _home(tester);
      // Two launches seed Recents (the strip), then switch layout.
      for (final id in ['app-1', 'app-2']) {
        await tester.tap(find.byKey(ValueKey('tile-$id')));
        await tester.pump();
        await tester.pump();
        await _settle(tester, 260);
      }
      await tester.runAsync(
        () => harness.controller.updateAppearance(
          (s) => s.copyWith(layoutSelection: layout),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(find.byType(JumpBackStrip), findsOneWidget);
      expect(HomeScreen.jumpBackPeerStatus, startsWith('count=2 '));
      final launches = harness.adapter.launchCount;

      await tester.tap(find.byKey(const Key('home-edit-button')));
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));
      expect(_state, startsWith('edit=on '));
      expect(find.byType(JumpBackStrip), findsNothing);
      expect(HomeScreen.jumpBackPeerStatus, isEmpty);
      // Up from the row / top row goes to the edit bar, never a card.
      if (layout == 'standard') {
        await _press(tester, harness, GamepadButton.dpadRight);
      }
      await _press(tester, harness, GamepadButton.dpadUp);
      expect(_state, contains('focus=bar:done'));
      expect(harness.adapter.launchCount, launches);

      await tester.tap(find.byKey(const Key('home-edit-done')));
      await tester.pump();
      await tester.pump();
      expect(_state, startsWith('edit=off '));
      expect(find.byType(JumpBackStrip), findsOneWidget);
      expect(HomeScreen.jumpBackPeerStatus, startsWith('count=2 '));
    });
  }

  testWidgets('M79: nothing launches in edit mode (A, Enter, taps, detail, '
      'menu); after Done A launches once', (tester) async {
    final harness = await _home(tester);
    await _enterEditOnTile1(tester, harness);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter); // pick
    await tester.pump();
    await _settle(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter); // drop
    await tester.pump();
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('tile-app-2'))); // pick
    await tester.pump();
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('tile-app-2'))); // drop
    await tester.pump();
    await _press(tester, harness, GamepadButton.back); // `-` detail
    expect(find.byKey(const Key('game-detail-page')), findsNothing);
    await _press(tester, harness, GamepadButton.start); // menu
    expect(find.byType(TileMenu), findsNothing);
    await _settle(tester);
    expect(harness.adapter.launchCount, 0);

    await tester.tap(find.byKey(const Key('home-edit-done')));
    await tester.pump();
    await tester.pump();
    expect(_state, startsWith('edit=off '));
    await _confirm(tester, harness);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
    expect(harness.adapter.launchCount, 1);
  });

  testWidgets('M79: tile menu Move enters edit mode with the tile picked up; '
      'A drops and leaves edit mode', (tester) async {
    final harness = await _home(tester);
    await _press(tester, harness, GamepadButton.dpadRight);
    harness.gamepad.emit(GamepadButton.start);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tap(find.byKey(const Key('menu-move')));
    await tester.pump();
    expect(_state, startsWith('edit=on picked=app-1 '));
    await _press(tester, harness, GamepadButton.rb);
    expect(harness.controller.home[15], 'app-1');
    await _confirm(tester, harness);
    expect(_state, startsWith('edit=off '));
    expect(harness.controller.home[15], 'app-1');
    expect(harness.adapter.launchCount, 0);
  });

  testWidgets('M79: Carousel shows the pencil; edit mode offers Remove / '
      'Media / Layout but no Move or pages', (tester) async {
    final harness = await _home(tester);
    await tester.runAsync(
      () => harness.controller.updateAppearance(
        (s) => s.copyWith(layoutSelection: 'carousel'),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const Key('home-edit-button')), findsOneWidget);
    await tester.tap(find.byKey(const Key('home-edit-button')));
    await tester.pump();
    await tester.pump();
    expect(_state, startsWith('edit=on '));
    expect(_state, contains('layout=carousel'));
    expect(find.byKey(const Key('home-edit-remove')), findsOneWidget);
    expect(find.byKey(const Key('home-edit-layout')), findsOneWidget);
    expect(find.byKey(const Key('home-edit-add-page')), findsNothing);
    expect(find.byKey(const Key('home-edit-remove-page')), findsNothing);
    // Native page peers follow the bar (Ally FAIL @ 0dcf113).
    expect(HomeScreen.homeEditPagePeersVisible, isFalse);
    await _confirm(tester, harness); // A never picks up or launches here
    expect(_state, contains('picked=none'));
    await _press(tester, harness, GamepadButton.x);
    final pins = harness.controller.home.slots.whereType<String>().length;
    expect(pins, 2);
    await _press(tester, harness, GamepadButton.b);
    expect(_state, startsWith('edit=off '));
    expect(harness.adapter.launchCount, 0);
  });

  testWidgets('M79: XMB edit mode hides the page buttons and page peers', (
    tester,
  ) async {
    final harness = await _home(tester);
    await tester.runAsync(
      () => harness.controller.updateAppearance(
        (s) => s.copyWith(layoutSelection: 'xmb'),
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.tap(find.byKey(const Key('home-edit-button')));
    await tester.pump();
    await tester.pump();
    expect(_state, startsWith('edit=on '));
    expect(_state, contains('layout=xmb'));
    expect(find.byKey(const Key('home-edit-add-page')), findsNothing);
    expect(find.byKey(const Key('home-edit-remove-page')), findsNothing);
    expect(HomeScreen.homeEditPagePeersVisible, isFalse);
    await _press(tester, harness, GamepadButton.y);
    expect(find.byKey(const Key('global-search')), findsNothing);
    expect(find.byKey(const Key('game-media-panel')), findsNothing);
    expect(harness.adapter.launchCount, 0);
  });

  testWidgets('M78: edit mode blocks the Trophies tab (C, dock) and the '
      'detail page, so Achievements is unreachable', (tester) async {
    final harness = await _home(tester);
    await _enterEditOnTile1(tester, harness);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await tester.pump();
    expect(find.byKey(const Key('achievements-tab')), findsNothing);
    expect(HomeScreen.achievementsPeerStatus, '');
    expect(_state, startsWith('edit=on '));
    await tester.sendKeyEvent(LogicalKeyboardKey.minus);
    await tester.pump();
    WindowsNativeBridge.onGameDetailPeer?.call('open');
    await tester.pump();
    expect(find.byKey(const Key('game-detail-page')), findsNothing);
    expect(HomeScreen.gameAchievementsPeerStatus, '');
    expect(_state, startsWith('edit=on '));
  });

  for (final slot in [0, 1, 4, 14, 15, 21, 35]) {
    testWidgets('Remove remembers game cell $slot on exit', (tester) async {
      final harness = await _home(tester);
      if (slot != 0) {
        await tester.runAsync(() => harness.controller.swapHomeSlots(0, slot));
        await tester.pump();
      }
      final removed = harness.controller.home[slot]!;
      await _press(tester, harness, GamepadButton.dpadUp);
      await _confirm(tester, harness);
      final later = slot >= 15;
      final local = later ? slot - 15 : slot;
      final columns = later ? 7 : 5;
      if (later) {
        await _press(tester, harness, GamepadButton.rb);
      } else {
        await _press(tester, harness, GamepadButton.dpadRight);
      }
      for (var i = 0; i < local % columns; i++) {
        await _press(tester, harness, GamepadButton.dpadRight);
      }
      for (var i = 0; i < local ~/ columns; i++) {
        await _press(tester, harness, GamepadButton.dpadDown);
      }
      expect(_state, contains('focus=$removed'));
      if (local < columns) {
        await _press(tester, harness, GamepadButton.dpadUp);
        await _press(tester, harness, GamepadButton.dpadRight);
        expect(_state, contains('focus=bar:remove'));
        await _confirm(tester, harness);
        await tester.pump();
        expect(_state, contains('focus=bar:remove'));
        expect(
          tester
              .widget<Focus>(
                find.byWidgetPredicate(
                  (widget) =>
                      widget is Focus &&
                      widget.key == const Key('home-edit-bar-focus'),
                ),
              )
              .focusNode!
              .hasPrimaryFocus,
          isTrue,
        );
      } else {
        // Bottom-row boundaries use the pointer action; Up would first
        // select intervening rows before entering the controller bar.
        await tester.tap(find.byKey(const Key('home-edit-remove')));
        await tester.pump();
      }
      expect(harness.controller.home[slot], isNull);
      expect(harness.controller.byId(removed), isNotNull);
      // Down returns to the edited cell; B leaves editing on that cell.
      if (local < columns) {
        await _press(tester, harness, GamepadButton.dpadDown);
      }
      expect(_state, contains('focus=__homedeck_empty_$slot '));
      if (slot == 1) {
        await _press(tester, harness, GamepadButton.dpadUp);
        expect(_state, contains('focus=bar:done'));
        await _confirm(tester, harness);
      } else {
        await _press(tester, harness, GamepadButton.b);
      }
      expect(_state, startsWith('edit=off '));
      expect(_state, contains('focus=__homedeck_empty_$slot '));
      expect(harness.adapter.launchCount, 0);
      final reloaded = await tester.runAsync(() async {
        final c = LibraryController(
          adapter: FakePlatformAdapter(),
          preferences: PreferencesRepository(harness.paths),
          icons: IconCache(harness.paths),
        );
        await c.load();
        return c;
      });
      expect(reloaded!.home[slot], isNull);
      expect(reloaded.byId(removed), isNotNull);
    });
  }

  testWidgets('fresh tile focus can leave the edit bar after Remove', (
    tester,
  ) async {
    final harness = await _home(tester);
    await _enterEditOnTile1(tester, harness);
    await _press(tester, harness, GamepadButton.dpadUp);
    await _press(tester, harness, GamepadButton.dpadRight);
    await _confirm(tester, harness);
    expect(_state, contains('focus=bar:remove'));
    final tileFocus = find.descendant(
      of: find.byKey(const ValueKey('tile-app-3')),
      matching: find.byType(Focus),
    );
    tester.widget<Focus>(tileFocus).focusNode!.requestFocus();
    await tester.pump();
    await tester.pump();
    expect(_state, contains('focus=app-3'));
    expect(focusOn(tester, const ValueKey('tile-app-3')), isTrue);
    await _confirm(tester, harness);
    expect(_state, contains('picked=app-3'));
    await _press(tester, harness, GamepadButton.dpadLeft);
    await _press(tester, harness, GamepadButton.b);
    expect(harness.controller.home[2], 'app-3');
    expect(_state, contains('focus=app-3'));
    expect(harness.adapter.launchCount, 0);
  });

  testWidgets('controller bar Remove of the last game leaves empty Home', (
    tester,
  ) async {
    final harness = await _home(tester, apps: 1);
    await _enterEditOnTile1(tester, harness);
    await _press(tester, harness, GamepadButton.dpadUp);
    await _press(tester, harness, GamepadButton.dpadRight);
    await _confirm(tester, harness);
    await tester.pump();
    expect(_state, isEmpty);
    expect(find.byKey(const Key('home-edit-bar')), findsNothing);
    expect(harness.controller.home.lastOccupiedIndex, -1);
    expect(harness.adapter.launchCount, 0);
  });
  // Deliberately replay saved production callbacks; this is not device/UIA acceptance.
  for (final stale in [false, true]) {
    testWidgets(
      'injected retained accessibility: removed tile delayed focus stale=$stale',
      (tester) async {
        final h = await _home(tester);
        await _enterEditOnTile1(tester, h);
        final semantics = tester.widget<Semantics>(
          find
              .descendant(
                of: find.byKey(const ValueKey('tile-app-1')),
                matching: find.byWidgetPredicate(
                  (w) =>
                      w is Semantics &&
                      w.properties.onDidGainAccessibilityFocus != null,
                ),
              )
              .first,
        );
        final delayed = semantics.properties.onDidGainAccessibilityFocus!;
        await _press(tester, h, GamepadButton.dpadUp);
        await _press(tester, h, GamepadButton.dpadRight);
        await _confirm(tester, h);
        expect(_state, contains('focus=bar:remove'));
        expect(h.controller.home[0], isNull);
        if (stale) {
          delayed();
          await tester.pump();
          await tester.pump();
        }
        expect(h.adapter.launchCount, 0);
        final after = _state;
        await _press(tester, h, GamepadButton.dpadDown);
        final down = _state;
        await _press(tester, h, GamepadButton.b);
        expect(_state, startsWith('edit=off '));
        expect(h.adapter.launchCount, 0);
        expect(after, contains('focus=bar:remove'));
        expect(down, contains('focus=__homedeck_empty_0 '));
      },
    );
  }

  testWidgets(
    'old eligible sibling callback is rejected; fresh accessibility focus is accepted',
    (tester) async {
      final h = await _home(tester);
      await _enterEditOnTile1(tester, h);
      VoidCallback callback() => tester
          .widget<Semantics>(
            find
                .descendant(
                  of: find.byKey(const ValueKey('tile-app-3')),
                  matching: find.byWidgetPredicate(
                    (w) =>
                        w is Semantics &&
                        w.properties.onDidGainAccessibilityFocus != null,
                  ),
                )
                .first,
          )
          .properties
          .onDidGainAccessibilityFocus!;
      final retained = callback();
      await _press(tester, h, GamepadButton.dpadUp);
      await _press(tester, h, GamepadButton.dpadRight);
      await _confirm(tester, h);
      retained();
      await tester.pump();
      await tester.pump();
      expect(_state, contains('focus=bar:remove'));
      callback()();
      await tester.pump();
      await tester.pump();
      expect(_state, contains('focus=app-3'));
      await _confirm(tester, h);
      expect(_state, contains('picked=app-3'));
      await _press(tester, h, GamepadButton.dpadLeft);
      await _press(tester, h, GamepadButton.b);
      expect(h.controller.home[2], 'app-3');
      expect(h.adapter.launchCount, 0);
    },
  );

  testWidgets(
    'retained off-page accessibility cannot replace edit-bar selection',
    (tester) async {
      final h = await _home(tester);
      await _enterEditOnTile1(tester, h);
      final retained = tester
          .widget<Semantics>(
            find
                .descendant(
                  of: find.byKey(const ValueKey('tile-app-1')),
                  matching: find.byWidgetPredicate(
                    (w) =>
                        w is Semantics &&
                        w.properties.onDidGainAccessibilityFocus != null,
                  ),
                )
                .first,
          )
          .properties
          .onDidGainAccessibilityFocus!;
      await _press(tester, h, GamepadButton.rb);
      await _press(tester, h, GamepadButton.dpadUp);
      expect(_state, contains('focus=bar:done'));
      retained();
      await tester.pump();
      await tester.pump();
      expect(_state, contains('focus=bar:done'));
      await _press(tester, h, GamepadButton.dpadDown);
      expect(_state, contains('focus=__homedeck_empty_15 '));
      expect(_state, contains('page=1'));
      expect(h.adapter.launchCount, 0);
    },
  );

  // Inject current callbacks separately from native/device acceptance.
  for (final target in ['app-1', 'app-3']) {
    testWidgets('fresh focus surface: fresh game focus $target from Done', (
      t,
    ) async {
      final h = await _home(t);
      await _enterEditOnTile1(t, h);
      await _press(t, h, GamepadButton.dpadUp);
      expect(_state, contains('focus=bar:done'));
      final fresh = t
          .widget<Semantics>(
            find
                .descendant(
                  of: find.byKey(ValueKey('tile-$target')),
                  matching: find.byWidgetPredicate(
                    (w) =>
                        w is Semantics &&
                        w.properties.onDidGainAccessibilityFocus != null,
                  ),
                )
                .first,
          )
          .properties
          .onDidGainAccessibilityFocus!;
      fresh();
      await t.pump();
      await t.pump();
      expect(h.adapter.launchCount, 0);
      expect(_state, contains('focus=$target '));
      await _confirm(t, h);
      expect(_state, contains('picked=$target '));
      await _press(t, h, GamepadButton.b);
      expect(h.adapter.launchCount, 0);
    });
  }
  testWidgets(
    'fresh focus surface: hidden page and Library callbacks are rejected',
    (t) async {
      final h = await _home(t);
      await _enterEditOnTile1(t, h);
      final saved = t
          .widget<Semantics>(
            find
                .descendant(
                  of: find.byKey(const ValueKey('tile-app-1')),
                  matching: find.byWidgetPredicate(
                    (w) =>
                        w is Semantics &&
                        w.properties.onDidGainAccessibilityFocus != null,
                  ),
                )
                .first,
          )
          .properties
          .onDidGainAccessibilityFocus!;
      await _press(t, h, GamepadButton.rb);
      final pageState = _state;
      saved();
      await t.pump();
      await t.pump();
      expect(_state, pageState);
      await _press(t, h, GamepadButton.b);
      await t.tap(find.byKey(const Key('tab-allApps')));
      await t.pump();
      await t.pump();
      final library = HomeScreen.homeLayoutPeerStatus;
      saved();
      await t.pump();
      await t.pump();
      expect(HomeScreen.homeLayoutPeerStatus, library);
      expect(h.adapter.launchCount, 0);
    },
  );
  testWidgets(
    'fresh focus surface: real FocusNode returns to remembered game',
    (t) async {
      final h = await _home(t);
      await _enterEditOnTile1(t, h);
      await _press(t, h, GamepadButton.dpadUp);
      final f = t.widget<Focus>(
        find.descendant(
          of: find.byKey(const ValueKey('tile-app-1')),
          matching: find.byType(Focus),
        ),
      );
      f.focusNode!.requestFocus();
      await t.pump();
      await t.pump();
      expect(f.focusNode!.hasPrimaryFocus, isTrue);
      final beforeConfirm = _state;
      await _confirm(t, h);
      expect(h.adapter.launchCount, 0);
      expect(beforeConfirm, contains('focus=app-1 '));
      expect(_state, contains('picked=app-1 '));
      await _press(t, h, GamepadButton.b);
      expect(_state, startsWith('edit=on picked=none focus=app-1 '));
      expect(h.controller.home[0], 'app-1');
      expect(h.adapter.launchCount, 0);
    },
  );

  testWidgets('edit-bar selection and actual focus survive status rebuilds', (
    tester,
  ) async {
    final h = await _home(tester);
    await _enterEditOnTile1(tester, h);
    await _press(tester, h, GamepadButton.dpadUp);
    for (final battery in [90, 89, 88]) {
      h.deviceStatus.setBatteryPercent(battery);
      await tester.pump();
      await tester.pump();
      expect(_state, contains('focus=bar:done'));
      final bar = tester.widget<Focus>(
        find.byWidgetPredicate(
          (widget) =>
              widget is Focus && widget.key == const Key('home-edit-bar-focus'),
        ),
      );
      expect(bar.focusNode!.hasPrimaryFocus, isTrue);
    }
    await _press(tester, h, GamepadButton.dpadRight);
    expect(_state, contains('focus=bar:remove'));
    await _press(tester, h, GamepadButton.dpadLeft);
    expect(_state, contains('focus=bar:done'));
    await _confirm(tester, h);
    expect(_state, startsWith('edit=off picked=none '));
    expect(h.controller.home[0], 'app-1');
    expect(h.adapter.launchCount, 0);
  });
}
