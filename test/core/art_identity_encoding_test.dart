import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/game_art.dart';
import 'package:homedeck/core/manage_media.dart';
import 'package:homedeck/core/models/app_record.dart';
import 'package:homedeck/core/off_thread.dart';
import 'package:homedeck/core/steamgriddb.dart';

import '../helpers/steamgriddb.dart' as mock;

import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;

void main() {
  test('malformed imported IDs cannot alias each other or literal replacement character', () async {
    final root = Directory.systemTemp.createTempSync('malformed-art-id-');
    addTearDown(() => root.deleteSync(recursive: true));
    AppRecord imported(int unit) => AppRecord.fromJson(
      jsonDecode(
        jsonEncode({
          'id': String.fromCharCode(unit),
          'displayName': 'Game',
          'targets': <String, Object?>{},
        }),
      ) as Map<String, dynamic>,
    );
    final a = imported(0xd800);
    final b = imported(0xd801);
    final valid = imported(0xfffd);
    expect({a.id, b.id, valid.id}.length, 3);
    expect(
      [
        a,
        b,
        valid,
      ].map((g) => gameArtDirectory(root.path, g.id)).toSet().length,
      3,
    );
    final first = MediaSession(
      gameId: a.id,
      title: 'Game',
      root: root.path,
      onChanged: () async {},
      offThread: runInline,
    );
    final second = MediaSession(
      gameId: b.id,
      title: 'Game',
      root: root.path,
      onChanged: () async {},
      offThread: runInline,
    );
    addTearDown(first.dispose);
    addTearDown(second.dispose);
    final input = File(p.join(root.path, 'input.png'))
      ..writeAsBytesSync(img.encodePng(img.Image(width: 11, height: 20)));
    await first.import(input.path);
    final before = File(p.join(first.directory, 'cover.png')).readAsBytesSync();
    input.writeAsBytesSync(img.encodePng(img.Image(width: 33, height: 44)));
    await second.import(input.path);
    expect(
      File(p.join(first.directory, 'cover.png')).readAsBytesSync(),
      before,
    );
    await second.reset(ArtSlot.cover);
    expect(
      File(p.join(first.directory, 'cover.png')).readAsBytesSync(),
      before,
    );
    expect(
      resolveGameArtSync(
        ArtQuery(id: b.id, displayName: 'Game'),
        ArtRoots(customRoot: root.path),
      ).cover,
      isNull,
    );
  });

  test('directory blocking replacement cannot shadow prior owned image or legacy fallback', () async {
    final root = Directory.systemTemp.createTempSync('image-directory-shadow-');
    addTearDown(() => root.deleteSync(recursive: true));
    var changes = 0;
    final s = MediaSession(
      gameId: 'A',
      title: 'Game',
      root: root.path,
      onChanged: () async {
        changes++;
      },
      offThread: runInline,
    );
    addTearDown(s.dispose);
    final owned = File(p.join(s.directory, 'box.jpg'))
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync([1, 2, 3]);
    final legacy = File(p.join(root.path, 'game', 'cover.png'))
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync([4, 5, 6]);
    Directory(p.join(s.directory, 'cover.png')).createSync();
    final input = File(p.join(root.path, 'input.png'))
      ..writeAsBytesSync(img.encodePng(img.Image(width: 3, height: 4)));
    await s.import(input.path);
    expect(s.message, contains('Could not use'));
    expect(changes, 0);
    expect(owned.readAsBytesSync(), [1, 2, 3]);
    expect(legacy.readAsBytesSync(), [4, 5, 6]);
    expect(
      Directory(s.directory).listSync().where((f) => f.path.endsWith('.tmp')),
      isEmpty,
    );
    const query = ArtQuery(id: 'A', displayName: 'Game');
    final roots = ArtRoots(customRoot: root.path);
    expect(resolveGameArtSync(query, roots).cover, owned.path);
    owned.deleteSync();
    expect(resolveGameArtSync(query, roots).cover, legacy.path);
    await s.reset(ArtSlot.cover);
    expect(resolveGameArtSync(query, roots).cover, isNull);
    expect(legacy.readAsBytesSync(), [4, 5, 6]);
  });
  test(
    'frozen valid UTF-8 and malformed UTF-16 path vectors stay compatible',
    () {
      final vectors = jsonDecode(
        File('test/fixtures/art_identity_paths.json').readAsStringSync(),
      ) as List;
      final root = p.join(Directory.systemTemp.path, 'art-vector-root');
      final paths = <String>{};
      for (final vector in vectors) {
        final id = String.fromCharCodes((vector['units'] as List).cast<int>());
        final path = gameArtDirectory(root, id);
        expect(
          p.relative(path, from: root).split(p.separator).join('/'),
          vector['relative'],
          reason: vector['name'] as String,
        );
        expect(
          paths.add(path),
          true,
          reason: 'Every distinct code-unit identity must stay isolated',
        );
      }
    },
  );
  test(
    'download and reset for malformed ID preserve valid U+FFFD owned art',
    () async {
      final root = Directory.systemTemp.createTempSync('malformed-download-');
      addTearDown(() => root.deleteSync(recursive: true));
      final validId = String.fromCharCode(0xfffd);
      final badId = String.fromCharCode(0xd800);
      final valid = MediaSession(
        gameId: validId,
        title: 'Game',
        root: root.path,
        onChanged: () async {},
        offThread: runInline,
      );
      addTearDown(valid.dispose);
      final input = File(p.join(root.path, 'input.png'))
        ..writeAsBytesSync(img.encodePng(img.Image(width: 11, height: 20)));
      await valid.import(input.path);
      final validFile = File(p.join(valid.directory, 'cover.png'));
      final before = validFile.readAsBytesSync();
      final client = mock.Client();
      final malformed = MediaSession(
        gameId: badId,
        title: 'Game',
        root: root.path,
        onChanged: () async {},
        offThread: runInline,
        onlineService: SteamGridDb(
          credentials: mock.MemoryCredentials(),
          client: () => client,
        ),
      )..openOnline();
      addTearDown(malformed.dispose);
      malformed.choosingCovers = true;
      malformed.onlineChoices = [
        CoverChoice(
          1,
          'Cover',
          Uri.parse('https://cdn2.steamgriddb.com/grid/synthetic.png'),
        ),
      ];
      client.responses.add(
        mock.Response([img.encodePng(img.Image(width: 33, height: 44))]),
      );
      await malformed.selectOnline(0);
      await malformed.saveOnline();
      expect(malformed.message, contains('Cover saved'));
      expect(validFile.readAsBytesSync(), before);
      await malformed.reset(ArtSlot.cover);
      expect(validFile.readAsBytesSync(), before);
      expect(
        resolveGameArtSync(
          ArtQuery(id: validId, displayName: 'Game'),
          ArtRoots(customRoot: root.path),
        ).cover,
        validFile.path,
      );
      expect(client.requests.length, 1);
    },
  );

  test('failed downloaded replacement retains visible alias and reset cannot revive legacy', () async {
    final root = Directory.systemTemp.createTempSync('download-dir-shadow-');
    addTearDown(() => root.deleteSync(recursive: true));
    final client = mock.Client();
    var changes = 0;
    final s = MediaSession(
      gameId: 'A',
      title: 'Game',
      root: root.path,
      onChanged: () async {
        changes++;
      },
      offThread: runInline,
      onlineService: SteamGridDb(
        credentials: mock.MemoryCredentials(),
        client: () => client,
      ),
    )..openOnline();
    addTearDown(s.dispose);
    final alias = File(p.join(s.directory, 'box.jpg'))
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync([1, 2, 3]);
    final legacy = File(p.join(root.path, 'game', 'cover.png'))
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync([4, 5, 6]);
    Directory(p.join(s.directory, 'cover.png')).createSync();
    s.choosingCovers = true;
    s.onlineChoices = [
      CoverChoice(
        1,
        'Cover',
        Uri.parse('https://cdn2.steamgriddb.com/grid/synthetic.png'),
      ),
    ];
    client.responses.add(
      mock.Response([img.encodePng(img.Image(width: 33, height: 44))]),
    );
    await s.selectOnline(0);
    await s.saveOnline();
    expect(s.message, contains('Could not complete'));
    expect(changes, 0);
    expect(alias.readAsBytesSync(), [1, 2, 3]);
    expect(legacy.readAsBytesSync(), [4, 5, 6]);
    final roots = ArtRoots(customRoot: root.path);
    const query = ArtQuery(id: 'A', displayName: 'Game');
    expect(resolveGameArtSync(query, roots).cover, alias.path);
    expect(
      Directory(s.directory).listSync().where((f) => f.path.endsWith('.tmp')),
      isEmpty,
    );
    expect(s.canGoBack, true);
    await s.reset(ArtSlot.cover);
    expect(resolveGameArtSync(query, roots).cover, isNull);
    expect(legacy.existsSync(), true);
  });
}
