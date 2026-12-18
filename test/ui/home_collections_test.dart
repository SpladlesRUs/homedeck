import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/collections.dart';
import 'package:homedeck/core/game_detail_info.dart';
import 'package:homedeck/core/gamepad.dart';
import 'package:homedeck/core/off_thread.dart';
import 'package:homedeck/platform/windows_native_bridge.dart';
import 'package:homedeck/ui/home_screen.dart';
import 'package:homedeck/ui/platform_folder.dart';
import 'package:homedeck/ui/tile_menu.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_harness.dart';

/// M86: pin a collection to Home, open it from Home and come back, remove
/// it in Home edit mode, follow rename / delete, and reorder its games.

DateTime _clock = DateTime(2026);

Harness? _harness;

String get _home => HomeScreen.collectionHomePeerStatus;
String get _edit => HomeScreen.homeEditPeerStatus;

Future<Harness> _setUp(
  WidgetTester tester, {
  String layout = 'standard',
}) async {
  _clock = DateTime(2026);
  HomeScreen.confirmationClock = () => _clock;
  addTearDown(() => HomeScreen.confirmationClock = DateTime.now);
  tester.view.physicalSize = const Size(1280, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  GameDetailInfoLoader.defaultOffThread = runInline;
  addTearDown(() => GameDetailInfoLoader.defaultOffThread = runInIsolate);
  final harness = await createHarnessForWidgets(
    tester,
    collections: (paths) => CollectionsStore(path: paths.collectionsFile),
  );
  _harness = harness;
  // Tile 1..3 (app-1..app-3) pinned in slots 0..2.
  await addSampleAppsForWidgets(tester, harness, count: 3);
  if (layout != 'standard') {
    await tester.runAsync(
      () => harness.controller.updateAppearance(
        (s) => s.copyWith(layoutSelection: layout),
      ),
    );
  }
  await pumpHomeDeck(tester, harness);
  await tester.pump();
  await tester.pump();
  expect(harness.controller.collections.loaded, isTrue);
  return harness;
}

CollectionsStore get _store => _harness!.controller.collections;

/// "Racing" holding app-1, app-2, app-3 (in that order).
String _racing() {
  final c = _store.create('Racing', gameId: 'app-1')!;
  _store
    ..add(c.id, 'app-2')
    ..add(c.id, 'app-3');
  return c.id;
}

Future<void> _press(WidgetTester tester, GamepadButton b) async {
  _harness!.gamepad.emit(b);
  await tester.pump();
  await tester.pump();
}

/// A press past every confirm guard (220 / 450 ms on the stubbed clock;
/// the edit-mode toggle echo runs on the wall clock).
Future<void> _a(WidgetTester tester) async {
  _clock = _clock.add(const Duration(milliseconds: 600));
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 480)),
  );
  await tester.pump();
  await _press(tester, GamepadButton.a);
  await tester.pump();
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.runAsync(() => Future<void>.delayed(Duration.zero));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

Future<void> _openLibrary(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('tab-allApps')));
  await tester.pump();
  await tester.pump();
}

/// Library root: Right until the Racing folder is focused.
Future<void> _focusRacingFolder(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    if (focusOn(tester, const Key('folder-racing'))) {
      return;
    }
    await _press(tester, GamepadButton.dpadRight);
  }
  expect(focusOn(tester, const Key('folder-racing')), isTrue);
}

/// `-` on the focused collection, Down to [row], A.
Future<void> _option(WidgetTester tester, String row) async {
  await _press(tester, GamepadButton.back);
  expect(find.byKey(const Key('collection-options')), findsOneWidget);
  for (var i = 0; i < 4; i++) {
    if (HomeScreen.collectionsPeerStatus.endsWith('row=$row')) {
      break;
    }
    await _press(tester, GamepadButton.dpadDown);
  }
  expect(HomeScreen.collectionsPeerStatus, endsWith('row=$row'));
  await _a(tester);
  await _settle(tester);
}

/// Pins Racing from the Library folder menu and returns to Home.
Future<void> _pinRacingAndGoHome(WidgetTester tester) async {
  await _openLibrary(tester);
  await _focusRacingFolder(tester);
  await _option(tester, 'pin');
  expect(find.byKey(const Key('collection-options')), findsNothing);
  await tester.tap(find.byKey(const Key('tab-home')));
  await _settle(tester);
}

List<String> _order(String id) => _store.byId(id)!.gameIds;

void main() {
  setUp(() {
    HomeScreen.collectionHomePeerStatus = '';
    HomeScreen.collectionsPeerStatus = '';
    HomeScreen.homeEditPeerStatus = '';
    HomeScreen.homeLayoutPeerStatus = '';
  });

  testWidgets('Pin from the folder menu puts a cover + name tile on Home; '
      'A opens the folder, B returns to the same tile; Unpin takes it off', (
    tester,
  ) async {
    final harness = await _setUp(tester);
    final id = _racing();
    await _pinRacingAndGoHome(tester);
    final slot = 'collection:$id';
    expect(harness.controller.home[3], slot);
    expect(harness.controller.isCollectionOnHome(id), isTrue);
    expect(_home, contains('pins=1 slots=3:$id'));
    expect(_home, contains('last=pin'));
    // The tile: box art mosaic (through artImage) + name band.
    final tile = find.byKey(ValueKey('tile-$slot'));
    expect(tile, findsOneWidget);
    expect(
      find.descendant(
        of: tile,
        matching: find.byType(HomeCollectionTile),
        matchRoot: true,
      ),
      findsOneWidget,
    );
    expect(find.text('Racing  ·  3'), findsOneWidget);

    // Now Playing → Right x4 reaches slot 3.
    for (var i = 0; i < 4; i++) {
      await _press(tester, GamepadButton.dpadRight);
    }
    expect(_edit, contains('focus=$slot'));
    expect(_home, contains('focus=$id where=home pinned=yes'));

    await _a(tester);
    await _settle(tester);
    expect(find.byKey(const Key('folder-interior')), findsOneWidget);
    expect(_home, contains('where=folder'));
    expect(_home, contains('last=open'));
    expect(harness.adapter.launchCount, 0);

    // A late copy of that Enter (inside the 450 ms guard) launches nothing.
    await WindowsNativeBridge.onConfirmFocused!();
    await tester.pump();
    expect(harness.adapter.launchCount, 0);

    await _press(tester, GamepadButton.b);
    await _settle(tester);
    expect(find.byKey(const Key('folder-interior')), findsNothing);
    expect(_edit, contains('focus=$slot'));
    expect(focusOn(tester, ValueKey('tile-$slot')), isTrue);
    expect(_home, contains('last=back'));

    // Start menu on the tile: Unpin collection from Home.
    await _press(tester, GamepadButton.start);
    await tester.pump();
    expect(find.byKey(const Key('menu-unpin-collection')), findsOneWidget);
    await tester.tap(find.byKey(const Key('menu-unpin-collection')));
    await _settle(tester);
    expect(harness.controller.home[3], isNull);
    expect(find.byType(TileMenu), findsNothing);
    expect(_store.byId(id), isNotNull);
    expect(_edit, contains('focus=__homedeck_empty_3'));
  });

  testWidgets('Home edit mode: A carries the collection tile, X removes it '
      '(the collection stays)', (tester) async {
    final harness = await _setUp(tester);
    final id = _racing();
    await _pinRacingAndGoHome(tester);
    final slot = 'collection:$id';

    // Up onto the pencil, A: edit mode; back down to the grid.
    await _press(tester, GamepadButton.dpadUp);
    expect(_edit, contains('focus=pencil'));
    await _a(tester);
    expect(_edit, startsWith('edit=on '));
    for (var i = 0; i < 5; i++) {
      if (_edit.contains('focus=$slot')) {
        break;
      }
      await _press(tester, GamepadButton.dpadRight);
    }
    expect(_edit, contains('focus=$slot'));

    // Pick up, Left, drop: it moves like a game tile.
    await _a(tester);
    expect(_edit, contains('picked=$slot'));
    expect(find.byKey(const Key('tile-picked')), findsOneWidget);
    await _press(tester, GamepadButton.dpadLeft);
    expect(harness.controller.home[2], slot);
    expect(harness.controller.home[3], 'app-3');
    await _a(tester);
    expect(_edit, contains('picked=none'));

    // X removes it from Home.
    await _press(tester, GamepadButton.x);
    await _settle(tester);
    expect(harness.controller.home.contains(slot), isFalse);
    expect(_store.byId(id), isNotNull);
    expect(_edit, contains('focus=__homedeck_empty_2'));
    expect(harness.adapter.launchCount, 0);
  });

  testWidgets('Rename updates the Home tile; Delete takes it off Home', (
    tester,
  ) async {
    final harness = await _setUp(tester);
    final id = _racing();
    await tester.runAsync(() => harness.controller.pinCollectionToHome(id));
    await _settle(tester);
    final slot = 'collection:$id';
    expect(find.text('Racing  ·  3'), findsOneWidget);

    _store.rename(id, 'Speed');
    await _settle(tester);
    expect(find.text('Speed  ·  3'), findsOneWidget);
    expect(harness.controller.home[3], slot);

    _store.delete(id);
    await _settle(tester);
    expect(harness.controller.home.contains(slot), isFalse);
    expect(find.byKey(ValueKey('tile-$slot')), findsNothing);
    // Saved too: a reload has no collection slot.
    expect(harness.controller.state.home.slots.any((s) => s == slot), isFalse);
  });

  testWidgets('Delete from the Home tile options leaves focus on the empty '
      'cell', (tester) async {
    final harness = await _setUp(tester);
    final id = _racing();
    await tester.runAsync(() => harness.controller.pinCollectionToHome(id));
    await _settle(tester);
    for (var i = 0; i < 4; i++) {
      await _press(tester, GamepadButton.dpadRight);
    }
    expect(_edit, contains('focus=collection:$id'));
    await _option(tester, 'delete');
    expect(find.byKey(const Key('collection-delete-confirm')), findsOneWidget);
    await _a(tester);
    await _settle(tester);
    expect(_store.byId(id), isNull);
    expect(harness.controller.home[3], isNull);
    expect(_edit, contains('focus=__homedeck_empty_3'));
  });

  testWidgets('Reorder: D-pad carries the game, A drops and it persists', (
    tester,
  ) async {
    final harness = await _setUp(tester);
    final id = _racing();
    await _openLibrary(tester);
    await _focusRacingFolder(tester);
    await _option(tester, 'reorder');
    expect(find.byKey(const Key('folder-interior')), findsOneWidget);
    expect(find.byKey(const Key('collection-reorder-hint')), findsOneWidget);
    expect(find.byKey(const Key('tile-picked')), findsOneWidget);
    expect(_home, contains('reorder=1/3'));

    await _press(tester, GamepadButton.dpadRight);
    await _press(tester, GamepadButton.dpadRight);
    expect(_order(id), ['app-2', 'app-3', 'app-1']);
    expect(_home, contains('reorder=3/3'));
    // Past the end: nothing moves.
    await _press(tester, GamepadButton.dpadRight);
    expect(_order(id), ['app-2', 'app-3', 'app-1']);
    await _press(tester, GamepadButton.dpadLeft);
    expect(_order(id), ['app-2', 'app-1', 'app-3']);

    await _a(tester);
    await _settle(tester);
    expect(find.byKey(const Key('collection-reorder-hint')), findsNothing);
    expect(_home, contains('reorder=off'));
    expect(_home, contains('last=reorder_drop'));
    expect(harness.adapter.launchCount, 0);
    // The folder shows the new order and the file has it.
    final section = harness.controller.collectionSections().single;
    expect([for (final a in section.apps) a.id], ['app-2', 'app-1', 'app-3']);
    await tester.runAsync(() => _store.idle);
    final saved = await tester.runAsync(
      () => File(_store.path!).readAsString(),
    );
    final games = [
      for (final c in (jsonDecode(saved!) as Map)['collections'] as List)
        if ((c as Map)['id'] == id) ...c['games'] as List,
    ];
    expect(games, ['app-2', 'app-1', 'app-3']);

    // After the drop the D-pad moves focus again, not the game.
    await _press(tester, GamepadButton.dpadRight);
    expect(_order(id), ['app-2', 'app-1', 'app-3']);
  });

  testWidgets('Reorder: B cancels and puts the old order back', (tester) async {
    final harness = await _setUp(tester);
    final id = _racing();
    await _openLibrary(tester);
    await _focusRacingFolder(tester);
    await _a(tester);
    await _settle(tester);
    expect(find.byKey(const Key('folder-interior')), findsOneWidget);
    // Inside the folder: Right to app-2. The Start menu offers Reorder
    // games; the `collection-reorder` peer runs the same action and
    // carries the focused game.
    await _press(tester, GamepadButton.dpadRight);
    await _press(tester, GamepadButton.start);
    await tester.pump();
    expect(find.byKey(const Key('menu-reorder-collection')), findsOneWidget);
    await _press(tester, GamepadButton.b);
    expect(find.byType(TileMenu), findsNothing);
    WindowsNativeBridge.onCollectionHomePeer!('reorder');
    await _settle(tester);
    expect(_home, contains('reorder=2/3'));
    await _press(tester, GamepadButton.dpadLeft);
    expect(_order(id), ['app-2', 'app-1', 'app-3']);

    await _press(tester, GamepadButton.b);
    await _settle(tester);
    expect(_order(id), ['app-1', 'app-2', 'app-3']);
    expect(_home, contains('reorder=off'));
    expect(_home, contains('last=reorder_cancel'));
    // Still in the folder (B only cancelled), focus on the game.
    expect(find.byKey(const Key('folder-interior')), findsOneWidget);
    expect(focusOn(tester, const ValueKey('tile-app-2')), isTrue);
    expect(harness.adapter.launchCount, 0);
  });

  for (final layout in ['carousel', 'xmb']) {
    testWidgets('$layout: the pinned collection shows on Home; A opens it '
        'and B comes back to it', (tester) async {
      final harness = await _setUp(tester, layout: layout);
      final id = _racing();
      await tester.runAsync(() => harness.controller.pinCollectionToHome(id));
      await _settle(tester);
      final slot = 'collection:$id';
      final prefix = layout == 'xmb' ? 'xmb-tile' : 'carousel-tile';
      for (var i = 0; i < 3; i++) {
        if (HomeScreen.homeLayoutPeerStatus.contains('focus=$slot')) {
          break;
        }
        await _press(
          tester,
          layout == 'xmb' ? GamepadButton.dpadDown : GamepadButton.dpadRight,
        );
      }
      expect(HomeScreen.homeLayoutPeerStatus, contains('focus=$slot'));
      expect(HomeScreen.homeLayoutPeerStatus, contains('game=Racing'));
      expect(find.byKey(ValueKey('$prefix-$slot')), findsOneWidget);

      await _a(tester);
      await _settle(tester);
      expect(find.byKey(const Key('folder-interior')), findsOneWidget);
      expect(harness.adapter.launchCount, 0);

      await _press(tester, GamepadButton.b);
      await _settle(tester);
      expect(find.byKey(const Key('folder-interior')), findsNothing);
      expect(HomeScreen.homeLayoutPeerStatus, contains('focus=$slot'));
    });
  }

  for (final slot in [0, 3, 4, 14, 15, 21, 35]) {
    testWidgets('Remove remembers collection cell $slot', (tester) async {
      final harness = await _setUp(tester);
      final id = _racing();
      await tester.runAsync(() => harness.controller.pinCollectionToHome(id));
      if (slot != 3) {
        await tester.runAsync(() => harness.controller.swapHomeSlots(3, slot));
      }
      await _settle(tester);
      await _press(tester, GamepadButton.dpadUp);
      await _a(tester);
      final later = slot >= 15;
      final local = later ? slot - 15 : slot;
      final columns = later ? 7 : 5;
      await _press(tester, later ? GamepadButton.rb : GamepadButton.dpadRight);
      for (var i = 0; i < local % columns; i++) {
        await _press(tester, GamepadButton.dpadRight);
      }
      for (var i = 0; i < local ~/ columns; i++) {
        await _press(tester, GamepadButton.dpadDown);
      }
      expect(_edit, contains('focus=collection:$id'));
      if (local < columns) {
        await _press(tester, GamepadButton.dpadUp);
        await _press(tester, GamepadButton.dpadRight);
        await _a(tester);
        await _settle(tester);
        expect(_edit, contains('focus=bar:remove'));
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
        await tester.tap(find.byKey(const Key('home-edit-remove')));
        await _settle(tester);
      }
      expect(harness.controller.home[slot], isNull);
      expect(_store.byId(id), isNotNull);
      if (local < columns) {
        await _press(tester, GamepadButton.dpadDown);
      }
      expect(_edit, contains('focus=__homedeck_empty_$slot '));
      await _press(tester, GamepadButton.b);
      expect(_edit, startsWith('edit=off '));
      expect(_edit, contains('focus=__homedeck_empty_$slot '));
      expect(harness.adapter.launchCount, 0);
      final saved = await tester.runAsync(
        () => File(harness.paths.libraryFile).readAsString(),
      );
      expect(
        ((jsonDecode(saved!) as Map)['home'] as Map)['slots'],
        isNot(contains('collection:$id')),
      );
    });
  }
  // Deliberately replay saved production callbacks; this is not device/UIA acceptance.
  for (final stale in [false, true]) {
    testWidgets(
      'injected retained accessibility: removed collection delayed focus stale=$stale',
      (tester) async {
        final h = await _setUp(tester);
        final id = _racing();
        await tester.runAsync(() => h.controller.pinCollectionToHome(id));
        await _settle(tester);
        await _press(tester, GamepadButton.dpadUp);
        await _a(tester);
        for (var i = 0; i < 4; i++) {
          await _press(tester, GamepadButton.dpadRight);
        }
        expect(_edit, contains('focus=collection:$id'));
        final semantics = tester.widget<Semantics>(
          find
              .descendant(
                of: find.byKey(ValueKey('tile-collection:$id')),
                matching: find.byWidgetPredicate(
                  (w) =>
                      w is Semantics &&
                      w.properties.onDidGainAccessibilityFocus != null,
                ),
              )
              .first,
        );
        final delayed = semantics.properties.onDidGainAccessibilityFocus!;
        await _press(tester, GamepadButton.dpadUp);
        await _press(tester, GamepadButton.dpadRight);
        await _a(tester);
        expect(_edit, contains('focus=bar:remove'));
        expect(h.controller.home[3], isNull);
        if (stale) {
          delayed();
          await tester.pump();
          await tester.pump();
        }
        final after = _edit;
        await _press(tester, GamepadButton.dpadDown);
        final down = _edit;
        await _press(tester, GamepadButton.b);
        expect(_edit, startsWith('edit=off '));
        expect(h.adapter.launchCount, 0);
        expect(_store.byId(id), isNotNull);
        expect(after, contains('focus=bar:remove'));
        expect(down, contains('focus=__homedeck_empty_3 '));
      },
    );
  }

  testWidgets(
    'fresh collection accessibility focus after game Remove still picks and cancels',
    (tester) async {
      final h = await _setUp(tester);
      final id = _racing();
      await tester.runAsync(() => h.controller.pinCollectionToHome(id));
      await _settle(tester);
      await _press(tester, GamepadButton.dpadUp);
      await _a(tester);
      await _press(tester, GamepadButton.dpadRight);
      await _press(tester, GamepadButton.dpadUp);
      await _press(tester, GamepadButton.dpadRight);
      await _a(tester);
      expect(_edit, contains('focus=bar:remove'));
      final fresh = tester
          .widget<Semantics>(
            find
                .descendant(
                  of: find.byKey(ValueKey('tile-collection:$id')),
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
      await _settle(tester);
      expect(_edit, contains('focus=collection:$id'));
      await _a(tester);
      expect(_edit, contains('picked=collection:$id'));
      await _press(tester, GamepadButton.dpadLeft);
      await _press(tester, GamepadButton.b);
      expect(h.controller.home[3], 'collection:$id');
      expect(h.adapter.launchCount, 0);
    },
  );

  // Inject current callbacks separately from native/device acceptance.
  for (final remembered in [true, false]) {
    testWidgets(
      'fresh focus surface: fresh collection focus remembered=$remembered',
      (t) async {
        final h = await _setUp(t);
        final id = _racing();
        await t.runAsync(() => h.controller.pinCollectionToHome(id));
        await _settle(t);
        await _press(t, GamepadButton.dpadUp);
        await _a(t);
        for (var i = 0; i < (remembered ? 4 : 1); i++) {
          await _press(t, GamepadButton.dpadRight);
        }
        await _press(t, GamepadButton.dpadUp);
        expect(_edit, contains('focus=bar:done'));
        final fresh = t
            .widget<Semantics>(
              find
                  .descendant(
                    of: find.byKey(ValueKey('tile-collection:$id')),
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
        await _settle(t);
        expect(h.adapter.launchCount, 0);
        expect(_edit, contains('focus=collection:$id '));
        await _a(t);
        expect(_edit, contains('picked=collection:$id '));
        await _press(t, GamepadButton.b);
        expect(h.adapter.launchCount, 0);
      },
    );
  }
}
