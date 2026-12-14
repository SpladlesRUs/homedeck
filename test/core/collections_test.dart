import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/collection_name_entry.dart';
import 'package:homedeck/core/collections.dart';
import 'package:homedeck/core/global_search.dart';
import 'package:homedeck/core/library_groups.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

Future<CollectionsStore> _loaded({
  String? path,
  Set<String> Function()? libraryIds,
}) async {
  final store = CollectionsStore(path: path, libraryIds: libraryIds)
    ..active = true;
  await Future<void>.delayed(Duration.zero);
  await store.idle;
  expect(store.loaded, isTrue);
  return store;
}

void main() {
  late Directory dir;
  late String file;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('homedeck_collections_');
    file = p.join(dir.path, 'collections.json');
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('nothing is read or written while inactive; edits wait for the '
      'first read', () async {
    File(file).writeAsStringSync(
      jsonEncode({
        'version': 1,
        'collections': [
          {
            'id': 'c4',
            'name': 'RPGs',
            'games': ['a', 'b'],
          },
        ],
      }),
    );
    final store = CollectionsStore(path: file);
    expect(store.loaded, isFalse);
    expect(store.create('Early'), isNull);
    await Future<void>.delayed(Duration.zero);
    expect(store.collections, isEmpty);

    store.active = true;
    await Future<void>.delayed(Duration.zero);
    await store.idle;
    expect(store.loaded, isTrue);
    expect(store.collections.single.name, 'RPGs');
    expect(store.collections.single.gameIds, ['a', 'b']);
    // Ids continue after the highest one read.
    expect(store.create('Racing')!.id, 'c5');
  });

  test(
    'create, add, remove, rename and delete persist across a relaunch',
    () async {
      final store = await _loaded(path: file);
      final racing = store.create('racing', gameId: 'g1')!;
      expect(racing.name, 'racing');
      expect(store.add(racing.id, 'g2'), isTrue);
      expect(store.add(racing.id, 'g2'), isFalse);
      final second = store.create('');
      expect(second!.name, 'Collection 1');
      expect(store.create('')!.name, 'Collection 2');
      expect(store.remove(racing.id, 'g1'), isTrue);
      expect(store.rename(racing.id, 'Fast Cars'), 'Fast Cars');
      expect(store.delete(second.id), isTrue);
      await store.idle;

      final again = await _loaded(path: file);
      expect(
        [for (final c in again.collections) c.name],
        ['Fast Cars', 'Collection 2'],
      );
      expect(again.collections.first.gameIds, ['g2']);
      expect(File('$file.tmp').existsSync(), isFalse);
    },
  );

  test('names stay unique among Library folders', () async {
    final store = await _loaded();
    expect(store.create('Steam')!.name, 'Steam 2');
    expect(store.create('Native')!.name, 'Native 2');
    final a = store.create('Shooters')!;
    expect(store.create('shooters')!.name, 'shooters 2');
    // Renaming to its own name keeps it.
    expect(store.rename(a.id, 'Shooters'), 'Shooters');
    expect(store.defaultName(), 'Collection 1');
    final long = 'X' * 40;
    expect(store.create(long)!.name.length, collectionNameMaxLength);
    expect(
      store.availableName(long).length,
      collectionNameMaxLength,
      reason: 'the suffix fits inside the limit',
    );
    expect(store.availableName(long), endsWith(' 2'));
    for (final c in store.collections) {
      expect(isReservedFolderSlug(folderSlugOf(c.name)), isFalse);
    }
  });

  test('games that leave the library drop out of every collection', () async {
    var ids = {'a', 'b', 'c'};
    final store = await _loaded(path: file, libraryIds: () => ids);
    final one = store.create('One', gameId: 'a')!;
    store.add(one.id, 'b');
    final two = store.create('Two', gameId: 'b')!;

    store.forget('b');
    expect(store.byId(one.id)!.gameIds, ['a']);
    expect(store.byId(two.id)!.gameIds, isEmpty);

    store.add(two.id, 'c');
    ids = {'a'};
    store.requestPrune();
    await Future<void>.delayed(Duration.zero);
    await store.idle;
    expect(store.byId(two.id)!.gameIds, isEmpty);
    expect(store.byId(one.id)!.gameIds, ['a']);

    // An empty library (scan in progress) never prunes.
    ids = {};
    store.requestPrune();
    await Future<void>.delayed(Duration.zero);
    expect(store.byId(one.id)!.gameIds, ['a']);
  });

  test('collectionsStatus', () {
    const a = GameCollection(id: 'c1', name: 'A', gameIds: ['x', 'y']);
    const b = GameCollection(id: 'c2', name: 'B b');
    expect(
      collectionsStatus(const []),
      'count=0 names= focused="" items=0 ui=none',
    );
    expect(
      collectionsStatus(
        const [a, b],
        focused: a,
        focusedItems: 2,
        ui: 'name',
        detail: 'key=done text="B b"',
      ),
      'count=2 names="A"|"B b" focused="A" items=2 ui=name '
      'key=done text="B b"',
    );
  });

  test('names never hold the quote or bar that delimit them', () {
    expect(normalizeCollectionName(' My "Best" | Games '), 'My Best Games');
    expect(GameCollection.fromJson({'id': 'c1', 'name': 'A|"B"'})!.name, 'AB');
    expect(GameCollection.fromJson({'id': 'c1', 'name': '"|"'}), isNull);
  });

  test('name entry: starts on Done, capitalises words, caps the length', () {
    final entry = CollectionNameEntry(placeholder: 'Collection 1');
    expect(entry.focusedKey, SearchKeys.done);
    expect(entry.result, 'Collection 1');
    for (final ch in ' racing  games'.split('')) {
      entry.type(ch);
    }
    expect(entry.text, 'Racing Games');
    entry.backspace();
    expect(entry.result, 'Racing Game');
    // M80: the accent row is below Done.
    expect(entry.moveKey(TraversalDirection.down), isTrue);
    expect(entry.focusedKey, 'ë');
    expect(entry.moveKey(TraversalDirection.down), isFalse);
    expect(entry.moveKey(TraversalDirection.up), isTrue);
    expect(entry.moveKey(TraversalDirection.up), isTrue);
    for (var i = 0; i < 40; i++) {
      entry.type('z');
    }
    expect(entry.text.length, collectionNameMaxLength);
    final rename = CollectionNameEntry(
      placeholder: 'Old',
      renameId: 'c1',
      text: 'Old',
    );
    rename.clear();
    expect(rename.result, 'Old');
  });
}
