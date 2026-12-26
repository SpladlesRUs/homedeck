/// Settings "Home music" (iiSU Settings → Audio → home music): play the
/// ten-track playlist in shuffle order (the default: random start, then in
/// order) or loop one chosen track. The choice is saved in library.json
/// (`audio.homeTrack`, written only when a track is chosen).
library;

import 'package:homedeck/core/menu_playlist.dart';
import 'package:path/path.dart' as p;

/// Shuffle: random start, then walk the playlist in order (pre-M90).
const int kHomeMusicShuffle = -1;

/// [raw] as a playlist index, or [kHomeMusicShuffle] for anything else
/// (missing key, a negative, a track a newer build added).
int normalizeHomeTrack(Object? raw, {int length = kHomeMusicTrackCount}) =>
    raw is int && raw >= 0 && raw < length ? raw : kHomeMusicShuffle;

/// M92 "Custom music": loop the user's own audio file
/// (`audio.customMusic`). Only valid while a file is set.
const int kHomeMusicCustom = -2;

/// [normalizeHomeTrack] that also keeps [kHomeMusicCustom] while
/// [hasCustom] (a custom file is set).
int normalizeHomePick(
  Object? raw, {
  int length = kHomeMusicTrackCount,
  required bool hasCustom,
}) => raw == kHomeMusicCustom && hasCustom
    ? kHomeMusicCustom
    : normalizeHomeTrack(raw, length: length);

/// Tracks the Settings row cycles through after Shuffle.
const int kHomeMusicTrackCount = 10;

/// The pick after [pick]: Shuffle → track 1 → … → track 10 → (the custom
/// file, while [hasCustom]) → Shuffle.
int nextHomeTrack(
  int pick, {
  int length = kHomeMusicTrackCount,
  bool hasCustom = false,
}) {
  final current = normalizeHomePick(pick, length: length, hasCustom: hasCustom);
  if (current == kHomeMusicCustom) {
    return kHomeMusicShuffle;
  }
  final next = current + 1;
  if (next < length) {
    return next;
  }
  return hasCustom ? kHomeMusicCustom : kHomeMusicShuffle;
}

/// Display name of a custom music file: its name without the extension.
String customMusicName(String path) {
  final context = path.contains(r'\') ? p.windows : p.context;
  final name = context.basenameWithoutExtension(path);
  return name.isEmpty ? context.basename(path) : name;
}

/// User-facing name of [pick]: `Shuffle`, the track title, or
/// `<file name> (custom)` for [kHomeMusicCustom] with [customPath] set.
String homeMusicLabel(int pick, {String? customPath}) {
  final hasCustom = customPath != null && customPath.isNotEmpty;
  final value = normalizeHomePick(
    pick,
    length: MenuPlaylist.titles.length,
    hasCustom: hasCustom,
  );
  if (value == kHomeMusicCustom) {
    return '${customMusicName(customPath!)} (custom)';
  }
  return value == kHomeMusicShuffle ? 'Shuffle' : MenuPlaylist.titleAt(value);
}

/// UIA Name of the `settings-home-music` peer, e.g. `Home music: Shuffle`.
String homeMusicRowName(int pick, {String? customPath}) =>
    'Home music: ${homeMusicLabel(pick, customPath: customPath)}';

/// Asset stem of playlist [index] (`menu-04`), as in the harness.
String homeMusicTrackId(int index) =>
    'menu-${(index + 1).toString().padLeft(2, '0')}';

/// `home-music-state` peer Name:
/// `pick=<shuffle|menu-NN|custom> now=<menu-NN|custom>`. [nowCustom]: the
/// custom file is what plays (or would play) now.
String homeMusicStatus({
  required int pick,
  required int now,
  bool hasCustom = false,
  bool nowCustom = false,
}) {
  final value = normalizeHomePick(
    pick,
    length: MenuPlaylist.tracks.length,
    hasCustom: hasCustom,
  );
  final pickId = switch (value) {
    kHomeMusicShuffle => 'shuffle',
    kHomeMusicCustom => 'custom',
    _ => homeMusicTrackId(value),
  };
  return 'pick=$pickId now=${nowCustom ? 'custom' : homeMusicTrackId(now)}';
}

/// M92 Settings "Custom music" row value: the file name or `None`.
String customMusicValue(String? path) =>
    path == null || path.isEmpty ? 'None' : customMusicName(path);

/// UIA Name of the `settings-custom-music` peer, e.g.
/// `Custom music: None`.
String customMusicRowName(String? path) =>
    'Custom music: ${customMusicValue(path)}';
