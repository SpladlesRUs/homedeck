import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/manage_media.dart';
import 'package:homedeck/core/steamgriddb.dart';
import 'package:homedeck/core/off_thread.dart';
import 'package:image/image.dart' as img;

import 'dart:typed_data';

import '../helpers/steamgriddb.dart';

MediaSession sessionFor(SteamGridDb service) => MediaSession(
  gameId: 'game',
  title: 'Game',
  root: 'unused',
  onChanged: () async {},
  offThread: runInline,
  onlineService: service,
)..openOnline();

void main() {
  test(
    'empty game and cover results focus the actionable Search row',
    () async {
      final client = Client();
      final session = sessionFor(
        SteamGridDb(credentials: MemoryCredentials(), client: () => client),
      );
      addTearDown(session.dispose);
      client.json([]);
      await session.searchOnline();
      expect(session.onlineRow, 1);
      client.json([
        {'id': 1, 'name': 'Game'},
      ]);
      await session.confirm(); // Search remains actionable without moving.
      expect(session.onlineChoices.length, 1);
      client.json([]);
      await session.selectOnline(0);
      expect(session.onlineChoices, isEmpty);
      expect(session.onlineRow, 1);
    },
  );

  test('Back immediately leaves a stalled read-only search', () async {
    final client = SlowClient();
    final session = sessionFor(
      SteamGridDb(credentials: MemoryCredentials(), client: () => client),
    );
    addTearDown(session.dispose);
    final search = session.searchOnline();
    await client.started.future;
    try {
      expect(session.back(), false);
      expect(session.online, false);
      expect(session.busy, false);
    } finally {
      client.complete([]);
      await search;
    }
  });
  for (final fail in [false, true]) {
    test(
      'late ${fail ? 'error' : 'success'} after Back cannot change local state',
      () async {
        final client = SlowClient();
        final session = sessionFor(
          SteamGridDb(credentials: MemoryCredentials(), client: () => client),
        );
        final search = session.searchOnline();
        await client.started.future;
        session.back();
        final message = session.message;
        if (fail) {
          client.fail();
        } else {
          client.complete([
            {'id': 1, 'name': 'Stale'},
          ]);
        }
        await search;
        expect(session.online, false);
        expect(session.busy, false);
        expect(session.message, message);
        expect(session.onlineChoices, isEmpty);
        session.dispose();
      },
    );
    test(
      'new search ignores older ${fail ? 'error' : 'success'} and its busy cleanup',
      () async {
        final old = SlowClient();
        final fresh = SlowClient();
        final clients = [old, fresh];
        final session = sessionFor(
          SteamGridDb(
            credentials: MemoryCredentials(),
            client: () => clients.removeAt(0),
          ),
        );
        addTearDown(session.dispose);
        final first = session.searchOnline();
        await old.started.future;
        final second = session.searchOnline();
        await fresh.started.future;
        if (fail) {
          old.fail();
        } else {
          old.complete([
            {'id': 1, 'name': 'Stale'},
          ]);
        }
        await first;
        expect(
          session.busy,
          true,
        ); // Old finally cannot release the current request.
        expect(session.onlineChoices, isEmpty);
        expect(session.message, isNot(contains('unavailable')));
        fresh.complete([
          {'id': 2, 'name': 'Current'},
        ]);
        await second;
        expect(session.busy, false);
        expect(session.onlineChoices.single.id, 2);
      },
    );
  }
  test(
    'late cover preview after leaving and reopening cannot restore preview',
    () async {
      final client = SlowClient();
      final session = sessionFor(
        SteamGridDb(credentials: MemoryCredentials(), client: () => client),
      );
      addTearDown(session.dispose);
      session.choosingCovers = true;
      session.onlineChoices = [
        CoverChoice(
          1,
          'Cover',
          Uri.parse('https://cdn2.steamgriddb.com/grid/synthetic.png'),
        ),
      ];
      final preview = session.selectOnline(0);
      await client.started.future;
      session.back();
      session.openOnline();
      client.completeBytes(img.encodePng(img.Image(width: 2, height: 3)));
      await preview;
      expect(session.preview, isNull);
      expect(session.previewChoice, isNull);
      expect(session.onlineChoices, isEmpty);
      expect(session.message, '');
      expect(session.busy, false);
    },
  );
  test('Back remains guarded for a genuine cover write and refresh', () async {
    final temp = Directory.systemTemp.createTempSync('online-save-guard-');
    addTearDown(() => temp.deleteSync(recursive: true));
    final write = Completer<void>();
    final refresh = Completer<void>();
    Future<R> heldWorker<R>(R Function() task) async {
      await write.future;
      return task();
    }

    final session = MediaSession(
      gameId: 'game',
      title: 'Game',
      root: temp.path,
      onChanged: () => refresh.future,
      offThread: heldWorker,
      onlineService: SteamGridDb(
        credentials: MemoryCredentials(),
        client: () => Client(),
      ),
    )..openOnline();
    addTearDown(session.dispose);
    session.preview = Uint8List.fromList(
      img.encodePng(img.Image(width: 2, height: 3)),
    );
    final save = session.saveOnline();
    expect(session.back(), false);
    expect(session.online, true);
    expect(session.canGoBack, false);
    final file = File('${session.directory}/cover.png');
    expect(file.existsSync(), false);
    write.complete();
    await Future<void>.delayed(Duration.zero);
    expect(file.existsSync(), true);
    expect(session.canGoBack, false);
    session.back();
    expect(session.online, true);
    refresh.complete();
    await save;
    expect(session.canGoBack, true);
    expect(session.message, contains('Cover saved'));
    session.back();
    expect(session.online, false);
  });
  for (final fail in [false, true]) {
    test(
      'older ${fail ? 'error' : 'success'} cannot replace completed newer results',
      () async {
        final old = SlowClient();
        final fresh = SlowClient();
        final clients = [old, fresh];
        final session = sessionFor(
          SteamGridDb(
            credentials: MemoryCredentials(),
            client: () => clients.removeAt(0),
          ),
        );
        addTearDown(session.dispose);
        final first = session.searchOnline();
        await old.started.future;
        final second = session.searchOnline();
        await fresh.started.future;
        fresh.complete([
          {'id': 2, 'name': 'Current'},
        ]);
        await second;
        final message = session.message;
        if (fail) {
          old.fail();
        } else {
          old.complete([
            {'id': 1, 'name': 'Stale'},
          ]);
        }
        await first;
        expect(session.onlineChoices.single.id, 2);
        expect(session.message, message);
        expect(session.busy, false);
      },
    );
  }
  test('credential save and deletion retain their dismissal guards', () async {
    final credentials = HeldCredentials();
    final session = sessionFor(
      SteamGridDb(credentials: credentials, client: () => Client()),
    );
    addTearDown(session.dispose);
    session.editKey();
    for (final char in synthetic.split('')) {
      session.typeKey(char);
    }
    final save = session.pressKey(2, 2);
    expect(session.maskedKey, '•' * 32);
    expect(session.canGoBack, false);
    session.back();
    expect(session.enteringKey, true);
    credentials.writeGate.complete();
    await save;
    expect(session.maskedKey, '');
    expect(session.canGoBack, true);
    final remove = session.removeKey();
    expect(session.canGoBack, false);
    session.back();
    expect(session.online, true);
    credentials.removeGate.complete();
    await remove;
    expect(credentials.value, isNull);
    expect(session.canGoBack, true);
  });
}

class HeldCredentials extends MemoryCredentials {
  final writeGate = Completer<void>();
  final removeGate = Completer<void>();
  @override
  Future<void> write(String value) async {
    await writeGate.future;
    await super.write(value);
  }

  @override
  Future<void> remove() async {
    await removeGate.future;
    await super.remove();
  }
}
