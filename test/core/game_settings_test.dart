import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/game_art.dart';
import 'package:homedeck/core/game_settings.dart';
import 'package:homedeck/core/global_search.dart';
import 'package:homedeck/core/models/app_platform.dart';
import 'package:homedeck/core/models/app_record.dart';
import 'package:homedeck/core/models/game_overrides.dart';
import 'package:homedeck/core/models/game_source.dart';
import 'package:homedeck/core/models/home_deck_state.dart';
import 'package:homedeck/core/models/launch_target.dart';
import 'package:homedeck/core/models/tile_kind.dart';
import 'package:homedeck/core/preferences_repository.dart';
import 'package:homedeck/platform/platform_adapter.dart';
import 'package:flutter/widgets.dart';

import '../helpers/test_harness.dart';

AppRecord _app(
  String id,
  LaunchTarget target, {
  TileKind kind = TileKind.native,
  String name = 'Game',
}) => AppRecord(
  id: id,
  displayName: name,
  position: 0,
  kind: kind,
  store: kind == TileKind.native ? SourceInference.storeFor(target) : null,
  console: kind == TileKind.emulated ? ConsoleSystem.gba : null,
  targets: {AppPlatform.windows: target},
);

LaunchTarget _exe(String path) => LaunchTarget(
  platform: AppPlatform.windows,
  kind: LaunchTargetKind.windowsExecutable,
  value: path,
  arguments: const ['-base'],
);

void main() {
  group('effective records', () {
    test('rename, folder and exe launch options apply; raw is untouched', () {
      final raw = _app('a', _exe(r'C:\Games\Alpha\alpha.exe'), name: 'Alpha');
      const overrides = GameOverrides(
        name: 'Alpha Remix',
        folder: 'store:steam',
        args: '-windowed "two words"',
        workingDirectory: r'C:\Games\Alpha\bin',
        maximized: true,
      );
      final app = applyGameOverrides(raw, overrides);
      expect(app.displayName, 'Alpha Remix');
      expect(app.store, Storefront.steam);
      final target = app.targets[AppPlatform.windows]!;
      expect(target.value, r'C:\Games\Alpha\alpha.exe');
      expect(target.arguments, ['-base', '-windowed', 'two words']);
      expect(target.workingDirectory, r'C:\Games\Alpha\bin');
      expect(target.maximized, isTrue);
      expect(raw.displayName, 'Alpha');
      expect(raw.targets[AppPlatform.windows]!.arguments, ['-base']);
      expect(applyGameOverrides(raw, GameOverrides.none), same(raw));
    });

    test('Steam launch options use steam://run/<id>//<args>/', () {
      final raw = _app(
        's',
        windowsTarget(
          'steam://rungameid/440',
          kind: LaunchTargetKind.windowsUri,
        ),
      );
      expect(gameLaunchKind(raw), GameLaunchKind.steam);
      final app = applyGameOverrides(
        raw,
        const GameOverrides(args: '-novid -console'),
      );
      expect(
        app.targets[AppPlatform.windows]!.value,
        'steam://run/440//-novid%20-console/',
      );
      expect(steamAppIdFor(app.targets[AppPlatform.windows]!.value), '440');
      // A non-Steam shortcut id (64-bit) has no arguments form.
      final shortcut = _app(
        'n',
        windowsTarget(
          'steam://rungameid/12345678901234567890',
          kind: LaunchTargetKind.windowsUri,
        ),
      );
      expect(gameLaunchKind(shortcut), GameLaunchKind.store);
      expect(storeLaunchOptionsHint(shortcut), 'Set in Steam');
    });

    test('other store URIs are read-only', () {
      final raw = _app(
        'e',
        windowsTarget(
          'com.epicgames.launcher://apps/fn?action=launch',
          kind: LaunchTargetKind.windowsUri,
        ),
      );
      expect(gameLaunchKind(raw), GameLaunchKind.store);
      expect(storeLaunchOptionsHint(raw), 'Set in Epic');
      final app = applyGameOverrides(raw, const GameOverrides(args: '-x'));
      expect(
        app.targets[AppPlatform.windows],
        raw.targets[AppPlatform.windows],
      );
      expect(
        gameSettingsRows(raw),
        isNot(contains(GameSettingsRow.workingDirectory)),
      );
    });

    test('ROM args replace the emulator template; folder is a console', () {
      const target = LaunchTarget(
        platform: AppPlatform.windows,
        kind: LaunchTargetKind.windowsEmulated,
        value: r'C:\Emu\mgba.exe',
        romPath: r'C:\Roms\GBA\a.gba',
        argsTemplate: '{rom}',
      );
      final raw = _app('r', target, kind: TileKind.emulated);
      expect(gameLaunchKind(raw), GameLaunchKind.rom);
      final app = applyGameOverrides(
        raw,
        const GameOverrides(args: '-f {rom}', folder: 'console:nds'),
      );
      expect(app.console, ConsoleSystem.nds);
      expect(app.targets[AppPlatform.windows]!.resolvedArguments, [
        '-f',
        r'C:\Roms\GBA\a.gba',
      ]);
      // A native folder never applies to a ROM.
      expect(
        applyGameOverrides(
          raw,
          const GameOverrides(folder: 'store:steam'),
        ).store,
        isNull,
      );
    });

    test('a shortcut with a working folder launches its resolved target', () {
      final raw = _app('l', windowsTarget(r'C:\Menu\Alpha.lnk'));
      expect(gameLaunchKind(raw), GameLaunchKind.shortcut);
      final app = applyGameOverrides(
        raw,
        const GameOverrides(
          args: '-x',
          workingDirectory: r'C:\Work',
          shortcutTarget: r'C:\Games\alpha.exe',
          shortcutArgs: '--from-lnk',
        ),
      );
      final target = app.targets[AppPlatform.windows]!;
      expect(target.kind, LaunchTargetKind.windowsExecutable);
      expect(target.value, r'C:\Games\alpha.exe');
      expect(target.arguments, ['--from-lnk', '-x']);
      expect(target.workingDirectory, r'C:\Work');
    });

    test('folder options cycle and label PC', () {
      final raw = _app('a', _exe(r'C:\Games\a.exe'));
      expect(gameFolderWire(raw), 'store:other');
      expect(gameFolderLabel('store:other'), 'PC (Other / Standalone)');
      expect(nextGameFolder(raw, 'store:other', 1), 'store:steam');
      expect(nextGameFolder(raw, 'store:steam', -1), 'store:other');
    });
  });

  group('persistence', () {
    test('library.json round-trips overrides and show hidden', () {
      final state = HomeDeckState(
        apps: [_app('a', _exe(r'C:\a.exe'))],
        gameOverrides: const {
          'a': GameOverrides(name: 'B', hidden: true, args: '-x'),
        },
        showHiddenGames: true,
      );
      final json = jsonDecode(jsonEncode(state.toJson())) as Map;
      final back = HomeDeckState.fromJson(
        json.map((k, v) => MapEntry('$k', v)),
      );
      expect(back.gameOverrides, state.gameOverrides);
      expect(back.gameOverrides['a']!.name, 'B');
      expect(back.showHiddenGames, isTrue);
      expect(HomeDeckState.fromJson(const {'apps': []}).gameOverrides, isEmpty);
    });
  });

  group('text entry', () {
    test('names and args take symbols (M82 Ally: Half-Life: Alyx)', () {
      final name = GameTextEntry(field: GameTextField.name, text: 'Half');
      for (final ch in ['-', 'L', '=', r'\', ':']) {
        name.type(ch);
      }
      expect(name.text, r'Half-L=\:');
      expect(name.rows.last, gameSettingsSymbolRow);
      expect(name.moveKey(TraversalDirection.down), isTrue);
      expect(name.moveKey(TraversalDirection.down), isTrue);
      expect(name.moveKey(TraversalDirection.down), isFalse);
      final args = GameTextEntry(field: GameTextField.args, text: '-a');
      for (final ch in [' ', r'\', ':', '"']) {
        args.type(ch);
      }
      expect(args.text, '-a \\:"');
      expect(args.rows.last, gameSettingsSymbolRow);
      args.backspace();
      expect(args.text, r'-a \:');
      expect(args.focusedKey, SearchKeys.done);
    });
  });

  group('LibraryController', () {
    test('rename / hide / folder / reset apply live and persist', () async {
      final harness = await createHarness();
      await addSampleApps(harness, count: 3);
      final c = harness.controller;
      await c.pinToHome('app-1');
      await c.setGameName('app-1', 'Renamed One');
      expect(c.byId('app-1')!.displayName, 'Renamed One');
      expect(c.rawById('app-1')!.displayName, isNot('Renamed One'));
      expect(
        buildSearchIndex(c.librarySections(LibraryGroupMode.store))
            .map((hit) => hit.title),
        contains('Renamed One'),
      );
      // Setting the store name back resets it.
      await c.setGameName('app-1', c.rawById('app-1')!.displayName);
      expect(c.overridesFor('app-1').name, isNull);
      await c.setGameName('app-1', 'Renamed One');

      await c.setGameFolder('app-2', 'store:gog');
      expect(
        c
            .librarySections(LibraryGroupMode.store)
            .firstWhere((s) => s.title == Storefront.gog.label)
            .apps
            .map((a) => a.id),
        ['app-2'],
      );

      await c.setGameHidden('app-1', true);
      final visible = [
        for (final s in c.librarySections(LibraryGroupMode.store))
          for (final a in s.apps) a.id,
      ];
      expect(visible, isNot(contains('app-1')));
      expect(c.homeSlots(minLength: 4), isNot(contains('app-1')));
      expect(c.apps.map((a) => a.id), contains('app-1'));
      c.recordLaunch('app-1');
      expect(c.recentApps, isEmpty);
      await c.setShowHiddenGames(true);
      expect([
        for (final s in c.librarySections(LibraryGroupMode.store))
          for (final a in s.apps) a.id,
      ], contains('app-1'));
      // Show hidden games puts it back on Home too.
      expect(c.homeSlots(minLength: 4), contains('app-1'));
      await c.setShowHiddenGames(false);
      expect(c.homeSlots(minLength: 4), isNot(contains('app-1')));

      // Reload from disk.
      await c.load();
      expect(c.byId('app-1')!.displayName, 'Renamed One');
      expect(c.isHidden('app-1'), isTrue);
      expect(c.byId('app-2')!.store, Storefront.gog);

      await c.resetGameSettings('app-1');
      expect(c.overridesFor('app-1'), GameOverrides.none);
      expect(c.homeSlots(minLength: 4), contains('app-1'));
      await c.remove('app-2');
      expect(c.state.gameOverrides.containsKey('app-2'), isFalse);
    });

    test('hiding a pinned game closes Home up; unhide, Show hidden games '
        'and reset put it back in its slot', () async {
      final harness = await createHarness();
      final c = harness.controller;
      for (final name in ['A', 'B', 'C', 'D']) {
        await c.addRecord(
          displayName: name,
          target: windowsTarget('C:\\$name.exe'),
          pinToHome: true,
        );
      }
      List<String?> home() => c.homeSlots(minLength: 0);
      expect(home(), ['app-1', 'app-2', 'app-3', 'app-4']);

      await c.setGameHidden('app-2', true);
      expect(home(), ['app-1', 'app-3', 'app-4']);
      expect(c.isOnHome('app-2'), isTrue);
      expect(c.overridesFor('app-2').homeSlot, 1);

      await c.setGameHidden('app-3', true);
      expect(home(), ['app-1', 'app-4']);
      await c.setShowHiddenGames(true);
      expect(home(), ['app-1', 'app-2', 'app-3', 'app-4']);
      await c.setShowHiddenGames(false);
      expect(home(), ['app-1', 'app-4']);
      expect(c.overridesFor('app-2').homeSlot, 1);
      expect(c.overridesFor('app-3').homeSlot, 2);

      await c.setGameHidden('app-3', false);
      expect(home(), ['app-1', 'app-3', 'app-4']);
      await c.resetGameSettings('app-2');
      expect(home(), ['app-1', 'app-2', 'app-3', 'app-4']);
      expect(c.state.gameOverrides, isEmpty);

      // Unpinning a hidden game forgets its slot; pinning one remembers.
      await c.setGameHidden('app-4', true);
      await c.unpinFromHome('app-4');
      expect(c.isOnHome('app-4'), isFalse);
      await c.pinToHome('app-4');
      expect(c.isOnHome('app-4'), isTrue);
      expect(home(), ['app-1', 'app-2', 'app-3']);
      await c.setGameHidden('app-4', false);
      expect(home(), ['app-1', 'app-2', 'app-3', 'app-4']);
    });

    test('reset keeps a scanned shortcut "Start in" (M82 Ally G10)', () async {
      final harness = await createHarness();
      final c = harness.controller;
      await c.addRecord(
        displayName: 'M82 Argv',
        target: const LaunchTarget(
          platform: AppPlatform.windows,
          kind: LaunchTargetKind.windowsExecutable,
          value: r'C:\Fixture\bin\ArgvFixture.exe',
          startIn: r'C:\Fixture\work',
        ),
      );
      await c.setGameWorkingDirectory('app-1', r'C:\Elsewhere');
      expect(
        c.byId('app-1')!.targets[AppPlatform.windows]!.workingDirectory,
        r'C:\Elsewhere',
      );
      await c.resetGameSettings('app-1');
      final target = c.byId('app-1')!.targets[AppPlatform.windows]!;
      expect(target.workingDirectory, isNull);
      expect(target.startIn, r'C:\Fixture\work');
      await c.launch('app-1');
      expect(harness.adapter.launched.single.startIn, r'C:\Fixture\work');
    });

    test('a rescan keeps every setting and does not re-import', () async {
      final harness = await createHarness();
      final c = harness.controller;
      final discovered = [
        DiscoveredApp(
          displayName: 'Portal',
          target: windowsTarget(
            'steam://rungameid/400',
            kind: LaunchTargetKind.windowsUri,
          ),
        ),
        DiscoveredApp(
          displayName: 'Tool',
          target: windowsTarget(r'C:\Tools\tool.exe'),
        ),
      ];
      harness.adapter.discoverResult = discovered;
      expect(await c.importDiscovered(), 2);
      final portal = c.apps.firstWhere((a) => a.displayName == 'Portal').id;
      final tool = c.apps.firstWhere((a) => a.displayName == 'Tool').id;
      await c.setGameArgs(portal, '-novid');
      await c.setGameName(tool, 'My Tool');
      await c.setGameHidden(tool, true);
      await c.setGameFolder(tool, 'store:steam');

      expect(await c.importDiscovered(), 0);
      expect(c.apps, hasLength(2));
      expect(
        c.byId(portal)!.targets[AppPlatform.windows]!.value,
        'steam://run/400//-novid/',
      );
      expect(c.byId(tool)!.displayName, 'My Tool');
      expect(c.isHidden(tool), isTrue);
      final reloaded = await PreferencesRepository(harness.paths).load();
      expect(reloaded.gameOverrides[tool]!.folder, 'store:steam');
      expect(reloaded.gameOverrides[portal]!.args, '-novid');
      // The runner reports the effective Steam URI it launched.
      expect(c.recordLaunchByPath('steam://run/400//-novid/')?.id, portal);
    });

    test('launch passes args, working folder and maximized', () async {
      final harness = await createHarness();
      await addSampleApps(harness, count: 1);
      final c = harness.controller;
      await c.setGameArgs('app-1', '-fullscreen 1');
      await c.setGameWorkingDirectory('app-1', r'C:\Work');
      await c.setGameMaximized('app-1', true);
      await c.launch('app-1');
      final target = harness.adapter.launched.single;
      expect(target.arguments, containsAllInOrder(['-fullscreen', '1']));
      expect(target.workingDirectory, r'C:\Work');
      expect(target.maximized, isTrue);
    });

    test('a shortcut working folder resolves the .lnk once', () async {
      final harness = await createHarness();
      final c = harness.controller;
      harness.adapter.shortcuts[r'C:\Menu\A.lnk'] = (
        target: r'C:\Games\a.exe',
        arguments: '-lnk',
      );
      await c.addRecord(
        displayName: 'A',
        target: windowsTarget(r'C:\Menu\A.lnk'),
      );
      await c.setGameWorkingDirectory('app-1', r'C:\Games');
      final target = c.byId('app-1')!.targets[AppPlatform.windows]!;
      expect(target.value, r'C:\Games\a.exe');
      expect(target.arguments, ['-lnk']);
      expect(target.workingDirectory, r'C:\Games');
      await c.setGameWorkingDirectory('app-1', '');
      expect(
        c.byId('app-1')!.targets[AppPlatform.windows]!.value,
        r'C:\Menu\A.lnk',
      );
    });
  });
}
