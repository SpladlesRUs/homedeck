import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/platform/battlenet_library.dart';
import 'package:homedeck/platform/ea_library.dart';
import 'package:homedeck/platform/epic_library.dart';
import 'package:homedeck/platform/gog_library.dart';
import 'package:homedeck/platform/rom_library.dart';
import 'package:homedeck/platform/start_menu_library.dart';
import 'package:homedeck/platform/steam_library.dart';
import 'package:homedeck/platform/store_fixtures.dart';
import 'package:homedeck/platform/ubisoft_library.dart';
import 'package:homedeck/platform/xbox_library.dart';

void main() {
  tearDown(() => storesFixtureEnvironment = () => Platform.environment);

  test('HOMEDECK_STORES_FIXTURE_ONLY is on only for "1"', () {
    for (final (value, on) in [
      (null, false),
      ('', false),
      ('0', false),
      ('true', false),
      ('1', true),
      (' 1 ', true),
    ]) {
      storesFixtureEnvironment = () => {kStoresFixtureOnlyEnv: ?value};
      expect(storesFixtureOnly(), on, reason: 'value=$value');
    }
  });

  test('fixture-only: no real roots, registry or Settings ROM folder', () async {
    storesFixtureEnvironment = () => {kStoresFixtureOnlyEnv: '1'};
    final hasFixture = <String>{
      for (final name in [
        'HOMEDECK_STEAM_ROOT',
        'HOMEDECK_EPIC_ROOT',
        'HOMEDECK_GOG_ROOT',
        'HOMEDECK_UBISOFT_ROOT',
        'HOMEDECK_EA_ROOT',
        'HOMEDECK_BATTLENET_ROOT',
        'HOMEDECK_XBOX_ROOT',
        'HOMEDECK_START_MENU_ROOT',
        'HOMEDECK_ROM_ROOT',
      ])
        if ((Platform.environment[name] ?? '').trim().isNotEmpty) name,
    };
    // The test host sets no fixture roots, so every scanner finds no root.
    expect(hasFixture, isEmpty);
    expect(SteamLibraryScanner.defaultCandidateRoots(), isEmpty);
    expect(EpicLibraryScanner.defaultCandidateManifestRoots(), isEmpty);
    expect(GogLibraryScanner.defaultCandidateRoots(), isEmpty);
    expect(UbisoftLibraryScanner.defaultCandidateRoots(), isEmpty);
    expect(EaLibraryScanner.defaultCandidateRoots(), isEmpty);
    expect(BattlenetLibraryScanner.defaultCandidateRoots(), isEmpty);
    expect(BattlenetLibraryScanner.defaultProductDbPaths(), isEmpty);
    expect(XboxLibraryScanner.defaultCandidateRoots(), isEmpty);
    expect(StartMenuScanner.defaultProgramRoots(), isEmpty);
    expect(
      RomFolderScanner.defaultRomRoots(configured: r'D:\ROMs'),
      isEmpty,
    );
    expect(await SteamLibraryScanner.querySteamPathFromRegistry(), isNull);
    expect(await EpicLibraryScanner.queryAppDataPathFromRegistry(), isNull);
    expect(await GogLibraryScanner.queryInstallRootsFromRegistry(), isEmpty);
    expect(await XboxLibraryScanner.queryInstallsFromRegistry(), isEmpty);
  });

  test('unset: the Settings ROM folder is still scanned', () {
    storesFixtureEnvironment = () => const {};
    expect(
      RomFolderScanner.defaultRomRoots(configured: r'D:\ROMs'),
      isNotEmpty,
    );
  });
}
