import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/collections.dart';
import 'package:homedeck/core/home_layouts.dart';
import 'package:homedeck/core/library_groups.dart';
import 'package:homedeck/core/models/app_record.dart';
import 'package:homedeck/core/models/home_deck_state.dart';
import 'package:homedeck/core/models/home_layout.dart';
import 'package:path/path.dart' as p;

/// M86: the Home slot format (game ids plus `collection:<id>` slots) and
/// the order of games inside a collection.
void main() {
  group('Home slot format', () {
    test('a pre-M86 profile loads unchanged and saves byte for byte', () {
      const raw =
          '{"version":1,"apps":[],"layout":{"orderedIds":["a","b"]},'
          '"home":{"slots":["a",null,"b"],"extraPages":1}}';
      final json = jsonDecode(raw) as Map<String, Object?>;
      final state = HomeDeckState.fromJson(json);
      expect(state.home.slots, ['a', null, 'b']);
      expect(state.home.extraPages, 1);
      expect(state.home.slots.any(isCollectionSlotId), isFalse);
      expect(jsonEncode(state.home.toJson()), jsonEncode(json['home']));
    });

    test('a legacy packed layout (no home key) still becomes Home', () {
      final state = HomeDeckState.fromJson({
        'layout': {
          'orderedIds': ['x', 'y'],
        },
      });
      expect(state.home.slots, ['x', 'y']);
    });

    test('a collection slot round-trips as "collection:<id>"', () {
      final home = const HomeLayout(slots: ['a'])
          .pinning(collectionSlotId('c3'), at: 2);
      expect(home.slots, ['a', null, 'collection:c3']);
      final json = jsonDecode(jsonEncode(home.toJson()));
      expect(json, {
        'slots': ['a', null, 'collection:c3'],
      });
      final back = HomeLayout.fromJson(Map<String, Object?>.from(json as Map));
      expect(back, home);
      expect(collectionIdOfSlot(back[2]), 'c3');
      expect(collectionIdOfSlot(back[0]), isNull);
    });

    test('a {"collection": id} entry reads as a collection slot; a bare '
        '"collection:" reads empty', () {
      final home = HomeLayout.fromJson({
        'slots': [
          {'collection': 'c7'},
          'collection:',
          'game-1',
          null,
        ],
      });
      expect(home.slots, ['collection:c7', null, 'game-1', null]);
    });

    test('collection slots move, swap and unpin like game slots', () {
      final slot = collectionSlotId('c1');
      var home = const HomeLayout(slots: ['a', 'b']).pinning(slot);
      expect(home.indexOf(slot), 2);
      home = home.swapping(2, 0);
      expect(home.slots, [slot, 'b', 'a']);
      home = home.unpinning(slot);
      expect(home.slots, [null, 'b', 'a']);
      expect(home.contains(slot), isFalse);
    });
  });

  group('Collection order', () {
    test('movedInCollection moves among the shown games', () {
      const order = ['a', 'b', 'c', 'd'];
      expect(movedInCollection(order, order, 'a', 1), ['b', 'a', 'c', 'd']);
      expect(movedInCollection(order, order, 'd', 0), ['d', 'a', 'b', 'c']);
      // Clamped to the ends; unchanged at the same place or for a game
      // that is not shown.
      expect(movedInCollection(order, order, 'b', 99), ['a', 'c', 'd', 'b']);
      expect(movedInCollection(order, order, 'b', 1), order);
      expect(movedInCollection(order, order, 'zz', 0), order);
    });

    test('games that are not shown (hidden / removed) keep their place', () {
      const order = ['a', 'h1', 'b', 'c', 'h2'];
      const shown = ['a', 'b', 'c'];
      expect(movedInCollection(order, shown, 'c', 0), [
        'c',
        'h1',
        'a',
        'b',
        'h2',
      ]);
      expect(movedInCollection(order, shown, 'a', 2), [
        'b',
        'h1',
        'c',
        'a',
        'h2',
      ]);
    });

    test('reorder persists a new order and ignores anything that is not '
        'the same games', () async {
      final dir = Directory.systemTemp.createTempSync('homedeck_m86_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = p.join(dir.path, 'collections.json');
      final store = CollectionsStore(path: file)..active = true;
      await Future<void>.delayed(Duration.zero);
      await store.idle;
      final c = store.create('Racing', gameId: 'a')!;
      store
        ..add(c.id, 'b')
        ..add(c.id, 'c');
      expect(store.reorder(c.id, ['c', 'a', 'b']), isTrue);
      expect(store.reorder(c.id, ['c', 'a', 'b']), isFalse);
      expect(store.reorder(c.id, ['a', 'b']), isFalse);
      expect(store.reorder(c.id, ['a', 'b', 'x']), isFalse);
      expect(store.reorder(c.id, ['a', 'a', 'b']), isFalse);
      expect(store.reorder('nope', ['a']), isFalse);
      await store.idle;

      final reread = CollectionsStore(path: file)..active = true;
      await Future<void>.delayed(Duration.zero);
      await reread.idle;
      expect(reread.byId(c.id)!.gameIds, ['c', 'a', 'b']);
    });
  });

  test('collection-home-state lists collection slots, focus, reorder and '
      'the shown order', () {
    expect(
      collectionHomeStatus(
        slots: ['g1', null, 'collection:c1', 'collection:c4'],
        focusId: 'c1',
        where: 'home',
        pinned: true,
        order: ['Alpha', 'Bravo'],
        last: 'pin',
      ),
      'pins=2 slots=2:c1,3:c4 focus=c1 where=home pinned=yes reorder=off '
      'last=pin order="Alpha"|"Bravo"',
    );
    expect(
      collectionHomeStatus(
        slots: const [],
        focusId: 'c2',
        where: 'folder',
        pinned: false,
        movingIndex: 2,
        order: ['A', 'B', 'C'],
        last: 'reorder_move',
      ),
      'pins=0 slots= focus=c2 where=folder pinned=no reorder=2/3 '
      'last=reorder_move order="A"|"B"|"C"',
    );
    expect(
      collectionHomeStatus(slots: const []),
      'pins=0 slots= focus=none where=none pinned=- reorder=off last=none '
      'order=',
    );
  });

  test('the XMB Home column takes collections in slot order', () {
    const game = AppRecord(
      id: 'g1',
      displayName: 'Alpha',
      iconRef: 'x',
      position: 0,
    );
    const section = LibrarySection(
      title: 'Racing',
      apps: [game],
      collectionId: 'c1',
    );
    final categories = buildXmbCategories(
      pins: const [],
      recents: const [game],
      sections: const [],
      homePins: const [HomePin.collection(section), HomePin.game(game)],
    );
    final home = categories.first;
    expect(home.id, 'home');
    expect([for (final i in home.items) i.id], ['collection:c1', 'g1']);
    expect(home.items.first.kind, XmbItemKind.collection);
    expect(home.items.first.title, 'Racing');
    // Recents is games only.
    expect([for (final i in categories[1].items) i.id], ['g1']);
    expect(categories.last.id, 'settings');
  });
}
