import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/game_art.dart';
import 'package:homedeck/core/game_art_cache.dart';
import 'package:homedeck/core/manage_media.dart';
import 'package:homedeck/core/off_thread.dart';
import 'package:homedeck/core/steamgriddb.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;

import '../helpers/steamgriddb.dart' as mock;

void main() {
  for (final names in [
    ('Same Game', 'Same Game'),
    ('Pilot: One', 'Pilot One'),
  ]) {
    for (final online in [false, true]) {
      test(
        '${online ? "downloaded" : "local"} media isolates ${names.$1}/${names.$2} and reset retains legacy for other game',
        () async {
          final temp = Directory.systemTemp.createTempSync('art-identity-');
          addTearDown(() => temp.deleteSync(recursive: true));
          final root = p.join(temp.path, 'art');
          final legacy = File(p.join(root, artSlugFor(names.$1), 'cover.png'))
            ..parent.createSync(recursive: true)
            ..writeAsBytesSync(img.encodePng(img.Image(width: 11, height: 20)));
          final before = legacy.readAsBytesSync();
          final roots = ArtRoots(customRoot: root);
          final a = ArtQuery(id: 'game-a', displayName: names.$1);
          final b = ArtQuery(id: 'game-b', displayName: names.$2);
          final client = mock.Client();
          final session = MediaSession(
            gameId: b.id,
            title: b.displayName,
            root: root,
            offThread: runInline,
            onChanged: () async {},
            onlineService: SteamGridDb(
              credentials: mock.MemoryCredentials(),
              client: () => client,
            ),
          );
          addTearDown(session.dispose);
          final bytes = img.encodePng(img.Image(width: 33, height: 44));
          if (online) {
            session.openOnline();
            client.json([
              {'id': 2, 'name': names.$2},
            ]);
            await session.searchOnline();
            client.json([
              {
                'id': 3,
                'url': 'https://cdn2.steamgriddb.com/grid/synthetic.png',
              },
            ]);
            await session.selectOnline(0);
            client.responses.add(mock.Response([bytes]));
            await session.selectOnline(0);
            await session.saveOnline();
          } else {
            final input = File(p.join(temp.path, 'input.png'))
              ..writeAsBytesSync(bytes);
            await session.import(input.path);
          }
          expect(
            img
                .decodePng(
                  File(resolveGameArtSync(b, roots).cover!).readAsBytesSync(),
                )!
                .width,
            33,
          );
          expect(
            legacy.readAsBytesSync(),
            before,
            reason: 'Editing game B must not overwrite shared legacy art',
          );
          expect(resolveGameArtSync(a, roots).cover, legacy.path);
          expect(session.directory, isNot(legacy.parent.path));
          await session.reset(ArtSlot.cover);
          expect(
            resolveGameArtSync(b, roots).cover,
            isNull,
            reason: 'Reset must not resurrect legacy cover',
          );
          expect(resolveGameArtSync(a, roots).cover, legacy.path);
          expect(legacy.readAsBytesSync(), before);
          final reopened = MediaSession(
            gameId: b.id,
            title: b.displayName,
            root: root,
            onChanged: () async {},
            offThread: runInline,
          );
          expect(reopened.directory, session.directory);
          expect(resolveGameArtSync(b, roots).cover, isNull);
          reopened.dispose();
          if (online) expect(client.requests.length, 3);
        },
      );
    }
  }
  test(
    'safe ID paths are bounded, case-sensitive and stable across renames',
    () async {
      final temp = Directory.systemTemp.createTempSync('safe-art-id-');
      addTearDown(() => temp.deleteSync(recursive: true));
      final ids = [
        '../escape',
        r'C:\\art\\CON',
        'CON',
        'con',
        'A',
        'a',
        'é',
        'e',
        'x' * 2000,
      ];
      final paths = [for (final id in ids) gameArtDirectory(temp.path, id)];
      expect(paths.toSet().length, ids.length);
      for (final path in paths) {
        expect(p.isWithin(temp.path, path), true);
        expect(RegExp(r'^[0-9a-f]{64}$').hasMatch(p.basename(path)), true);
      }
      final first = MediaSession(
        gameId: 'stable-id',
        title: 'Old',
        root: temp.path,
        onChanged: () async {},
      );
      final renamed = MediaSession(
        gameId: 'stable-id',
        title: 'New',
        root: temp.path,
        onChanged: () async {},
      );
      expect(first.directory, renamed.directory);
      first.dispose();
      renamed.dispose();
    },
  );

  test('reset suppresses every legacy alias for only that slot and keeps Steam fallback after reopen', () async {
    final temp = Directory.systemTemp.createTempSync('legacy-art-reset-');
    addTearDown(() => temp.deleteSync(recursive: true));
    final root = p.join(temp.path, 'art');
    final legacy = Directory(p.join(root, 'portal'))
      ..createSync(recursive: true);
    for (final name in [
      'cover.png',
      'box.jpg',
      'grid.webp',
      'hero.png',
      'logo.png',
      'icon.png',
    ]) {
      File(p.join(legacy.path, name))
          .writeAsBytesSync(img.encodePng(img.Image(width: 11, height: 20)));
    }
    final steam = Directory(p.join(temp.path, 'steam'))..createSync();
    final defaultCover = File(p.join(steam.path, '620_library_600x900.jpg'))
      ..writeAsBytesSync([1]);
    final roots = ArtRoots(customRoot: root, steamLibraryCaches: [steam.path]);
    const a = ArtQuery(id: 'other', displayName: 'Portal');
    const b = ArtQuery(
      id: 'reset',
      displayName: 'Portal',
      targetValue: 'steam://run/620',
    );
    final session = MediaSession(
      gameId: b.id,
      title: b.displayName,
      root: root,
      onChanged: () async {},
      offThread: runInline,
    );
    addTearDown(session.dispose);
    expect(
      resolveGameArtSync(b, roots).cover,
      p.join(legacy.path, 'cover.png'),
    );
    await session.reset(ArtSlot.cover);
    var resolved = resolveGameArtSync(b, roots);
    expect(resolved.cover, defaultCover.path);
    expect(resolved.sourceFor(ArtSlot.cover), ArtSource.steam);
    expect(resolved.overrides, {ArtSlot.hero, ArtSlot.logo, ArtSlot.icon});
    expect(
      resolveGameArtSync(a, roots).cover,
      p.join(legacy.path, 'cover.png'),
    );
    expect(legacy.listSync().length, 6);
    final input = File(p.join(temp.path, 'input.png'))
      ..writeAsBytesSync(img.encodePng(img.Image(width: 44, height: 50)));
    await session.import(
      input.path,
    ); // A new explicit override wins over its reset marker.
    expect(
      resolveGameArtSync(b, roots).cover,
      p.join(session.directory, 'cover.png'),
    );
    await session.reset(ArtSlot.cover);
    expect(resolveGameArtSync(b, roots).cover, defaultCover.path);
    final reopened = MediaSession(
      gameId: b.id,
      title: 'Renamed Portal',
      root: root,
      onChanged: () async {},
      offThread: runInline,
    );
    reopened.slot = ArtSlot.hero;
    await reopened.import(input.path);
    final renamed = ArtQuery(
      id: b.id,
      displayName: 'Renamed Portal',
      targetValue: b.targetValue,
    );
    resolved = resolveGameArtSync(renamed, roots);
    expect(resolved.cover, defaultCover.path);
    expect(resolved.hero, p.join(session.directory, 'hero.png'));
    reopened.dispose();
    expect(legacy.listSync().length, 6);
  });

  test(
    'failed reset marker persistence preserves owned and legacy images',
    () async {
      final temp = Directory.systemTemp.createTempSync('art-reset-failure-');
      addTearDown(() => temp.deleteSync(recursive: true));
      final session = MediaSession(
        gameId: 'g',
        title: 'Game',
        root: temp.path,
        onChanged: () async {},
        offThread: runInline,
      );
      addTearDown(session.dispose);
      final input = File(p.join(temp.path, 'input.png'))
        ..writeAsBytesSync(img.encodePng(img.Image(width: 11, height: 20)));
      await session.import(input.path);
      final path = p.join(session.directory, 'cover.png');
      final before = File(path).readAsBytesSync();
      Directory(gameArtResetPath(session.directory, ArtSlot.cover))
          .createSync();
      await session.reset(ArtSlot.cover);
      expect(session.message, contains('Could not reset'));
      expect(File(path).readAsBytesSync(), before);
      expect(
        Directory(session.directory)
            .listSync()
            .where((f) => f.path.endsWith('.tmp')),
        isEmpty,
      );
    },
  );

  test('cache refresh and stale disk index cannot resurrect a reset legacy override', () async {
    final temp = Directory.systemTemp.createTempSync('art-index-reset-');
    addTearDown(() => temp.deleteSync(recursive: true));
    final root = p.join(temp.path, 'art');
    final legacy = File(p.join(root, 'game', 'cover.png'))
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync([1]);
    final roots = ArtRoots(customRoot: root);
    final index = p.join(temp.path, 'art_index.json');
    const query = ArtQuery(id: 'g', displayName: 'Game');
    final cache = GameArtCache(
      customRoot: root,
      discoverRoots: () => roots,
      indexPath: index,
    );
    addTearDown(cache.dispose);
    cache.lookup(query);
    await cache.idle;
    expect(cache.lookup(query)!.cover, legacy.path);
    final stale = File(index).readAsStringSync();
    final session = MediaSession(
      gameId: 'g',
      title: 'Game',
      root: root,
      offThread: runInline,
      onChanged: () async {
        cache.invalidate('g');
        cache.lookup(query);
        await cache.idle;
      },
    );
    addTearDown(session.dispose);
    await session.reset(ArtSlot.cover);
    expect(cache.lookup(query)!.cover, isNull);
    File(index).writeAsStringSync(
      stale,
    ); // Simulate a crash before the updated index became durable.
    final fresh = GameArtCache(
      customRoot: root,
      discoverRoots: () => roots,
      indexPath: index,
    );
    addTearDown(fresh.dispose);
    fresh.lookup(const ArtQuery(id: 'first-hop', displayName: 'Other'));
    await fresh.idle;
    expect(
      fresh.lookup(query),
      isNull,
      reason: 'Unvalidated cached custom art must never paint after reset',
    );
    await fresh.idle;
    expect(fresh.lookup(query)!.cover, isNull);
    expect(legacy.existsSync(), true);
    final input = File(p.join(temp.path, 'new.png'))
      ..writeAsBytesSync(img.encodePng(img.Image(width: 33, height: 44)));
    await session.import(input.path);
    expect(cache.lookup(query)!.cover, p.join(session.directory, 'cover.png'));
  });
  test(
    'resetting one owned game never removes another owned game with same title',
    () async {
      final temp = Directory.systemTemp.createTempSync('owned-art-isolation-');
      addTearDown(() => temp.deleteSync(recursive: true));
      final roots = ArtRoots(customRoot: temp.path);
      final input = File(p.join(temp.path, 'input.png'));
      final a = MediaSession(
        gameId: 'A',
        title: 'Same',
        root: temp.path,
        onChanged: () async {},
        offThread: runInline,
      );
      final b = MediaSession(
        gameId: 'B',
        title: 'Same',
        root: temp.path,
        onChanged: () async {},
        offThread: runInline,
      );
      addTearDown(a.dispose);
      addTearDown(b.dispose);
      input.writeAsBytesSync(img.encodePng(img.Image(width: 11, height: 20)));
      await a.import(input.path);
      input.writeAsBytesSync(img.encodePng(img.Image(width: 33, height: 44)));
      await b.import(input.path);
      final savedA = File(p.join(a.directory, 'cover.png')).readAsBytesSync();
      await b.reset(ArtSlot.cover);
      expect(File(p.join(a.directory, 'cover.png')).readAsBytesSync(), savedA);
      expect(
        resolveGameArtSync(
          const ArtQuery(id: 'A', displayName: 'Same'),
          roots,
        ).cover,
        p.join(a.directory, 'cover.png'),
      );
      expect(
        resolveGameArtSync(
          const ArtQuery(id: 'B', displayName: 'Same'),
          roots,
        ).cover,
        isNull,
      );
    },
  );
}
