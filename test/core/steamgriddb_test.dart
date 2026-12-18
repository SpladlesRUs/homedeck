import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/steamgriddb.dart';
import 'package:homedeck/core/manage_media.dart';
import 'package:homedeck/core/game_art.dart';
import 'package:homedeck/core/off_thread.dart';
import 'package:image/image.dart' as img;

import '../helpers/steamgriddb.dart';

void main() {
  late MemoryCredentials credentials;
  late Client client;
  late SteamGridDb service;
  setUp(() {
    credentials = MemoryCredentials();
    client = Client();
    service = SteamGridDb(credentials: credentials, client: () => client);
  });
  test('explicit search encodes title, bearer only API; images never read credentials', () async {
    client.json([
      {'id': 1, 'name': 'Game / &?'},
    ]);
    final games = await service.search('Game / &?');
    expect(games.single.id, 1);
    expect(client.requests.single.$1.pathSegments.last, 'Game / &?');
    expect(
      client.requests.single.$2.headers.values[HttpHeaders.authorizationHeader],
      'Bearer $synthetic',
    );
    expect(client.requests.single.$2.redirects, false);
    client.json([
      {
        'id': 2,
        'url': 'https://cdn2.steamgriddb.com/grid/test.png',
        'author': {'name': 'Artist'},
      },
      {'id': 3, 'url': 'https://evil.test/key.png'},
    ]);
    final covers = await service.covers(1);
    expect(covers.length, 1);
    client.responses.add(
      Response([
        [1, 2, 3],
      ]),
    );
    await service.download(covers.single);
    expect(credentials.reads, 2);
    expect(
      client.requests.last.$2.headers.values.containsKey(
        HttpHeaders.authorizationHeader,
      ),
      false,
    );
    expect(client.requests.last.$2.redirects, false);
    expect(
      client.requests.every((r) => !r.$1.toString().contains(synthetic)),
      true,
    );
  });
  test(
    'strict origins reject authority tricks, unsafe assets and query strings',
    () async {
      for (final url in [
        'http://www.steamgriddb.com/api/v2',
        'https://www.steamgriddb.com.evil.test/api/v2',
        'https://user@www.steamgriddb.com/api/v2',
        'https://www.steamgriddb.com:444/api/v2',
      ]) {
        expect(SteamGridDb.apiOrigin(Uri.parse(url)), false);
      }
      for (final url in [
        'http://cdn2.steamgriddb.com/grid/a.png',
        'https://cdn2.steamgriddb.com.evil.test/grid/a.png',
        'https://cdn2.steamgriddb.com/grid/a.png?secret=x',
        'https://127.0.0.1/grid/a.png',
        'file:///grid/a.png',
      ]) {
        expect(
          () => service.download(CoverChoice(1, 'x', Uri.parse(url))),
          throwsFormatException,
        );
      }
      expect(client.requests, isEmpty);
    },
  );
  test(
    'redirect, auth and rate failures are sanitized and do not follow',
    () async {
      for (final code in [301, 302, 307, 308, 401, 403, 429, 500]) {
        client.responses.add(
          Response([utf8.encode(synthetic)], statusCode: code),
        );
        await expectLater(
          service.search('Game'),
          throwsA(
            isA<CoverFailure>().having(
              (e) => e.toString(),
              'sanitized',
              isNot(contains(synthetic)),
            ),
          ),
        );
      }
      expect(client.requests.length, 8);
      expect(client.requests.every((r) => !r.$2.redirects), true);
    },
  );
  test('declared and streamed body limits, compressed and malformed responses fail', () async {
    client.responses.add(Response([], contentLength: 1024 * 1024 + 1));
    await expectLater(service.search('Game'), throwsA(isA<CoverFailure>()));
    client.responses.add(
      Response([List.filled(600000, 0), List.filled(600000, 0)]),
    );
    await expectLater(service.search('Game'), throwsA(isA<CoverFailure>()));
    final compressed = Response([]);
    compressed.headers.values[HttpHeaders.contentEncodingHeader] = 'gzip';
    client.responses.add(compressed);
    await expectLater(service.search('Game'), throwsA(isA<CoverFailure>()));
    client.responses.add(Response([utf8.encode('bad json')]));
    await expectLater(service.search('Game'), throwsA(isA<CoverFailure>()));
    credentials.value = null;
    await expectLater(service.search('Game'), throwsA(isA<CoverFailure>()));
    expect(client.requests.length, 4);
  });
  test(
    'image decode validates format and dimensions before allocating pixels',
    () {
      expect(
        () => normalizeOnlineCover(Uint8List.fromList([1, 2, 3])),
        throwsFormatException,
      );
      final png = Uint8List.fromList(
        img.encodePng(img.Image(width: 2, height: 3)),
      );
      expect(img.decodePng(normalizeOnlineCover(png))!.height, 3);
      final tooWide = Uint8List.fromList(
        img.encodePng(img.Image(width: 4097, height: 1)),
      );
      expect(() => normalizeOnlineCover(tooWide), throwsFormatException);
      final jpeg = Uint8List.fromList(
        img.encodeJpg(img.Image(width: 3, height: 2)),
      );
      expect(img.decodePng(normalizeOnlineCover(jpeg))!.width, 3);
      final animation = img.Image(width: 2, height: 2)
        ..addFrame(img.Image(width: 2, height: 2));
      expect(
        () =>
            normalizeOnlineCover(Uint8List.fromList(img.encodePng(animation))),
        throwsFormatException,
      );
      final bomb = Uint8List.fromList(png);
      ByteData.sublistView(bomb).setUint32(16, 65535);
      expect(() => normalizeOnlineCover(bomb), throwsA(anything));
      final large = Uint8List.fromList(
        img.encodePng(img.Image(width: 1201, height: 10)),
      );
      expect(img.decodePng(normalizeOnlineCover(large))!.width, 1200);
    },
  );
  test('controller flow previews without save, saves offline override and removes independently', () async {
    final dir = Directory.systemTemp.createTempSync('hd-online-test-');
    addTearDown(() => dir.deleteSync(recursive: true));
    var changes = 0;
    final session = MediaSession(
      gameId: 'a',
      title: 'Game',
      root: dir.path,
      onChanged: () async {
        changes++;
      },
      offThread: runInline,
      onlineService: service,
    );
    addTearDown(session.dispose);
    await session.initialize();
    expect(credentials.reads, 0);
    session.move(0, 5);
    await session.confirm();
    expect(session.online, true);
    expect(client.requests, isEmpty);
    client.json([
      {'id': 1, 'name': 'Game'},
    ]);
    session.move(0, 1);
    await session.confirm();
    client.json([
      {'id': 2, 'url': 'https://cdn2.steamgriddb.com/grid/a.png'},
    ]);
    await session.confirm();
    client.responses.add(
      Response([img.encodePng(img.Image(width: 4, height: 6))]),
    );
    await session.confirm();
    expect(session.preview, isNotNull);
    expect(changes, 0);
    expect(File('${session.directory}/cover.png').existsSync(), false);
    await session.confirm();
    expect(changes, 1);
    final art = resolveGameArtSync(
      const ArtQuery(id: 'a', displayName: 'Game'),
      ArtRoots(customRoot: dir.path),
    );
    expect(art.sourceFor(ArtSlot.cover), ArtSource.custom);
    final before = File(art.cover!).readAsBytesSync();
    client.responses.add(
      Response([
        [1, 2, 3],
      ]),
    );
    await session.selectOnline(0);
    expect(File(art.cover!).readAsBytesSync(), before);
    expect(changes, 1);
    expect(session.message, contains('Could not complete'));
    await session.removeKey();
    expect(credentials.value, null);
    expect(File(art.cover!).existsSync(), true);
    expect(session.back(), false);
    await session.reset(ArtSlot.cover);
    expect(File(art.cover!).existsSync(), false);
    expect(client.requests.length, 4);
  });
  test(
    'key entry remains masked and cancellation never changes stored key',
    () async {
      final s = MediaSession(
        gameId: 'a',
        title: 'Game',
        root: 'unused',
        onChanged: () async {},
        onlineService: service,
      );
      s.openOnline();
      s.editKey();
      for (final c in synthetic.split('')) {
        s.typeKey(c);
      }
      expect(s.maskedKey, '•' * 32);
      s.back();
      expect(s.maskedKey, '');
      expect(credentials.value, synthetic);
      expect(s.message, isNot(contains(synthetic)));
      expect(credentials.reads, 0);
      s.dispose();
    },
  );
}
