import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/search_history.dart';
import 'package:path/path.dart' as p;

void main() {
  test('keeps the last 8 queries, most recent first, without repeats', () {
    final store = SearchHistoryStore();
    for (var i = 0; i < 10; i++) {
      store.record('game $i');
    }
    expect(store.entries, hasLength(SearchHistoryStore.capacity));
    expect(store.entries.first, 'game 9');
    expect(store.entries.last, 'game 2');

    // Same query in another case / spacing / accent moves to the top.
    store.record('  GAME   5 ');
    expect(store.entries.first, 'GAME 5');
    expect(
      store.entries.where((q) => q.toLowerCase() == 'game 5'),
      hasLength(1),
    );
    store.record('pokémon');
    store.record('Pokemon');
    expect(store.entries.first, 'Pokemon');
    expect(store.entries, isNot(contains('pokémon')));

    store.record('   ');
    expect(store.entries.first, 'Pokemon');
  });

  test('remove and clear', () {
    final store = SearchHistoryStore()
      ..record('moon')
      ..record('sun');
    var notified = 0;
    store.addListener(() => notified++);
    store.remove('moon');
    expect(store.entries, ['sun']);
    store.clear();
    expect(store.entries, isEmpty);
    expect(notified, 2);
    store.clear();
    expect(notified, 2);
  });

  test('persists to search_history.json only while active', () async {
    final dir = await Directory.systemTemp.createTemp('search_history');
    addTearDown(() => dir.delete(recursive: true));
    final path = p.join(dir.path, 'search_history.json');

    final store = SearchHistoryStore(path: path)..record('armelo');
    expect(store.entries, ['armelo']);
    await store.idle;
    expect(File(path).existsSync(), isFalse, reason: 'inactive: no disk IO');

    store.active = true;
    await Future<void>.delayed(Duration.zero);
    await store.idle;
    expect(store.loaded, isTrue);
    expect(jsonDecode(File(path).readAsStringSync()), {
      'version': 1,
      'queries': ['armelo'],
    });

    store.record('kindom');
    await store.idle;

    final reread = SearchHistoryStore(path: path)..active = true;
    await Future<void>.delayed(Duration.zero);
    await reread.idle;
    expect(reread.entries, ['kindom', 'armelo']);

    // Changes before the read are applied on top of the file.
    final early = SearchHistoryStore(path: path)..remove('armelo');
    early.active = true;
    await Future<void>.delayed(Duration.zero);
    await early.idle;
    expect(early.entries, ['kindom']);
  });

  test('a corrupt file starts empty', () async {
    final dir = await Directory.systemTemp.createTemp('search_history');
    addTearDown(() => dir.delete(recursive: true));
    final path = p.join(dir.path, 'search_history.json');
    File(path).writeAsStringSync('{not json');
    final store = SearchHistoryStore(path: path)..active = true;
    await Future<void>.delayed(Duration.zero);
    await store.idle;
    expect(store.entries, isEmpty);
    store.record('hades');
    await store.idle;
    expect(store.entries, ['hades']);
  });

  test('normalizeSearchQuery trims, single-spaces and caps the length', () {
    expect(normalizeSearchQuery('  half   life '), 'half life');
    expect(
      normalizeSearchQuery('x' * 100),
      hasLength(SearchHistoryStore.maxLength),
    );
  });
}
