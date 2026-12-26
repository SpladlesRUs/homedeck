import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/custom_music.dart';
import 'package:homedeck/core/home_music.dart';
import 'package:homedeck/core/menu_music.dart';
import 'package:homedeck/core/menu_playlist.dart';
import 'package:homedeck/core/models/audio_prefs.dart';
import 'package:path/path.dart' as p;

String _asset(int i) => MenuPlaylist.playerAsset(MenuPlaylist.tracks[i]);

const _song = '/music/Theme.mp3';
const _other = '/music/Other.ogg';

MenuMusicController _music(
  SilentMenuMusicPlayer player, {
  AudioPrefs prefs = const AudioPrefs(),
  List<AudioPrefs>? saved,
  Set<String> existing = const {_song, _other},
}) => MenuMusicController(
  player: player,
  randomInt: (max) => 3,
  prefs: prefs,
  fadeIn: Duration.zero,
  fadeOut: Duration.zero,
  persist: saved == null ? null : (p) async => saved.add(p),
  fileExists: existing.contains,
);

Future<void> _settle() => Future<void>.delayed(Duration.zero);

void main() {
  group('helpers', () {
    test(
      'the Home music row reaches the custom file only while one is set',
      () {
        var pick = kHomeMusicShuffle;
        final seen = <int>[];
        for (var i = 0; i <= kHomeMusicTrackCount + 1; i++) {
          pick = nextHomeTrack(pick, hasCustom: true);
          seen.add(pick);
        }
        expect(seen, [
          0, 1, 2, 3, 4, 5, 6, 7, 8, 9, //
          kHomeMusicCustom,
          kHomeMusicShuffle,
        ]);
        expect(nextHomeTrack(9), kHomeMusicShuffle);
        // A custom pick with no file is Shuffle.
        expect(nextHomeTrack(kHomeMusicCustom), 0);
        expect(
          normalizeHomePick(kHomeMusicCustom, hasCustom: false),
          kHomeMusicShuffle,
        );
        expect(
          normalizeHomePick(kHomeMusicCustom, hasCustom: true),
          kHomeMusicCustom,
        );
        expect(normalizeHomeTrack(kHomeMusicCustom), kHomeMusicShuffle);
      },
    );

    test('labels and peer names', () {
      expect(customMusicName(r'C:\Users\me\Music\My Song.mp3'), 'My Song');
      expect(customMusicName('/home/me/Music/theme.flac'), 'theme');
      expect(customMusicValue(null), 'None');
      expect(customMusicRowName(null), 'Custom music: None');
      expect(customMusicRowName(_song), 'Custom music: Theme');
      expect(
        homeMusicLabel(kHomeMusicCustom, customPath: _song),
        'Theme (custom)',
      );
      expect(homeMusicLabel(kHomeMusicCustom), 'Shuffle');
      expect(
        homeMusicRowName(kHomeMusicCustom, customPath: _song),
        'Home music: Theme (custom)',
      );
      expect(
        homeMusicStatus(
          pick: kHomeMusicCustom,
          now: 2,
          hasCustom: true,
          nowCustom: true,
        ),
        'pick=custom now=custom',
      );
      expect(
        homeMusicStatus(pick: kHomeMusicCustom, now: 2, hasCustom: true),
        'pick=custom now=menu-03',
      );
      expect(isCustomMusicFile(r'D:\a\B.MP3'), isTrue);
      expect(isCustomMusicFile('/a/b.m4a'), isTrue);
      expect(isCustomMusicFile('/a/b.txt'), isFalse);
      expect(isCustomMusicFile('/a/cover.png'), isFalse);
    });

    test('prefs: the file and a custom pick round-trip; Shuffle files stay '
        'unchanged', () {
      const none = AudioPrefs();
      expect(none.toJson().containsKey('customMusic'), isFalse);
      final set = none.copyWith(
        customMusic: _song,
        homeTrack: kHomeMusicCustom,
      );
      expect(set.homeTrack, kHomeMusicCustom);
      expect(set.toJson()['customMusic'], _song);
      expect(set.toJson()['homeTrack'], kHomeMusicCustom);
      final back = AudioPrefs.fromJson(set.toJson());
      expect(back, set);
      // Clearing the file turns a custom pick into Shuffle.
      final cleared = set.copyWith(clearCustomMusic: true);
      expect(cleared.customMusic, isNull);
      expect(cleared.homeTrack, kHomeMusicShuffle);
      expect(cleared.toJson().containsKey('customMusic'), isFalse);
      expect(cleared.toJson().containsKey('homeTrack'), isFalse);
      // A custom pick with no file (hand-edited) reads as Shuffle.
      expect(
        AudioPrefs.fromJson({'homeTrack': kHomeMusicCustom}).homeTrack,
        kHomeMusicShuffle,
      );
      expect(AudioPrefs.fromJson({'customMusic': '  '}).customMusic, isNull);
      expect(AudioPrefs.fromJson({'customMusic': 3}).customMusic, isNull);
      // A track pick keeps the file for later.
      final track = set.copyWith(homeTrack: 2);
      expect(track.customMusic, _song);
      expect(track.homeTrack, 2);
    });
  });

  group('listing', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('hd_music_'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('folders first, then audio files, both sorted; others hidden', () {
      Directory(p.join(dir.path, 'b-folder')).createSync();
      Directory(p.join(dir.path, 'A-folder')).createSync();
      Directory(p.join(dir.path, '.hidden')).createSync();
      Directory(p.join(dir.path, r'$RECYCLE.BIN')).createSync();
      for (final name in ['zeta.mp3', 'Alpha.FLAC', 'notes.txt', '.x.mp3']) {
        File(p.join(dir.path, name)).writeAsStringSync('x');
      }
      final entries = listMusicFolderSync(dir.path);
      expect(entries.map((e) => (e.name, e.folder)).toList(), [
        ('A-folder', true),
        ('b-folder', true),
        ('Alpha.FLAC', false),
        ('zeta.mp3', false),
      ]);
    });

    test('an unreadable folder lists as empty', () {
      expect(listMusicFolderSync(p.join(dir.path, 'missing')), isEmpty);
    });
  });

  group('browser session', () {
    final tree = <String, List<MusicEntry>>{
      '/music': const [
        MusicEntry('/music/albums', folder: true),
        MusicEntry('/music/Theme.mp3', folder: false),
        MusicEntry('/music/Other.ogg', folder: false),
      ],
      '/music/albums': const [MusicEntry('/music/albums/a.mp3', folder: false)],
      '/downloads': const [],
    };

    MusicPickerSession session({String? current}) => MusicPickerSession(
      current: current,
      roots: () => ['/music', '/downloads'],
      list: (path) async => tree[path] ?? const [],
    );

    test(
      'roots, open a folder (lands on its first file), pick, back up',
      () async {
        final s = session();
        s.initialize();
        await _settle();
        expect(s.path, isNull);
        expect(s.hasRemoveRow, isFalse);
        expect(s.entries.map((e) => e.name), ['music', 'downloads']);
        expect(s.selected, 0);
        expect(s.status, 'picker=roots path= focus=music items=2 busy=false');

        expect(s.activate(), isNull);
        await _settle();
        expect(s.path, '/music');
        // Lands on the first audio file, past the subfolder.
        expect(s.selectedEntry?.name, 'Theme.mp3');
        expect(s.move(1), isTrue);
        expect(s.selectedEntry?.name, 'Other.ogg');
        expect(s.move(1), isFalse, reason: 'clamped at the last row');
        final picked = s.activate();
        expect(picked, isA<MusicPicked>());
        expect((picked! as MusicPicked).path, '/music/Other.ogg');

        // B from a starting place returns to the starting places, with the
        // folder selected; B there closes.
        expect(s.back(), isFalse);
        await _settle();
        expect(s.path, isNull);
        expect(s.selectedEntry?.name, 'music');
        expect(s.back(), isTrue);
        s.dispose();
      },
    );

    test('B inside a subfolder goes to its parent', () async {
      final s = session();
      s.initialize();
      await _settle();
      s.activate();
      await _settle();
      s.move(-1);
      expect(s.selectedEntry?.name, 'albums');
      s.activate();
      await _settle();
      expect(s.path, '/music/albums');
      expect(s.back(), isFalse);
      await _settle();
      expect(s.path, '/music');
      expect(s.selectedEntry?.name, 'albums');
      s.dispose();
    });

    test('with a file set, the first row removes it', () async {
      final s = session(current: _song);
      s.initialize();
      await _settle();
      expect(s.hasRemoveRow, isTrue);
      expect(s.rowCount, 3);
      expect(s.removeSelected, isTrue);
      expect(s.status, startsWith('picker=roots path= focus=remove'));
      expect(s.activate(), isA<MusicRemoved>());
      s.move(1);
      expect(s.selectedEntry?.name, 'music');
      s.dispose();
    });

    test('an empty folder has no rows and A does nothing', () async {
      final s = session();
      s.initialize();
      await _settle();
      s.move(1);
      s.activate();
      await _settle();
      expect(s.path, '/downloads');
      expect(s.rowCount, 0);
      expect(s.activate(), isNull);
      expect(s.move(1), isFalse);
      s.dispose();
    });

    test('a listing that finishes after dispose is ignored', () async {
      final s = MusicPickerSession(
        roots: () => ['/slow'],
        list: (path) => Future<List<MusicEntry>>.delayed(
          const Duration(milliseconds: 5),
          () => const [MusicEntry('/slow/a.mp3', folder: false)],
        ),
      );
      s.initialize();
      await _settle();
      s.activate();
      s.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 10));
    });
  });

  group('playback', () {
    test('a custom file plays now, loops and is saved', () async {
      final player = SilentMenuMusicPlayer();
      final saved = <AudioPrefs>[];
      final music = _music(player, saved: saved);
      await music.start();
      expect(player.plays, [_asset(3)]);

      await music.setCustomMusic(_song);
      expect(music.homeTrack, kHomeMusicCustom);
      expect(music.customMusic, _song);
      expect(music.playingCustom, isTrue);
      expect(music.currentTitle, 'Theme');
      expect(player.plays.last, _song);
      expect(saved.last.customMusic, _song);
      expect(saved.last.homeTrack, kHomeMusicCustom);

      player.emitComplete();
      await _settle();
      await _settle();
      expect(player.plays.last, _song);
      expect(music.playingCustom, isTrue);
      music.dispose();
    });

    test('a missing or unplayable file falls back to the playlist', () async {
      final player = SilentMenuMusicPlayer()..failFiles.add(_other);
      final music = _music(player);
      await music.start();

      await music.setCustomMusic('/music/gone.mp3');
      expect(music.homeTrack, kHomeMusicCustom);
      expect(music.customFailed, isTrue);
      expect(music.playingCustom, isFalse);
      expect(player.files, isEmpty, reason: 'a missing file is not opened');
      expect(player.plays.last, _asset(3));

      await music.setCustomMusic(_other);
      expect(player.files, [_other]);
      expect(music.customFailed, isTrue);
      expect(player.plays.last, _asset(3));
      // The playlist walks on instead of retrying the file every loop.
      player.emitComplete();
      await _settle();
      await _settle();
      expect(player.plays.last, _asset(4));
      expect(player.files, [_other]);

      // A good file clears the failure.
      await music.setCustomMusic(_song);
      expect(music.customFailed, isFalse);
      expect(player.plays.last, _song);
      music.dispose();
    });

    test('a new file replaces the playing one at once', () async {
      final player = SilentMenuMusicPlayer();
      final music = _music(player);
      await music.start();
      await music.setCustomMusic(_song);
      await music.setCustomMusic(_other);
      expect(player.plays.last, _other);
      // The same file again does not restart it.
      final count = player.plays.length;
      await music.setCustomMusic(_other);
      expect(player.plays, hasLength(count));
      music.dispose();
    });

    test('removing the file returns to the playlist track at once', () async {
      final player = SilentMenuMusicPlayer();
      final saved = <AudioPrefs>[];
      final music = _music(player, saved: saved);
      await music.start();
      await music.setCustomMusic(_song);
      await music.clearCustomMusic();
      expect(music.customMusic, isNull);
      expect(music.homeTrack, kHomeMusicShuffle);
      expect(music.playingCustom, isFalse);
      expect(player.plays.last, _asset(3));
      expect(saved.last.customMusic, isNull);
      music.dispose();
    });

    test('Home music Shuffle while the file plays: it finishes, then the '
        'playlist resumes', () async {
      final player = SilentMenuMusicPlayer();
      final music = _music(player);
      await music.start();
      await music.setCustomMusic(_song);
      await music.setHomeTrack(kHomeMusicShuffle);
      expect(player.plays.last, _song);
      expect(music.customMusic, _song, reason: 'the file stays set');
      player.emitComplete();
      await _settle();
      await _settle();
      expect(player.plays.last, _asset(3));
      player.emitComplete();
      await _settle();
      await _settle();
      expect(player.plays.last, _asset(4));
      // And back to the file through the Home music row.
      await music.setHomeTrack(kHomeMusicCustom);
      expect(player.plays.last, _song);
      music.dispose();
    });

    test('a pick made while paused or ducked plays on resume', () async {
      final player = SilentMenuMusicPlayer();
      final music = _music(player);
      await music.start();
      await music.togglePause();
      await music.setCustomMusic(_song);
      expect(player.plays.last, _asset(3), reason: 'nothing plays paused');
      await music.togglePause();
      expect(player.plays.last, _song);

      await music.duck();
      await music.clearCustomMusic();
      expect(player.plays.last, _song);
      await music.unduck();
      expect(player.plays.last, _asset(3));
      music.dispose();
    });

    test('with music off the file is saved; enabling plays it', () async {
      final player = SilentMenuMusicPlayer();
      final music = _music(player);
      await music.start();
      await music.setEnabled(false);
      await music.setCustomMusic(_song);
      expect(player.files, isEmpty);
      await music.setEnabled(true);
      expect(player.plays.last, _song);
      music.dispose();
    });

    test('the next start plays the saved file', () async {
      final player = SilentMenuMusicPlayer();
      final music = _music(
        player,
        prefs: const AudioPrefs(
          customMusic: _song,
          homeTrack: kHomeMusicCustom,
        ),
      );
      await music.start();
      expect(player.plays, [_song]);
      expect(music.playingCustom, isTrue);
      music.dispose();
    });

    test('a saved file that is gone at start falls back silently', () async {
      final player = SilentMenuMusicPlayer();
      final music = _music(
        player,
        prefs: const AudioPrefs(
          customMusic: _song,
          homeTrack: kHomeMusicCustom,
        ),
        existing: const {},
      );
      await music.start();
      expect(player.plays, [_asset(3)]);
      expect(music.customFailed, isTrue);
      expect(music.homeTrack, kHomeMusicCustom, reason: 'the pick is kept');
      music.dispose();
    });

    test('removing the file while its loop restart is opening is not a '
        'failure', () async {
      // CI #124 @ 354d1e8: the loop restart's open was interrupted by the
      // removal's playlist switch and threw; failed=true stuck.
      final player = _GatedFilePlayer();
      final music = _music(player);
      await music.start();
      await music.setCustomMusic(_song);
      expect(player.plays.last, _song);
      player.gate = Completer<void>();
      player.emitComplete();
      await _settle();
      expect(player.opening, isTrue);
      await music.clearCustomMusic();
      expect(player.plays.last, _asset(3));
      player.gate!.completeError(StateError('stopped'));
      await _settle();
      await _settle();
      expect(music.customFailed, isFalse);
      expect(music.playingCustom, isFalse);
      expect(music.customMusic, isNull);
      expect(player.plays.last, _asset(3));
      music.dispose();
    });

    test('replacing the file while the old one is opening plays the new one',
        () async {
      final player = _GatedFilePlayer();
      final music = _music(player);
      await music.start();
      final firstGate = player.gate = Completer<void>();
      final first = music.setCustomMusic(_song);
      await _settle();
      expect(player.opening, isTrue);
      player.gate = null;
      await music.setCustomMusic(_other);
      expect(player.plays.last, _other);
      firstGate.completeError(StateError('stopped'));
      await first;
      expect(player.plays.last, _other);
      expect(music.customFailed, isFalse);
      expect(music.playingCustom, isTrue);
      music.dispose();
    });

    test('skip next leaves the file for the playlist', () async {
      final player = SilentMenuMusicPlayer();
      final music = _music(player);
      await music.start();
      await music.setCustomMusic(_song);
      await music.skipNext();
      expect(music.playingCustom, isFalse);
      expect(player.plays.last, _asset(4));
      music.dispose();
    });
  });
}

/// [playFile] waits on [gate] (when set); completing it with an error is
/// an open interrupted by another play's stop.
class _GatedFilePlayer extends SilentMenuMusicPlayer {
  Completer<void>? gate;
  var opening = false;

  @override
  Future<void> playFile(String path) async {
    final wait = gate;
    if (wait != null) {
      opening = true;
      try {
        await wait.future;
      } finally {
        opening = false;
      }
    }
    await super.playFile(path);
  }
}
