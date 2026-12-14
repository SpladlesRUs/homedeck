import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/models/app_platform.dart';
import 'package:homedeck/core/models/app_record.dart';
import 'package:homedeck/core/models/appearance_prefs.dart';
import 'package:homedeck/core/models/audio_prefs.dart';
import 'package:homedeck/core/models/home_deck_state.dart';
import 'package:homedeck/core/models/game_source.dart';
import 'package:homedeck/core/models/home_layout.dart';
import 'package:homedeck/core/models/launch_target.dart';
import 'package:homedeck/core/models/tile_kind.dart';
import 'package:homedeck/core/models/tile_layout.dart';
import 'package:path/path.dart' as p;

void main() {
  test('AppRecord round-trips JSON with a Windows-only target', () {
    final record = AppRecord(
      id: '11111111-1111-4111-8111-111111111111',
      displayName: 'Photo Deck',
      iconRef: p.posix.join(
        'icons',
        '11111111-1111-4111-8111-111111111111.png',
      ),
      position: 2,
      category: 'apps',
      favorite: true,
      targets: {
        AppPlatform.windows: LaunchTarget(
          platform: AppPlatform.windows,
          kind: LaunchTargetKind.windowsExecutable,
          value: p.windows.join(
            r'\\server\share',
            'Photo Deck',
            'PhotoDeck.exe',
          ),
          arguments: const ['--fullscreen'],
        ),
      },
    );

    final decoded = AppRecord.fromJson(record.toJson());
    expect(decoded, record);
    expect(decoded.targets.containsKey(AppPlatform.macos), isFalse);
    expect(decoded.targets.containsKey(AppPlatform.linux), isFalse);
    expect(decoded.targets.containsKey(AppPlatform.android), isFalse);
    expect(decoded.iconRef, isNot(contains(r'\')));
    expect(p.isRelative(decoded.iconRef!), isTrue);
  });

  test('HomeDeckState round-trips mixed optional fields', () {
    final state = HomeDeckState(
      apps: [
        AppRecord(
          id: 'a',
          displayName: 'A',
          position: 0,
          targets: {
            AppPlatform.windows: LaunchTarget(
              platform: AppPlatform.windows,
              kind: LaunchTargetKind.windowsShortcut,
              value: p.windows.join('Games', 'A.lnk'),
            ),
          },
        ),
      ],
      layout: const TileLayout(orderedIds: ['a']),
      window: const WindowPrefs(
        fullscreen: true,
        borderless: true,
        fullscreenOnLaunch: false,
        restoreOnExit: false,
      ),
      audio: const AudioPrefs(
        musicEnabled: false,
        musicVolume: 0.2,
        uiClicksEnabled: false,
      ),
      consoleFolderOrder: const ['SNES', 'Saturn'],
      hideEmptyPlatforms: false,
      dynamicBorders: true,
      manageMediaHints: true,
      fontSelection: 'cal-sans',
      glassBlur: false,
      heroesEnabled: true,
      darkModePlatformIcons: false,
      backgroundOpacity: 50,
      appearance: const AppearancePrefs(
        preset: 'custom',
        accent: 0xFFFF5C5C,
        background: 0xFF101010,
        text: 0xFFFFE08A,
        blurStrength: 16,
        selectionStyle: 'solid',
        selectionStart: 0xFF7CE38B,
        selectionEnd: 0xFFFFFFFF,
      ),
    );

    expect(HomeDeckState.fromJson(state.toJson()), state);
  });

  test('hideEmptyPlatforms defaults ON when JSON omits the key', () {
    final decoded = HomeDeckState.fromJson({
      'version': 1,
      'apps': <Object?>[],
      'layout': {'orderedIds': <Object?>[]},
    });
    expect(decoded.hideEmptyPlatforms, isTrue);
  });

  test('dynamicBorders defaults OFF when JSON omits the key', () {
    final decoded = HomeDeckState.fromJson({
      'version': 1,
      'apps': <Object?>[],
      'layout': {'orderedIds': <Object?>[]},
    });
    expect(decoded.dynamicBorders, isFalse);
  });

  test('manageMediaHints defaults OFF when JSON omits the key', () {
    final decoded = HomeDeckState.fromJson({
      'version': 1,
      'apps': <Object?>[],
      'layout': {'orderedIds': <Object?>[]},
    });
    expect(decoded.manageMediaHints, isFalse);
  });

  test('appearance defaults when JSON omits the key', () {
    final decoded = HomeDeckState.fromJson({
      'version': 1,
      'apps': <Object?>[],
      'layout': {'orderedIds': <Object?>[]},
    });
    expect(decoded.appearance, const AppearancePrefs());
  });

  test('appearance clamps blur strength and normalizes the ring style', () {
    final decoded = HomeDeckState.fromJson({
      'version': 1,
      'apps': <Object?>[],
      'layout': {'orderedIds': <Object?>[]},
      'appearance': {
        'blurStrength': 99,
        'selectionStyle': 'rainbow',
        'accent': 'junk',
      },
    });
    expect(decoded.appearance.blurStrength, AppearancePrefs.maxBlurStrength);
    expect(decoded.appearance.selectionStyle, 'sweep');
    expect(decoded.appearance.accent, const AppearancePrefs().accent);
  });

  test('stored Carousel / XMB layouts round-trip (M75)', () {
    for (final id in ['carousel', 'xmb', 'standard']) {
      final decoded = HomeDeckState.fromJson({
        'version': 1,
        'apps': <Object?>[],
        'layout': {'orderedIds': <Object?>[]},
        'layoutSelection': id,
      });
      expect(decoded.layoutSelection, id);
      expect(HomeDeckState.fromJson(decoded.toJson()).layoutSelection, id);
    }
  });

  test('layoutSelection defaults to standard when JSON omits the key', () {
    final decoded = HomeDeckState.fromJson({
      'version': 1,
      'apps': <Object?>[],
      'layout': {'orderedIds': <Object?>[]},
    });
    expect(decoded.layoutSelection, 'standard');
  });

  test('glassBlur defaults ON when JSON omits the key', () {
    final decoded = HomeDeckState.fromJson({
      'version': 1,
      'apps': <Object?>[],
      'layout': {'orderedIds': <Object?>[]},
    });
    expect(decoded.glassBlur, isTrue);
  });

  test('heroesEnabled defaults OFF when JSON omits the key', () {
    final decoded = HomeDeckState.fromJson({
      'version': 1,
      'apps': <Object?>[],
      'layout': {'orderedIds': <Object?>[]},
    });
    expect(decoded.heroesEnabled, isFalse);
  });

  test('backgroundOpacity defaults to 25 when JSON omits the key', () {
    final decoded = HomeDeckState.fromJson({
      'version': 1,
      'apps': <Object?>[],
      'layout': {'orderedIds': <Object?>[]},
    });
    expect(decoded.backgroundOpacity, 25);
  });

  test('backgroundOpacity clamps out-of-range values', () {
    final low = HomeDeckState.fromJson({
      'version': 1,
      'apps': <Object?>[],
      'layout': {'orderedIds': <Object?>[]},
      'backgroundOpacity': -10,
    });
    expect(low.backgroundOpacity, 0);
    final high = HomeDeckState.fromJson({
      'version': 1,
      'apps': <Object?>[],
      'layout': {'orderedIds': <Object?>[]},
      'backgroundOpacity': 150,
    });
    expect(high.backgroundOpacity, 100);
  });

  test('layoutSelection unknown values normalize to standard', () {
    final decoded = HomeDeckState.fromJson({
      'version': 1,
      'apps': <Object?>[],
      'layout': {'orderedIds': <Object?>[]},
      'layoutSelection': 'unknown-layout',
    });
    expect(decoded.layoutSelection, 'standard');
  });

  test('fontSelection defaults to system when JSON omits the key', () {
    final decoded = HomeDeckState.fromJson({
      'version': 1,
      'apps': <Object?>[],
      'layout': {'orderedIds': <Object?>[]},
    });
    expect(decoded.fontSelection, 'system');
  });

  test('fontSelection unknown values normalize to system', () {
    final decoded = HomeDeckState.fromJson({
      'version': 1,
      'apps': <Object?>[],
      'layout': {'orderedIds': <Object?>[]},
      'fontSelection': 'unknown-font',
    });
    expect(decoded.fontSelection, 'system');
  });

  test('darkModePlatformIcons defaults ON when JSON omits the key', () {
    final decoded = HomeDeckState.fromJson({
      'version': 1,
      'apps': <Object?>[],
      'layout': {'orderedIds': <Object?>[]},
    });
    expect(decoded.darkModePlatformIcons, isTrue);
  });

  test('WindowPrefs.fullscreenOnLaunch defaults ON when JSON omits the key', () {
    final decoded = WindowPrefs.fromJson({
      'fullscreen': false,
      'borderless': false,
    });
    expect(decoded.fullscreenOnLaunch, isTrue);
    expect(
      WindowPrefs.fromJson({
        'fullscreen': false,
        'borderless': false,
        'fullscreenOnLaunch': false,
      }).fullscreenOnLaunch,
      isFalse,
    );
  });

  test('WindowPrefs.restoreOnExit defaults ON when JSON omits the key', () {
    final decoded = WindowPrefs.fromJson({
      'fullscreen': false,
      'borderless': false,
    });
    expect(decoded.restoreOnExit, isTrue);
    expect(
      WindowPrefs.fromJson({
        'fullscreen': false,
        'borderless': false,
        'restoreOnExit': false,
      }).restoreOnExit,
      isFalse,
    );
  });

  test('emulated tile round-trips kind, ROM path, and args template', () {
    final record = AppRecord(
      id: 'emu-1',
      displayName: 'Star Pilot',
      position: 0,
      kind: TileKind.emulated,
      console: ConsoleSystem.n64,
      targets: {
        AppPlatform.windows: LaunchTarget(
          platform: AppPlatform.windows,
          kind: LaunchTargetKind.windowsEmulated,
          value: p.windows.join('Emulators', 'RetroArch.exe'),
          romPath: p.windows.join('Roms', 'Star Pilot.z64'),
          argsTemplate: '{rom}',
        ),
      },
    );
    final decoded = AppRecord.fromJson(record.toJson());
    expect(decoded, record);
    expect(decoded.kind, TileKind.emulated);
    expect(decoded.console, ConsoleSystem.n64);
    expect(decoded.targets.values.single.romPath, contains('Star Pilot.z64'));
  });

  test(
    'HomeLayout keeps empty slots and round-trips separately from library',
    () {
      const home = HomeLayout(slots: ['a', null, 'b', null]);
      expect(home.unpinning('a').slots, [null, null, 'b', null]);
      expect(home.pinning('c').slots, ['a', 'c', 'b', null]);
      final state = HomeDeckState(
        apps: [
          const AppRecord(id: 'a', displayName: 'A', position: 0),
          const AppRecord(id: 'b', displayName: 'B', position: 1),
        ],
        home: home,
      );
      expect(HomeDeckState.fromJson(state.toJson()).home, home);
    },
  );

  test('legacy JSON without kind defaults to native', () {
    final decoded = AppRecord.fromJson({
      'id': 'legacy',
      'displayName': 'Old Tile',
      'position': 0,
      'targets': {
        'windows': {
          'platform': 'windows',
          'kind': 'windowsExecutable',
          'value': r'C:\Games\Old.exe',
        },
      },
    });
    expect(decoded.kind, TileKind.native);
  });
}
