import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/models/launch_outcome.dart';
import 'package:homedeck/core/recents.dart';
import 'package:path/path.dart' as p;

import '../helpers/test_harness.dart';

void main() {
  late Directory tmp;
  late String file;
  var now = DateTime.utc(2026, 12, 5, 12);

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('homedeck_recents_');
    file = p.join(tmp.path, 'recents.json');
    now = DateTime.utc(2026, 12, 5, 12);
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  RecentsStore store({Set<String> Function()? ids}) => RecentsStore(
    path: file,
    clock: () => now = now.add(const Duration(minutes: 1)),
    libraryIds: ids,
  );

  List<Object?> onDisk() =>
      (jsonDecode(File(file).readAsStringSync()) as Map)['entries'] as List;

  test(
    'session end survives a transient replacement sharing violation',
    () async {
      var failWrite = false;
      var failures = 0;
      Future<R> runner<R>(R Function() task) async {
        if (failWrite) {
          failWrite = false;
          failures++;
          throw FileSystemException(
            'sharing violation',
            file,
            const OSError('sharing violation', 32),
          );
        }
        return task();
      }

      final recents = RecentsStore(path: file, offThread: runner)
        ..active = true;
      await Future<void>.delayed(Duration.zero);
      await recents.idle;
      recents.recordLaunch('a', 'Alpha');
      await recents.idle;
      failWrite = true;
      recents.endSession();
      await recents.idle;
      expect(failures, 1);
      expect((onDisk().first as Map)['endedAt'], isNotNull);
    },
  );

  test(
    'Windows reader without delete sharing does not lose session end',
    () async {
      void Function()? onSharingFailure;
      Future<R> runner<R>(R Function() task) async {
        try {
          return task();
        } on FileSystemException {
          onSharingFailure?.call();
          rethrow;
        }
      }

      final recents = RecentsStore(path: file, offThread: runner)
        ..active = true;
      await Future<void>.delayed(Duration.zero);
      await recents.idle;
      recents.recordLaunch('a', 'Alpha');
      await recents.idle;
      final kernel = DynamicLibrary.open('kernel32.dll');
      final open = kernel
          .lookupFunction<
            Pointer<Void> Function(
              Pointer<Utf16>,
              Uint32,
              Uint32,
              Pointer<Void>,
              Uint32,
              Uint32,
              Pointer<Void>,
            ),
            Pointer<Void> Function(
              Pointer<Utf16>,
              int,
              int,
              Pointer<Void>,
              int,
              int,
              Pointer<Void>,
            )
          >('CreateFileW');
      final close = kernel
          .lookupFunction<
            Int32 Function(Pointer<Void>),
            int Function(Pointer<Void>)
          >('CloseHandle');
      final name = file.toNativeUtf16();
      final handle = open(name, 0x80000000, 3, nullptr, 3, 0, nullptr);
      calloc.free(name);
      expect(handle.address, isNot(-1));
      expect(handle.address, isNot(0));
      var closed = false;
      void release() {
        if (!closed) {
          close(handle);
          closed = true;
        }
      }

      addTearDown(release);
      // Establish the actual Windows failure mechanism before exercising
      // the store: a reader allows data access but denies atomic replacement.
      final candidate = File('$file.probe')..writeAsStringSync('{}');
      expect(
        () => candidate.renameSync(file),
        throwsA(isA<FileSystemException>()),
      );
      candidate.deleteSync();
      Future<void>? releasing;
      onSharingFailure = () {
        onSharingFailure = null;
        releasing = Future<void>.delayed(
          const Duration(milliseconds: 50),
          release,
        );
      };
      recents.endSession();
      await recents.idle;
      expect(releasing, isNotNull, reason: 'the real save met the held reader');
      await releasing!;
      expect((onDisk().first as Map)['endedAt'], isNotNull);
    },
    skip: !Platform.isWindows,
  );

  test(
    'session end is visible before lazy load and resets on a new launch',
    () {
      final recents = store();
      expect(recents.currentSessionEnded, isFalse);
      recents.recordLaunch('a', 'Alpha');
      expect(recents.currentSessionEnded, isFalse);
      recents.endSession();
      expect(recents.currentSessionEnded, isTrue);
      expect(recents.loaded, isFalse);
      recents.recordLaunch('b', 'Bravo');
      expect(recents.currentSessionEnded, isFalse);
    },
  );

  test(
    'no disk IO while inactive; launches merge after the first read',
    () async {
      final recents = store();
      recents.recordLaunch('a', 'Alpha');
      await recents.idle;
      expect(File(file).existsSync(), isFalse);
      expect(recents.loaded, isFalse);
      expect(recents.entries, isEmpty);

      recents.active = true;
      await Future<void>.delayed(Duration.zero);
      await recents.idle;
      expect(recents.loaded, isTrue);
      expect(recents.entries.map((e) => e.id), ['a']);
      expect(onDisk(), hasLength(1));
    },
  );

  test('most recent first, relaunch moves to front, capped at 20', () async {
    final recents = store()..active = true;
    await Future<void>.delayed(Duration.zero);
    await recents.idle;
    recents.recordLaunch('a', 'Alpha');
    recents.recordLaunch('b', 'Bravo');
    recents.recordLaunch('a', 'Alpha');
    expect(recents.entries.map((e) => e.id), ['a', 'b']);
    expect(recents.entries.first.launches, 2);
    for (var i = 0; i < 25; i++) {
      recents.recordLaunch('g$i', 'Game $i');
    }
    expect(recents.entries, hasLength(RecentsStore.capacity));
    expect(recents.entries.first.id, 'g24');
    await recents.idle;
    expect(onDisk(), hasLength(RecentsStore.capacity));
  });

  test('persists across a reload with session end and clear', () async {
    final first = store()..active = true;
    await Future<void>.delayed(Duration.zero);
    await first.idle;
    first.recordLaunch('a', 'Alpha');
    first.recordLaunch('b', 'Bravo');
    first.endSession();
    await first.idle;
    expect(File('$file.tmp').existsSync(), isFalse);

    final second = store()..active = true;
    await Future<void>.delayed(Duration.zero);
    await second.idle;
    expect(second.entries.map((e) => e.name), ['Bravo', 'Alpha']);
    expect(second.entries.first.endedAt, isNotNull);
    expect(second.entries.last.endedAt, isNull);

    second.clear();
    await second.idle;
    expect(second.entries, isEmpty);
    expect(onDisk(), isEmpty);
  });

  test('prunes games that left the library once active', () async {
    var ids = {'a', 'b'};
    final seed = store()..active = true;
    await Future<void>.delayed(Duration.zero);
    await seed.idle;
    seed.recordLaunch('a', 'Alpha');
    seed.recordLaunch('b', 'Bravo');
    await seed.idle;

    ids = {'b'};
    final recents = store(ids: () => ids)..active = true;
    await Future<void>.delayed(Duration.zero);
    await recents.idle;
    expect(recents.entries.map((e) => e.id), ['b']);

    // A rescan that drops 'b' prunes only when the store is active again.
    recents.active = false;
    ids = {'c'};
    recents.requestPrune();
    await Future<void>.delayed(Duration.zero);
    expect(recents.entries.map((e) => e.id), ['b']);
    recents.active = true;
    await Future<void>.delayed(Duration.zero);
    await recents.idle;
    expect(recents.entries, isEmpty);
    expect(onDisk(), isEmpty);
  });

  test('LibraryController records successful launches only', () async {
    final harness = await createHarness(
      recents: (paths) => RecentsStore(path: paths.recentsFile),
    );
    await addSampleApps(harness);
    final controller = harness.controller;
    controller.recents.active = true;
    await Future<void>.delayed(Duration.zero);
    await controller.recents.idle;

    await controller.launch('app-1');
    await controller.launch('app-2');
    expect(controller.recentApps.map((a) => a.id), ['app-2', 'app-1']);

    harness.adapter.launchResult = LaunchFailure.launchFailed();
    await controller.launch('app-3');
    expect(controller.recentApps.map((a) => a.id), ['app-2', 'app-1']);

    final byPath = controller.recordLaunchByPath(
      controller.byId('app-3')!.targets.values.first.value.toUpperCase(),
    );
    expect(byPath?.id, 'app-3');
    expect(controller.recentApps.first.id, 'app-3');

    await controller.remove('app-2');
    expect(controller.recentApps.map((a) => a.id), ['app-3', 'app-1']);
    expect(controller.recents.entries.map((e) => e.id), ['app-3', 'app-1']);
    await controller.recents.idle;
    expect(File(harness.paths.recentsFile).existsSync(), isTrue);
  });
}
