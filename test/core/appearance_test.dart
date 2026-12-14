import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/appearance.dart';
import 'package:homedeck/core/border_colors.dart';
import 'package:homedeck/core/models/app_platform.dart';
import 'package:homedeck/core/models/app_record.dart';
import 'package:homedeck/core/models/appearance_prefs.dart';
import 'package:homedeck/core/models/game_source.dart';
import 'package:homedeck/core/models/home_deck_state.dart';
import 'package:homedeck/core/models/launch_target.dart';
import 'package:homedeck/core/models/tile_kind.dart';
import 'package:homedeck/ui/appearance_panel.dart';

void main() {
  group('appearance-state', () {
    test('defaults read as the HomeDeck theme', () {
      expect(
        HomeDeckAppearance.fromState(const HomeDeckState()).status(),
        'accent=#7AE7FF font=system blur=10 gradient=sweep bgopacity=25 '
        'borders=off icons=on preset=homedeck bg=#0E141E text=#F4F7FB '
        'ring=theme',
      );
    });

    test('blur reads 0 while glass blur is off; ring shows the art colour', () {
      const state = HomeDeckState(glassBlur: false, dynamicBorders: true);
      final status = HomeDeckAppearance.fromState(state)
          .status(dynamicBorder: const Color(0xFF8B1A1A));
      expect(status, contains('blur=0 '));
      expect(status, contains('borders=on'));
      expect(status, endsWith('ring=#8B1A1A'));
    });
  });

  group('appearance peers', () {
    test('accent walks the presets and wraps', () {
      var state = const HomeDeckState();
      final seen = <String>[];
      for (var i = 0; i < kThemePresets.length; i++) {
        state = applyAppearancePeer(state, 'accent')!;
        seen.add(state.appearance.preset);
      }
      expect(seen, [
        for (final preset in kThemePresets.skip(1)) preset.id,
        kThemePresets.first.id,
      ]);
      expect(state.appearance.accent, kThemePresets.first.accent);
    });

    test('blur cycles High → Off → Low → Medium, never past the cap', () {
      var state = const HomeDeckState();
      final seen = <int>[];
      for (var i = 0; i < 4; i++) {
        state = applyAppearancePeer(state, 'blur')!;
        seen.add(HomeDeckAppearance.fromState(state).blurSigma.round());
      }
      expect(seen, [16, 0, 6, 10]);
      expect(
        kBlurStrengths.every((s) => s <= AppearancePrefs.maxBlurStrength),
        isTrue,
      );
    });

    test('bgopacity, gradient, font, borders, icons, reset', () {
      var state = const HomeDeckState();
      state = applyAppearancePeer(state, 'bgopacity')!;
      expect(state.backgroundOpacity, 50);
      state = applyAppearancePeer(state, 'gradient')!;
      expect(state.appearance.selectionStyle, 'gradient');
      state = applyAppearancePeer(state, 'font')!;
      expect(state.fontSelection, 'cal-sans');
      state = applyAppearancePeer(state, 'borders')!;
      expect(state.dynamicBorders, isTrue);
      state = applyAppearancePeer(state, 'icons')!;
      expect(state.darkModePlatformIcons, isFalse);
      state = applyAppearancePeer(state, 'accent')!;
      state = applyAppearancePeer(state, 'reset')!;
      expect(state, const HomeDeckState());
      expect(applyAppearancePeer(state, 'nope'), isNull);
    });
  });

  group('panel rows', () {
    test('editing a colour marks the theme custom', () {
      final next = applyAppearanceRow(
        const HomeDeckState(),
        AppearancePanelKind.themeEditor,
        'accent',
        1,
      )!;
      expect(next.appearance.preset, 'custom');
      expect(next.appearance.accent, kAccentSwatches[1]);
      final back = applyAppearanceRow(
        next,
        AppearancePanelKind.themeEditor,
        'accent',
        -1,
      )!;
      expect(back.appearance.accent, kAccentSwatches[0]);
    });

    test('every layout can be picked (M75)', () {
      final rows = appearanceRows(
        AppearancePanelKind.layout,
        const HomeDeckState(),
      );
      expect([for (final row in rows) row.id], ['standard', 'carousel', 'xmb']);
      expect([for (final row in rows) row.enabled], [true, true, true]);
      expect([for (final row in rows) row.checked], [true, false, false]);
      final xmb = applyAppearanceRow(
        const HomeDeckState(),
        AppearancePanelKind.layout,
        'xmb',
        0,
      )!;
      expect(xmb.layoutSelection, 'xmb');
      expect(
        applyAppearanceRow(xmb, AppearancePanelKind.layout, 'carousel', 1),
        isNull,
      );
      expect(applyAppearancePeer(xmb, 'layout-carousel')!.layoutSelection,
          'carousel');
      expect(applyAppearancePeer(xmb, 'layout-bogus'), isNull);
      expect(resetAppearance(xmb).layoutSelection, 'standard');
    });

    test('blur strength is locked while blur is off', () {
      expect(
        applyAppearanceRow(
          const HomeDeckState(glassBlur: false),
          AppearancePanelKind.glassBlur,
          'strength',
          1,
        ),
        isNull,
      );
      final next = applyAppearanceRow(
        const HomeDeckState(),
        AppearancePanelKind.glassBlur,
        'strength',
        1,
      )!;
      expect(next.appearance.blurStrength, 16);
    });

    test('option rows apply on A only', () {
      expect(
        applyAppearanceRow(
          const HomeDeckState(),
          AppearancePanelKind.backgroundOpacity,
          '75',
          1,
        ),
        isNull,
      );
      expect(
        applyAppearanceRow(
          const HomeDeckState(),
          AppearancePanelKind.backgroundOpacity,
          '75',
          0,
        )!.backgroundOpacity,
        75,
      );
    });
  });

  test('ring colours follow the style', () {
    const appearance = HomeDeckAppearance();
    expect(appearance.ringColors().length, 5);
    expect(appearance.ringColors().first, appearance.accent);
    const solid = HomeDeckAppearance(
      prefs: AppearancePrefs(selectionStyle: 'solid'),
    );
    expect(solid.ringColors(dynamic: const Color(0xFF112233)), [
      const Color(0xFF112233),
      const Color(0xFF112233),
    ]);
  });

  test('platform badges name the store or console', () {
    AppRecord native(String value, {Storefront? store}) => AppRecord(
      id: 'a',
      displayName: 'A',
      position: 0,
      store: store,
      targets: {
        AppPlatform.windows: LaunchTarget(
          platform: AppPlatform.windows,
          kind: LaunchTargetKind.windowsUri,
          value: value,
        ),
      },
    );
    expect(platformBadgeLabel(native('steam://rungameid/1')), 'STEAM');
    expect(platformBadgeLabel(native('x', store: Storefront.epic)), 'EPIC');
    expect(
      platformBadgeLabel(
        const AppRecord(
          id: 'r',
          displayName: 'R',
          position: 0,
          kind: TileKind.emulated,
          console: ConsoleSystem.snes,
        ),
      ),
      'SNES',
    );
  });

  group('dynamic border colour', () {
    test('a red cover gives a red ring, grey art stays grey', () {
      final red = Uint8List.fromList([
        for (var i = 0; i < 64; i++) ...[139, 20, 20, 255],
      ]);
      final color = borderColorFromRgba(red)!;
      expect((color.r * 255).round(), greaterThan((color.g * 255).round()));
      expect((color.r * 255).round(), greaterThan((color.b * 255).round()));
      final grey = Uint8List.fromList([
        for (var i = 0; i < 64; i++) ...[90, 90, 90, 255],
      ]);
      final g = borderColorFromRgba(grey)!;
      expect((g.r - g.g).abs(), lessThan(0.02));
      expect(borderColorFromRgba(Uint8List(16)), isNull);
    });

    test('only the newest request is sampled and results are cached', () async {
      final reads = <String>[];
      final cache = BorderColorCache(
        reader: (path) async {
          reads.add(path);
          return const Color(0xFF00FF00);
        },
      );
      expect(cache.colorFor('a'), isNull);
      expect(cache.colorFor('b'), isNull);
      expect(cache.colorFor('c'), isNull);
      await cache.idle;
      expect(reads, ['c']);
      expect(cache.colorFor('c'), const Color(0xFF00FF00));
      expect(cache.colorFor('c'), const Color(0xFF00FF00));
      expect(reads, ['c']);
      expect(cache.colorFor('a', schedule: false), isNull);
      await cache.idle;
      expect(reads, ['c']);
      cache.dispose();
    });
  });
}
