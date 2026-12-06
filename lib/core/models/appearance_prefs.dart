/// Theme editor, glass blur strength and selection ring settings (M71).
/// The older Appearance toggles (glass blur on/off, font, background
/// opacity, dynamic borders, platform icons, heroes, layout) stay flat on
/// `HomeDeckState` under their original keys.
class AppearancePrefs {
  const AppearancePrefs({
    this.preset = 'homedeck',
    this.accent = 0xFF7AE7FF,
    this.background = 0xFF0E141E,
    this.text = 0xFFF4F7FB,
    this.blurStrength = defaultBlurStrength,
    this.selectionStyle = 'sweep',
    this.selectionStart = followAccent,
    this.selectionEnd = 0xFFF5C542,
  });

  static const defaultBlurStrength = 10;

  /// Blur sigma ceiling. Larger kernels cost the Ally's iGPU frames.
  static const maxBlurStrength = 16;
  static const minBlurStrength = 2;

  /// [selectionStart] value meaning "use the accent colour".
  static const followAccent = 0;

  static const selectionStyles = <String>['sweep', 'gradient', 'solid'];

  /// Theme preset id, or `custom` once a colour is edited by hand.
  final String preset;

  /// ARGB colours.
  final int accent;
  final int background;
  final int text;

  /// Backdrop blur sigma while glass blur is on.
  final int blurStrength;

  /// Focus ring: `sweep` (animated), `gradient` (static two-colour) or
  /// `solid` (start colour only).
  final String selectionStyle;
  final int selectionStart;
  final int selectionEnd;

  AppearancePrefs copyWith({
    String? preset,
    int? accent,
    int? background,
    int? text,
    int? blurStrength,
    String? selectionStyle,
    int? selectionStart,
    int? selectionEnd,
  }) {
    return AppearancePrefs(
      preset: preset ?? this.preset,
      accent: accent ?? this.accent,
      background: background ?? this.background,
      text: text ?? this.text,
      blurStrength: clampBlur(blurStrength ?? this.blurStrength),
      selectionStyle: normalizeStyle(selectionStyle ?? this.selectionStyle),
      selectionStart: selectionStart ?? this.selectionStart,
      selectionEnd: selectionEnd ?? this.selectionEnd,
    );
  }

  Map<String, Object?> toJson() => {
    'preset': preset,
    'accent': accent,
    'background': background,
    'text': text,
    'blurStrength': blurStrength,
    'selectionStyle': selectionStyle,
    'selectionStart': selectionStart,
    'selectionEnd': selectionEnd,
  };

  factory AppearancePrefs.fromJson(Map<String, Object?> json) {
    const defaults = AppearancePrefs();
    final preset = json['preset'];
    return AppearancePrefs(
      preset: preset is String && preset.trim().isNotEmpty
          ? preset.trim()
          : defaults.preset,
      accent: _color(json['accent'], defaults.accent),
      background: _color(json['background'], defaults.background),
      text: _color(json['text'], defaults.text),
      blurStrength: clampBlur(
        _int(json['blurStrength']) ?? defaults.blurStrength,
      ),
      selectionStyle: normalizeStyle(json['selectionStyle']),
      selectionStart: _int(json['selectionStart']) ?? defaults.selectionStart,
      selectionEnd: _color(json['selectionEnd'], defaults.selectionEnd),
    );
  }

  static int clampBlur(int value) {
    if (value < minBlurStrength) {
      return minBlurStrength;
    }
    if (value > maxBlurStrength) {
      return maxBlurStrength;
    }
    return value;
  }

  static String normalizeStyle(Object? raw) {
    final value = raw is String ? raw.trim().toLowerCase() : '';
    return selectionStyles.contains(value) ? value : 'sweep';
  }

  @override
  bool operator ==(Object other) {
    return other is AppearancePrefs &&
        other.preset == preset &&
        other.accent == accent &&
        other.background == background &&
        other.text == text &&
        other.blurStrength == blurStrength &&
        other.selectionStyle == selectionStyle &&
        other.selectionStart == selectionStart &&
        other.selectionEnd == selectionEnd;
  }

  @override
  int get hashCode => Object.hash(
    preset,
    accent,
    background,
    text,
    blurStrength,
    selectionStyle,
    selectionStart,
    selectionEnd,
  );
}

int? _int(Object? raw) => switch (raw) {
  int i => i,
  num n => n.round(),
  String s => int.tryParse(s.trim()),
  _ => null,
};

/// Opaque ARGB; anything unreadable falls back to [fallback].
int _color(Object? raw, int fallback) {
  final value = _int(raw);
  if (value == null) {
    return fallback;
  }
  return 0xFF000000 | (value & 0xFFFFFF);
}
