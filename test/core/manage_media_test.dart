import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/game_art.dart';
import 'package:homedeck/core/game_art_cache.dart';
import 'package:homedeck/core/manage_media.dart';
import 'package:homedeck/core/off_thread.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;

void main() {
  late Directory temp;
  setUp(() {
    temp = Directory.systemTemp.createTempSync('hd-media-');
  });
  tearDown(() {
    temp.deleteSync(recursive: true);
  });

  test('Epic overrides merge each slot, replace, persist recent folders and reset independently', () async {
    final input = File(p.join(temp.path, 'chosen.png'))
      ..writeAsBytesSync(img.encodePng(img.Image(width: 20, height: 10)));
    final root = p.join(temp.path, 'art');
    const query = ArtQuery(
      id: 'epic-a',
      displayName: 'Epic A',
      targetValue: 'com.epicgames.launcher://apps/a',
    );
    final roots = ArtRoots(customRoot: root);
    var changes = 0;
    final session = MediaSession(
      gameId: query.id,
      title: query.displayName,
      root: root,
      offThread: runInline,
      folders: [temp.path],
      onChanged: () async {
        changes++;
      },
    );
    await session.initialize();
    for (final slot in ArtSlot.values) {
      session.slot = slot;
      await session.import(input.path);
      final art = resolveGameArtSync(query, roots);
      expect(art.sourceFor(slot), ArtSource.custom);
      expect(art.pathFor(slot), p.join(session.directory, '${slot.name}.png'));
      expect(gameArtStatus('Epic A', art), contains('source=override'));
    }
    final full = resolveGameArtSync(query, roots);
    expect(GameArt.fromJson(full.toJson()), full);
    await session.reset(ArtSlot.hero);
    final reset = resolveGameArtSync(query, roots);
    expect(reset.hero, isNull);
    expect(reset.cover, full.cover);
    expect(reset.overrides, {ArtSlot.cover, ArtSlot.logo, ArtSlot.icon});
    final reopened = MediaSession(
      gameId: query.id,
      title: query.displayName,
      root: root,
      folders: [],
      offThread: runInline,
      onChanged: () async {},
    );
    await reopened.initialize();
    expect(reopened.folders, contains(temp.path));
    expect(changes, 5);
    session.dispose();
    reopened.dispose();
  });

  test('browser filters images, navigates folders, cancel and invalid image preserve overrides', () async {
    Directory(p.join(temp.path, 'child')).createSync();
    final bad = File(p.join(temp.path, 'bad.png'))
      ..writeAsStringSync('not an image');
    File(p.join(temp.path, 'ignore.txt')).writeAsStringSync('x');
    final session = MediaSession(
      gameId: 'a',
      title: 'A',
      root: p.join(temp.path, 'art'),
      folders: [temp.path],
      offThread: runInline,
      onChanged: () async {},
    );
    await session.choose(ArtSlot.cover);
    expect(session.entries.map((e) => e.name), isNot(contains('ignore.txt')));
    session.focus = session.entries.indexWhere((e) => e.name == 'child');
    await session.confirm();
    expect(session.path, p.join(temp.path, 'child'));
    expect(session.back(), isFalse);
    expect(session.browser, isFalse);
    expect(Directory(session.directory).existsSync(), isFalse);
    await session.import(bad.path);
    expect(session.message, contains('valid PNG'));
    expect(Directory(session.directory).existsSync(), isFalse);
    await session.list(p.join(temp.path, 'missing'));
    expect(session.message, contains('Could not read'));
    expect(session.busy, isFalse);
    session.dispose();
  });

  test(
    'reset cover resolves Steam default while custom hero remains',
    () async {
      final cache = Directory(p.join(temp.path, 'steam'))..createSync();
      File(p.join(cache.path, '620_library_600x900.jpg')).writeAsBytesSync([1]);
      final dir = Directory(p.join(temp.path, 'art', 'portal'))
        ..createSync(recursive: true);
      File(p.join(dir.path, 'hero.png')).writeAsBytesSync([1]);
      const query = ArtQuery(
        id: 'p',
        displayName: 'Portal',
        targetValue: 'steam://run/620',
      );
      final art = resolveGameArtSync(
        query,
        ArtRoots(
          customRoot: p.dirname(dir.path),
          steamLibraryCaches: [cache.path],
        ),
      );
      expect(art.sourceFor(ArtSlot.cover), ArtSource.steam);
      expect(art.sourceFor(ArtSlot.hero), ArtSource.custom);
      expect(art.cover, p.join(cache.path, '620_library_600x900.jpg'));
    },
  );

  test('8K decode and resize runs on worker isolate while main isolate keeps ticking', () async {
    final input = p.join(temp.path, 'huge.png');
    await Isolate.run(() {
      File(
        input,
      ).writeAsBytesSync(img.encodePng(img.Image(width: 8192, height: 4096)));
    });
    var ticks = 0;
    final timer = Timer.periodic(const Duration(milliseconds: 5), (_) {
      ticks++;
    });
    final session = MediaSession(
      gameId: 'a',
      title: 'Huge',
      root: p.join(temp.path, 'art'),
      folders: [temp.path],
      onChanged: () async {},
    );
    session.slot = ArtSlot.hero;
    await session.import(input);
    timer.cancel();
    expect(session.message, 'hero updated.');
    expect(ticks, greaterThan(5));
    final output = img.decodePng(
      File(p.join(session.directory, 'hero.png')).readAsBytesSync(),
    )!;
    expect(output.width, 1920);
    expect(output.height, 960);
    session.dispose();
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('invalidate queues fresh art but respects scan gate', () async {
    final root = Directory(p.join(temp.path, 'art', 'a'))
      ..createSync(recursive: true);
    final cache = GameArtCache(
      customRoot: p.dirname(root.path),
      discoverRoots: () => ArtRoots(customRoot: p.dirname(root.path)),
    );
    const query = ArtQuery(id: 'a', displayName: 'A');
    cache.lookup(query);
    await cache.idle;
    cache.active = false;
    File(p.join(root.path, 'cover.png')).writeAsBytesSync([1]);
    cache.invalidate('a');
    expect(cache.lookup(query), isNull);
    cache.active = true;
    await cache.idle;
    expect(cache.lookup(query)!.source, ArtSource.custom);
    cache.dispose();
  });
}
