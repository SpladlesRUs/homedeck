import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/collections.dart';
import 'package:homedeck/core/game_detail_info.dart';
import 'package:homedeck/core/gamepad.dart';
import 'package:homedeck/core/off_thread.dart';
import 'package:homedeck/platform/windows_native_bridge.dart';
import 'package:homedeck/ui/home_screen.dart';
import 'package:homedeck/ui/tile_menu.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../helpers/test_harness.dart';

DateTime _confirmationTime = DateTime(2026);

void _setView(WidgetTester tester) {
  _confirmationTime = DateTime(2026);
  HomeScreen.confirmationClock = () => _confirmationTime;
  addTearDown(() => HomeScreen.confirmationClock = DateTime.now);
  tester.view.physicalSize = const Size(1280, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  GameDetailInfoLoader.defaultOffThread = runInline;
  addTearDown(() => GameDetailInfoLoader.defaultOffThread = runInIsolate);
}

/// [count] Library games (app-1 …) and a collections file in the harness.
Future<Harness> _library(WidgetTester tester, int count) async {
  final harness = await createHarnessForWidgets(
    tester,
    collections: (paths) => CollectionsStore(path: paths.collectionsFile),
  );
  await tester.runAsync(() async {
    for (var i = 1; i <= count; i++) {
      final name = 'Game ${i.toString().padLeft(2, '0')}';
      await harness.controller.addRecord(
        displayName: name,
        target: windowsTarget(p.join(harness.directory.path, '$name.exe')),
      );
    }
  });
  return harness;
}

Future<void> _pump(WidgetTester tester, Harness harness) async {
  await pumpHomeDeck(tester, harness);
  await tester.pump();
  await tester.pump();
  expect(harness.controller.collections.loaded, isTrue);
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.runAsync(() => Future<void>.delayed(Duration.zero));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

/// Steps past the 450 ms copy guard of the press that opened a sheet.
Future<void> _afterConfirm(WidgetTester tester) async {
  _confirmationTime = _confirmationTime.add(const Duration(milliseconds: 500));
  await tester.pump();
}

Future<void> _press(
  Harness harness,
  WidgetTester tester,
  GamepadButton b,
) async {
  harness.gamepad.emit(b);
  await tester.pump();
  await tester.pump();
}

Future<void> _openLibrary(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('tab-allApps')));
  await tester.pump();
  await tester.pump();
}

CollectionsStore _store(Harness harness) => harness.controller.collections;

List<String> _names(Harness harness) => [
  for (final c in _store(harness).collections) c.name,
];

Finder get _picker => find.byKey(const Key('collection-picker'));
Finder get _nameSheet => find.byKey(const Key('collection-name-sheet'));
Finder get _deleteConfirm => find.byKey(const Key('collection-delete-confirm'));
Finder get _removeConfirm => find.byKey(const Key('collection-remove-confirm'));
Finder get _options => find.byKey(const Key('collection-options'));
Finder get _detailPage => find.byKey(const Key('game-detail-page'));
Finder get _interior => find.byKey(const Key('folder-interior'));

/// One Enter as the Windows runner can deliver it: the consumed confirm,
/// the Flutter key and a second confirm.
Future<void> _enterThreeTimes(
  WidgetTester tester, {
  bool slowDelivery = false,
}) async {
  await WindowsNativeBridge.onConfirmFocused!();
  if (slowDelivery) {
    // A slow Windows frame must not advance the simulated input clock:
    // these are still copies of one press inside the 450 ms guard.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 500)),
    );
  }
  await tester.sendKeyEvent(LogicalKeyboardKey.enter);
  await WindowsNativeBridge.onConfirmFocused!();
  await tester.pump();
  await tester.pump();
}

void main() {
  setUp(() {
    HomeScreen.collectionsPeerStatus = '';
    HomeScreen.tileMenuPeerStatus = '';
  });

  testWidgets('detail page → Add to collection → New collection: A on Done '
      'creates "Collection 1" with the game, shown as a Library folder after '
      'the store folders', (tester) async {
    _setView(tester);
    final harness = await _library(tester, 3);
    await _pump(tester, harness);
    await _openLibrary(tester);
    expect(
      HomeScreen.collectionsPeerStatus,
      'count=0 names= focused="" items=0 ui=none',
    );
    await tester.tap(find.byKey(const Key('folder-native')));
    await tester.pump();
    expect(focusOn(tester, const ValueKey('tile-app-1')), isTrue);

    await _press(harness, tester, GamepadButton.back);
    expect(_detailPage, findsOneWidget);
    await _press(harness, tester, GamepadButton.dpadRight);
    await _press(harness, tester, GamepadButton.dpadRight);
    await _press(harness, tester, GamepadButton.a);
    expect(_picker, findsOneWidget);
    expect(HomeScreen.collectionsPeerStatus, endsWith('ui=picker row=new'));

    await _afterConfirm(tester);
    await _press(harness, tester, GamepadButton.a);
    expect(_picker, findsNothing);
    expect(_nameSheet, findsOneWidget);
    expect(
      HomeScreen.collectionsPeerStatus,
      endsWith('ui=name key=done text=""'),
    );
    expect(find.text('Collection 1'), findsOneWidget);

    await _afterConfirm(tester);
    await _press(harness, tester, GamepadButton.a);
    expect(_nameSheet, findsNothing);
    expect(_names(harness), ['Collection 1']);
    expect(_store(harness).collections.single.gameIds, ['app-1']);
    // Back on the detail page it came from.
    expect(_detailPage, findsOneWidget);

    await _press(harness, tester, GamepadButton.b);
    await _press(harness, tester, GamepadButton.b);
    expect(_interior, findsNothing);
    expect(find.byKey(const Key('folder-collection-1')), findsOneWidget);
    expect(find.byKey(const Key('folder-collection-badge')), findsOneWidget);
    final nativeX = tester
        .getTopLeft(find.byKey(const Key('folder-native')))
        .dx;
    final collectionX = tester
        .getTopLeft(find.byKey(const Key('folder-collection-1')))
        .dx;
    expect(collectionX, greaterThan(nativeX));

    // The file is written off the UI thread, atomically.
    await tester.pump();
    final saved = jsonDecode(
      File(harness.paths.collectionsFile).readAsStringSync(),
    ) as Map;
    expect(saved['version'], 1);
    expect((saved['collections'] as List).single, {
      'id': 'c1',
      'name': 'Collection 1',
      'games': ['app-1'],
    });
  });

  testWidgets('menu New collection: typed name, Start saves, focus lands on '
      'the new folder; it survives a relaunch', (tester) async {
    _setView(tester);
    final harness = await _library(tester, 2);
    await _pump(tester, harness);
    await _openLibrary(tester);

    await _press(harness, tester, GamepadButton.start);
    await tester.tap(find.byKey(const Key('menu-new-collection')));
    await tester.pump();
    expect(find.byKey(const Key('tile-menu')), findsNothing);
    expect(_nameSheet, findsOneWidget);

    // Bare letters type (X must not switch the Library grouping).
    for (final key in [
      LogicalKeyboardKey.keyR,
      LogicalKeyboardKey.keyP,
      LogicalKeyboardKey.keyX,
    ]) {
      await tester.sendKeyEvent(key);
    }
    await tester.pump();
    // X on the controller deletes, Y types a space.
    await _press(harness, tester, GamepadButton.x);
    WindowsNativeBridge.onSearchChar!('g');
    await _press(harness, tester, GamepadButton.y);
    WindowsNativeBridge.onSearchChar!('s');
    await tester.pump();
    expect(HomeScreen.collectionsPeerStatus, endsWith('text="Rpg S"'));

    await _press(harness, tester, GamepadButton.start);
    expect(_nameSheet, findsNothing);
    expect(_names(harness), ['Rpg S']);
    expect(focusOn(tester, const Key('folder-rpg-s')), isTrue);
    expect(
      HomeScreen.collectionsPeerStatus,
      contains('focused="Rpg S" items=0'),
    );

    // Relaunch: a fresh store reads the same file.
    await tester.pump();
    final again = CollectionsStore(path: harness.paths.collectionsFile)
      ..active = true;
    await tester.pump();
    await tester.pump();
    expect([for (final c in again.collections) c.name], ['Rpg S']);
  });

  testWidgets('inside a collection: A launches once, - opens details, B '
      'returns to the same tile, Delete asks once and takes the game out', (
    tester,
  ) async {
    _setView(tester);
    final harness = await _library(tester, 3);
    await _pump(tester, harness);
    final racing = _store(harness).create('Racing', gameId: 'app-2')!;
    _store(harness).add(racing.id, 'app-3');
    await _openLibrary(tester);
    await _press(harness, tester, GamepadButton.dpadRight);
    expect(focusOn(tester, const Key('folder-racing')), isTrue);
    expect(
      HomeScreen.collectionsPeerStatus,
      'count=1 names="Racing" focused="Racing" items=2 ui=none',
    );

    await _press(harness, tester, GamepadButton.a);
    expect(_interior, findsOneWidget);
    expect(focusOn(tester, const ValueKey('tile-app-2')), isTrue);
    await _press(harness, tester, GamepadButton.dpadRight);
    expect(focusOn(tester, const ValueKey('tile-app-3')), isTrue);

    await _afterConfirm(tester);
    await _press(harness, tester, GamepadButton.a);
    await _settle(tester);
    expect(harness.adapter.launchCount, 1);
    expect(harness.adapter.launched.single.value, endsWith('Game 03.exe'));

    await _press(harness, tester, GamepadButton.back);
    expect(_detailPage, findsOneWidget);
    await _press(harness, tester, GamepadButton.b);
    expect(_detailPage, findsNothing);
    expect(focusOn(tester, const ValueKey('tile-app-3')), isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pump();
    await tester.pump();
    // The collection confirm, not the Library remove one.
    expect(find.byKey(const Key('remove-confirm')), findsNothing);
    expect(_removeConfirm, findsOneWidget);
    expect(
      HomeScreen.collectionsPeerStatus,
      endsWith('ui=remove from="Racing" game="Game 03"'),
    );
    // B keeps it.
    await _press(harness, tester, GamepadButton.b);
    expect(_removeConfirm, findsNothing);
    expect(_store(harness).byId(racing.id)!.gameIds, ['app-2', 'app-3']);
    expect(focusOn(tester, const ValueKey('tile-app-3')), isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pump();
    await tester.pump();
    await _afterConfirm(tester);
    await _enterThreeTimes(tester);
    await _afterConfirm(tester);
    expect(_removeConfirm, findsNothing);
    expect(_store(harness).byId(racing.id)!.gameIds, ['app-2']);
    expect(harness.controller.byId('app-3'), isNotNull);
    expect(focusOn(tester, const ValueKey('tile-app-2')), isTrue);
    expect(harness.adapter.launchCount, 1);

    await _press(harness, tester, GamepadButton.b);
    expect(_interior, findsNothing);
    expect(focusOn(tester, const Key('folder-racing')), isTrue);
  });

  testWidgets('- on a collection folder: Rename on the keyboard keeps the '
      'folder focused under its new name', (tester) async {
    _setView(tester);
    final harness = await _library(tester, 2);
    await _pump(tester, harness);
    _store(harness).create('Racing', gameId: 'app-1');
    await _openLibrary(tester);
    await _press(harness, tester, GamepadButton.dpadRight);

    await _press(harness, tester, GamepadButton.back);
    expect(_options, findsOneWidget);
    expect(HomeScreen.collectionsPeerStatus, endsWith('ui=options row=rename'));
    await _afterConfirm(tester);
    await _press(harness, tester, GamepadButton.a);
    expect(_nameSheet, findsOneWidget);
    expect(HomeScreen.collectionsPeerStatus, endsWith('text="Racing"'));

    for (var i = 0; i < 'Racing'.length; i++) {
      await _press(harness, tester, GamepadButton.x);
    }
    for (final ch in 'kart'.split('')) {
      WindowsNativeBridge.onSearchChar!(ch);
    }
    await tester.pump();
    await _press(harness, tester, GamepadButton.start);
    expect(_names(harness), ['Kart']);
    await tester.pump();
    expect(find.byKey(const Key('folder-kart')), findsOneWidget);
    expect(focusOn(tester, const Key('folder-kart')), isTrue);
    expect(
      HomeScreen.collectionsPeerStatus,
      'count=1 names="Kart" focused="Kart" items=1 ui=none',
    );
  });

  testWidgets('Delete collection: one Enter delivered three times deletes '
      'once and does not open the next folder', (tester) async {
    _setView(tester);
    final harness = await _library(tester, 2);
    await _pump(tester, harness);
    _store(harness).create('Racing', gameId: 'app-1');
    _store(harness).create('Puzzle', gameId: 'app-2');
    await _openLibrary(tester);
    await _press(harness, tester, GamepadButton.dpadRight);
    expect(focusOn(tester, const Key('folder-racing')), isTrue);

    await _press(harness, tester, GamepadButton.back);
    // M86: Rename, Pin to Home, Delete (Reorder needs two games); the
    // last Down stops on Delete.
    for (var i = 0; i < 3; i++) {
      await _press(harness, tester, GamepadButton.dpadDown);
    }
    expect(HomeScreen.collectionsPeerStatus, endsWith('ui=options row=delete'));
    await _afterConfirm(tester);
    await _enterThreeTimes(tester, slowDelivery: true);
    expect(_options, findsNothing);
    expect(_deleteConfirm, findsOneWidget);
    expect(_names(harness), ['Racing', 'Puzzle']);
    expect(
      HomeScreen.collectionsPeerStatus,
      endsWith('ui=delete name="Racing"'),
    );

    await _afterConfirm(tester);
    await _enterThreeTimes(tester);
    await _afterConfirm(tester);
    expect(_deleteConfirm, findsNothing);
    expect(_names(harness), ['Puzzle']);
    expect(_interior, findsNothing);
    expect(focusOn(tester, const Key('folder-puzzle')), isTrue);
    expect(harness.adapter.launchCount, 0);
    // The games stay in the Library.
    expect(harness.controller.byId('app-1'), isNotNull);
  });

  testWidgets('picker: a collection takes the game once per Enter, a checked '
      'one asks before taking it out; B closes it', (tester) async {
    _setView(tester);
    final harness = await _library(tester, 2);
    await _pump(tester, harness);
    final racing = _store(harness).create('Racing')!;
    await _openLibrary(tester);
    await tester.tap(find.byKey(const Key('folder-native')));
    await tester.pump();

    await _press(harness, tester, GamepadButton.back);
    await _press(harness, tester, GamepadButton.dpadRight);
    await _press(harness, tester, GamepadButton.dpadRight);
    await _press(harness, tester, GamepadButton.a);
    expect(_picker, findsOneWidget);
    await _press(harness, tester, GamepadButton.dpadDown);
    expect(
      HomeScreen.collectionsPeerStatus,
      endsWith('ui=picker row="Racing"'),
    );

    await _afterConfirm(tester);
    await _enterThreeTimes(tester);
    expect(_picker, findsNothing);
    expect(_store(harness).byId(racing.id)!.gameIds, ['app-1']);
    // The detail page's selected action was not run again.
    expect(_detailPage, findsOneWidget);

    await _afterConfirm(tester);
    await _press(harness, tester, GamepadButton.a);
    expect(_picker, findsOneWidget);
    expect(find.byKey(const Key('collection-pick-1-checked')), findsOneWidget);
    await _press(harness, tester, GamepadButton.b);
    expect(_picker, findsNothing);
    expect(_detailPage, findsOneWidget);
    expect(_store(harness).byId(racing.id)!.gameIds, ['app-1']);

    await _afterConfirm(tester);
    await _press(harness, tester, GamepadButton.a);
    await _press(harness, tester, GamepadButton.dpadDown);
    await _afterConfirm(tester);
    await _press(harness, tester, GamepadButton.a);
    expect(_picker, findsNothing);
    expect(_removeConfirm, findsOneWidget);
    expect(_store(harness).byId(racing.id)!.gameIds, ['app-1']);
    await _afterConfirm(tester);
    await _enterThreeTimes(tester);
    expect(_removeConfirm, findsNothing);
    expect(_store(harness).byId(racing.id)!.gameIds, isEmpty);
    expect(_detailPage, findsOneWidget);
  });

  testWidgets('tile menu on the D-pad: A does nothing until a row is '
      'focused, Up / Down walk rows, one Enter delivered three times opens '
      'Add to collection once, B closes', (tester) async {
    _setView(tester);
    final harness = await _library(tester, 2);
    await _pump(tester, harness);
    _store(harness).create('Racing');
    await _openLibrary(tester);
    await tester.tap(find.byKey(const Key('folder-native')));
    await tester.pump();
    expect(focusOn(tester, const ValueKey('tile-app-1')), isTrue);

    await _press(harness, tester, GamepadButton.start);
    await tester.pump(const Duration(milliseconds: 60));
    final menu = find.byKey(const Key('tile-menu'));
    expect(menu, findsOneWidget);
    final rows = tester.widget<TileMenu>(find.byType(TileMenu)).entries;
    final ids = [for (final row in rows) row.id];
    expect(
      HomeScreen.tileMenuPeerStatus,
      'row=none index=-1 rows=${ids.length}',
    );

    // A on a fresh open: nothing (the same rule as Settings).
    await _enterThreeTimes(tester);
    expect(menu, findsOneWidget);
    expect(HomeScreen.tileMenuPeerStatus, startsWith('row=none '));
    // Past the 220 ms repeat guard: the next Enter is a new press.
    await _afterConfirm(tester);

    await _press(harness, tester, GamepadButton.dpadDown);
    expect(HomeScreen.tileMenuPeerStatus, startsWith('row=${ids.first} '));
    await _press(harness, tester, GamepadButton.dpadUp);
    expect(HomeScreen.tileMenuPeerStatus, startsWith('row=${ids.first} '));
    final target = ids.indexOf('menu-add-to-collection');
    expect(target, greaterThan(0));
    for (var i = 0; i < target; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
    }
    expect(
      HomeScreen.tileMenuPeerStatus,
      'row=menu-add-to-collection index=$target rows=${ids.length}',
    );

    await _enterThreeTimes(tester);
    expect(menu, findsNothing);
    expect(HomeScreen.tileMenuPeerStatus, isEmpty);
    expect(_picker, findsOneWidget);
    // The late copies did not pick New collection.
    expect(_nameSheet, findsNothing);
    expect(HomeScreen.collectionsPeerStatus, endsWith('ui=picker row=new'));
    await _press(harness, tester, GamepadButton.dpadDown);
    await _afterConfirm(tester);
    await _press(harness, tester, GamepadButton.a);
    expect(_store(harness).collections.single.gameIds, ['app-1']);
    expect(harness.adapter.launchCount, 0);

    // From none, Up is the last row; B closes the menu.
    await _press(harness, tester, GamepadButton.start);
    await tester.pump(const Duration(milliseconds: 60));
    await _press(harness, tester, GamepadButton.dpadUp);
    expect(HomeScreen.tileMenuPeerStatus, startsWith('row=settings-exit '));
    await _press(harness, tester, GamepadButton.b);
    expect(menu, findsNothing);
    expect(focusOn(tester, const ValueKey('tile-app-1')), isTrue);
  });

  for (final path in ['flutter-key', 'runner-confirm']) {
    testWidgets('tile menu row runs on one Enter with no focused FocusNode '
        '(Ally @ 8285bcb), via $path', (tester) async {
      _setView(tester);
      final harness = await _library(tester, 2);
      await _pump(tester, harness);
      _store(harness).create('Racing');
      await _openLibrary(tester);
      await tester.tap(find.byKey(const Key('folder-native')));
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.equal);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.byKey(const Key('tile-menu')), findsOneWidget);
      final ids = [
        for (final row
            in tester.widget<TileMenu>(find.byType(TileMenu)).entries)
          row.id,
      ];
      // One row per action: no duplicates, whatever the library holds.
      expect(ids.toSet(), hasLength(ids.length));
      // The Ally lost the Shortcuts' focused node here.
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      final target = ids.indexOf('menu-add-to-collection');
      for (var i = 0; i <= target; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
      }
      expect(
        HomeScreen.tileMenuPeerStatus,
        startsWith('row=menu-add-to-collection '),
      );
      await _afterConfirm(tester);
      switch (path) {
        case 'flutter-key':
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        default:
          // The runner consumes Enter while `tile-menu-state` shows and
          // posts one confirm (the Ally path).
          await WindowsNativeBridge.onConfirmFocused!();
      }
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsNothing);
      expect(_picker, findsOneWidget);
      expect(_nameSheet, findsNothing);
      expect(harness.adapter.launchCount, 0);
    });
  }

  testWidgets('an empty collection shows the hint on screen; it goes once a '
      'game is added', (tester) async {
    _setView(tester);
    final harness = await _library(tester, 2);
    await _pump(tester, harness);
    _store(harness).create('Racing');
    await _openLibrary(tester);
    await tester.tap(find.byKey(const Key('folder-racing')));
    await tester.pump();
    await tester.pump();
    expect(_interior, findsOneWidget);
    final hint = find.byKey(const Key('collection-empty'));
    expect(hint, findsOneWidget);
    expect(
      tester.widget<Text>(hint).data,
      'No games yet. On any game, Start (or −) → Add to collection.',
    );
    // Laid out inside the window, not clipped away.
    final box = tester.getRect(hint);
    expect(box.width, greaterThan(0));
    expect(box.height, greaterThan(0));
    expect(const Rect.fromLTWH(0, 0, 1280, 800).contains(box.center), isTrue);

    _store(harness).add(_store(harness).collections.single.id, 'app-1');
    await _settle(tester);
    expect(hint, findsNothing);
    expect(find.byKey(const ValueKey('tile-app-1')), findsOneWidget);
  });

  testWidgets('collection peers hide under Settings and the tile menu, and '
      'stay on the detail page', (tester) async {
    _setView(tester);
    final harness = await _library(tester, 2);
    await _pump(tester, harness);
    _store(harness).create('Racing');
    await _openLibrary(tester);
    await tester.tap(find.byKey(const Key('folder-native')));
    await tester.pump();
    await tester.pump();
    expect(HomeScreen.collectionsPeerStatus, startsWith('count=1 '));

    await _press(harness, tester, GamepadButton.start);
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.byKey(const Key('tile-menu')), findsOneWidget);
    expect(HomeScreen.collectionsPeerStatus, isEmpty);
    await tester.ensureVisible(find.byKey(const Key('menu-settings')));
    await tester.tap(find.byKey(const Key('menu-settings')));
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const Key('tile-menu')), findsNothing);
    expect(HomeScreen.collectionsPeerStatus, isEmpty);

    await _press(harness, tester, GamepadButton.b);
    await tester.pump();
    expect(HomeScreen.collectionsPeerStatus, startsWith('count=1 '));

    await _press(harness, tester, GamepadButton.back);
    expect(_detailPage, findsOneWidget);
    expect(HomeScreen.collectionsPeerStatus, startsWith('count=1 '));
  });

  testWidgets('collection peers: add / new / confirm / remove drive the '
      'same paths', (tester) async {
    _setView(tester);
    final harness = await _library(tester, 2);
    await _pump(tester, harness);
    await _openLibrary(tester);
    await tester.tap(find.byKey(const Key('folder-native')));
    await tester.pump();

    final peer = WindowsNativeBridge.onCollectionsPeer!;
    peer('add');
    await tester.pump();
    expect(_picker, findsOneWidget);
    peer('new');
    await tester.pump();
    expect(_nameSheet, findsOneWidget);
    WindowsNativeBridge.onSearchChar!('a');
    peer('confirm');
    await tester.pump();
    expect(_names(harness), ['A']);
    expect(_store(harness).collections.single.gameIds, ['app-1']);

    peer('new');
    await tester.pump();
    peer('confirm');
    await tester.pump();
    expect(_names(harness), ['A', 'Collection 1']);
    expect(_store(harness).collections.last.gameIds, isEmpty);
    peer('cancel');
    await tester.pump();
  });

  testWidgets('games removed from the Library drop out of collections', (
    tester,
  ) async {
    _setView(tester);
    final harness = await _library(tester, 3);
    await _pump(tester, harness);
    final racing = _store(harness).create('Racing', gameId: 'app-1')!;
    _store(harness).add(racing.id, 'app-2');
    await tester.runAsync(() => harness.controller.remove('app-1'));
    await tester.pump();
    expect(_store(harness).byId(racing.id)!.gameIds, ['app-2']);
    expect(
      harness.controller.collectionSections().single.apps.map((a) => a.id),
      ['app-2'],
    );
  });
}
