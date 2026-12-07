import 'dart:ui';

import 'package:homedeck/core/home_layouts.dart';
import 'package:homedeck/core/models/app_record.dart';
import 'package:homedeck/core/models/appearance_prefs.dart';
import 'package:homedeck/core/models/game_source.dart';
import 'package:homedeck/core/models/home_deck_state.dart';
import 'package:homedeck/core/models/tile_kind.dart';

/// Theme editor preset: accent, background and text colours.
class ThemePreset {
  const ThemePreset(
    this.id,
    this.label,
    this.accent,
    this.background,
    this.text,
  );

  final String id;
  final String label;
  final int accent;
  final int background;
  final int text;
}

const kThemePresets = <ThemePreset>[
  ThemePreset('homedeck', 'HomeDeck', 0xFF7AE7FF, 0xFF0E141E, 0xFFF4F7FB),
  ThemePreset('sunset', 'Sunset', 0xFFFF9E5E, 0xFF1E1018, 0xFFFFF1E6),
  ThemePreset('forest', 'Forest', 0xFF7CE38B, 0xFF0C1A13, 0xFFEFFAF1),
  ThemePreset('sakura', 'Sakura', 0xFFFF8AC8, 0xFF1C1020, 0xFFFFF0F7),
  ThemePreset('mono', 'Mono', 0xFFE6E6E6, 0xFF101010, 0xFFFFFFFF),
];

/// Hand-pick swatches for the theme editor colour rows.
const kAccentSwatches = <int>[
  0xFF7AE7FF,
  0xFFFF9E5E,
  0xFF7CE38B,
  0xFFFF8AC8,
  0xFFB388FF,
  0xFFF5C542,
  0xFFFF5C5C,
  0xFFE6E6E6,
];
const kBackgroundSwatches = <int>[
  0xFF0E141E,
  0xFF1E1018,
  0xFF0C1A13,
  0xFF1C1020,
  0xFF101010,
  0xFF0B1630,
  0xFF22180C,
];
const kTextSwatches = <int>[
  0xFFF4F7FB,
  0xFFFFF1E6,
  0xFFEFFAF1,
  0xFFFFF0F7,
  0xFFFFFFFF,
  0xFFFFE08A,
];

/// Selection ring colours; [AppearancePrefs.followAccent] first.
const kRingSwatches = <int>[
  AppearancePrefs.followAccent,
  0xFF7AE7FF,
  0xFF2EC4FF,
  0xFFF5C542,
  0xFFFF5C5C,
  0xFF7CE38B,
  0xFFFF8AC8,
  0xFFFFFFFF,
];

/// Glass blur strength steps (sigma), all within the Ally cap.
const kBlurStrengths = <int>[6, 10, 16];

String blurStrengthLabel(int sigma) {
  if (sigma <= 6) {
    return 'Low';
  }
  if (sigma <= 10) {
    return 'Medium';
  }
  return 'High';
}

const kBackgroundOpacityOptions = <int>[0, 25, 50, 75, 100];

const kFontOptions = <String>['system', 'cal-sans', 'rounded'];

const kFontLabels = <String, String>{
  'system': 'System',
  'cal-sans': 'Cal Sans',
  'rounded': 'Rounded',
};

/// Bundled font family for [fontId] (pubspec `fonts:`); null = platform
/// default (Segoe UI on Windows).
String? fontFamilyFor(String fontId) => switch (fontId) {
  'cal-sans' => 'CalSans',
  'rounded' => 'Nunito',
  _ => null,
};

const kSelectionStyleLabels = <String, String>{
  'sweep': 'Sweep',
  'gradient': 'Gradient',
  'solid': 'Solid',
};

String hexColor(int argb) =>
    '#${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

/// Everything the UI needs to draw the current Appearance settings.
class HomeDeckAppearance {
  const HomeDeckAppearance({
    this.prefs = const AppearancePrefs(),
    this.fontId = 'system',
    this.glassBlur = true,
    this.backgroundOpacity = 25,
    this.dynamicBorders = false,
    this.platformIcons = true,
  });

  factory HomeDeckAppearance.fromState(HomeDeckState state) {
    return HomeDeckAppearance(
      prefs: state.appearance,
      fontId: state.fontSelection,
      glassBlur: state.glassBlur,
      backgroundOpacity: state.backgroundOpacity,
      dynamicBorders: state.dynamicBorders,
      platformIcons: state.darkModePlatformIcons,
    );
  }

  final AppearancePrefs prefs;
  final String fontId;
  final bool glassBlur;
  final int backgroundOpacity;
  final bool dynamicBorders;
  final bool platformIcons;

  Color get accent => Color(prefs.accent);
  Color get background => Color(prefs.background);
  Color get text => Color(prefs.text);
  String? get fontFamily => fontFamilyFor(fontId);

  /// Opaque surface of solid panels (Settings): the theme background,
  /// lifted slightly so it separates from the scrim behind it.
  Color get panel => Color.alphaBlend(const Color(0x1AFFFFFF), background);

  /// Body text on [panel]; at least [kMinTextContrast] for any colours.
  Color get panelText => readableOn(panel, text);

  /// Secondary text (hints, scan results) on [panel].
  Color get panelMuted => readableOn(panel, Color.lerp(text, panel, 0.25)!);

  /// Section headings on [panel], in the accent when it reads.
  Color get panelHeading => readableOn(panel, accent);

  /// Backdrop blur sigma, 0 when glass blur is off.
  double get blurSigma => glassBlur ? prefs.blurStrength.toDouble() : 0;

  /// Black scrim alpha over the hero backdrop.
  double get backdropDim => backgroundOpacity.clamp(0, 100) / 100 * 0.9;

  String get selectionStyle => prefs.selectionStyle;

  Color get ringStart => prefs.selectionStart == AppearancePrefs.followAccent
      ? accent
      : Color(prefs.selectionStart);

  Color get ringEnd => Color(prefs.selectionEnd);

  /// Focus ring colours; [dynamic] (the focused art's colour) replaces the
  /// start colour while Dynamic borders is on.
  List<Color> ringColors({Color? dynamic}) {
    final start = dynamic ?? ringStart;
    final end = ringEnd;
    switch (selectionStyle) {
      case 'solid':
        return [start, start];
      case 'gradient':
        return [start, end];
      default:
        final mid = Color.lerp(start, end, 0.35)!;
        return [start, mid, end, mid, start];
    }
  }

  /// `appearance-state` UIA Name.
  String status({Color? dynamicBorder}) {
    final ring = dynamicBorders && dynamicBorder != null
        ? hexColor(dynamicBorder.toARGB32())
        : 'theme';
    return 'accent=${hexColor(prefs.accent)} font=$fontId '
        'blur=${blurSigma.round()} gradient=$selectionStyle '
        'bgopacity=$backgroundOpacity '
        'borders=${dynamicBorders ? 'on' : 'off'} '
        'icons=${platformIcons ? 'on' : 'off'} '
        'preset=${prefs.preset} bg=${hexColor(prefs.background)} '
        'text=${hexColor(prefs.text)} ring=$ring';
  }

  @override
  bool operator ==(Object other) {
    return other is HomeDeckAppearance &&
        other.prefs == prefs &&
        other.fontId == fontId &&
        other.glassBlur == glassBlur &&
        other.backgroundOpacity == backgroundOpacity &&
        other.dynamicBorders == dynamicBorders &&
        other.platformIcons == platformIcons;
  }

  @override
  int get hashCode => Object.hash(
    prefs,
    fontId,
    glassBlur,
    backgroundOpacity,
    dynamicBorders,
    platformIcons,
  );
}

/// WCAG AA minimum for body text.
const double kMinTextContrast = 4.5;

/// WCAG contrast ratio (1–21) of two opaque colours.
double contrastRatio(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

/// [preferred] when it reaches [min] contrast on [background], otherwise
/// white or near-black, whichever reads better.
Color readableOn(
  Color background,
  Color preferred, {
  double min = kMinTextContrast,
}) {
  final bg = background.withValues(alpha: 1);
  if (contrastRatio(preferred.withValues(alpha: 1), bg) >= min) {
    return preferred;
  }
  const light = Color(0xFFFFFFFF);
  const dark = Color(0xFF0E141E);
  return contrastRatio(light, bg) >= contrastRatio(dark, bg) ? light : dark;
}

/// Next (`delta > 0`) or previous entry of [values] after [current]; wraps,
/// and an unknown [current] starts at the first / last entry.
T cycle<T>(List<T> values, T current, int delta) {
  final index = values.indexOf(current);
  if (index < 0) {
    return values[delta < 0 ? values.length - 1 : 0];
  }
  final step = delta < 0 ? -1 : 1;
  return values[(index + step + values.length) % values.length];
}

HomeDeckState applyThemePreset(HomeDeckState state, ThemePreset preset) {
  return state.copyWith(
    appearance: state.appearance.copyWith(
      preset: preset.id,
      accent: preset.accent,
      background: preset.background,
      text: preset.text,
    ),
  );
}

/// Every Appearance setting back to its default; other state untouched.
HomeDeckState resetAppearance(HomeDeckState state) {
  const defaults = HomeDeckState();
  return state.copyWith(
    appearance: defaults.appearance,
    fontSelection: defaults.fontSelection,
    glassBlur: defaults.glassBlur,
    backgroundOpacity: defaults.backgroundOpacity,
    dynamicBorders: defaults.dynamicBorders,
    darkModePlatformIcons: defaults.darkModePlatformIcons,
    heroesEnabled: defaults.heroesEnabled,
    layoutSelection: defaults.layoutSelection,
  );
}

/// The M71 `appearance-*` UIA peer actions (Ally harness, no eyes).
HomeDeckState? applyAppearancePeer(HomeDeckState state, String action) {
  switch (action) {
    case 'accent':
      final ids = [for (final preset in kThemePresets) preset.id];
      final next = cycle(ids, state.appearance.preset, 1);
      return applyThemePreset(
        state,
        kThemePresets.firstWhere((preset) => preset.id == next),
      );
    case 'blur':
      // Off → Low → Medium → High → Off.
      if (!state.glassBlur) {
        return state.copyWith(
          glassBlur: true,
          appearance: state.appearance.copyWith(
            blurStrength: kBlurStrengths.first,
          ),
        );
      }
      final current = state.appearance.blurStrength;
      final index = kBlurStrengths.indexOf(current);
      if (index < 0 || index == kBlurStrengths.length - 1) {
        return state.copyWith(glassBlur: false);
      }
      return state.copyWith(
        appearance: state.appearance.copyWith(
          blurStrength: kBlurStrengths[index + 1],
        ),
      );
    case 'bgopacity':
      return state.copyWith(
        backgroundOpacity: cycle(
          kBackgroundOpacityOptions,
          state.backgroundOpacity,
          1,
        ),
      );
    case 'gradient':
      return state.copyWith(
        appearance: state.appearance.copyWith(
          selectionStyle: cycle(
            AppearancePrefs.selectionStyles,
            state.appearance.selectionStyle,
            1,
          ),
        ),
      );
    case 'font':
      return state.copyWith(
        fontSelection: cycle(kFontOptions, state.fontSelection, 1),
      );
    case 'borders':
      return state.copyWith(dynamicBorders: !state.dynamicBorders);
    case 'icons':
      return state.copyWith(
        darkModePlatformIcons: !state.darkModePlatformIcons,
      );
    case 'reset':
      return resetAppearance(state);
  }
  // M75 `appearance-layout-<id>` peers pick a Home layout.
  if (action.startsWith('layout-')) {
    final id = action.substring('layout-'.length);
    if (kHomeLayouts.contains(id)) {
      return state.copyWith(layoutSelection: id);
    }
  }
  return null;
}

/// Short store / console badge for a game tile (Platform icons).
String platformBadgeLabel(AppRecord app) {
  if (app.kind == TileKind.emulated) {
    return switch (app.console ?? ConsoleSystem.other) {
      ConsoleSystem.nes => 'NES',
      ConsoleSystem.snes => 'SNES',
      ConsoleSystem.n64 => 'N64',
      ConsoleSystem.gamecube => 'GC',
      ConsoleSystem.wii => 'WII',
      ConsoleSystem.wiiu => 'WII U',
      ConsoleSystem.gb => 'GB',
      ConsoleSystem.gba => 'GBA',
      ConsoleSystem.nds => 'DS',
      ConsoleSystem.n3ds => '3DS',
      ConsoleSystem.ps1 => 'PS1',
      ConsoleSystem.ps2 => 'PS2',
      ConsoleSystem.ps3 => 'PS3',
      ConsoleSystem.psp => 'PSP',
      ConsoleSystem.genesis => 'GEN',
      ConsoleSystem.saturn => 'SAT',
      ConsoleSystem.dreamcast => 'DC',
      ConsoleSystem.xbox => 'XBOX',
      ConsoleSystem.xbox360 => 'X360',
      ConsoleSystem.arcade => 'ARC',
      ConsoleSystem.other => 'ROM',
    };
  }
  final store =
      app.store ??
      (app.targets.values.isEmpty
          ? Storefront.other
          : SourceInference.storeFor(app.targets.values.first));
  return switch (store) {
    Storefront.steam => 'STEAM',
    Storefront.gog => 'GOG',
    Storefront.epic => 'EPIC',
    Storefront.ea => 'EA',
    Storefront.xbox => 'XBOX',
    Storefront.battlenet => 'B.NET',
    Storefront.ubisoft => 'UBI',
    Storefront.other => 'PC',
  };
}
