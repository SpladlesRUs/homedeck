import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/models/app_platform.dart';
import 'package:homedeck/core/models/home_deck_state.dart';
import 'package:homedeck/core/models/launch_target.dart';
import 'package:homedeck/core/models/tile_kind.dart';
import 'package:homedeck/core/notifications.dart';
import 'package:homedeck/core/rom_folders.dart';
import 'package:homedeck/platform/platform_adapter.dart';
import 'package:homedeck/platform/rom_library.dart';

import '../helpers/fake_platform_adapter.dart';
import '../helpers/test_harness.dart';

DiscoveredApp _rom(String name, String path) => DiscoveredApp(
  displayName: name,
  kind: TileKind.emulated,
  target: LaunchTarget(
    platform: AppPlatform.windows,
    kind: LaunchTargetKind.windowsEmulated,
    value: '',
    romPath: path,
    argsTemplate: '{rom}',
  ),
);

/// A fake disk: folder → subfolders.
Map<String, List<String>> _disk() => {
  r'C:\': [r'C:\Games', r'C:\Users'],
  r'C:\Games': [r'C:\Games\Roms', r'C:\Games\Tools'],
  r'C:\Games\Roms': [r'C:\Games\Roms\GBA', r'C:\Games\Roms\PS1'],
  r'C:\Games\Roms\GBA': const [],
  r'E:\': [r'E:\Roms'],
  r'E:\Roms': const [],
};

RomFolderSession _session({Completer<void>? gate}) {
  final disk = _disk();
  return RomFolderSession(
    roots: () => const [r'C:\', r'E:\'],
    list: (path) async {
      await gate?.future;
      return disk[path] ?? const [];
    },
  );
}

Future<void> _idle() => Future<void>.delayed(Duration.zero);

void main() {
  group('rom folder paths', () {
    test('key folds case, separators and trailing separators', () {
      expect(romFolderKey(r'D:\Roms\'), romFolderKey('d:/roms'));
      expect(romFolderKey(r'D:\'), 'd:');
    });

    test('inside: the folder itself and anything below, not siblings', () {
      expect(isInsideRomFolder(r'D:\Roms', r'D:\roms\'), isTrue);
      expect(isInsideRomFolder(r'D:\Roms\GBA\a.gba', r'D:\Roms'), isTrue);
      expect(isInsideRomFolder(r'D:\Roms2\a.gba', r'D:\Roms'), isFalse);
      expect(isInsideRomFolder(r'D:\Roms\a.gba', r'D:\'), isTrue);
      expect(isInsideRomFolder(r'E:\Roms\a.gba', r'D:\'), isFalse);
    });

    test('list: primary first, blanks and duplicates dropped', () {
      expect(
        romFolderList(r'D:\Roms', [r'E:\Roms', ' ', r'd:\roms\', r'E:\Roms']),
        [r'D:\Roms', r'E:\Roms'],
      );
      expect(romFolderList(null, [r'E:\Roms']), [r'E:\Roms']);
      expect(romFolderList(null, const []), isEmpty);
    });

    test('add check: duplicate, inside a linked folder, full, added', () {
      final linked = [r'D:\Roms', r'E:\'];
      expect(checkRomFolderAdd(linked, r'd:\ROMS\'), RomFolderAdd.duplicate);
      expect(checkRomFolderAdd(linked, r'D:\Roms\GBA'), RomFolderAdd.inside);
      expect(coveringRomFolder(linked, r'E:\Games\Roms'), r'E:\');
      expect(checkRomFolderAdd(linked, r'F:\Roms'), RomFolderAdd.added);
      // A parent of a linked folder is allowed (its scan dedupes ROMs).
      expect(checkRomFolderAdd(linked, r'D:\'), RomFolderAdd.added);
      final full = [for (var i = 0; i < kMaxRomFolders; i++) 'F:\\R$i'];
      expect(checkRomFolderAdd(full, r'G:\Roms'), RomFolderAdd.full);
    });

    test('remove label asks for a second press naming the games', () {
      expect(romFolderRemoveLabel(armed: false, games: 4), 'Remove');
      expect(
        romFolderRemoveLabel(armed: true, games: 0),
        'Press again to remove',
      );
      expect(
        romFolderRemoveLabel(armed: true, games: 1),
        'Press again: remove + 1 game',
      );
      expect(
        romFolderRemoveLabel(armed: true, games: 3),
        'Press again: remove + 3 games',
      );
    });

    test('defaultRomRoots walks the primary and every extra once', () {
      expect(
        RomFolderScanner.defaultRomRoots(
          configured: r'D:\Roms',
          extra: const [r'E:\Roms', r'd:\roms'],
        ),
        [r'D:\Roms', r'E:\Roms'],
      );
    });
  });

  group('RomFolderSession', () {
    test('starts at the starting places; A opens; inside a folder Add and '
        'Up come first and focus lands on the first subfolder', () async {
      final session = _session();
      session.initialize();
      await _idle();
      expect(session.path, isNull);
      expect(session.rows, [r'C:\', r'E:\']);
      expect(session.status, startsWith('browse=roots path= focus=C:\\ '));

      expect(session.activate(), isNull);
      await _idle();
      expect(session.path, r'C:\');
      expect(session.rows, [
        kRomBrowseUseRow,
        kRomBrowseUpRow,
        r'C:\Games',
        r'C:\Users',
      ]);
      expect(session.selectedRow, r'C:\Games');
      expect(session.upLabel, 'Back to drives');

      session.activate();
      await _idle();
      expect(session.path, r'C:\Games');
      expect(session.upLabel, 'Up');
      expect(
        session.status,
        r'browse=folder path=C:\Games focus=C:\Games\Roms items=2 busy=false',
      );
    });

    test('Add this folder returns the listed folder; an empty folder '
        'lands on it', () async {
      final session = _session();
      session.initialize();
      await _idle();
      session.move(1);
      session.activate();
      await _idle();
      expect(session.path, r'E:\');
      session.activate(); // E:\Roms (empty)
      await _idle();
      expect(session.path, r'E:\Roms');
      expect(session.selectedRow, kRomBrowseUseRow);
      expect(session.status, contains('focus=use items=0'));
      expect(session.activate(), r'E:\Roms');
    });

    test('B goes up re-selecting the folder left; at a drive it returns '
        'to the starting places; there it asks to close', () async {
      final session = _session();
      session.initialize();
      await _idle();
      session.activate(); // C:\
      await _idle();
      session.activate(); // C:\Games
      await _idle();
      session.move(1); // C:\Games\Tools
      session.activate();
      await _idle();
      expect(session.path, r'C:\Games\Tools');

      expect(session.back(), isFalse);
      await _idle();
      expect(session.path, r'C:\Games');
      expect(session.selectedRow, r'C:\Games\Tools');

      expect(session.back(), isFalse);
      await _idle();
      expect(session.path, r'C:\');
      expect(session.selectedRow, r'C:\Games');

      expect(session.back(), isFalse);
      await _idle();
      expect(session.path, isNull);
      expect(session.selectedRow, r'C:\');
      expect(session.back(), isTrue);
    });

    test('the Up row goes up like B', () async {
      final session = _session();
      session.initialize();
      await _idle();
      session.activate();
      await _idle();
      session.activate();
      await _idle();
      expect(session.path, r'C:\Games');
      session.focusRow(1);
      expect(session.selectedRow, kRomBrowseUpRow);
      expect(session.activate(), isNull);
      await _idle();
      expect(session.path, r'C:\');
    });

    test('moves clamp at both ends; nothing moves or activates while a '
        'listing is pending; a late listing is dropped', () async {
      final gate = Completer<void>();
      final session = _session(gate: gate);
      session.initialize();
      await _idle();
      expect(session.move(-1), isFalse);
      expect(session.move(1), isTrue);
      expect(session.move(1), isFalse);
      session.move(-1);
      session.activate(); // C:\ (pending)
      await _idle();
      expect(session.busy, isTrue);
      expect(session.move(1), isFalse);
      expect(session.activate(), isNull);
      // B while pending goes to the starting places; the old listing is
      // dropped when it lands.
      expect(session.back(), isFalse);
      await _idle();
      expect(session.path, isNull);
      gate.complete();
      await _idle();
      await _idle();
      expect(session.path, isNull);
      expect(session.rows, [r'C:\', r'E:\']);
    });
  });

  group('HomeDeckState extraRomFolders', () {
    test('JSON round trip; only written with a second folder', () {
      const one = HomeDeckState(romRoot: r'D:\Roms');
      expect(one.toJson().containsKey('extraRomFolders'), isFalse);
      expect(one.romFolders, [r'D:\Roms']);

      const two = HomeDeckState(
        romRoot: r'D:\Roms',
        extraRomFolders: [r'E:\Roms'],
      );
      final json = jsonDecode(jsonEncode(two.toJson())) as Map<String, Object?>;
      expect(json['romRoot'], r'D:\Roms');
      expect(json['extraRomFolders'], [r'E:\Roms']);
      final back = HomeDeckState.fromJson(json);
      expect(back, two);
      expect(back.romFolders, [r'D:\Roms', r'E:\Roms']);
      expect(back.hashCode, two.hashCode);
    });

    test('legacy file (romRoot only) loads one folder; junk is ignored', () {
      final legacy = HomeDeckState.fromJson({'romRoot': r'D:\Roms'});
      expect(legacy.romFolders, [r'D:\Roms']);
      final junk = HomeDeckState.fromJson({
        'extraRomFolders': ['  ', r'E:\Roms'],
      });
      expect(junk.extraRomFolders, [r'E:\Roms']);
      expect(junk.romFolders, [r'E:\Roms']);
      expect(
        HomeDeckState.fromJson({'extraRomFolders': 'x'}).extraRomFolders,
        isEmpty,
      );
    });
  });

  group('LibraryController ROM folders', () {
    test('add links the first as romRoot, the rest as extras; the scan '
        'gets them all', () async {
      final harness = await createHarness();
      final c = harness.controller;
      expect(await c.addRomFolder(r'D:\Roms'), RomFolderAdd.added);
      expect(c.state.romRoot, r'D:\Roms');
      expect(c.state.extraRomFolders, isEmpty);
      expect(await c.addRomFolder(r'E:\Roms'), RomFolderAdd.added);
      expect(await c.addRomFolder(r'e:\roms\'), RomFolderAdd.duplicate);
      expect(await c.addRomFolder(r'D:\Roms\GBA'), RomFolderAdd.inside);
      expect(c.romFolders, [r'D:\Roms', r'E:\Roms']);
      expect(c.state.toJson()['extraRomFolders'], [r'E:\Roms']);

      await c.importRoms();
      expect(harness.adapter.lastRomRoot, r'D:\Roms');
      expect(harness.adapter.lastExtraRomFolders, [r'E:\Roms']);
    });

    test('setRomRoot (setup) moves a linked extra to the front once', () async {
      final harness = await createHarness();
      final c = harness.controller;
      await c.addRomFolder(r'D:\Roms');
      await c.addRomFolder(r'E:\Roms');
      await c.setRomRoot(r'E:\Roms');
      expect(c.state.romRoot, r'E:\Roms');
      expect(c.romFolders, [r'E:\Roms']);
    });

    test('remove unlinks the folder and removes only its games (one '
        'notification, pins and collections follow)', () async {
      final adapter = FakePlatformAdapter(
        discoverRomsResult: [
          _rom('Alpha', r'D:\Roms\Alpha.gba'),
          _rom('Beta', r'D:\Roms\GBA\Beta.gba'),
          _rom('Card', r'E:\Roms\Card.nds'),
        ],
      );
      final harness = await createHarness(adapter: adapter);
      final c = harness.controller;
      await c.addRomFolder(r'D:\Roms');
      await c.addRomFolder(r'E:\Roms');
      expect(await c.importRoms(), 3);
      final alpha = c.apps.firstWhere((a) => a.displayName == 'Alpha');
      final card = c.apps.firstWhere((a) => a.displayName == 'Card');
      await c.pinToHome(alpha.id);
      expect(c.isOnHome(alpha.id), isTrue);
      c.collections.active = true;
      await Future<void>.delayed(Duration.zero);
      await c.collections.idle;
      expect(c.collections.loaded, isTrue);
      final collection = c.collections.create('Faves')!;
      c.collections.add(collection.id, alpha.id);
      c.collections.add(collection.id, card.id);

      expect([
        for (final a in c.romFolderGames(r'D:\Roms')) a.displayName,
      ], unorderedEquals(['Alpha', 'Beta']));
      expect(await c.removeRomFolder(r'D:\Roms'), 2);
      expect(c.romFolders, [r'E:\Roms']);
      expect(c.state.romRoot, r'E:\Roms');
      expect(c.state.extraRomFolders, isEmpty);
      expect([for (final a in c.apps) a.displayName], ['Card']);
      expect(c.isOnHome(alpha.id), isFalse);
      expect(c.collections.byId(collection.id)!.gameIds, [card.id]);
      final top = c.notifications.entries.first;
      expect(top.kind, NotificationKind.gameRemoved);
      expect(top.title, '2 games removed');

      expect(await c.removeRomFolder(r'D:\Roms'), -1);
      expect(await c.removeRomFolder(r'E:\Roms'), 1);
      expect(c.romFolders, isEmpty);
      expect(c.state.romRoot, isNull);
      expect(c.apps, isEmpty);
    });

    test('a game also inside another linked folder stays', () async {
      final adapter = FakePlatformAdapter(
        discoverRomsResult: [_rom('Deep', r'D:\Roms\GBA\Deep.gba')],
      );
      final harness = await createHarness(adapter: adapter);
      final c = harness.controller;
      await c.addRomFolder(r'D:\Roms\GBA');
      // A parent folder linked after its child.
      expect(await c.addRomFolder(r'D:\Roms'), RomFolderAdd.added);
      await c.importRoms();
      expect(c.romFolderGames(r'D:\Roms'), isEmpty);
      expect(await c.removeRomFolder(r'D:\Roms'), 0);
      expect(c.apps, hasLength(1));
      expect(c.romFolders, [r'D:\Roms\GBA']);
    });
  });
}
