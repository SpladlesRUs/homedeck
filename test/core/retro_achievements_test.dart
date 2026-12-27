import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/models/app_platform.dart';
import 'package:homedeck/core/models/app_record.dart';
import 'package:homedeck/core/models/launch_target.dart';
import 'package:homedeck/core/models/tile_kind.dart';
import 'package:homedeck/core/off_thread.dart';
import 'package:homedeck/core/retro_achievements.dart';
import 'package:homedeck/core/retro_hash.dart';
import 'package:homedeck/core/retro_service.dart';
import 'package:homedeck/core/retro_signin.dart';
import 'package:homedeck/core/scan_trace.dart';
import 'package:homedeck/platform/retro_credentials.dart';
import 'package:path/path.dart' as p;

import '../helpers/retro_fake.dart';

String _md5(List<int> bytes) => md5.convert(bytes).toString();

AppRecord _romApp(String id, String path) => AppRecord(
  id: id,
  displayName: 'ROM $id',
  position: 0,
  kind: TileKind.emulated,
  targets: {
    AppPlatform.windows: LaunchTarget(
      platform: AppPlatform.windows,
      kind: LaunchTargetKind.windowsEmulated,
      value: '',
      romPath: path,
      argsTemplate: '{rom}',
    ),
  },
);

AppRecord _exeApp(String id) => AppRecord(
  id: id,
  displayName: 'Exe $id',
  position: 1,
  kind: TileKind.native,
  targets: {
    AppPlatform.windows: LaunchTarget(
      platform: AppPlatform.windows,
      kind: LaunchTargetKind.windowsExecutable,
      value: r'C:\Games\game.exe',
    ),
  },
);

/// Lets queued service work (isolate stand-in, fake transport) finish.
Future<void> _settle(RetroService service) async {
  for (var i = 0; i < 50; i++) {
    await Future<void>.delayed(Duration.zero);
    if (!service.refreshing && !service.busy) {
      await Future<void>.delayed(Duration.zero);
      return;
    }
  }
}

void main() {
  group('ROM hashes (rcheevos rules)', () {
    test('whole-file consoles hash the file', () {
      final bytes = fakeRomBytes();
      expect(retroHashBytes(RetroConsole.gameBoy, bytes), _md5(bytes));
      expect(retroHashBytes(RetroConsole.gameBoyAdvance, bytes), _md5(bytes));
      expect(retroHashBytes(RetroConsole.megaDrive, bytes), _md5(bytes));
    });

    test('NES skips the 16-byte iNES header', () {
      final body = fakeRomBytes(3);
      final headered = Uint8List.fromList([
        0x4E,
        0x45,
        0x53,
        0x1A,
        ...List<int>.filled(12, 7),
        ...body,
      ]);
      expect(retroHashBytes(RetroConsole.nintendo, headered), _md5(body));
      expect(retroHashBytes(RetroConsole.nintendo, body), _md5(body));
    });

    test('SNES skips a 512-byte copier header only when the size says so', () {
      final body = Uint8List(0x2000 * 2);
      for (var i = 0; i < body.length; i++) {
        body[i] = i & 0xFF;
      }
      final headered = Uint8List.fromList([
        ...List<int>.filled(512, 1),
        ...body,
      ]);
      expect(retroHashBytes(RetroConsole.superNintendo, headered), _md5(body));
      expect(retroHashBytes(RetroConsole.superNintendo, body), _md5(body));
    });

    test('N64 v64 and n64 byte orders hash as z64', () {
      final z64 = Uint8List.fromList([0x80, 0x37, 0x12, 0x40, 1, 2, 3, 4]);
      final v64 = Uint8List.fromList([0x37, 0x80, 0x40, 0x12, 2, 1, 4, 3]);
      final n64 = Uint8List.fromList([0x40, 0x12, 0x37, 0x80, 4, 3, 2, 1]);
      final expected = _md5(z64);
      expect(retroHashBytes(RetroConsole.nintendo64, z64), expected);
      expect(retroHashBytes(RetroConsole.nintendo64, v64), expected);
      expect(retroHashBytes(RetroConsole.nintendo64, n64), expected);
      expect(
        retroHashBytes(RetroConsole.nintendo64, Uint8List.fromList([1, 2])),
        isNull,
      );
    });

    test('Lynx skips its 64-byte header', () {
      final body = fakeRomBytes(5);
      final headered = Uint8List.fromList([
        0x4C,
        0x59,
        0x4E,
        0x58,
        0x00,
        ...List<int>.filled(59, 0),
        ...body,
      ]);
      expect(retroHashBytes(RetroConsole.atariLynx, headered), _md5(body));
    });

    test('only hashable cartridge types map to a console', () {
      expect(retroConsoleForPath(r'C:\Roms\a.gb'), RetroConsole.gameBoy);
      expect(retroConsoleForPath(r'C:\Roms\a.SFC'), RetroConsole.superNintendo);
      expect(retroConsoleForPath(r'C:\Roms\a.iso'), isNull);
      expect(retroConsoleForPath(r'C:\Roms\a.zip'), isNull);
      expect(retroConsoleForPath(r'C:\Roms\a.chd'), isNull);
      expect(retroConsoleForPath(r'C:\Roms.gb\noext'), isNull);
    });
  });

  group('loopback override', () {
    test('accepts only a loopback http origin', () {
      expect(
        retroLoopbackOrigin('http://127.0.0.1:8137'),
        Uri.parse('http://127.0.0.1:8137'),
      );
      expect(retroLoopbackOrigin('http://localhost:9000/'), isNotNull);
      expect(retroLoopbackOrigin(null), isNull);
      expect(retroLoopbackOrigin(''), isNull);
      expect(retroLoopbackOrigin('https://retroachievements.org'), isNull);
      expect(retroLoopbackOrigin('http://127.0.0.1.example.com'), isNull);
      expect(retroLoopbackOrigin('http://user@127.0.0.1:1'), isNull);
      expect(retroLoopbackOrigin('http://127.0.0.1:1/API?x=1'), isNull);
      expect(retroLoopbackOrigin('ftp://127.0.0.1:1'), isNull);
    });

    test('the production origin is retroachievements.org over https', () {
      final transport = FakeRetroTransport();
      final client = RetroClient(transport: transport);
      expect(client.origin, kRetroApiOrigin);
      expect(kRetroApiOrigin.scheme, 'https');
      expect(kRetroApiOrigin.host, 'retroachievements.org');
    });
  });

  group('fake client', () {
    test(
      'success: profile, hash list, completion and recent unlocks',
      () async {
        final transport = FakeRetroTransport();
        final client = RetroClient(transport: transport);
        final profile = await client.profile(
          const RetroCredentials(user: 'fakeuser01', apiKey: kFakeRetroKey),
        );
        expect(profile.user, kFakeRetroUser);
        expect(profile.ulid, kFakeRetroUlid);
        final index = await client.hashIndex(
          fakeCredentials,
          RetroConsole.gameBoy,
        );
        expect(index[fakeRomHash()]?.id, kFakeRetroGameId);
        expect(index[fakeRomHash()]?.achievements, 40);
        final completion = await client.completion(fakeCredentials);
        expect(completion[kFakeRetroGameId]?.awarded, 12);
        expect(completion[kFakeRetroGameId]?.total, 40);
        final recent = await client.recent(fakeCredentials);
        expect(recent.single.title, 'First Synthetic Step');
        expect(recent.single.at, DateTime.utc(2026, 12, 20, 10));
        expect(client.requestCount, 4);
        // The key travels only as `y`; user queries use the ULID.
        final last = transport.requests.last;
        expect(last.queryParameters['y'], kFakeRetroKey);
        expect(last.queryParameters['u'], kFakeRetroUlid);
        expect(transport.requests.first.path, '/API/API_GetUserProfile.php');
      },
    );

    test(
      'bad key: 401, 403, 404, an empty profile or an auth message',
      () async {
        for (final answer in <FakeAnswer>[
          const FakeAnswer.status(401),
          const FakeAnswer.status(403),
          const FakeAnswer.status(404),
          const FakeAnswer.json(<String, Object?>{}),
          const FakeAnswer.json({'message': 'Unauthenticated.'}),
        ]) {
          final client = RetroClient(
            transport: FakeRetroTransport(
              answers: {'API_GetUserProfile': answer},
            ),
          );
          await expectLater(
            client.profile(fakeCredentials),
            throwsA(
              isA<RetroFailure>().having(
                (f) => f.kind,
                'kind',
                RetroFailureKind.badKey,
              ),
            ),
          );
          // A refused key is not a reason to back off.
          expect(client.blockedUntil, isNull);
        }
      },
    );

    test(
      'rate limited: backs off (Retry-After) without asking again',
      () async {
        var now = DateTime.utc(2026, 12, 27, 12);
        final transport = FakeRetroTransport(
          answers: {
            'API_GetUserProfile': const FakeAnswer.status(
              429,
              retryAfter: Duration(minutes: 2),
            ),
          },
        );
        final client = RetroClient(transport: transport, clock: () => now);
        await expectLater(
          client.profile(fakeCredentials),
          throwsA(
            isA<RetroFailure>()
                .having((f) => f.kind, 'kind', RetroFailureKind.rateLimited)
                .having((f) => f.backoff, 'backoff', isFalse),
          ),
        );
        expect(client.blockedUntil, now.add(const Duration(minutes: 2)));
        await expectLater(
          client.profile(fakeCredentials),
          throwsA(
            isA<RetroFailure>()
                .having((f) => f.kind, 'kind', RetroFailureKind.rateLimited)
                .having((f) => f.backoff, 'backoff', isTrue),
          ),
        );
        expect(transport.requests, hasLength(1));
        now = now.add(const Duration(minutes: 3));
        transport.answers['API_GetUserProfile'] =
            FakeRetroTransport.successAnswers(
              romHash: fakeRomHash(),
            )['API_GetUserProfile']!;
        expect((await client.profile(fakeCredentials)).user, kFakeRetroUser);
        expect(transport.requests, hasLength(2));
        expect(client.blockedUntil, isNull);
      },
    );

    test('offline: a socket error is offline, then doubling backoff', () async {
      var now = DateTime.utc(2026, 12, 27, 12);
      final transport = FakeRetroTransport(
        answers: {'API_GetUserProfile': const FakeAnswer.offline()},
      );
      final client = RetroClient(transport: transport, clock: () => now);
      await expectLater(
        client.profile(fakeCredentials),
        throwsA(
          isA<RetroFailure>().having(
            (f) => f.kind,
            'kind',
            RetroFailureKind.offline,
          ),
        ),
      );
      expect(client.blockedUntil, now.add(const Duration(seconds: 30)));
      now = now.add(const Duration(seconds: 31));
      await expectLater(
        client.profile(fakeCredentials),
        throwsA(isA<RetroFailure>()),
      );
      expect(client.blockedUntil, now.add(const Duration(seconds: 60)));
      expect(transport.requests, hasLength(2));
    });

    test('timeout: a request with no answer gives up in time', () async {
      final transport = FakeRetroTransport(
        answers: {'API_GetUserProfile': const FakeAnswer.hang()},
      );
      final client = RetroClient(
        transport: transport,
        timeout: const Duration(milliseconds: 40),
      );
      final watch = Stopwatch()..start();
      await expectLater(
        client.profile(fakeCredentials),
        throwsA(
          isA<RetroFailure>().having(
            (f) => f.kind,
            'kind',
            RetroFailureKind.timeout,
          ),
        ),
      );
      expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
      expect(client.blockedUntil, isNotNull);
    });

    test('server errors and unreadable answers are server failures', () async {
      for (final answer in <FakeAnswer>[
        const FakeAnswer.status(500),
        const FakeAnswer.status(302),
        const FakeAnswer.json('not a profile'),
      ]) {
        final client = RetroClient(
          transport: FakeRetroTransport(
            answers: {'API_GetUserProfile': answer},
          ),
        );
        await expectLater(
          client.profile(fakeCredentials),
          throwsA(
            isA<RetroFailure>().having(
              (f) => f.kind,
              'kind',
              RetroFailureKind.server,
            ),
          ),
        );
      }
    });

    test('failures never carry the key, the user name or the URL', () async {
      for (final kind in RetroFailureKind.values) {
        final failure = RetroFailure(kind);
        for (final text in [
          failure.message,
          failure.toString(),
          failure.code,
        ]) {
          expect(text, isNot(contains(kFakeRetroKey)));
          expect(text, isNot(contains(kFakeRetroUser)));
          expect(text, isNot(contains('http')));
          expect(text, isNot(contains('y=')));
        }
      }
    });
  });

  group('credential store', () {
    test('records round-trip; toString is redacted', () {
      final encoded = fakeCredentials.encode();
      final decoded = RetroCredentials.decode(encoded)!;
      expect(decoded.user, kFakeRetroUser);
      expect(decoded.apiKey, kFakeRetroKey);
      expect(decoded.ulid, kFakeRetroUlid);
      expect(decoded.target, kFakeRetroUlid);
      expect(fakeCredentials.toString(), 'RetroCredentials(<redacted>)');
      expect('$fakeCredentials', isNot(contains(kFakeRetroKey)));
      expect('$fakeCredentials', isNot(contains(kFakeRetroUser)));
    });

    test('garbage, other versions and bad values decode to null', () {
      expect(RetroCredentials.decode('nope'), isNull);
      expect(RetroCredentials.decode('{"v":2,"user":"a1","key":"x"}'), isNull);
      expect(
        RetroCredentials.decode(
          '{"v":1,"user":"bad name!","key":"$kFakeRetroKey"}',
        ),
        isNull,
      );
      expect(
        RetroCredentials.decode('{"v":1,"user":"$kFakeRetroUser","key":"k"}'),
        isNull,
      );
    });

    test('the Windows store keeps one fixed Credential Manager target', () {
      expect(
        WindowsRetroCredentialStore.target,
        'HortonPress/HomeDeck/RetroAchievements',
      );
    });

    test('sign-in saves to the store; a refused key saves nothing', () async {
      final store = MemoryRetroCredentialStore();
      final transport = FakeRetroTransport(
        answers: {'API_GetUserProfile': const FakeAnswer.status(401)},
      );
      final service = RetroService(
        store: store,
        client: RetroClient(transport: transport),
      );
      await service.load();
      expect(service.signedIn, isFalse);
      final refused = await service.signIn(kFakeRetroUser, kFakeRetroKey);
      expect(refused, RetroFailure(RetroFailureKind.badKey).message);
      expect(store.value, isNull);
      expect(store.writes, 0);
      expect(service.signedIn, isFalse);
      expect(service.last, 'bad_key');

      transport.answers.addAll(
        FakeRetroTransport.successAnswers(romHash: fakeRomHash()),
      );
      expect(await service.signIn('fakeuser01', kFakeRetroKey), isNull);
      expect(service.signedIn, isTrue);
      // The site's casing and the ULID are saved.
      expect(store.value?.user, kFakeRetroUser);
      expect(store.value?.apiKey, kFakeRetroKey);
      expect(store.value?.ulid, kFakeRetroUlid);
      expect(service.userName, kFakeRetroUser);
    });

    test(
      'a malformed user name or key is refused before any request',
      () async {
        final transport = FakeRetroTransport();
        final service = RetroService(
          store: MemoryRetroCredentialStore(),
          client: RetroClient(transport: transport),
        );
        expect(await service.signIn('a b', kFakeRetroKey), isNotNull);
        expect(await service.signIn(kFakeRetroUser, 'short'), isNotNull);
        expect(transport.requests, isEmpty);
      },
    );

    test('a store that cannot write leaves HomeDeck signed out', () async {
      final store = FlakyRetroStore()..failWrite = true;
      final service = RetroService(
        store: store,
        client: RetroClient(transport: FakeRetroTransport()),
      );
      expect(await service.signIn(kFakeRetroUser, kFakeRetroKey), isNotNull);
      expect(service.signedIn, isFalse);
      expect(service.last, 'store_failed');
    });

    test('a saved sign-in is read back at load', () async {
      final service = RetroService(
        store: MemoryRetroCredentialStore(fakeCredentials),
        client: RetroClient(transport: FakeRetroTransport()),
      );
      await service.load();
      expect(service.signedIn, isTrue);
      expect(service.requests, 0, reason: 'loading reads no network');
    });
  });

  group('service', () {
    late Directory temp;
    late String romPath;

    setUp(() {
      temp = Directory.systemTemp.createTempSync('homedeck_retro_');
      romPath = p.join(temp.path, 'Synthetic Quest.gb');
      File(romPath).writeAsBytesSync(fakeRomBytes());
    });

    tearDown(() {
      if (temp.existsSync()) {
        temp.deleteSync(recursive: true);
      }
    });

    RetroService signedIn(FakeRetroTransport transport, {String? cache}) =>
        RetroService(
          store: MemoryRetroCredentialStore(fakeCredentials),
          client: RetroClient(transport: transport),
          cacheDirectory: cache,
        );

    test('signed out: zero requests, no cache, nothing shown', () async {
      final transport = FakeRetroTransport();
      final cache = p.join(temp.path, 'retroachievements');
      final service = RetroService(
        store: MemoryRetroCredentialStore(),
        client: RetroClient(transport: transport),
        cacheDirectory: cache,
      );
      await service.load();
      final apps = [_romApp('a', romPath), _exeApp('b')];
      for (var i = 0; i < 5; i++) {
        service.refresh(apps, force: true);
        await _settle(service);
      }
      expect(transport.requests, isEmpty);
      expect(service.requests, 0);
      expect(Directory(cache).existsSync(), isFalse);
      expect(service.progressFor(apps.first).state, RetroGameState.unsupported);
      expect(retroDetailLine(service.progressFor(apps.first)), isNull);
      expect(service.trophyRows(apps), isEmpty);
      expect(service.status(), contains('signed_in=no'));
      expect(service.status(), contains('requests=0'));
    });

    test('signed in: matches by hash and reads progress once', () async {
      final transport = FakeRetroTransport();
      final cache = p.join(temp.path, 'retroachievements');
      final service = signedIn(transport, cache: cache);
      await service.load();
      final app = _romApp('a', romPath);
      expect(service.progressFor(app).state, RetroGameState.loading);
      service.refresh([app, _exeApp('b')]);
      await _settle(service);
      final progress = service.progressFor(app);
      expect(progress.state, RetroGameState.ready);
      expect(progress.gameId, kFakeRetroGameId);
      expect(progress.awarded, 12);
      expect(progress.total, 40);
      expect(retroDetailLine(progress), '12 / 40 unlocked  ·  30%');
      expect(transport.count('API_GetGameList'), 1);
      expect(transport.count('API_GetUserCompletionProgress'), 1);
      expect(transport.count('API_GetUserRecentAchievements'), 1);
      final rows = service.trophyRows([app]);
      expect(rows.single.appId, 'ra:$kFakeRetroGameId');
      expect(rows.single.data.unlocked, 12);
      expect(rows.single.data.total, 40);
      expect(rows.single.data.sourceLabel, 'RetroAchievements');
      expect(rows.single.data.recent.single.name, 'First Synthetic Step');
      // Minimal volume: a second look within 10 minutes asks nothing.
      service.refresh([app]);
      await _settle(service);
      expect(transport.requests, hasLength(3));
      expect(service.status(), contains('matched=1'));
    });

    test(
      'real isolates (production runner): hash, match, cache, read back',
      () async {
        // Unit tests otherwise run inline; production hashes and does cache
        // IO in an isolate, so the closures must carry only sendable values.
        final cache = p.join(temp.path, 'retroachievements');
        Future<void> until(bool Function() done) async {
          for (var i = 0; i < 250 && !done(); i++) {
            await Future<void>.delayed(const Duration(milliseconds: 20));
          }
        }

        final service = RetroService(
          store: MemoryRetroCredentialStore(fakeCredentials),
          client: RetroClient(transport: FakeRetroTransport()),
          cacheDirectory: cache,
          offThread: runInIsolate,
        );
        // The app's listener reaches the widget tree; an unsendable
        // ReceivePort stands in for it, so an isolate message that carried
        // the service would fail here.
        final port = ReceivePort();
        addTearDown(port.close);
        service.addListener(() => port.hashCode);
        await service.load();
        final app = _romApp('a', romPath);
        service.refresh([app]);
        await until(
          () => service.progressFor(app).state == RetroGameState.ready,
        );
        expect(service.progressFor(app).state, RetroGameState.ready);
        await until(() => !service.refreshing);
        expect(File(p.join(cache, 'progress.json')).existsSync(), isTrue);
        final again = RetroService(
          store: MemoryRetroCredentialStore(fakeCredentials),
          client: RetroClient(transport: FakeRetroTransport()),
          cacheDirectory: cache,
          offThread: runInIsolate,
        );
        again.addListener(() => port.hashCode);
        await again.load();
        again.refresh([app]);
        await until(() => again.progressFor(app).state == RetroGameState.ready);
        expect(again.progressFor(app).awarded, 12);
        expect(again.requests, 0);
        // Its cache write runs in an isolate: let it finish before tearDown
        // deletes the folder (Windows refuses to delete an open file).
        await until(() => !again.refreshing);
        expect(again.refreshing, isFalse);
      },
    );

    test(
      'cached across runs: the hash list and progress come from disk',
      () async {
        final cache = p.join(temp.path, 'retroachievements');
        final first = signedIn(FakeRetroTransport(), cache: cache);
        await first.load();
        final app = _romApp('a', romPath);
        first.refresh([app]);
        await _settle(first);
        expect(first.progressFor(app).state, RetroGameState.ready);
        final transport = FakeRetroTransport();
        final second = signedIn(transport, cache: cache);
        await second.load();
        second.refresh([app]);
        await _settle(second);
        expect(second.progressFor(app).awarded, 12);
        expect(transport.requests, isEmpty, reason: 'fresh cache, no requests');
      },
    );

    test('an unmatched ROM asks for the hash list only', () async {
      final other = p.join(temp.path, 'Unknown.gb');
      File(other).writeAsBytesSync(fakeRomBytes(9));
      final transport = FakeRetroTransport();
      final service = signedIn(transport);
      await service.load();
      final app = _romApp('x', other);
      service.refresh([app]);
      await _settle(service);
      expect(service.progressFor(app).state, RetroGameState.noMatch);
      expect(transport.count('API_GetGameList'), 1);
      expect(transport.count('API_GetUserCompletionProgress'), 0);
    });

    test('offline: the ROM shows unavailable; saved progress stays', () async {
      final transport = FakeRetroTransport(
        answers: {'API_GetGameList': const FakeAnswer.offline()},
      );
      final service = signedIn(transport);
      await service.load();
      final app = _romApp('a', romPath);
      service.refresh([app]);
      await _settle(service);
      expect(service.progressFor(app).state, RetroGameState.unavailable);
      expect(service.last, 'offline');
      expect(service.signedIn, isTrue);
      // Backoff: an immediate retry sends nothing.
      service.refresh([app], force: true);
      await _settle(service);
      expect(transport.requests, hasLength(1));
    });

    test(
      'sign-out deletes the credential and every cached file and value',
      () async {
        final store = MemoryRetroCredentialStore(fakeCredentials);
        final cache = p.join(temp.path, 'retroachievements');
        final service = RetroService(
          store: store,
          client: RetroClient(transport: FakeRetroTransport()),
          cacheDirectory: cache,
        );
        await service.load();
        final app = _romApp('a', romPath);
        service.refresh([app]);
        await _settle(service);
        expect(Directory(cache).listSync(), isNotEmpty);
        expect(service.progressFor(app).state, RetroGameState.ready);

        expect(await service.signOut(), isTrue);
        expect(store.value, isNull);
        expect(store.removes, 1);
        expect(Directory(cache).existsSync(), isFalse);
        expect(service.signedIn, isFalse);
        expect(service.userName, isNull);
        expect(service.progressFor(app).state, RetroGameState.unsupported);
        expect(service.trophyRows([app]), isEmpty);
        expect(service.status(), contains('matched=0'));
        expect(service.last, 'signed_out');
        // Signing in again starts from nothing (the old cache is gone).
        final transport = FakeRetroTransport();
        final again = RetroService(
          store: store,
          client: RetroClient(transport: transport),
          cacheDirectory: cache,
        );
        expect(await again.signIn(kFakeRetroUser, kFakeRetroKey), isNull);
        again.refresh([app]);
        await _settle(again);
        expect(transport.count('API_GetGameList'), 1);
      },
    );

    test(
      'sign-out during a refresh: nothing is written back afterwards',
      () async {
        final cache = p.join(temp.path, 'retroachievements');
        final transport = FakeRetroTransport(
          answers: {
            ...FakeRetroTransport.successAnswers(romHash: fakeRomHash()),
            'API_GetUserCompletionProgress': const FakeAnswer.hang(),
          },
        );
        final service = RetroService(
          store: MemoryRetroCredentialStore(fakeCredentials),
          client: RetroClient(
            transport: transport,
            timeout: const Duration(milliseconds: 60),
          ),
          cacheDirectory: cache,
        );
        await service.load();
        service.refresh([_romApp('a', romPath)]);
        await Future<void>.delayed(const Duration(milliseconds: 10));
        expect(await service.signOut(), isTrue);
        await Future<void>.delayed(const Duration(milliseconds: 150));
        expect(Directory(cache).existsSync(), isFalse);
        expect(service.refreshing, isFalse);
      },
    );

    test('sign-out still clears memory when the store cannot delete', () async {
      final store = FlakyRetroStore(fakeCredentials)..failRemove = true;
      final service = RetroService(
        store: store,
        client: RetroClient(transport: FakeRetroTransport()),
      );
      await service.load();
      expect(await service.signOut(), isFalse);
      expect(service.signedIn, isFalse);
      expect(service.last, 'store_failed');
      store.failRemove = false;
      expect(await service.signOut(), isTrue);
      expect(store.value, isNull);
    });
  });

  group('no secrets in logs, traces, status or cache files', () {
    late Directory temp;
    final lines = <String>[];
    late bool traceEnabled;
    DebugPrintCallback? savedPrint;

    setUp(() {
      temp = Directory.systemTemp.createTempSync('homedeck_retro_log_');
      lines.clear();
      traceEnabled = ScanTrace.enabled;
      ScanTrace.enabled = true;
      ScanTrace.appendForTest = (path, line) async => lines.add(line);
      savedPrint = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) {
        if (message != null) {
          lines.add(message);
        }
      };
    });

    tearDown(() async {
      await ScanTrace.idle;
      ScanTrace.enabled = traceEnabled;
      ScanTrace.appendForTest = null;
      debugPrint = savedPrint!;
      if (temp.existsSync()) {
        temp.deleteSync(recursive: true);
      }
    });

    test('every outcome is traced by kind only', () async {
      final romPath = p.join(temp.path, 'Synthetic Quest.gb');
      File(romPath).writeAsBytesSync(fakeRomBytes());
      final cache = p.join(temp.path, 'retroachievements');
      final transport = FakeRetroTransport(
        answers: {'API_GetUserProfile': const FakeAnswer.status(401)},
      );
      final service = RetroService(
        store: MemoryRetroCredentialStore(),
        client: RetroClient(
          transport: transport,
          timeout: const Duration(milliseconds: 40),
        ),
        cacheDirectory: cache,
      );
      final statuses = <String>[];
      service.addListener(() => statuses.add(service.status()));
      final messages = <String?>[
        await service.signIn(kFakeRetroUser, kFakeRetroKey),
      ];
      transport.answers['API_GetUserProfile'] = const FakeAnswer.status(429);
      messages.add(await service.signIn(kFakeRetroUser, kFakeRetroKey));
      service.client.resetBackoff();
      transport.answers['API_GetUserProfile'] = const FakeAnswer.hang();
      messages.add(await service.signIn(kFakeRetroUser, kFakeRetroKey));
      transport.answers.addAll(
        FakeRetroTransport.successAnswers(romHash: fakeRomHash()),
      );
      messages.add(await service.signIn(kFakeRetroUser, kFakeRetroKey));
      final app = _romApp('a', romPath);
      service.refresh([app]);
      await _settle(service);
      statuses.add(service.status());
      transport.answers['API_GetUserCompletionProgress'] =
          const FakeAnswer.offline();
      service.refresh([app], force: true);
      await _settle(service);
      await service.signOut();
      await ScanTrace.idle;

      expect(lines, isNotEmpty, reason: 'outcomes are traced');
      expect(
        lines.any((l) => l.contains('retro_signin result=bad_key')),
        isTrue,
      );
      expect(lines.any((l) => l.contains('retro_signin result=ok')), isTrue);
      final texts = [
        ...lines,
        ...statuses,
        for (final m in messages) ?m,
        service.status(sheet: 'open', extra: RetroSignInSession().status),
      ];
      for (final text in texts) {
        expect(text, isNot(contains(kFakeRetroKey)), reason: text);
        expect(text, isNot(contains(kFakeRetroUser)), reason: text);
        expect(
          text.toLowerCase(),
          isNot(contains(kFakeRetroUser.toLowerCase())),
          reason: text,
        );
        expect(text, isNot(contains(kFakeRetroUlid)), reason: text);
        expect(
          text,
          isNot(contains('retroachievements.org/API')),
          reason: text,
        );
      }
    });

    test(
      'cache files hold parsed values, never the key or user name',
      () async {
        final romPath = p.join(temp.path, 'Synthetic Quest.gb');
        File(romPath).writeAsBytesSync(fakeRomBytes());
        final cache = p.join(temp.path, 'retroachievements');
        final service = RetroService(
          store: MemoryRetroCredentialStore(fakeCredentials),
          client: RetroClient(transport: FakeRetroTransport()),
          cacheDirectory: cache,
        );
        await service.load();
        service.refresh([_romApp('a', romPath)]);
        await _settle(service);
        final files = Directory(cache).listSync().whereType<File>().toList();
        expect(
          files.map((f) => p.basename(f.path)),
          containsAll([
            'rom_hashes.json',
            'hashes_${RetroConsole.gameBoy}.json',
            'progress.json',
          ]),
        );
        for (final file in files) {
          final text = file.readAsStringSync();
          expect(text, isNot(contains(kFakeRetroKey)));
          expect(text, isNot(contains(kFakeRetroUser)));
          expect(text, isNot(contains(kFakeRetroUlid)));
        }
      },
    );

    test('the sign-in session status carries lengths, not values', () {
      final session = RetroSignInSession();
      for (final ch in kFakeRetroUser.split('')) {
        session.type(ch);
      }
      session.switchField();
      for (final ch in kFakeRetroKey.split('')) {
        session.type(ch);
      }
      expect(session.user, kFakeRetroUser);
      expect(session.apiKey, kFakeRetroKey);
      expect(session.maskedKey, '•' * kFakeRetroKey.length);
      expect(session.status, contains('user_len=${kFakeRetroUser.length}'));
      expect(session.status, contains('key_len=${kFakeRetroKey.length}'));
      expect(session.status, isNot(contains(kFakeRetroUser)));
      expect(session.status, isNot(contains(kFakeRetroKey)));
      session.dispose();
      expect(session.user, isEmpty);
      expect(session.apiKey, isEmpty);
    });
  });

  group('sign-in keyboard', () {
    test('Shift types capitals; Next moves to the key; Sign in submits', () {
      final session = RetroSignInSession();
      expect(session.rows[1].first, 'q');
      session.row = RetroSignInSession.actionRow;
      session.col = 0;
      session.press();
      expect(session.upper, isTrue);
      expect(session.rows[1].first, 'Q');
      expect(session.press(1, 0), RetroSignInAction.none);
      expect(session.user, 'Q');
      expect(
        session.press(RetroSignInSession.actionRow, 4),
        RetroSignInAction.none,
      );
      expect(session.active, RetroSignInField.key);
      expect(session.labelFor(RetroSignInSession.done), 'Sign in');
      session.type('A');
      session.type('!');
      expect(session.apiKey, 'A');
      expect(
        session.press(RetroSignInSession.actionRow, 4),
        RetroSignInAction.submit,
      );
      session.failed('nope');
      expect(session.apiKey, isEmpty);
      expect(session.user, 'Q');
      session.dispose();
    });
  });
}
