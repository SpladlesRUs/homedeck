import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/auto_art.dart';
import 'package:homedeck/core/game_art.dart';
import 'package:homedeck/core/game_art_cache.dart';
import 'package:homedeck/core/scan_trace.dart';
import 'package:path/path.dart' as p;

import '../helpers/auto_art_fake.dart';

// M98 automatic artwork from the official SteamGridDB API v2 with the
// user's own key. Every test uses a fake client or a local server on
// 127.0.0.1 and a synthetic key; nothing here reaches the internet.

late Directory _tmp;
late String _auto;
late String _custom;

ArtRoots get _roots => ArtRoots(customRoot: _custom);

AutoArtService _service(
  FakeAutoArtClient client,
  List<ArtQuery> queries, {
  List<Duration>? sleeps,
  int concurrency = 1,
  MemoryCredentials? credentials,
}) {
  final service =
      AutoArtService(
          root: _auto,
          client: () => client,
          credentials: credentials ?? MemoryCredentials(),
          sleep: (d) async => sleeps?.add(d),
          concurrency: concurrency,
        )
        ..queries = (() => queries)
        ..roots = (() => _roots);
  addTearDown(service.dispose);
  return service;
}

Future<AutoArtService> _run(
  FakeAutoArtClient client,
  List<ArtQuery> queries, {
  List<Duration>? sleeps,
  int concurrency = 1,
  MemoryCredentials? credentials,
}) async {
  final service = _service(
    client,
    queries,
    sleeps: sleeps,
    concurrency: concurrency,
    credentials: credentials,
  );
  service
    ..enabled = true
    ..gate = true;
  await service.idle;
  return service;
}

const _id440 = AutoArtIdentity.steam('440');

bool _sgdbHost(Uri u) => u.host == kSgdbApiHost || u.host == kSgdbCdnHost;

void main() {
  setUp(() {
    _tmp = Directory.systemTemp.createTempSync('homedeck_autoart_');
    _auto = p.join(_tmp.path, 'art-auto');
    _custom = p.join(_tmp.path, 'art');
  });
  tearDown(() {
    try {
      _tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  group('exact matches only', () {
    test('a Steam appid is exact; the API request is by platform id with '
        'limit=1 and safe static filters', () {
      final match = autoArtMatchFor(steamQuery('a', '440'));
      expect(match.identity, _id440);
      final cover = _id440.apiUrl(ArtSlot.cover);
      expect(cover.scheme, 'https');
      expect(cover.host, 'www.steamgriddb.com');
      expect(cover.path, '/api/v2/grids/steam/440');
      expect(cover.queryParameters, {
        'dimensions': '600x900',
        'mimes': 'image/png,image/jpeg',
        'types': 'static',
        'nsfw': 'false',
        'humor': 'false',
        'epilepsy': 'false',
        'limit': '1',
      });
      expect(_id440.apiUrl(ArtSlot.hero).path, '/api/v2/heroes/steam/440');
      expect(_id440.apiUrl(ArtSlot.logo).path, '/api/v2/logos/steam/440');
      for (final slot in _id440.slots) {
        expect(autoArtIsApiUrl(_id440.apiUrl(slot)), isTrue);
        expect(_id440.apiUrl(slot).path, isNot(contains('search')));
      }
    });

    test('ROMs and other stores have no exact id: no match, not counted', () {
      for (final q in [
        romQuery('r', r'D:\Roms\GB\Tetris (World) (Rev 1).gb'),
        romQuery('r2', '/roms/Final Fantasy VII (USA).iso'),
        const ArtQuery(id: 'x', displayName: 'Tool', targetValue: r'C:\t.exe'),
        const ArtQuery(
          id: 'e',
          displayName: 'Epic',
          targetValue: 'com.epicgames.launcher://apps/abc?action=launch',
        ),
      ]) {
        final m = autoArtMatchFor(q);
        expect(m.identity, isNull);
        expect(m.reason, isNull);
      }
      expect(
        autoArtMatchFor(steamQuery('z', '12345678901')).reason,
        'bad_appid',
      );
    });

    test('only the SteamGridDB API and its image CDN are reachable; the Steam '
        'CDN and libretro hosts of the first draft are refused', () {
      expect(
        autoArtUrlAllowed(
          Uri.parse('https://cdn2.steamgriddb.com/grid/abc.png'),
        ),
        isTrue,
      );
      expect(
        autoArtUrlAllowed(Uri.parse('https://cdn2.steamgriddb.com/hero/a.jpg')),
        isTrue,
      );
      expect(
        autoArtUrlAllowed(Uri.parse('https://cdn2.steamgriddb.com/logo/a.png')),
        isTrue,
      );
      for (final bad in [
        'https://shared.steamstatic.com/store_item_assets/steam/apps/440/library_600x900.jpg',
        'https://cdn.cloudflare.steamstatic.com/steam/apps/440/header.jpg',
        'https://steamcdn-a.akamaihd.net/steam/apps/440/header.jpg',
        'https://raw.githubusercontent.com/libretro-thumbnails/Nintendo_-_Game_Boy/master/Named_Boxarts/a.png',
        'https://thumbnails.libretro.com/Nintendo%20-%20Game%20Boy/Named_Boxarts/a.png',
        'https://www.steamgriddb.com/game/440',
        'http://www.steamgriddb.com/api/v2/grids/steam/440',
        'https://www.steamgriddb.com:8443/api/v2/grids/steam/440',
        'https://cdn2.steamgriddb.com/grid/a.png?x=1',
        'https://cdn2.steamgriddb.com/other/a.png',
        'https://u:p@cdn2.steamgriddb.com/grid/a.png',
        'https://evil.example/grid/a.png',
      ]) {
        expect(autoArtUrlAllowed(Uri.parse(bad)), isFalse, reason: bad);
      }
      // The key may only go to the API.
      expect(
        autoArtIsApiUrl(Uri.parse('https://cdn2.steamgriddb.com/grid/a.png')),
        isFalse,
      );
    });

    test('the loopback override accepts only 127.0.0.1 / ::1 over http', () {
      expect(
        autoArtLoopbackBase('http://127.0.0.1:8123')?.toString(),
        'http://127.0.0.1:8123',
      );
      expect(autoArtLoopbackBase('http://[::1]:9000')?.port, 9000);
      for (final bad in [
        'https://127.0.0.1:8123',
        'http://localhost:8123',
        'http://10.0.0.2:8123',
        'http://127.0.0.1',
        'http://u:p@127.0.0.1:8123',
        'http://127.0.0.1:8123/?k=1',
        'http://example.com:80',
        '',
        null,
      ]) {
        expect(autoArtLoopbackBase(bad), isNull, reason: '$bad');
      }
    });
  });

  group('fake client', () {
    test('success: one exact-id lookup with the key, one CDN download '
        'without it, per empty slot; validated and cached', () async {
      final client = FakeAutoArtClient(sgdbRoutesFor('440'));
      final changed = <String>{};
      final service = _service(client, [steamQuery('g1', '440')])
        ..onArtChanged = changed.addAll
        ..enabled = true
        ..gate = true;
      await service.idle;
      final c = service.counts;
      expect(c.queued, 3);
      expect(c.fetched, 3);
      expect(c.requests, 6);
      expect(service.last, 'done');
      expect(changed, {'g1'});
      for (final call in client.calls) {
        expect(_sgdbHost(call.url), isTrue);
        if (call.url.host == kSgdbApiHost) {
          expect(call.bearer, synthetic);
          expect(call.url.query, isNot(contains(synthetic)));
        } else {
          expect(call.bearer, isNull, reason: 'no key to the CDN');
        }
      }
      for (final slot in _id440.slots) {
        final file = File(autoArtFilePath(_auto, _id440, slot));
        expect(file.existsSync(), isTrue, reason: '$slot');
        expect(file.readAsBytesSync().sublist(1, 4), 'PNG'.codeUnits);
        final source = File(autoArtSourcePath(_auto, _id440, slot))
            .readAsStringSync();
        expect(source, startsWith('provider=steamgriddb slot=${slot.name}'));
        expect(source, contains('id=7 author=Artist'));
        expect(source, isNot(contains(synthetic)));
        expect(File('${file.path}.part').existsSync(), isFalse);
      }
      final art = resolveGameArtSync(
        steamQuery('g1', '440'),
        _roots.withAutoRoot(_auto),
      );
      expect(art.source, ArtSource.online);
      expect(art.autoSlots, {ArtSlot.cover, ArtSlot.hero, ArtSlot.logo});
      expect(art.sourceFor(ArtSlot.hero), ArtSource.online);
      expect(
        autoArtStatus(enabled: true, counts: c, last: service.last),
        'enabled=yes queued=3 fetched=3 skipped_uncertain=0 skipped_manual=0 '
        'requests=6 last=done',
      );
    });

    test('no key, or a malformed one: no client and no request', () async {
      for (final value in [null, 'not-a-key', '${synthetic}0']) {
        var created = 0;
        final creds = MemoryCredentials()..value = value;
        final service =
            AutoArtService(
                root: _auto,
                client: () {
                  created++;
                  return FakeAutoArtClient()..forbidden = true;
                },
                credentials: creds,
              )
              ..queries = (() => [steamQuery('g', '440')])
              ..roots = (() => _roots)
              ..enabled = true
              ..gate = true;
        addTearDown(service.dispose);
        await service.idle;
        expect(created, 0, reason: '$value');
        expect(service.counts.requests, 0);
        expect(service.last, 'no_key');
        expect(
          autoArtSummary(
            enabled: true,
            counts: service.counts,
            last: service.last,
          ),
          'Add your SteamGridDB API key in Manage Media first.',
        );
      }
      // No credential store at all (non-Windows hosts) behaves the same.
      final none =
          AutoArtService(
              root: _auto,
              client: () => FakeAutoArtClient()..forbidden = true,
            )
            ..queries = (() => [steamQuery('g', '440')])
            ..roots = (() => _roots)
            ..enabled = true
            ..gate = true;
      addTearDown(none.dispose);
      await none.idle;
      expect(none.last, 'no_key');
    });

    test('a rejected key (401/403) stops the pass at once', () async {
      for (final code in [401, 403]) {
        final client = FakeAutoArtClient({
          '/api/v2/': AutoArtResponse(statusCode: code),
        });
        final service = await _run(client, [
          steamQuery('a', '440'),
          steamQuery('b', '570'),
        ]);
        expect(client.requests, hasLength(1));
        expect(service.last, 'key_rejected');
        expect(Directory(_auto).existsSync(), isFalse);
      }
    });

    test('two tiles with the same appid share one lookup per slot', () async {
      final client = FakeAutoArtClient(sgdbRoutesFor('440'));
      final service = await _run(client, [
        steamQuery('a', '440'),
        steamQuery('b', '440'),
      ]);
      expect(
        client.requests.where((u) => u.path == '/api/v2/grids/steam/440'),
        hasLength(1),
      );
      expect(service.counts.requests, 6);
    });

    test('not found (404 or an empty list): remembered; only "now" asks '
        'again', () async {
      final client = FakeAutoArtClient({
        '/api/v2/grids/': sgdbEmpty(),
        '/api/v2/heroes/': const AutoArtResponse(statusCode: 404),
        '/api/v2/logos/': sgdbEmpty(),
      });
      final service = await _run(client, [steamQuery('g', '440')]);
      expect(service.counts.notFound, 3);
      expect(service.counts.fetched, 0);
      expect(client.requests, hasLength(3));
      expect(
        File(autoArtMissPath(_auto, _id440, ArtSlot.cover)).existsSync(),
        isTrue,
      );
      final next = await _run(client, [steamQuery('g', '440')]);
      expect(next.counts.requests, 0);
      expect(client.requests, hasLength(3));
      client.routes
        ..clear()
        ..addAll(sgdbRoutesFor('440'));
      next.runNow();
      await next.idle;
      expect(next.counts.fetched, 3);
      expect(
        File(autoArtMissPath(_auto, _id440, ArtSlot.cover)).existsSync(),
        isFalse,
      );
    });

    test('ROMs and other stores make no request at all', () async {
      final client = FakeAutoArtClient();
      final service = await _run(client, [
        romQuery('a', '/roms/Tetris (World).gb'),
        romQuery('b', '/roms/Game (USA).iso'),
        const ArtQuery(id: 'x', displayName: 'Tool', targetValue: r'C:\t.exe'),
      ]);
      expect(client.requests, isEmpty);
      expect(service.counts.queued, 0);
      expect(Directory(_auto).existsSync(), isFalse);
    });

    test(
      'zero requests to the Steam CDN or libretro in a full mixed pass',
      () async {
        final client = FakeAutoArtClient(sgdbRoutesFor('440'));
        await _run(client, [
          steamQuery('s', '440'),
          romQuery('r', '/roms/Tetris (World) (Rev 1).gb'),
          romQuery('r2', '/roms/Sonic (USA).md'),
        ], concurrency: 2);
        expect(client.requests, isNotEmpty);
        for (final u in client.requests) {
          expect(_sgdbHost(u), isTrue, reason: '$u');
        }
      },
    );

    test('an image URL outside the allowlist is never requested', () async {
      final client = FakeAutoArtClient({
        '/api/v2/grids/': sgdbList(
          'https://shared.steamstatic.com/store_item_assets/steam/apps/440/library_600x900.jpg',
        ),
        '/api/v2/heroes/': sgdbList('https://evil.example/hero/a.png'),
        '/api/v2/logos/': sgdbList('http://cdn2.steamgriddb.com/logo/a.png'),
      });
      final service = await _run(client, [steamQuery('g', '440')]);
      expect(client.requests.every((u) => u.host == kSgdbApiHost), isTrue);
      expect(service.counts.failed, 3);
      expect(
        File(autoArtMissPath(_auto, _id440, ArtSlot.cover)).existsSync(),
        isFalse,
      );
    });

    test(
      'rate limited: Retry-After then backoff, three tries, then stop',
      () async {
        final client = FakeAutoArtClient({
          '/api/v2/': const AutoArtResponse(
            statusCode: 429,
            retryAfter: Duration(seconds: 3),
          ),
        });
        final sleeps = <Duration>[];
        final service = await _run(client, [
          steamQuery('s', '440'),
          steamQuery('t', '570'),
        ], sleeps: sleeps);
        expect(client.requests, hasLength(3));
        expect(sleeps, [
          const Duration(seconds: 3),
          const Duration(seconds: 3),
        ]);
        expect(service.last, 'rate_limited');
        final client2 = FakeAutoArtClient({
          '/api/v2/': const AutoArtResponse(statusCode: 503),
        });
        final sleeps2 = <Duration>[];
        await _run(client2, [steamQuery('s', '440')], sleeps: sleeps2);
        expect(sleeps2, [
          const Duration(seconds: 2),
          const Duration(seconds: 4),
        ]);
        final client3 = FakeAutoArtClient({
          '/api/v2/': const AutoArtResponse(
            statusCode: 429,
            retryAfter: Duration(hours: 1),
          ),
        });
        final sleeps3 = <Duration>[];
        final s3 = await _run(client3, [
          steamQuery('s', '440'),
        ], sleeps: sleeps3);
        expect(sleeps3, isEmpty);
        expect(client3.requests, hasLength(1));
        expect(s3.last, 'rate_limited');
      },
    );

    test('offline: the first connection failure stops the pass', () async {
      final client = FakeAutoArtClient({
        '/': const AutoArtFailure(AutoArtFailureKind.offline),
      });
      final service = await _run(client, [
        steamQuery('a', '440'),
        steamQuery('b', '570'),
      ]);
      expect(client.requests, hasLength(1));
      expect(service.last, 'offline');
      expect(
        autoArtSummary(
          enabled: true,
          counts: service.counts,
          last: service.last,
        ),
        'Stopped: no connection. 0 downloaded.',
      );
      expect(Directory(_auto).existsSync(), isFalse);
    });

    test('timeout: two timeouts in a row stop the pass', () async {
      final client = FakeAutoArtClient({
        '/': const AutoArtFailure(AutoArtFailureKind.timeout),
      });
      final service = await _run(client, [
        steamQuery('a', '440'),
        steamQuery('b', '570'),
      ]);
      expect(client.requests, hasLength(2));
      expect(service.last, 'offline');
      expect(Directory(_auto).existsSync(), isFalse);
    });

    test('bad content type (API or image) and malformed JSON: nothing '
        'written or marked', () async {
      final client = FakeAutoArtClient({
        '/api/v2/grids/': sgdbList('https://cdn2.steamgriddb.com/grid/a.png'),
        '/grid/a.png': AutoArtResponse(
          statusCode: 200,
          contentType: 'text/html',
          bytes: fakePng(),
        ),
        '/api/v2/heroes/': AutoArtResponse(
          statusCode: 200,
          contentType: 'text/html',
          bytes: Uint8List.fromList('<html>'.codeUnits),
        ),
        '/api/v2/logos/': AutoArtResponse(
          statusCode: 200,
          contentType: 'application/json',
          bytes: Uint8List.fromList('{"success":tru'.codeUnits),
        ),
      });
      final service = await _run(client, [steamQuery('g', '440')]);
      expect(service.counts.fetched, 0);
      expect(service.counts.failed, 3);
      for (final slot in _id440.slots) {
        expect(
          File(autoArtFilePath(_auto, _id440, slot)).existsSync(),
          isFalse,
        );
        expect(
          File(autoArtMissPath(_auto, _id440, slot)).existsSync(),
          isFalse,
        );
      }
      // An image that claims PNG but is not one.
      final client2 = FakeAutoArtClient({
        ...sgdbRoutesFor('440'),
        '/grid/440.png': AutoArtResponse(
          statusCode: 200,
          contentType: 'image/png',
          bytes: Uint8List.fromList('MZ\x90\x00 not an image'.codeUnits),
        ),
      });
      final s2 = await _run(client2, [steamQuery('g', '440')]);
      expect(s2.counts.failed, 1);
      expect(
        File(autoArtFilePath(_auto, _id440, ArtSlot.cover)).existsSync(),
        isFalse,
      );
    });

    test(
      'oversize: refused by the client or by length; nothing written',
      () async {
        final client = FakeAutoArtClient({
          ...sgdbRoutesFor('440'),
          '/grid/440.png': const AutoArtFailure(AutoArtFailureKind.oversize),
          '/hero/440.png': AutoArtResponse(
            statusCode: 200,
            contentType: 'image/png',
            bytes: Uint8List(AutoArtClient.maxBytes + 1),
          ),
        });
        final service = await _run(client, [steamQuery('g', '440')]);
        expect(service.counts.fetched, 1);
        expect(service.counts.failed, 2);
        expect(
          File(autoArtFilePath(_auto, _id440, ArtSlot.cover)).existsSync(),
          isFalse,
        );
        expect(
          File(autoArtFilePath(_auto, _id440, ArtSlot.hero)).existsSync(),
          isFalse,
        );
        expect(() => normalizeAutoArt(Uint8List(0)), throwsFormatException);
      },
    );

    test('concurrency stays within the limit', () async {
      var inFlight = 0;
      var peak = 0;
      final routes = <String, Object>{
        for (var i = 1; i <= 5; i++) ...sgdbRoutesFor('${100 + i}'),
      };
      final inner = FakeAutoArtClient(routes);
      final client = _CountingClient((url, bearer) async {
        inFlight++;
        peak = inFlight > peak ? inFlight : peak;
        await Future<void>.delayed(const Duration(milliseconds: 5));
        inFlight--;
        return inner.get(url, bearer: bearer);
      });
      final service =
          AutoArtService(
              root: _auto,
              client: () => client,
              credentials: MemoryCredentials(),
              concurrency: 2,
            )
            ..queries = (() => [
              for (var i = 1; i <= 5; i++) steamQuery('g$i', '${100 + i}'),
            ])
            ..roots = (() => _roots)
            ..enabled = true
            ..gate = true;
      addTearDown(service.dispose);
      await service.idle;
      expect(service.counts.fetched, 15);
      expect(peak, 2);
    });

    test(
      'the gate closing mid-pass with spare workers never drops the pass '
      '(regression: a waiting worker found the queue already empty)',
      () async {
        final client = FakeAutoArtClient(sgdbRoutesFor('440'));
        final service = _service(client, [
          steamQuery('g', '440'),
        ], concurrency: 2);
        for (final slot in [ArtSlot.hero, ArtSlot.logo]) {
          markAutoArtMissingSync(_auto, _id440, slot);
        }
        service
          ..enabled = true
          ..gate = true
          ..gate = false;
        await Future<void>.delayed(const Duration(milliseconds: 5));
        expect(client.requests, isEmpty);
        service.gate = true;
        await service.idle;
        expect(service.last, 'done');
        expect(service.counts.fetched, 1);
        expect(client.requests, hasLength(2));
      },
    );

    test(
      'a closed gate (scan running) holds requests until it opens',
      () async {
        final client = FakeAutoArtClient(sgdbRoutesFor('440'));
        final service = _service(client, [steamQuery('g', '440')])
          ..enabled = true;
        await Future<void>.delayed(Duration.zero);
        expect(service.running, isFalse);
        expect(client.requests, isEmpty);
        service.gate = true;
        await service.idle;
        expect(client.requests, hasLength(6));
      },
    );
  });

  group('manual art is never replaced', () {
    void ownedCover(String id) {
      final dir = gameArtDirectory(_custom, id);
      Directory(dir).createSync(recursive: true);
      File(p.join(dir, 'cover.png')).writeAsBytesSync(fakePng());
    }

    void resetHero(String id) {
      final dir = gameArtDirectory(_custom, id);
      Directory(dir).createSync(recursive: true);
      File(gameArtResetPath(dir, ArtSlot.hero)).writeAsStringSync('');
    }

    test('user overrides and reset markers are never requested and win in '
        'resolution, also after a rescan re-resolves', () async {
      ownedCover('g');
      resetHero('g');
      final client = FakeAutoArtClient(sgdbRoutesFor('440'));
      final service = await _run(client, [steamQuery('g', '440')]);
      expect(service.counts.skippedManual, 2);
      expect(client.requests.map((u) => u.path), [
        '/api/v2/logos/steam/440',
        '/logo/440.png',
      ]);
      for (final slot in [ArtSlot.cover, ArtSlot.hero]) {
        final f = File(autoArtFilePath(_auto, _id440, slot));
        f.parent.createSync(recursive: true);
        f.writeAsBytesSync(fakePng());
      }
      final owned = p.join(gameArtDirectory(_custom, 'g'), 'cover.png');
      final before = File(owned).readAsBytesSync();
      for (var pass = 0; pass < 2; pass++) {
        final art = resolveGameArtSync(
          steamQuery('g', '440'),
          _roots.withAutoRoot(_auto),
        );
        expect(art.cover, owned);
        expect(art.sourceFor(ArtSlot.cover), ArtSource.custom);
        expect(art.hero, isNull, reason: 'reset means the store default');
        expect(art.sourceFor(ArtSlot.logo), ArtSource.online);
      }
      final cache = GameArtCache(
        customRoot: _custom,
        discoverRoots: () => _roots,
      )..autoRoot = _auto;
      cache.lookup(steamQuery('g', '440'));
      await cache.idle;
      final art = cache.lookup(steamQuery('g', '440'))!;
      expect(art.cover, owned);
      expect(art.overrides, {ArtSlot.cover});
      expect(art.autoSlots, {ArtSlot.logo});
      expect(File(owned).readAsBytesSync(), before);
      trimAutoArtCacheSync(_auto, capBytes: 0);
      expect(File(owned).existsSync(), isTrue);
    });

    test(
      'store art already on disk is kept; only empty slots are asked',
      () async {
        final steam = p.join(_tmp.path, 'steam', 'appcache', 'librarycache');
        Directory(p.join(steam, '440')).createSync(recursive: true);
        File(p.join(steam, '440', 'library_600x900.jpg'))
            .writeAsBytesSync(fakeJpeg());
        final roots = ArtRoots(
          customRoot: _custom,
          steamLibraryCaches: [steam],
        );
        final client = FakeAutoArtClient(sgdbRoutesFor('440'));
        final service =
            AutoArtService(
                root: _auto,
                client: () => client,
                credentials: MemoryCredentials(),
              )
              ..queries = (() => [steamQuery('g', '440')])
              ..roots = (() => roots)
              ..enabled = true
              ..gate = true;
        addTearDown(service.dispose);
        await service.idle;
        expect(
          client.requests
              .where((u) => u.host == kSgdbApiHost)
              .map((u) => u.path),
          unorderedEquals([
            '/api/v2/heroes/steam/440',
            '/api/v2/logos/steam/440',
          ]),
        );
        final art = resolveGameArtSync(
          steamQuery('g', '440'),
          roots.withAutoRoot(_auto),
        );
        expect(art.source, ArtSource.steam);
        expect(art.cover, p.join(steam, '440', 'library_600x900.jpg'));
        expect(art.autoSlots, {ArtSlot.hero, ArtSlot.logo});
      },
    );
  });

  group('cache', () {
    test(
      'a second (offline) session makes zero requests and shows the art',
      () async {
        final client = FakeAutoArtClient(sgdbRoutesFor('440'));
        await _run(client, [steamQuery('g', '440')]);
        expect(client.requests, hasLength(6));
        final offline = FakeAutoArtClient()..forbidden = true;
        final next = await _run(offline, [steamQuery('g', '440')]);
        expect(next.counts.requests, 0);
        expect(next.counts.queued, 0);
        final cache = GameArtCache(
          customRoot: _custom,
          discoverRoots: () => _roots,
        )..autoRoot = next.readRoot;
        cache.lookup(steamQuery('g', '440'));
        await cache.idle;
        final art = cache.lookup(steamQuery('g', '440'))!;
        expect(art.source, ArtSource.online);
        expect(art.artCover, isNotNull);
        expect(art.heroFile?.existsSync(), isTrue);
      },
    );

    test('writes are atomic and the cache stays under its cap', () {
      const a = AutoArtIdentity.steam('1');
      const b = AutoArtIdentity.steam('2');
      final big = fakePng(w: 300, h: 300);
      expect(
        storeAutoArtSync(
          root: _auto,
          identity: a,
          slot: ArtSlot.cover,
          bytes: big,
        ),
        isTrue,
      );
      final first = File(autoArtFilePath(_auto, a, ArtSlot.cover));
      first.setLastModifiedSync(DateTime(2020));
      final size = first.lengthSync();
      expect(
        storeAutoArtSync(
          root: _auto,
          identity: b,
          slot: ArtSlot.cover,
          bytes: big,
          capBytes: size + size ~/ 2,
        ),
        isTrue,
      );
      expect(first.existsSync(), isFalse, reason: 'oldest trimmed');
      expect(
        File(autoArtFilePath(_auto, b, ArtSlot.cover)).existsSync(),
        isTrue,
      );
      expect(
        storeAutoArtSync(
          root: _auto,
          identity: a,
          slot: ArtSlot.hero,
          bytes: Uint8List.fromList([1, 2, 3]),
        ),
        isFalse,
      );
      expect(
        File(autoArtFilePath(_auto, a, ArtSlot.hero)).existsSync(),
        isFalse,
      );
      expect(
        Directory(_auto)
            .listSync(recursive: true)
            .where((e) => e.path.endsWith('.part')),
        isEmpty,
      );
    });
  });

  group('off means today', () {
    test('off: no client, no key read, nothing is read', () async {
      var created = 0;
      final creds = MemoryCredentials();
      final service =
          AutoArtService(
              root: _auto,
              client: () {
                created++;
                return FakeAutoArtClient()..forbidden = true;
              },
              credentials: creds,
            )
            ..queries = (() => [steamQuery('g', '440')])
            ..roots = (() => _roots)
            ..gate = true;
      addTearDown(service.dispose);
      service.runNow();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await service.idle;
      expect(created, 0);
      expect(creds.reads, 0);
      expect(service.counts.requests, 0);
      expect(service.readRoot, isNull);
      expect(
        autoArtStatus(
          enabled: false,
          counts: service.counts,
          last: service.last,
        ),
        'enabled=no queued=0 fetched=0 skipped_uncertain=0 skipped_manual=0 '
        'requests=0 last=idle',
      );
      service.enabled = true;
      service.enabled = false;
      await service.idle;
      expect(created, 0);
    });

    test('off: cached files on disk change nothing; fingerprints are the '
        'pre-M98 ones', () async {
      final f = File(autoArtFilePath(_auto, _id440, ArtSlot.cover));
      f.parent.createSync(recursive: true);
      f.writeAsBytesSync(fakePng());
      final q = steamQuery('g', '440');
      expect(resolveGameArtSync(q, _roots), GameArt.placeholder);
      expect(
        q.fingerprint,
        'art-v2|Game|windowsUri|steam://rungameid/440|null',
      );
      final cache = GameArtCache(
        customRoot: _custom,
        discoverRoots: () => _roots,
      );
      cache.lookup(q);
      await cache.idle;
      expect(cache.lookup(q), GameArt.placeholder);
      expect(GameArt.placeholder.toJson().containsKey('auto'), isFalse);
      cache.autoRoot = _auto;
      cache.lookup(q);
      await cache.idle;
      expect(cache.lookup(q)!.source, ArtSource.online);
      cache.autoRoot = null;
      cache.lookup(q);
      await cache.idle;
      expect(cache.lookup(q), GameArt.placeholder);
    });

    test(
      'under flutter test the production client refuses every request',
      () async {
        await expectLater(
          const NoNetworkAutoArtClient().get(_id440.apiUrl(ArtSlot.cover)),
          throwsA(isA<AutoArtFailure>()),
        );
      },
    );
  });

  test('log scrub: the key, URLs and titles never reach traces, the peer or '
      'the cache', () async {
    final lines = <String>[];
    final wasEnabled = ScanTrace.enabled;
    ScanTrace.enabled = true;
    ScanTrace.appendForTest = (path, line) async => lines.add(line);
    addTearDown(() {
      ScanTrace.enabled = wasEnabled;
      ScanTrace.appendForTest = null;
    });
    final client = FakeAutoArtClient({
      ...sgdbRoutesFor('440'),
      '/api/v2/grids/steam/570': const AutoArtResponse(statusCode: 429),
      '/api/v2/heroes/steam/570': const AutoArtResponse(statusCode: 401),
    });
    final service = await _run(client, [
      steamQuery('g', '440', name: 'Secret Title'),
      steamQuery('h', '570', name: 'Other Title'),
      romQuery('r', r'C:\Users\me\Roms\Private (USA).iso', name: 'Private'),
    ]);
    service.runNow();
    await service.idle;
    await ScanTrace.idle;
    final status = autoArtStatus(
      enabled: true,
      counts: service.counts,
      last: service.last,
    );
    final cacheText = Directory(_auto).existsSync()
        ? [
            for (final f in Directory(_auto).listSync(recursive: true))
              if (f is File && !f.path.endsWith('.png')) f.readAsStringSync(),
          ].join('\n')
        : '';
    final text = [...lines, status, cacheText].join('\n');
    expect(lines.where((l) => l.contains('autoart_')), isNotEmpty);
    for (final banned in [
      synthetic,
      synthetic.toUpperCase(),
      'Bearer',
      'http',
      'steamgriddb.com',
      '440',
      '570',
      'Secret',
      'Title',
      'Private',
      r'C:\',
      'Users',
      'token',
    ]) {
      expect(text.contains(banned), isFalse, reason: 'leaks "$banned"');
    }
  });

  group('IoAutoArtClient against a local fake server on 127.0.0.1', () {
    late HttpServer server;
    late Uri base;
    final hits = <String>[];
    final auth = <String, String?>{};

    setUp(() async {
      hits.clear();
      auth.clear();
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      base = Uri.parse('http://127.0.0.1:${server.port}');
      server.listen((request) async {
        final path = Uri.decodeComponent(request.uri.path);
        hits.add(path);
        auth[path] = request.headers.value(HttpHeaders.authorizationHeader);
        expect(request.headers.value(HttpHeaders.cookieHeader), isNull);
        final res = request.response;
        if (path.startsWith('/api/v2/')) {
          if (auth[path] != 'Bearer $synthetic') {
            res.statusCode = 401;
          } else if (path == '/api/v2/grids/steam/440') {
            res.headers.contentType = ContentType.json;
            res.write(
              '{"success":true,"data":[{"id":9,"url":"$base/cdn/grid/a.png",'
              '"author":{"name":"Fake"}}]}',
            );
          } else if (path == '/api/v2/heroes/steam/440') {
            res.headers.contentType = ContentType.json;
            res.write('{"success":true,"data":[]}');
          } else if (path == '/api/v2/logos/steam/440') {
            res.statusCode = 429;
            res.headers.set(HttpHeaders.retryAfterHeader, '7');
          } else if (path == '/api/v2/grids/steam/570') {
            res.headers.contentType = ContentType.json;
            res.add(Uint8List(AutoArtClient.maxJsonBytes + 10));
          } else {
            res.statusCode = 404;
          }
        } else if (path == '/cdn/grid/a.png') {
          res.headers.contentType = ContentType('image', 'png');
          res.add(fakePng());
        } else if (path == '/cdn/grid/html.png') {
          res.headers.contentType = ContentType('text', 'html');
          res.write('<html>captive portal</html>');
        } else if (path == '/cdn/grid/redirect.png') {
          res.statusCode = 302;
          res.headers.set(HttpHeaders.locationHeader, 'http://127.0.0.1:1/x');
        } else if (path == '/cdn/grid/big.png') {
          res.headers.contentType = ContentType('image', 'png');
          final chunk = Uint8List(1024 * 1024);
          for (var i = 0; i < 13; i++) {
            res.add(chunk);
          }
        } else {
          res.statusCode = 404;
        }
        await res.close();
      });
    });
    tearDown(() => server.close(force: true));

    test('key only on API requests; redirects, types and limits', () async {
      final client = IoAutoArtClient(loopback: base);
      final api = await client.get(
        _id440.apiUrl(ArtSlot.cover, loopback: base),
        bearer: synthetic,
      );
      expect(api.statusCode, 200);
      expect(api.contentType, 'application/json');
      final hit = parseSgdbFirstImage(api.bytes!, loopback: base)!;
      expect(hit.url.path, '/cdn/grid/a.png');
      final image = await client.get(hit.url);
      expect(image.contentType, 'image/png');
      expect(auth['/cdn/grid/a.png'], isNull, reason: 'no key to the CDN');
      expect(auth['/api/v2/grids/steam/440'], 'Bearer $synthetic');
      // A key for a non-API URL is refused before any socket.
      final before = hits.length;
      await expectLater(
        client.get(hit.url, bearer: synthetic),
        throwsA(isA<AutoArtFailure>()),
      );
      expect(hits.length, before);
      final html = await client.get(base.replace(path: '/cdn/grid/html.png'));
      expect(html.bytes, isNull);
      final redirect = await client.get(
        base.replace(path: '/cdn/grid/redirect.png'),
      );
      expect(redirect.statusCode, 302, reason: 'redirects are not followed');
      await expectLater(
        client.get(base.replace(path: '/cdn/grid/big.png')),
        throwsA(
          isA<AutoArtFailure>().having(
            (e) => e.kind,
            'kind',
            AutoArtFailureKind.oversize,
          ),
        ),
      );
      await expectLater(
        client.get(
          const AutoArtIdentity.steam('570')
              .apiUrl(ArtSlot.cover, loopback: base),
          bearer: synthetic,
        ),
        throwsA(
          isA<AutoArtFailure>().having(
            (e) => e.kind,
            'kind',
            AutoArtFailureKind.oversize,
          ),
        ),
      );
      final limited = await client.get(
        _id440.apiUrl(ArtSlot.logo, loopback: base),
        bearer: synthetic,
      );
      expect(limited.statusCode, 429);
      expect(limited.retryAfter, const Duration(seconds: 7));
      // With a loopback base, public URLs are refused before any socket.
      final n = hits.length;
      await expectLater(
        client.get(_id440.apiUrl(ArtSlot.cover), bearer: synthetic),
        throwsA(isA<AutoArtFailure>()),
      );
      expect(hits.length, n);
    });

    test('a full pass through the real client and the fake server', () async {
      final service =
          AutoArtService(
              root: _auto,
              loopback: base,
              client: () => IoAutoArtClient(loopback: base),
              credentials: MemoryCredentials(),
              sleep: (_) async {},
            )
            ..queries = (() => [steamQuery('g', '440')])
            ..roots = (() => _roots)
            ..enabled = true
            ..gate = true;
      addTearDown(service.dispose);
      await service.idle;
      expect(service.counts.fetched, 1);
      expect(service.counts.notFound, 1);
      expect(service.last, 'rate_limited');
      final art = resolveGameArtSync(
        steamQuery('g', '440'),
        _roots.withAutoRoot(_auto),
      );
      expect(art.sourceFor(ArtSlot.cover), ArtSource.online);
      for (final h in hits) {
        expect(h.startsWith('/api/v2/') || h.startsWith('/cdn/'), isTrue);
      }
    });

    test('a closed port reads as offline', () async {
      final dead = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final port = dead.port;
      await dead.close();
      final deadBase = Uri.parse('http://127.0.0.1:$port');
      final client = IoAutoArtClient(loopback: deadBase);
      await expectLater(
        client.get(
          _id440.apiUrl(ArtSlot.cover, loopback: deadBase),
          bearer: synthetic,
        ),
        throwsA(
          isA<AutoArtFailure>().having(
            (e) => e.kind,
            'kind',
            AutoArtFailureKind.offline,
          ),
        ),
      );
    });
  });
}

class _CountingClient implements AutoArtClient {
  _CountingClient(this.handler);
  final Future<AutoArtResponse> Function(Uri, String?) handler;
  @override
  Future<AutoArtResponse> get(Uri url, {String? bearer}) =>
      handler(url, bearer);
}
