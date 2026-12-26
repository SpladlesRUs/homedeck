import 'package:homedeck/core/home_music.dart';

/// Persisted menu-music settings. Modest default volume is Wii U-like.
class AudioPrefs {
  const AudioPrefs({
    this.musicEnabled = true,
    this.musicVolume = defaultMusicVolume,
    this.uiClicksEnabled = true,
    this.homeTrack = kHomeMusicShuffle,
    this.customMusic,
  });

  static const defaultMusicVolume = 0.35;

  final bool musicEnabled;

  /// 0..1 linear volume. Clamped on parse.
  final double musicVolume;
  final bool uiClicksEnabled;

  /// M90 Settings "Home music": [kHomeMusicShuffle] (default) or the
  /// playlist index that loops.
  /// M92 or [kHomeMusicCustom] while [customMusic] is set.
  final int homeTrack;

  /// M92 Settings "Custom music": full path of the user's audio file, or
  /// null. Written only when set.
  final String? customMusic;

  bool get hasCustomMusic => customMusic != null && customMusic!.isNotEmpty;

  /// [clearCustomMusic] removes the file (a custom pick falls back to
  /// Shuffle).
  AudioPrefs copyWith({
    bool? musicEnabled,
    double? musicVolume,
    bool? uiClicksEnabled,
    int? homeTrack,
    String? customMusic,
    bool clearCustomMusic = false,
  }) {
    final custom = clearCustomMusic
        ? null
        : (customMusic != null && customMusic.isNotEmpty
              ? customMusic
              : this.customMusic);
    final hasCustom = custom != null && custom.isNotEmpty;
    return AudioPrefs(
      musicEnabled: musicEnabled ?? this.musicEnabled,
      musicVolume: (musicVolume ?? this.musicVolume).clamp(0.0, 1.0),
      uiClicksEnabled: uiClicksEnabled ?? this.uiClicksEnabled,
      homeTrack: normalizeHomePick(
        homeTrack ?? this.homeTrack,
        hasCustom: hasCustom,
      ),
      customMusic: custom,
    );
  }

  Map<String, Object?> toJson() => {
    'musicEnabled': musicEnabled,
    'musicVolume': musicVolume,
    'uiClicksEnabled': uiClicksEnabled,
    // Only a chosen track is written; Shuffle keeps older files unchanged.
    if (homeTrack != kHomeMusicShuffle) 'homeTrack': homeTrack,
    if (hasCustomMusic) 'customMusic': customMusic,
  };

  factory AudioPrefs.fromJson(Map<String, Object?> json) {
    final rawVolume = json['musicVolume'];
    final volume = rawVolume is num
        ? rawVolume.toDouble().clamp(0.0, 1.0)
        : defaultMusicVolume;
    final rawCustom = json['customMusic'];
    final custom = rawCustom is String && rawCustom.trim().isNotEmpty
        ? rawCustom
        : null;
    return AudioPrefs(
      musicEnabled: json['musicEnabled'] as bool? ?? true,
      musicVolume: volume,
      uiClicksEnabled: json['uiClicksEnabled'] as bool? ?? true,
      homeTrack: normalizeHomePick(
        json['homeTrack'],
        hasCustom: custom != null,
      ),
      customMusic: custom,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is AudioPrefs &&
        other.musicEnabled == musicEnabled &&
        other.musicVolume == musicVolume &&
        other.uiClicksEnabled == uiClicksEnabled &&
        other.homeTrack == homeTrack &&
        other.customMusic == customMusic;
  }

  @override
  int get hashCode => Object.hash(
    musicEnabled,
    musicVolume,
    uiClicksEnabled,
    homeTrack,
    customMusic,
  );
}
