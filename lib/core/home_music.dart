/// Settings "Home music" (iiSU Settings → Audio → home music): play the
/// ten-track playlist in shuffle order (the default: random start, then in
/// order) or loop one chosen track. The choice is saved in library.json
/// (`audio.homeTrack`, written only when a track is chosen).
library;

import 'package:homedeck/core/menu_playlist.dart';

/// Shuffle: random start, then walk the playlist in order (pre-M90).
const int kHomeMusicShuffle = -1;

/// [raw] as a playlist index, or [kHomeMusicShuffle] for anything else
/// (missing key, a negative, a track a newer build added).
int normalizeHomeTrack(Object? raw, {int length = kHomeMusicTrackCount}) =>
    raw is int && raw >= 0 && raw < length ? raw : kHomeMusicShuffle;

/// Tracks the Settings row cycles through after Shuffle.
const int kHomeMusicTrackCount = 10;

/// The pick after [pick]: Shuffle → track 1 → … → track 10 → Shuffle.
int nextHomeTrack(int pick, {int length = kHomeMusicTrackCount}) {
  final current = normalizeHomeTrack(pick, length: length);
  final next = current + 1;
  return next >= length ? kHomeMusicShuffle : next;
}

/// User-facing name of [pick]: `Shuffle` or the track title.
String homeMusicLabel(int pick) {
  final value = normalizeHomeTrack(pick, length: MenuPlaylist.titles.length);
  return value == kHomeMusicShuffle ? 'Shuffle' : MenuPlaylist.titleAt(value);
}

/// UIA Name of the `settings-home-music` peer, e.g. `Home music: Shuffle`.
String homeMusicRowName(int pick) => 'Home music: ${homeMusicLabel(pick)}';

/// Asset stem of playlist [index] (`menu-04`), as in the harness.
String homeMusicTrackId(int index) =>
    'menu-${(index + 1).toString().padLeft(2, '0')}';

/// `home-music-state` peer Name: `pick=<shuffle|menu-NN> now=<menu-NN>`.
String homeMusicStatus({required int pick, required int now}) {
  final p = normalizeHomeTrack(pick, length: MenuPlaylist.tracks.length);
  return 'pick=${p == kHomeMusicShuffle ? 'shuffle' : homeMusicTrackId(p)} '
      'now=${homeMusicTrackId(now)}';
}
