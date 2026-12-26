import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/home_music.dart';
import 'package:homedeck/core/menu_music.dart';
import 'package:homedeck/core/menu_playlist.dart';
import 'package:homedeck/core/models/audio_prefs.dart';

String _asset(int i) => MenuPlaylist.playerAsset(MenuPlaylist.tracks[i]);

MenuMusicController _music(
  SilentMenuMusicPlayer player, {
  AudioPrefs prefs = const AudioPrefs(),
  int random = 3,
  List<AudioPrefs>? saved,
}) => MenuMusicController(
  player: player,
  randomInt: (max) => random,
  prefs: prefs,
  fadeIn: Duration.zero,
  fadeOut: Duration.zero,
  persist: saved == null ? null : (p) async => saved.add(p),
);

Future<void> _settle() => Future<void>.delayed(Duration.zero);

void main() {
  group('helpers', () {
    test('the row cycles Shuffle, every track, then Shuffle', () {
      expect(kHomeMusicTrackCount, MenuPlaylist.tracks.length);
      expect(kHomeMusicTrackCount, MenuPlaylist.titles.length);
      var pick = kHomeMusicShuffle;
      final seen = <int>[];
      for (var i = 0; i <= kHomeMusicTrackCount; i++) {
        pick = nextHomeTrack(pick);
        seen.add(pick);
      }
      expect(seen, [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, kHomeMusicShuffle]);
    });

    test('unknown values are Shuffle', () {
      expect(normalizeHomeTrack(null), kHomeMusicShuffle);
      expect(normalizeHomeTrack('3'), kHomeMusicShuffle);
      expect(normalizeHomeTrack(-4), kHomeMusicShuffle);
      expect(normalizeHomeTrack(10), kHomeMusicShuffle);
      expect(normalizeHomeTrack(9), 9);
      expect(nextHomeTrack(42), 0);
    });

    test('labels, peer name and status', () {
      expect(homeMusicLabel(kHomeMusicShuffle), 'Shuffle');
      expect(homeMusicLabel(2), 'Cozy Rainy Afternoon');
      expect(homeMusicRowName(kHomeMusicShuffle), 'Home music: Shuffle');
      expect(homeMusicRowName(9), 'Home music: Save Game');
      expect(
        homeMusicStatus(pick: kHomeMusicShuffle, now: 0),
        'pick=shuffle now=menu-01',
      );
      expect(homeMusicStatus(pick: 9, now: 9), 'pick=menu-10 now=menu-10');
    });
  });

  group('AudioPrefs.homeTrack', () {
    test('Shuffle is the default and is not written', () {
      const prefs = AudioPrefs();
      expect(prefs.homeTrack, kHomeMusicShuffle);
      expect(prefs.toJson().containsKey('homeTrack'), isFalse);
      expect(
        AudioPrefs.fromJson(const {'musicEnabled': true}).homeTrack,
        kHomeMusicShuffle,
      );
    });

    test('a chosen track round-trips; bad values read as Shuffle', () {
      final prefs = const AudioPrefs().copyWith(homeTrack: 4);
      expect(prefs.toJson()['homeTrack'], 4);
      expect(AudioPrefs.fromJson(prefs.toJson()), prefs);
      expect(
        AudioPrefs.fromJson(const {'homeTrack': 99}).homeTrack,
        kHomeMusicShuffle,
      );
      expect(
        AudioPrefs.fromJson(const {'homeTrack': 'menu-03'}).homeTrack,
        kHomeMusicShuffle,
      );
      // Other copyWith calls keep the pick.
      expect(prefs.copyWith(uiClicksEnabled: false).homeTrack, 4);
      expect(prefs == const AudioPrefs(), isFalse);
    });
  });

  group('MenuMusicController', () {
    test('a saved pick starts on that track and loops it', () async {
      final player = SilentMenuMusicPlayer();
      final music = _music(
        player,
        prefs: const AudioPrefs(homeTrack: 6),
        random: 1,
      );
      await music.start();
      expect(music.currentIndex, 6);
      expect(player.plays, [_asset(6)]);
      for (var i = 0; i < 3; i++) {
        player.emitComplete();
        await _settle();
      }
      expect(music.currentIndex, 6);
      expect(player.plays, List.filled(4, _asset(6)));
      music.dispose();
    });

    test('picking a track while playing switches now and saves', () async {
      final player = SilentMenuMusicPlayer();
      final saved = <AudioPrefs>[];
      final music = _music(player, saved: saved);
      await music.start();
      expect(player.plays, [_asset(3)]);

      await music.setHomeTrack(7);
      expect(music.homeTrack, 7);
      expect(music.currentIndex, 7);
      expect(player.plays.last, _asset(7));
      expect(music.isPlaying, isTrue);
      expect(player.volumes.last, AudioPrefs.defaultMusicVolume);
      expect(saved.last.homeTrack, 7);

      // Re-picking the track already playing does not restart it.
      final plays = player.plays.length;
      await music.setHomeTrack(7);
      expect(player.plays, hasLength(plays));
      music.dispose();
    });

    test('back to Shuffle keeps the current track then walks on', () async {
      final player = SilentMenuMusicPlayer();
      final music = _music(player, prefs: const AudioPrefs(homeTrack: 9));
      await music.start();
      expect(player.plays, [_asset(9)]);
      await music.setHomeTrack(kHomeMusicShuffle);
      expect(player.plays, [_asset(9)]);
      player.emitComplete();
      await _settle();
      expect(music.currentIndex, 0);
      expect(player.plays.last, _asset(0));
      music.dispose();
    });

    test('a pick while paused plays on resume, not the old track', () async {
      final player = SilentMenuMusicPlayer();
      final music = _music(player);
      await music.start();
      await music.togglePause();
      expect(music.isPlaying, isFalse);
      await music.setHomeTrack(1);
      // Nothing plays while paused.
      expect(player.plays, [_asset(3)]);
      expect(music.isPlaying, isFalse);
      await music.togglePause();
      expect(player.plays.last, _asset(1));
      expect(music.isPlaying, isTrue);
      music.dispose();
    });

    test('a pick while ducked plays on unduck', () async {
      final player = SilentMenuMusicPlayer();
      final music = _music(player);
      await music.start();
      await music.duck();
      await music.setHomeTrack(5);
      expect(player.plays, [_asset(3)]);
      await music.unduck();
      expect(player.plays.last, _asset(5));
      expect(music.isPlaying, isTrue);
      expect(player.volumes.last, AudioPrefs.defaultMusicVolume);
      music.dispose();
    });

    test('a pick with music off plays when music is turned on', () async {
      final player = SilentMenuMusicPlayer();
      final music = _music(player);
      await music.start();
      await music.setEnabled(false);
      await music.setHomeTrack(2);
      expect(player.plays, [_asset(3)]);
      await music.setEnabled(true);
      expect(player.plays.last, _asset(2));
      expect(music.isPlaying, isTrue);
      music.dispose();
    });

    test('a pick before start is used by start', () async {
      final player = SilentMenuMusicPlayer();
      final music = _music(player);
      await music.setHomeTrack(8);
      expect(player.plays, isEmpty);
      await music.start();
      expect(player.plays, [_asset(8)]);
      music.dispose();
    });

    test('Skip still moves on; the new track then loops', () async {
      final player = SilentMenuMusicPlayer();
      final music = _music(player, prefs: const AudioPrefs(homeTrack: 4));
      await music.start();
      await music.skipNext();
      expect(player.plays.last, _asset(5));
      player.emitComplete();
      await _settle();
      expect(player.plays.last, _asset(5));
      music.dispose();
    });

    test('a pick after dispose is ignored', () async {
      final player = SilentMenuMusicPlayer();
      final music = _music(player);
      await music.start();
      music.dispose();
      await music.setHomeTrack(2);
      expect(player.plays, [_asset(3)]);
    });
  });
}
