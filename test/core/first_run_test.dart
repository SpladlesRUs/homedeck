import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/first_run.dart';
import 'package:homedeck/core/gamepad.dart';
import 'package:homedeck/core/shared_gamepad.dart';
import 'package:path/path.dart' as p;

void main() {
  group('skipFirstRunRequested', () {
    test('flag or env bypasses setup', () {
      expect(
        skipFirstRunRequested(const ['--skip-first-run'], const {}),
        isTrue,
      );
      expect(
        skipFirstRunRequested(const [], const {'HOMEDECK_SKIP_FIRST_RUN': '1'}),
        isTrue,
      );
      expect(
        skipFirstRunRequested(const [], const {
          'HOMEDECK_SKIP_FIRST_RUN': 'true',
        }),
        isTrue,
      );
      expect(skipFirstRunRequested(const ['--autostart'], const {}), isFalse);
      expect(
        skipFirstRunRequested(const [], const {'HOMEDECK_SKIP_FIRST_RUN': '0'}),
        isFalse,
      );
    });
  });

  group('FirstRunStore', () {
    late Directory dir;
    late FirstRunStore store;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('homedeck_first_run_');
      store = FirstRunStore(p.join(dir.path, 'setup.json'));
    });

    tearDown(() {
      if (dir.existsSync()) {
        dir.deleteSync(recursive: true);
      }
    });

    test('fresh profile shows setup until it is completed', () async {
      expect(
        await store.shouldShow(skip: false, libraryHasApps: false),
        isTrue,
      );
      // Not written just by showing: a quit mid-setup shows it again.
      expect(await store.readCompleted(), isNull);
      await store.markCompleted();
      expect(
        await store.shouldShow(skip: false, libraryHasApps: false),
        isFalse,
      );
    });

    test('bypass never shows and never writes the flag', () async {
      expect(
        await store.shouldShow(skip: true, libraryHasApps: false),
        isFalse,
      );
      expect(File(store.path).existsSync(), isFalse);
    });

    test('an existing library from before setup is marked done', () async {
      expect(
        await store.shouldShow(skip: false, libraryHasApps: true),
        isFalse,
      );
      expect(await store.readCompleted(), isTrue);
    });

    test('Run setup again shows it, even with games', () async {
      await store.markCompleted();
      await store.reset();
      expect(await store.shouldShow(skip: false, libraryHasApps: true), isTrue);
    });

    test('a corrupt file counts as never seen', () async {
      File(store.path).writeAsStringSync('{not json');
      expect(await store.readCompleted(), isNull);
      expect(
        await store.shouldShow(skip: false, libraryHasApps: false),
        isTrue,
      );
    });
  });

  test('detectSetupStoresSync reports every store', () {
    final detected = detectSetupStoresSync();
    expect(detected.keys.toSet(), {
      for (final store in SetupStore.values) store.name,
    });
  });

  group('SharedGamepad', () {
    test('the incoming view keeps input when the outgoing one stops', () {
      final source = MemoryGamepadSource();
      final shared = SharedGamepad(source);
      final home = shared.view();
      final setup = shared.view();
      final homePresses = <GamepadButton>[];
      final setupPresses = <GamepadButton>[];

      setup.start(setupPresses.add);
      // Swap: Home starts before setup stops (same frame).
      home.start(homePresses.add);
      setup.stop();
      source.emit(GamepadButton.a);

      expect(homePresses, [GamepadButton.a]);
      expect(setupPresses, isEmpty);

      home.stop();
      source.emit(GamepadButton.b);
      expect(homePresses, [GamepadButton.a]);
    });
  });

  group('M81 ROM folder helpers', () {
    late Directory temp;
    setUp(() => temp = Directory.systemTemp.createTempSync('hd_rom_'));
    tearDown(() => temp.deleteSync(recursive: true));

    test('counts ROM files recursively by extension', () {
      File(p.join(temp.path, 'a.gba')).writeAsStringSync('x');
      File(p.join(temp.path, 'readme.txt')).writeAsStringSync('x');
      Directory(p.join(temp.path, 'PS2')).createSync();
      File(p.join(temp.path, 'PS2', 'b.ISO')).writeAsStringSync('x');
      File(p.join(temp.path, 'PS2', 'c.chd')).writeAsStringSync('x');
      expect(countRomFilesSync(temp.path), 3);
      expect(countRomFilesSync(p.join(temp.path, 'missing')), 0);
      final partial = countRomFilesBudgetedSync(temp.path, maxEntries: 2);
      expect(partial.complete, isFalse);
      final full = countRomFilesBudgetedSync(temp.path, maxEntries: 100);
      expect(full, (count: 3, complete: true));
    });

    test('counts nes / sfc / gba and a cue sheet once', () {
      for (final name in ['Zelda.nes', 'Mario.sfc', 'Metroid.gba', 'x.txt']) {
        File(p.join(temp.path, name)).writeAsStringSync('x');
      }
      Directory(p.join(temp.path, 'PSX')).createSync();
      for (final name in [
        'Crash.cue',
        'Crash (Track 1).bin',
        'Crash (Track 2).bin',
      ]) {
        File(p.join(temp.path, 'PSX', name)).writeAsStringSync('x');
      }
      expect(countRomFilesSync(temp.path), 4);
    });

    test('lists visible subfolders sorted, unreadable as empty', () {
      for (final name in ['beta', 'Alpha', '.hidden', r'$Recycle']) {
        Directory(p.join(temp.path, name)).createSync();
      }
      File(p.join(temp.path, 'file.gba')).writeAsStringSync('x');
      expect(listSetupSubfoldersSync(temp.path).map(p.basename).toList(), [
        'Alpha',
        'beta',
      ]);
      expect(listSetupSubfoldersSync(p.join(temp.path, 'missing')), isEmpty);
    });

    test('parent folder stops at a drive or filesystem root', () {
      expect(setupParentFolder(r'D:\Games\Roms'), r'D:\Games');
      expect(setupParentFolder(r'D:\Games'), r'D:\');
      expect(setupParentFolder(r'D:\'), isNull);
      if (!Platform.isWindows) {
        expect(setupParentFolder('/home/x'), '/home');
        expect(setupParentFolder('/'), isNull);
      }
    });

    test('starting places list drives and the home folder', () {
      final roots = setupFolderRootsSync();
      expect(roots, isNotEmpty);
      final home =
          Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'];
      if (home != null && Directory(home).existsSync()) {
        expect(roots, contains(home));
      }
      expect(roots.toSet(), hasLength(roots.length));
    });
  });
}
