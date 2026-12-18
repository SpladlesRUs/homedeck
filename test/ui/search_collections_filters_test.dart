import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/collections.dart';
import 'package:homedeck/core/game_detail_info.dart';
import 'package:homedeck/core/gamepad.dart';
import 'package:homedeck/core/models/game_source.dart';
import 'package:homedeck/core/models/tile_kind.dart';
import 'package:homedeck/core/off_thread.dart';
import 'package:homedeck/platform/windows_native_bridge.dart';
import 'package:homedeck/ui/home_screen.dart';
import 'package:homedeck/ui/search_sheet.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../helpers/test_harness.dart';

/// M87. Home: Tile 1–3 (app-1..3, store Other / Standalone). Library
/// only: Moon Kart and Hades (Steam), Moon Racer (Epic), Moon Quest (SNES
/// ROM). Collection "Moon Picks" holds Moon Racer and Moon Kart. The
/// Library groups by console, so Search lists SNES, then Native, then the
/// collection; the chips are All, Steam, Epic, Other / Standalone, SNES.
Future<Harness> _harness(WidgetTester tester) async {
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
  await addSampleAppsForWidgets(tester, harness, count: 3);
  final ids = <String, String>{};
  await tester.runAsync(() async {
    for (final (name, store, console) in [
      ('Moon Kart', Storefront.steam, null),
      ('Hades', Storefront.steam, null),
      ('Moon Racer', Storefront.epic, null),
      ('Moon Quest', null, ConsoleSystem.snes),
    ]) {
      final record = await harness.controller.addRecord(
        displayName: name,
        target: windowsTarget(p.join(harness.directory.path, '$name.exe')),
        store: store,
        console: console,
        kind: console == null ? TileKind.native : TileKind.emulated,
      );
      ids[name] = record.id;
    }
  });
  await pumpHomeDeck(tester, harness);
  await tester.pump();
  await tester.pump();
  final store = harness.controller.collections;
  expect(store.loaded, isTrue);
  final picks = store.create('Moon Picks', gameId: ids['Moon Racer'])!;
  store.add(picks.id, ids['Moon Kart']!);
  await tester.runAsync(() => store.idle);
  await tester.pump();
  return harness;
}

Finder get _sheet => find.byKey(const Key('global-search'));
Finder get _interior => find.byKey(const Key('folder-interior'));
Finder get _pill => find.byKey(const Key('search-filter-pill'));

String get _state => HomeScreen.searchPeerStatus;

Future<void> _gap(WidgetTester tester, [int ms = 120]) =>
    tester.runAsync(() => Future<void>.delayed(Duration(milliseconds: ms)));

Future<void> _pad(
  WidgetTester tester,
  Harness harness,
  GamepadButton button,
) async {
  harness.gamepad.emit(button);
  await tester.pump();
}

/// A past the 220 ms echo guard of the last confirm (keyboard hidden).
Future<void> _a(WidgetTester tester, Harness harness) async {
  await _gap(tester, 250);
  await _pad(tester, harness, GamepadButton.a);
  await tester.pump();
}

Future<void> _typeKeys(WidgetTester tester, String text) async {
  for (final char in text.split('')) {
    final key = char == ' '
        ? LogicalKeyboardKey.space
        : LogicalKeyboardKey(
            LogicalKeyboardKey.keyA.keyId + char.codeUnitAt(0) - 97,
          );
    await tester.sendKeyEvent(key);
    await tester.pump();
  }
  await tester.pump(const Duration(milliseconds: 200));
}

/// Y, then B: Search open with the D-pad on the results.
Future<void> _openSearch(WidgetTester tester, Harness harness) async {
  await _pad(tester, harness, GamepadButton.y);
  expect(_sheet, findsOneWidget);
  await _pad(tester, harness, GamepadButton.b);
  expect(_state, contains(' keyboard=off '));
}

void main() {
  testWidgets('empty collection from Home has no stale launch target; '
      'B restores Search and then the original tile', (tester) async {
    final harness = await _harness(tester);
    await sendArrow(tester, LogicalKeyboardKey.arrowRight);
    final home = [
      for (final id in ['app-1', 'app-2', 'app-3'])
        if (focusOn(tester, ValueKey('tile-$id'))) id,
    ].single;
    harness.controller.collections.create('Vacant');
    await tester.runAsync(() => harness.controller.collections.idle);
    await tester.pump();
    await _openSearch(tester, harness);
    await _typeKeys(tester, 'vacant');
    WindowsNativeBridge.onSearchPeer!('activate');
    await tester.pump();
    await tester.pump();
    expect(_sheet, findsNothing);
    expect(_interior, findsOneWidget);
    expect(harness.adapter.launchCount, 0);

    // Past both confirmation echo guards: this is a deliberate new press.
    await _gap(tester, 600);
    await _pad(tester, harness, GamepadButton.a);
    await _gap(tester);
    await tester.pump();
    expect(harness.adapter.launchCount, 0);
    expect(_interior, findsOneWidget);

    await _pad(tester, harness, GamepadButton.b);
    await tester.pump();
    expect(
      _state,
      'query=vacant results=1 focused=Vacant keyboard=off '
      'recent=1 mode=results',
    );
    expect(_interior, findsNothing);
    await _pad(tester, harness, GamepadButton.b);
    await tester.pump();
    expect(_sheet, findsNothing);
    expect(focusOn(tester, ValueKey('tile-$home')), isTrue);
    expect(harness.adapter.launchCount, 0);
  });

  testWidgets('held Search refreshes collection count and cover after removal '
      'without losing query or focused result', (tester) async {
    final harness = await _harness(tester);
    await _openSearch(tester, harness);
    await _typeKeys(tester, 'picks');
    final collection = harness.controller.collections.collections.single;
    final removed = collection.gameIds.first;
    final remaining = collection.gameIds.last;
    final before = tester
        .widget<GlobalSearchSheet>(find.byType(GlobalSearchSheet))
        .session;
    expect(before.focusedHit?.coverApp?.id, removed);
    final filter = before.filter;
    // Filters exclude collections; the round trip must preserve All.
    expect(filter, isNull);
    WindowsNativeBridge.onSearchPeer!('activate');
    await tester.pump();
    await tester.pump();
    expect(_interior, findsOneWidget);
    harness.controller.collections.remove(collection.id, removed);
    await tester.runAsync(() => harness.controller.collections.idle);
    await tester.pump();
    await _pad(tester, harness, GamepadButton.b);
    await tester.pump();
    final after = tester
        .widget<GlobalSearchSheet>(find.byType(GlobalSearchSheet))
        .session;
    expect(identical(after, before), isTrue);
    expect(after.filter, filter);
    expect(
      _state,
      'query=picks results=1 focused=Moon Picks keyboard=off '
      'recent=1 mode=results',
    );
    expect(find.text('Collection · 1 game'), findsOneWidget);
    expect(find.text('Collection · 2 games'), findsNothing);
    expect(after.focusedHit?.coverApp?.id, remaining);
    final thumb = tester.widget<Image>(
      find.byKey(const Key('search-thumb-__homedeck_folder_moon-picks')),
    );
    final provider = (thumb.image as ResizeImage).imageProvider as FileImage;
    expect(
      provider.file.path,
      harness.controller.iconFile(harness.controller.byId(remaining)!)!.path,
    );
    expect(harness.adapter.launchCount, 0);
    // The existing filter/query interaction still works on the refreshed session.
    WindowsNativeBridge.onSearchPeer!('filter-next');
    await tester.pump();
    expect(
      _state,
      'query=picks results=0 focused= keyboard=off '
      'recent=1 mode=results filter=Steam',
    );
    WindowsNativeBridge.onSearchPeer!('filter-clear');
    await tester.pump();
    expect(after.focusedHit?.collectionId, collection.id);
    expect(after.focusedHit?.coverApp?.id, remaining);
    await _pad(tester, harness, GamepadButton.b);
    await tester.pump();
    expect(_sheet, findsNothing);
    expect(harness.adapter.launchCount, 0);
  });

  testWidgets('a collection is a result: A opens its folder, B brings Search '
      'back with the query and the focused row', (tester) async {
    final harness = await _harness(tester);
    await sendArrow(tester, LogicalKeyboardKey.arrowRight);
    final home = [
      for (final id in ['app-1', 'app-2', 'app-3'])
        if (focusOn(tester, ValueKey('tile-$id'))) id,
    ];
    expect(home, hasLength(1));
    await _openSearch(tester, harness);
    await _typeKeys(tester, 'moon');
    expect(_state, startsWith('query=moon results=4 focused=Moon Quest '));
    final hit = find.byKey(
      const Key('search-hit-__homedeck_folder_moon-picks'),
    );
    expect(hit, findsOneWidget);
    expect(
      find.descendant(of: hit, matching: find.text('Collection')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: hit, matching: find.text('Collection · 2 games')),
      findsOneWidget,
    );
    // Box art through the bounded artImage path (the first game's cover).
    expect(
      find.byKey(const Key('search-thumb-__homedeck_folder_moon-picks')),
      findsOneWidget,
    );
    for (var i = 0; i < 3; i++) {
      await _pad(tester, harness, GamepadButton.dpadDown);
    }
    expect(_state, contains('focused=Moon Picks '));

    final session = tester
        .widget<GlobalSearchSheet>(find.byType(GlobalSearchSheet))
        .session;
    final restoredState = (
      session.query,
      session.filter,
      session.focusedHit?.id,
      session.keyboardVisible,
      session.keyRow,
      session.keyCol,
      session.chipsFocused,
      session.chipIndex,
      session.resultIndex,
    );
    expect(harness.controller.searchHistory.entries, isEmpty);
    expect(session.recent, isEmpty);

    await _a(tester, harness);
    expect(_sheet, findsNothing);
    expect(_state, isEmpty);
    expect(_interior, findsOneWidget);
    expect(find.text('Moon Racer'), findsWidgets);
    expect(harness.controller.searchHistory.entries, ['moon']);

    await _pad(tester, harness, GamepadButton.b);
    await tester.pump();
    expect(_sheet, findsOneWidget);
    final restored = tester
        .widget<GlobalSearchSheet>(find.byType(GlobalSearchSheet))
        .session;
    expect((
      restored.query,
      restored.filter,
      restored.focusedHit?.id,
      restored.keyboardVisible,
      restored.keyRow,
      restored.keyCol,
      restored.chipsFocused,
      restored.chipIndex,
      restored.resultIndex,
    ), restoredState);
    // M80 records the query on collection open. History is independent of
    // exact restoration of query/filter/result and keyboard/chip focus.
    expect(harness.controller.searchHistory.entries, ['moon']);
    expect(restored.recent, ['moon']);
    expect(
      _state,
      'query=moon results=4 focused=Moon Picks keyboard=off recent=1 '
      'mode=results',
    );
    // Search was opened from Home: closing it lands back there, not in the
    // collection.
    await _pad(tester, harness, GamepadButton.b);
    await tester.pump();
    expect(_sheet, findsNothing);
    expect(_interior, findsNothing);
    expect(focusOn(tester, ValueKey('tile-${home.single}')), isTrue);
  });

  testWidgets('collection round trip by the search-result-activate and '
      'library back peers; a tab change drops the held Search', (tester) async {
    final harness = await _harness(tester);
    final peer = WindowsNativeBridge.onSearchPeer!;
    await _openSearch(tester, harness);
    await _typeKeys(tester, 'picks');
    expect(_state, startsWith('query=picks results=1 focused=Moon Picks '));
    peer('activate');
    await tester.pump();
    await tester.pump();
    expect(_interior, findsOneWidget);
    await _pad(tester, harness, GamepadButton.b);
    await tester.pump();
    expect(_state, startsWith('query=picks results=1 focused=Moon Picks '));

    peer('activate');
    await tester.pump();
    await tester.pump();
    expect(_interior, findsOneWidget);
    // LB / RB leave the collection: B there no longer reopens Search.
    await _pad(tester, harness, GamepadButton.rb);
    await _pad(tester, harness, GamepadButton.rb);
    await tester.pump();
    await _pad(tester, harness, GamepadButton.b);
    await tester.pump();
    expect(_sheet, findsNothing);
  });

  testWidgets('LB / RB pick the store filter (header pill); B clears it in '
      'one press; it lasts the session', (tester) async {
    final harness = await _harness(tester);
    final peer = WindowsNativeBridge.onSearchPeer!;
    await _openSearch(tester, harness);
    expect(_pill, findsNothing);
    await _pad(tester, harness, GamepadButton.rb);
    expect(_state, endsWith('mode=results filter=Steam'));
    expect(_state, startsWith('query= results=2 focused=Hades '));
    expect(
      find.descendant(of: _pill, matching: find.text('Steam')),
      findsOneWidget,
    );
    await _pad(tester, harness, GamepadButton.rb);
    expect(_state, endsWith('filter=Epic'));
    expect(_state, startsWith('query= results=1 focused=Moon Racer '));
    await _pad(tester, harness, GamepadButton.rb);
    expect(_state, endsWith('filter=Other / Standalone'));
    await _pad(tester, harness, GamepadButton.rb);
    expect(_state, endsWith('filter=SNES'));
    expect(_state, startsWith('query= results=1 focused=Moon Quest '));
    await _pad(tester, harness, GamepadButton.rb);
    expect(_state, endsWith('mode=results'));
    expect(_pill, findsNothing);
    await _pad(tester, harness, GamepadButton.lb);
    expect(_state, endsWith('filter=SNES'));
    await _pad(tester, harness, GamepadButton.lb);
    await _pad(tester, harness, GamepadButton.lb);
    expect(_state, endsWith('filter=Epic'));

    // Filter + query combine.
    await _typeKeys(tester, 'moon');
    expect(_state, startsWith('query=moon results=1 focused=Moon Racer '));
    await _pad(tester, harness, GamepadButton.lb);
    expect(_state, startsWith('query=moon results=1 focused=Moon Kart '));
    expect(_state, endsWith('filter=Steam'));

    // One B clears the filter; Search stays open on the query.
    await _pad(tester, harness, GamepadButton.b);
    expect(_sheet, findsOneWidget);
    expect(_state, startsWith('query=moon results=4 '));
    expect(_state, endsWith('mode=results'));

    // The peers do the same.
    peer('filter-next');
    await tester.pump();
    expect(_state, endsWith('filter=Steam'));
    peer('filter-previous');
    await tester.pump();
    expect(_state, endsWith('mode=results'));
    peer('filter-previous');
    await tester.pump();
    expect(_state, endsWith('filter=SNES'));
    peer('filter-clear');
    await tester.pump();
    expect(_state, endsWith('mode=results'));

    // Kept for the next Search in this run.
    await _pad(tester, harness, GamepadButton.rb);
    expect(_state, endsWith('filter=Steam'));
    await tester.tap(find.text('Close  ·  B'));
    await tester.pump();
    expect(_sheet, findsNothing);
    await _pad(tester, harness, GamepadButton.y);
    expect(_state, contains('query= results=2 '));
    expect(_state, endsWith('filter=Steam'));
  });

  testWidgets('chip row: D-pad Up from the first row, Left / Right, A picks, '
      'X clears, Down returns; taps on chips and the pill', (tester) async {
    final harness = await _harness(tester);
    await _openSearch(tester, harness);
    expect(find.byKey(const Key('search-chips')), findsOneWidget);
    expect(find.byKey(const Key('search-chip-0')), findsOneWidget);
    await _pad(tester, harness, GamepadButton.dpadDown);
    await _pad(tester, harness, GamepadButton.dpadUp);
    expect(_state, endsWith('mode=results'));
    await _pad(tester, harness, GamepadButton.dpadUp);
    expect(_state, endsWith('mode=results chip=All'));
    await _pad(tester, harness, GamepadButton.dpadRight);
    await _pad(tester, harness, GamepadButton.dpadRight);
    expect(_state, endsWith('chip=Epic'));
    await _a(tester, harness);
    expect(_state, endsWith('filter=Epic chip=Epic'));
    expect(_state, startsWith('query= results=1 focused=Moon Racer '));
    // X on the chips clears the filter.
    await _pad(tester, harness, GamepadButton.x);
    expect(_state, endsWith('mode=results chip=All'));
    for (var i = 0; i < 4; i++) {
      await _pad(tester, harness, GamepadButton.dpadRight);
    }
    expect(_state, endsWith('chip=SNES'));
    await _pad(tester, harness, GamepadButton.dpadRight);
    expect(_state, endsWith('chip=SNES'));
    await _a(tester, harness);
    expect(_state, startsWith('query= results=1 focused=Moon Quest '));
    // Down goes back to the results; B there clears the filter.
    await _pad(tester, harness, GamepadButton.dpadDown);
    expect(_state, endsWith('filter=SNES'));
    // B on the chips only leaves them.
    await _pad(tester, harness, GamepadButton.dpadUp);
    await _pad(tester, harness, GamepadButton.b);
    expect(_state, endsWith('filter=SNES'));

    await tester.tap(find.byKey(const Key('search-chip-1')));
    await tester.pump();
    expect(_state, endsWith('filter=Steam'));
    await tester.tap(_pill);
    await tester.pump();
    expect(_state, endsWith('mode=results'));
    expect(_sheet, findsOneWidget);

    // Y takes the D-pad to the keyboard; Up there never reaches the chips.
    await _pad(tester, harness, GamepadButton.dpadUp);
    expect(_state, endsWith('chip=All'));
    await _pad(tester, harness, GamepadButton.y);
    expect(_state, contains('keyboard=on'));
    expect(_state, isNot(contains('chip=')));
  });

  testWidgets('empty query + filter lists that store instead of the recent '
      'searches; with no filter the recent list is back', (tester) async {
    final harness = await _harness(tester);
    harness.controller.searchHistory
      ..record('hades')
      ..record('kart');
    await _openSearch(tester, harness);
    expect(_state, endsWith('recent=2 mode=recent'));
    expect(find.byKey(const Key('search-recent-heading')), findsOneWidget);
    await _pad(tester, harness, GamepadButton.rb);
    expect(
      _state,
      'query= results=2 focused=Hades keyboard=off recent=2 '
      'mode=results filter=Steam',
    );
    expect(find.byKey(const Key('search-recent-heading')), findsNothing);
    expect(find.byKey(const Key('search-hit-${'folder-steam'}')), findsNothing);
    expect(find.text('Search Steam'), findsOneWidget);
    await _pad(tester, harness, GamepadButton.b);
    expect(_state, endsWith('recent=2 mode=recent'));
    // Physical typing still works with a filter on.
    await _pad(tester, harness, GamepadButton.rb);
    await _typeKeys(tester, 'kart');
    expect(_state, startsWith('query=kart results=1 focused=Moon Kart '));
  });
}
