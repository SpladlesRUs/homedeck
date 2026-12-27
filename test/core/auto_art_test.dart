import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/auto_art.dart';
import 'package:homedeck/core/game_art.dart';
import 'package:homedeck/core/game_art_cache.dart';
import 'package:homedeck/core/scan_trace.dart';
import 'package:path/path.dart' as p;

import '../helpers/auto_art_fake.dart';

// M98 automatic artwork. Every test uses a fake client or a local server on
// 127.0.0.1; nothing here reaches the internet.

late Directory _tmp;
late String _auto;
late String _custom;

ArtRoots get _roots => ArtRoots(customRoot: _custom);

AutoArtService _service(
  FakeAutoArtClient client,
  List<ArtQuery> queries, {
  List<Duration>? sleeps,
  int concurrency = 1,
}) {
  final service =
      AutoArtService(
          root: _auto,
          client: () => client,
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
}) async {
  final service = _service(
    client,
    queries,
    sleeps: sleeps,
    concurrency: concurrency,
  );
  service
    ..enabled = true
    ..gate = true;
  await service.idle;
  return service;
}

const _cover = '/440/library_600x900.jpg';
const _hero = '/440/library_hero.jpg';
const _logo = '/440/logo.png';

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
    test('a Steam appid is exact; its URLs are the fixed CDN assets', () {
      final match = autoArtMatchFor(steamQuery('a', '440'));
      expect(match.identity, const AutoArtIdentity.steam('440'));
      final id = match.identity!;
      expect(
        id.url(ArtSlot.cover).toString(),
        'https://shared.steamstatic.com/store_item_assets/steam/apps/440/library_600x900.jpg',
      );
      expect(id.url(ArtSlot.hero).path, endsWith('/440/library_hero.jpg'));
      expect(id.url(ArtSlot.logo).path, endsWith('/440/logo.png'));
      for (final slot in id.slots) {
        expect(autoArtUrlAllowed(id.url(slot)), isTrue);
        expect(id.url(slot).query, isEmpty);
      }
    });

    test('a ROM with a No-Intro name and a one-system extension is exact', () {
      final match = autoArtMatchFor(
        romQuery('r', r'D:\Roms\GB\Tetris (World) (Rev 1).gb'),
      );
      final id = match.identity!;
      expect(id.provider, AutoArtProvider.libretro);
      expect(id.system, 'Nintendo_-_Game_Boy');
      expect(id.slots, [ArtSlot.cover]);
      expect(
        id.url(ArtSlot.cover).toString(),
        'https://raw.githubusercontent.com/libretro-thumbnails/'
        'Nintendo_-_Game_Boy/master/Named_Boxarts/'
        'Tetris%20(World)%20(Rev%201).png',
      );
      expect(autoArtUrlAllowed(id.url(ArtSlot.cover)), isTrue);
      // libretro's rule: &*/:`<>?\|" become _.
      expect(
        autoArtMatchFor(romQuery('r2', '/roms/Q*bert: Qubes (USA).nes'))
            .identity!
            .key,
        'Q_bert_ Qubes (USA)',
      );
    });

    test('ambiguous or fuzzy candidates are uncertain (reason only)', () {
      expect(
        autoArtMatchFor(romQuery('a', '/roms/Final Fantasy VII (USA).iso'))
            .reason,
        'ambiguous_system',
      );
      expect(
        autoArtMatchFor(romQuery('b', '/roms/Sonic (USA).zip')).reason,
        'ambiguous_system',
      );
      expect(
        autoArtMatchFor(romQuery('c', '/roms/tetris.gb')).reason,
        'not_exact_name',
      );
      expect(
        autoArtMatchFor(romQuery('d', '/roms/(USA).gb')).reason,
        'not_exact_name',
      );
      expect(
        autoArtMatchFor(romQuery('e', '/roms/noext')).reason,
        'no_extension',
      );
      // Not Steam, not a ROM: no provider (not counted as uncertain).
      final exe = autoArtMatchFor(
        const ArtQuery(id: 'x', displayName: 'Tool', targetValue: r'C:\t.exe'),
      );
      expect(exe.identity, isNull);
      expect(exe.reason, isNull);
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
      expect(
        autoArtUrlAllowed(
          Uri.parse(
            'https://evil.example/store_item_assets/steam/apps/1/a.jpg',
          ),
        ),
        isFalse,
      );
      expect(
        autoArtUrlAllowed(
          Uri.parse(
            'https://shared.steamstatic.com/store_item_assets/steam/apps/1/a.jpg?key=1',
          ),
        ),
        isFalse,
      );
      expect(
        autoArtUrlAllowed(
          Uri.parse(
            'http://shared.steamstatic.com/store_item_assets/steam/apps/1/a.jpg',
          ),
        ),
        isFalse,
      );
    });
  });

  group('fake client', () {
    test('success: empty slots are fetched, validated and cached', () async {
      final client = FakeAutoArtClient({
        _cover: okJpeg(),
        _hero: okJpeg(),
        _logo: okPng(),
      });
      final changed = <String>{};
      final service = _service(client, [steamQuery('g1', '440')])
        ..onArtChanged = changed.addAll
        ..enabled = true
        ..gate = true;
      await service.idle;
      final c = service.counts;
      expect(c.queued, 3);
      expect(c.fetched, 3);
      expect(c.requests, 3);
      expect(service.last, 'done');
      expect(changed, {'g1'});
      const id = AutoArtIdentity.steam('440');
      for (final slot in id.slots) {
        final file = File(autoArtFilePath(_auto, id, slot));
        expect(file.existsSync(), isTrue, reason: '$slot');
        // Stored re-encoded as PNG, whatever the server sent.
        expect(file.readAsBytesSync().sublist(1, 4), 'PNG'.codeUnits);
        expect(
          File(autoArtSourcePath(_auto, id, slot)).readAsStringSync(),
          startsWith('provider=steam asset='),
        );
        expect(File('${file.path}.part').existsSync(), isFalse);
      }
      final art = resolveGameArtSync(
        steamQuery('g1', '440'),
        _roots.withAutoRoot(_auto),
      );
      expect(art.source, ArtSource.online);
      expect(art.autoSlots, {ArtSlot.cover, ArtSlot.hero, ArtSlot.logo});
      expect(art.sourceFor(ArtSlot.hero), ArtSource.online);
      expect(art.artCover, isNotNull);
      expect(
        autoArtStatus(enabled: true, counts: c, last: service.last),
        'enabled=yes queued=3 fetched=3 skipped_uncertain=0 skipped_manual=0 '
        'requests=3 last=done',
      );
    });

    test('two tiles with the same appid make one request per slot', () async {
      final client = FakeAutoArtClient({_cover: okPng()});
      final service = await _run(client, [
        steamQuery('a', '440'),
        steamQuery('b', '440'),
      ]);
      expect(
        client.requests.where((u) => u.path.endsWith(_cover)),
        hasLength(1),
      );
      expect(service.counts.requests, 3);
    });

    test('not found: a miss is remembered; only "now" asks again', () async {
      final client = FakeAutoArtClient();
      final service = await _run(client, [steamQuery('g', '440')]);
      expect(service.counts.notFound, 3);
      expect(service.counts.fetched, 0);
      expect(client.requests, hasLength(3));
      const id = AutoArtIdentity.steam('440');
      expect(
        File(autoArtMissPath(_auto, id, ArtSlot.cover)).existsSync(),
        isTrue,
      );
      expect(
        File(autoArtFilePath(_auto, id, ArtSlot.cover)).existsSync(),
        isFalse,
      );
      // Next session's background pass: nothing to ask.
      final next = await _run(client, [steamQuery('g', '440')]);
      expect(next.counts.requests, 0);
      expect(client.requests, hasLength(3));
      // "Download missing artwork now" retries, and a later success clears
      // the marker.
      client.routes[_cover] = okPng();
      next.runNow();
      await next.idle;
      expect(client.requests, hasLength(6));
      expect(next.counts.fetched, 1);
      expect(
        File(autoArtMissPath(_auto, id, ArtSlot.cover)).existsSync(),
        isFalse,
      );
    });

    test('ambiguous matches are skipped with no request', () async {
      final client = FakeAutoArtClient();
      final service = await _run(client, [
        romQuery('a', '/roms/Game (USA).iso'),
        romQuery('b', '/roms/mygame.gb'),
        romQuery('c', '/roms/Other (USA).7z'),
      ]);
      expect(client.requests, isEmpty);
      expect(service.counts.skippedUncertain, 3);
      expect(service.counts.queued, 0);
      expect(Directory(_auto).existsSync(), isFalse);
    });

    test('rate limited: Retry-After then backoff, three tries, then that '
        'provider stops for this pass', () async {
      const limited = AutoArtResponse(
        statusCode: 429,
        retryAfter: Duration(seconds: 3),
      );
      final client = FakeAutoArtClient({
        '/440/': limited,
        '/Named_Boxarts/Tetris (World).png': okPng(),
      });
      final sleeps = <Duration>[];
      final service = await _run(client, [
        steamQuery('s', '440'),
        steamQuery('t', '570'),
        romQuery('r', '/roms/Tetris (World).gb'),
      ], sleeps: sleeps);
      // Three tries for the first Steam slot only; the rest of Steam is
      // skipped; libretro still runs.
      expect(
        client.requests.where((u) => u.host == kSteamArtHost),
        hasLength(3),
      );
      expect(sleeps, [const Duration(seconds: 3), const Duration(seconds: 3)]);
      expect(service.last, 'rate_limited');
      expect(service.counts.fetched, 1);
      // No Retry-After: exponential.
      final client2 = FakeAutoArtClient({
        '/440/': const AutoArtResponse(statusCode: 503),
      });
      final sleeps2 = <Duration>[];
      await _run(client2, [steamQuery('s', '440')], sleeps: sleeps2);
      expect(sleeps2, [const Duration(seconds: 2), const Duration(seconds: 4)]);
      // A Retry-After over 60 s stops at once.
      final client3 = FakeAutoArtClient({
        '/440/': const AutoArtResponse(
          statusCode: 429,
          retryAfter: Duration(hours: 1),
        ),
      });
      final sleeps3 = <Duration>[];
      final s3 = await _run(client3, [steamQuery('s', '440')], sleeps: sleeps3);
      expect(sleeps3, isEmpty);
      expect(client3.requests, hasLength(1));
      expect(s3.last, 'rate_limited');
    });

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
      expect(service.counts.failed, 1);
      expect(
        autoArtSummary(
          enabled: true,
          counts: service.counts,
          last: service.last,
        ),
        'Stopped: no connection. 0 downloaded.',
      );
      // Nothing written, no miss markers (offline is not "not found").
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

    test('bad content type: nothing is written or marked', () async {
      final client = FakeAutoArtClient({
        _cover: AutoArtResponse(
          statusCode: 200,
          contentType: 'text/html',
          bytes: fakePng(),
        ),
        _hero: AutoArtResponse(
          statusCode: 200,
          contentType: 'application/x-msdownload',
          bytes: fakePng(),
        ),
        // Claims PNG, is not an image.
        _logo: AutoArtResponse(
          statusCode: 200,
          contentType: 'image/png',
          bytes: Uint8List.fromList('MZ\x90\x00 not an image'.codeUnits),
        ),
      });
      final service = await _run(client, [steamQuery('g', '440')]);
      expect(service.counts.fetched, 0);
      expect(service.counts.failed, 3);
      const id = AutoArtIdentity.steam('440');
      for (final slot in id.slots) {
        expect(File(autoArtFilePath(_auto, id, slot)).existsSync(), isFalse);
        expect(File(autoArtMissPath(_auto, id, slot)).existsSync(), isFalse);
      }
    });

    test(
      'oversize: refused by the client or by length; nothing written',
      () async {
        final client = FakeAutoArtClient({
          _cover: const AutoArtFailure(AutoArtFailureKind.oversize),
          _hero: AutoArtResponse(
            statusCode: 200,
            contentType: 'image/png',
            bytes: Uint8List(AutoArtClient.maxBytes + 1),
          ),
        });
        final service = await _run(client, [steamQuery('g', '440')]);
        expect(service.counts.fetched, 0);
        expect(service.counts.failed, 2);
        expect(service.counts.notFound, 1);
        const id = AutoArtIdentity.steam('440');
        expect(
          File(autoArtFilePath(_auto, id, ArtSlot.cover)).existsSync(),
          isFalse,
        );
        expect(
          File(autoArtFilePath(_auto, id, ArtSlot.hero)).existsSync(),
          isFalse,
        );
        expect(() => normalizeAutoArt(Uint8List(0)), throwsFormatException);
      },
    );

    test('concurrency stays within the limit', () async {
      var inFlight = 0;
      var peak = 0;
      final client = _CountingClient((url) async {
        inFlight++;
        peak = inFlight > peak ? inFlight : peak;
        await Future<void>.delayed(const Duration(milliseconds: 5));
        inFlight--;
        return okPng();
      });
      final service =
          AutoArtService(root: _auto, client: () => client, concurrency: 2)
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
        final client = FakeAutoArtClient({'/440/library_600x900.jpg': okPng()});
        // One job, two workers: both wait at the closed gate.
        final service = _service(client, [
          steamQuery('g', '440'),
        ], concurrency: 2);
        const id = AutoArtIdentity.steam('440');
        for (final slot in [ArtSlot.hero, ArtSlot.logo]) {
          markAutoArtMissingSync(_auto, id, slot);
        }
        service
          ..enabled = true
          ..gate = true
          ..gate = false; // a scan starts while the pass is planning
        await Future<void>.delayed(const Duration(milliseconds: 5));
        expect(client.requests, isEmpty);
        service.gate = true;
        await service.idle;
        expect(service.last, 'done');
        expect(service.counts.fetched, 1);
        expect(client.requests, hasLength(1));
      },
    );

    test(
      'a closed gate (scan running) holds requests until it opens',
      () async {
        final client = FakeAutoArtClient({'/440/': okPng()});
        final service = _service(client, [steamQuery('g', '440')])
          ..enabled = true;
        await Future<void>.delayed(Duration.zero);
        expect(service.running, isFalse);
        expect(client.requests, isEmpty);
        service.gate = true;
        await service.idle;
        expect(client.requests, hasLength(3));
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

    test('user overrides and reset markers are skipped (counted) and win in '
        'resolution, also after a rescan re-resolves', () async {
      ownedCover('g');
      resetHero('g');
      final client = FakeAutoArtClient({'/440/': okPng()});
      final service = await _run(client, [steamQuery('g', '440')]);
      expect(service.counts.skippedManual, 2);
      expect(client.requests.map((u) => u.path.split('/').last), ['logo.png']);
      // Even if art for those slots were cached, it is not used.
      const id = AutoArtIdentity.steam('440');
      for (final slot in [ArtSlot.cover, ArtSlot.hero]) {
        final f = File(autoArtFilePath(_auto, id, slot));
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
      // A rescan (new cache instance, new session) resolves the same.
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
      // The user's file is byte-for-byte untouched.
      expect(File(owned).readAsBytesSync(), before);
      // Trimming the cache never touches the user's art folder.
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
        final client = FakeAutoArtClient({'/440/': okPng()});
        final service = AutoArtService(root: _auto, client: () => client)
          ..queries = (() => [steamQuery('g', '440')])
          ..roots = (() => roots)
          ..enabled = true
          ..gate = true;
        addTearDown(service.dispose);
        await service.idle;
        expect(
          client.requests.map((u) => u.path.split('/').last),
          unorderedEquals(['library_hero.jpg', 'logo.png']),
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
        final client = FakeAutoArtClient({'/440/': okPng()});
        await _run(client, [steamQuery('g', '440')]);
        expect(client.requests, hasLength(3));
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
      // Invalid bytes leave no file behind.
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
    test('off: no client is ever created and nothing is read', () async {
      var created = 0;
      final service =
          AutoArtService(
              root: _auto,
              client: () {
                created++;
                return FakeAutoArtClient()..forbidden = true;
              },
            )
            ..queries = (() => [steamQuery('g', '440')])
            ..roots = (() => _roots)
            ..gate = true;
      addTearDown(service.dispose);
      service.runNow();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await service.idle;
      expect(created, 0);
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
      // Turning it off mid-way stops before the next request.
      service.enabled = true;
      service.enabled = false;
      await service.idle;
      expect(created, 0);
    });

    test('off: cached files on disk change nothing; fingerprints are the '
        'pre-M98 ones', () async {
      const id = AutoArtIdentity.steam('440');
      final f = File(autoArtFilePath(_auto, id, ArtSlot.cover));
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
      // On, then off again: back to the placeholder.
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
          const NoNetworkAutoArtClient().get(
            const AutoArtIdentity.steam('1').url(ArtSlot.cover),
          ),
          throwsA(isA<AutoArtFailure>()),
        );
      },
    );
  });

  test('log scrub: traces and the peer carry counts and codes only', () async {
    final lines = <String>[];
    final wasEnabled = ScanTrace.enabled;
    ScanTrace.enabled = true;
    ScanTrace.appendForTest = (path, line) async => lines.add(line);
    addTearDown(() {
      ScanTrace.enabled = wasEnabled;
      ScanTrace.appendForTest = null;
    });
    final client = FakeAutoArtClient({
      '/440/library_600x900.jpg': okPng(),
      '/570/': const AutoArtResponse(statusCode: 429),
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
    final text = [...lines, status].join('\n');
    expect(lines.where((l) => l.contains('autoart_')), isNotEmpty);
    for (final banned in [
      'http',
      'steamstatic',
      'githubusercontent',
      '440',
      '570',
      'Secret',
      'Title',
      'Private',
      r'C:\',
      'Users',
      'Bearer',
      'key=',
      'token',
    ]) {
      expect(text.contains(banned), isFalse, reason: 'leaks "$banned"');
    }
  });

  group('IoAutoArtClient against a local fake server on 127.0.0.1', () {
    late HttpServer server;
    late Uri base;
    final hits = <String>[];

    setUp(() async {
      hits.clear();
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      base = Uri.parse('http://127.0.0.1:${server.port}');
      server.listen((request) async {
        hits.add(request.uri.path);
        expect(request.headers.value(HttpHeaders.authorizationHeader), isNull);
        expect(request.headers.value(HttpHeaders.cookieHeader), isNull);
        final res = request.response;
        final path = Uri.decodeComponent(request.uri.path);
        if (path.endsWith('/440/library_600x900.jpg')) {
          res.headers.contentType = ContentType('image', 'jpeg');
          res.add(fakeJpeg());
        } else if (path.endsWith('/440/logo.png')) {
          res.headers.contentType = ContentType('text', 'html');
          res.write('<html>captive portal</html>');
        } else if (path.endsWith('/440/library_hero.jpg')) {
          res.statusCode = 302;
          res.headers.set(HttpHeaders.locationHeader, 'http://127.0.0.1:1/x');
        } else if (path.endsWith('/570/library_600x900.jpg')) {
          res.headers.contentType = ContentType('image', 'png');
          // Streamed (no length) and over the limit.
          final chunk = Uint8List(1024 * 1024);
          for (var i = 0; i < 13; i++) {
            res.add(chunk);
          }
        } else if (path.endsWith('/570/library_hero.jpg')) {
          res.statusCode = 429;
          res.headers.set(HttpHeaders.retryAfterHeader, '7');
        } else if (path.contains('Named_Boxarts')) {
          res.headers.contentType = ContentType('image', 'png');
          res.add(fakePng());
        } else {
          res.statusCode = 404;
        }
        await res.close();
      });
    });
    tearDown(() => server.close(force: true));

    test('responses, redirects, types and limits', () async {
      final client = IoAutoArtClient(loopback: base);
      const steam = AutoArtIdentity.steam('440');
      final ok = await client.get(steam.url(ArtSlot.cover, loopback: base));
      expect(ok.statusCode, 200);
      expect(ok.contentType, 'image/jpeg');
      expect(ok.bytes, isNotEmpty);
      final html = await client.get(steam.url(ArtSlot.logo, loopback: base));
      expect(html.contentType, 'text/html');
      expect(html.bytes, isNull);
      final redirect = await client.get(
        steam.url(ArtSlot.hero, loopback: base),
      );
      expect(redirect.statusCode, 302, reason: 'redirects are not followed');
      await expectLater(
        client.get(
          const AutoArtIdentity.steam('570').url(ArtSlot.cover, loopback: base),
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
        const AutoArtIdentity.steam('570').url(ArtSlot.hero, loopback: base),
      );
      expect(limited.statusCode, 429);
      expect(limited.retryAfter, const Duration(seconds: 7));
      final missing = await client.get(
        const AutoArtIdentity.steam('999').url(ArtSlot.cover, loopback: base),
      );
      expect(missing.statusCode, 404);
      // With a loopback base, a public URL is refused before any socket.
      final before = hits.length;
      await expectLater(
        client.get(steam.url(ArtSlot.cover)),
        throwsA(isA<AutoArtFailure>()),
      );
      expect(hits.length, before);
    });

    test('a full pass through the real client and the fake server', () async {
      final service =
          AutoArtService(
              root: _auto,
              loopback: base,
              client: () => IoAutoArtClient(loopback: base),
            )
            ..queries = (() => [
              steamQuery('g', '440'),
              romQuery('r', '/roms/Tetris (World) (Rev 1).gb'),
            ])
            ..roots = (() => _roots)
            ..enabled = true
            ..gate = true;
      addTearDown(service.dispose);
      await service.idle;
      expect(service.counts.fetched, 2);
      expect(service.counts.requests, 4);
      expect(
        hits.every(
          (h) => h.startsWith('/steam/') || h.startsWith('/libretro/'),
        ),
        isTrue,
      );
      final art = resolveGameArtSync(
        romQuery('r', '/roms/Tetris (World) (Rev 1).gb'),
        _roots.withAutoRoot(_auto),
      );
      expect(art.source, ArtSource.online);
    });

    test('a closed port reads as offline', () async {
      final dead = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final port = dead.port;
      await dead.close();
      final deadBase = Uri.parse('http://127.0.0.1:$port');
      final client = IoAutoArtClient(loopback: deadBase);
      await expectLater(
        client.get(
          const AutoArtIdentity.steam('1')
              .url(ArtSlot.cover, loopback: deadBase),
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
  final Future<AutoArtResponse> Function(Uri) handler;
  @override
  Future<AutoArtResponse> get(Uri url) => handler(url);
}
