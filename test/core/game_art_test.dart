import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/game_art.dart';
import 'package:homedeck/core/game_art_cache.dart';
import 'package:homedeck/core/models/launch_target.dart';
import 'package:homedeck/core/placeholder_png.dart';
import 'package:path/path.dart' as p;

/// PNG header for a [w]x[h] image (enough for the size sniff).
Uint8List _pngHeader(int w, int h) {
  final bytes = Uint8List.fromList(placeholderPng);
  ByteData.sublistView(bytes)
    ..setUint32(16, w)
    ..setUint32(20, h);
  return bytes;
}

void _touch(String path, [List<int> bytes = const [1, 2, 3]]) {
  File(path)
    ..parent.createSync(recursive: true)
    ..writeAsBytesSync(bytes);
}

ArtQuery _steam(String appId, {String id = 'g', String name = 'Game'}) =>
    ArtQuery(
      id: id,
      displayName: name,
      targetKind: LaunchTargetKind.windowsUri,
      targetValue: 'steam://rungameid/$appId',
    );

void main() {
  late Directory tmp;
  late String steamRoot;
  late String cache;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('homedeck_art_');
    steamRoot = p.join(tmp.path, 'Steam');
    cache = p.join(steamRoot, 'appcache', 'librarycache');
    Directory(cache).createSync(recursive: true);
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  ArtRoots roots({List<String> gog = const [], String? custom}) =>
      discoverArtRootsSync(
        steamRoots: [steamRoot, p.join(tmp.path, 'missing')],
        gogWebcacheRoots: gog,
        customRoot: custom,
      );

  test('ids parse from store launch targets', () {
    expect(steamAppIdFor('steam://rungameid/620'), '620');
    expect(steamAppIdFor('steam://run/440'), '440');
    expect(steamAppIdFor(r'C:\Games\a.exe'), isNull);
    expect(gogProductIdFor('goggalaxy://openGameView/1207658924'), '1207658924');
    final gameDir = p.join(tmp.path, 'GOG Games', 'Witcher');
    _touch(p.join(gameDir, 'goggame-1495134320.info'));
    _touch(p.join(gameDir, 'bin', 'x64', 'witcher.exe'));
    expect(
      gogProductIdFor(p.join(gameDir, 'bin', 'x64', 'witcher.exe')),
      '1495134320',
    );
  });

  test('Steam flat librarycache layout gives cover + hero', () {
    _touch(p.join(cache, '620_library_600x900.jpg'));
    _touch(p.join(cache, '620_library_hero.jpg'));
    _touch(p.join(cache, '620_header.jpg'));
    final art = resolveGameArtSync(_steam('620'), roots());
    expect(art.source, ArtSource.steam);
    expect(art.cover, p.join(cache, '620_library_600x900.jpg'));
    expect(art.hero, p.join(cache, '620_library_hero.jpg'));
  });

  test('Steam per-app subfolder layout (incl. hashed subfolder)', () {
    _touch(p.join(cache, '440', 'header.jpg'));
    _touch(p.join(cache, '440', 'a1b2c3', 'library_600x900.jpg'));
    _touch(p.join(cache, '440', 'library_hero.jpg'));
    final art = resolveGameArtSync(_steam('440'), roots());
    expect(art.source, ArtSource.steam);
    expect(art.cover, p.join(cache, '440', 'a1b2c3', 'library_600x900.jpg'));
    expect(art.hero, p.join(cache, '440', 'library_hero.jpg'));
  });

  test('Steam header-only falls back to header as cover, no hero', () {
    _touch(p.join(cache, '70_header.jpg'));
    final art = resolveGameArtSync(_steam('70'), roots());
    expect(art.source, ArtSource.steam);
    expect(art.cover, p.join(cache, '70_header.jpg'));
    expect(art.hero, isNull);
  });

  test('Steam userdata custom grid wins over librarycache', () {
    final grid = p.join(steamRoot, 'userdata', '123', 'config', 'grid');
    _touch(p.join(grid, '620p.png'));
    _touch(p.join(cache, '620_library_600x900.jpg'));
    _touch(p.join(cache, '620_library_hero.jpg'));
    final art = resolveGameArtSync(_steam('620'), roots());
    expect(art.cover, p.join(grid, '620p.png'));
    expect(art.hero, p.join(cache, '620_library_hero.jpg'));
  });

  test('empty (0-byte) Steam files are ignored', () {
    _touch(p.join(cache, '9_library_600x900.jpg'), const []);
    expect(resolveGameArtSync(_steam('9'), roots()), GameArt.placeholder);
  });

  test('GOG Galaxy webcache vertical cover + background', () {
    final webcache = p.join(tmp.path, 'webcache');
    final dir = p.join(webcache, '4711', 'gog', '1207658924');
    _touch(p.join(dir, 'abc_glx_vertical_cover.webp'));
    _touch(p.join(dir, 'def_glx_background.webp'));
    _touch(p.join(dir, 'notes.txt'));
    final art = resolveGameArtSync(
      const ArtQuery(
        id: 'g',
        displayName: 'GOG Game',
        targetKind: LaunchTargetKind.windowsUri,
        targetValue: 'goggalaxy://openGameView/1207658924',
      ),
      roots(gog: [webcache]),
    );
    expect(art.source, ArtSource.gog);
    expect(p.basename(art.cover!), 'abc_glx_vertical_cover.webp');
    expect(p.basename(art.hero!), 'def_glx_background.webp');
  });

  test('custom art folder (by title slug) wins over every store', () {
    final custom = p.join(tmp.path, 'art');
    _touch(p.join(custom, 'portal-2', 'cover.png'));
    _touch(p.join(cache, '620_library_600x900.jpg'));
    final art = resolveGameArtSync(
      _steam('620', name: 'Portal 2'),
      roots(custom: custom),
    );
    expect(art.source, ArtSource.custom);
    expect(art.cover, p.join(custom, 'portal-2', 'cover.png'));
    expect(art.hero, isNull);
  });

  test('exe with an extracted icon is icon; scan placeholder is not', () {
    final exe = p.join(tmp.path, 'App', 'app.exe');
    _touch(exe);
    final icon = p.join(tmp.path, 'icons', 'g.png');
    _touch(icon, _pngHeader(256, 256));
    final query = ArtQuery(
      id: 'g',
      displayName: 'App',
      targetKind: LaunchTargetKind.windowsExecutable,
      targetValue: exe,
      iconPath: icon,
    );
    final art = resolveGameArtSync(query, roots());
    expect(art.source, ArtSource.icon);
    expect(art.cover, icon);
    expect(art.artCover, isNull, reason: 'tiles keep drawing the icon');

    _touch(icon, placeholderPng);
    expect(resolveGameArtSync(query, roots()), GameArt.placeholder);
  });

  test('Steam game with no cached art is placeholder', () {
    expect(resolveGameArtSync(_steam('999'), roots()), GameArt.placeholder);
  });

  test('gameArtStatus is the game-art-state UIA Name', () {
    expect(gameArtStatus('X', null), 'art=pending hero=no game=X');
    expect(
      gameArtStatus('Portal 2', const GameArt(
        source: ArtSource.steam,
        cover: 'c',
        hero: 'h',
      )),
      'art=steam hero=yes game=Portal 2',
    );
    expect(
      gameArtStatus('Y', GameArt.placeholder),
      'art=placeholder hero=no game=Y',
    );
  });

  group('GameArtCache', () {
    GameArtCache cacheFor(String indexPath) => GameArtCache(
      indexPath: indexPath,
      discoverRoots: () => roots(),
    );

    test('miss → null, then resolved art and one notify per batch', () async {
      _touch(p.join(cache, '620_library_600x900.jpg'));
      final art = cacheFor(p.join(tmp.path, 'art_index.json'));
      var notified = 0;
      art.addListener(() => notified++);
      expect(art.lookup(_steam('620', id: 'a')), isNull);
      expect(art.lookup(_steam('999', id: 'b')), isNull);
      await art.idle;
      expect(notified, 1);
      expect(art.lookup(_steam('620', id: 'a'))!.source, ArtSource.steam);
      expect(art.lookup(_steam('999', id: 'b')), GameArt.placeholder);
      await art.idle;
      expect(notified, 1, reason: 'resolved games are not re-queued');
    });

    test('disk index fills games not yet resolved, then revalidates', () async {
      final index = p.join(tmp.path, 'art_index.json');
      _touch(p.join(cache, '620_library_600x900.jpg'));
      _touch(p.join(cache, '440_library_600x900.jpg'));
      final first = cacheFor(index);
      first.lookup(_steam('620', id: 'a'));
      first.lookup(_steam('440', id: 'b'));
      await first.idle;
      expect(File(index).existsSync(), isTrue);

      File(p.join(cache, '440_library_600x900.jpg')).deleteSync();
      final second = cacheFor(index);
      expect(second.lookup(_steam('620', id: 'a')), isNull);
      await second.idle;
      // The first hop read the index: b paints from it at once…
      expect(second.lookup(_steam('440', id: 'b'))!.source, ArtSource.steam);
      await second.idle;
      // …and the per-session revalidation drops the deleted art.
      expect(second.lookup(_steam('440', id: 'b')), GameArt.placeholder);
    });

    test('inactive cache queues without IO until activated', () async {
      _touch(p.join(cache, '620_library_600x900.jpg'));
      var discovered = 0;
      final art = GameArtCache(
        discoverRoots: () {
          discovered++;
          return roots();
        },
        active: false,
      );
      var notified = 0;
      art.addListener(() => notified++);
      expect(art.lookup(_steam('620', id: 'a')), isNull);
      await Future<void>.delayed(Duration.zero);
      expect(discovered, 0);
      expect(notified, 0);
      art.active = true;
      await art.idle;
      expect(discovered, 1);
      expect(notified, 1);
      expect(art.lookup(_steam('620', id: 'a'))!.source, ArtSource.steam);
    });

    test('a pending game is notified even when its art matches the index',
        () async {
      final index = p.join(tmp.path, 'art_index.json');
      final first = cacheFor(index);
      first.lookup(_steam('999', id: 'a'));
      await first.idle;
      final second = cacheFor(index);
      var notified = 0;
      second.addListener(() => notified++);
      expect(second.lookup(_steam('999', id: 'a')), isNull);
      await second.idle;
      expect(notified, 1);
      expect(second.lookup(_steam('999', id: 'a')), GameArt.placeholder);
    });

    test('changed launch target re-resolves', () async {
      _touch(p.join(cache, '620_library_hero.jpg'));
      final art = cacheFor(p.join(tmp.path, 'art_index.json'));
      art.lookup(_steam('999', id: 'a'));
      await art.idle;
      expect(art.lookup(_steam('620', id: 'a')), isNull);
      await art.idle;
      expect(art.lookup(_steam('620', id: 'a'))!.hero, isNotNull);
    });

    test('large libraries resolve in batches', () async {
      final art = cacheFor(p.join(tmp.path, 'art_index.json'));
      var notified = 0;
      art.addListener(() => notified++);
      for (var i = 0; i < GameArtCache.batchSize * 3 + 1; i++) {
        art.lookup(_steam('$i', id: 'g$i'));
      }
      await art.idle;
      expect(notified, 4);
    });

    test('disabled cache is always placeholder', () {
      final art = GameArtCache.disabled();
      expect(art.lookup(_steam('620')), GameArt.placeholder);
    });
  });
}
