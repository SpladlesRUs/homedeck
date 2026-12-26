import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/menu_music.dart';
import 'package:homedeck/core/menu_playlist.dart';
import 'package:homedeck/core/models/audio_prefs.dart';

void main() {
  test('start plays a random track then wraps in order', () async {
    final player = SilentMenuMusicPlayer();
    final music = MenuMusicController(
      player: player,
      randomInt: (max) => 3,
      fadeIn: Duration.zero,
      fadeOut: Duration.zero,
    );
    await music.start();
    expect(music.currentIndex, 3);
    expect(player.plays, [MenuPlaylist.playerAsset(MenuPlaylist.tracks[3])]);

    player.emitComplete();
    await Future<void>.delayed(Duration.zero);
    expect(music.currentIndex, 4);
    expect(player.plays.last, MenuPlaylist.playerAsset(MenuPlaylist.tracks[4]));

    for (var i = 0; i < 6; i++) {
      player.emitComplete();
      await Future<void>.delayed(Duration.zero);
    }
    expect(music.currentIndex, 0);
    expect(player.plays.last, MenuPlaylist.playerAsset(MenuPlaylist.tracks[0]));
    music.dispose();
  });

  test('duck pauses and unduck resumes at the saved volume', () async {
    final player = SilentMenuMusicPlayer();
    final music = MenuMusicController(
      player: player,
      randomInt: (max) => 0,
      fadeIn: Duration.zero,
      fadeOut: Duration.zero,
    );
    await music.start();
    await music.duck();
    expect(music.isDucked, isTrue);
    expect(player.pauseCount, 1);
    expect(player.volumes.last, 0);
    await music.unduck();
    expect(music.isDucked, isFalse);
    expect(player.resumeCount, 1);
    expect(player.volumes.last, AudioPrefs.defaultMusicVolume);
    music.dispose();
  });

  test('a fade cut short by the next fade still completes', () async {
    // Launch ducks (400ms fade) and the launched window flashing focus away
    // and back unducks mid-fade. The duck must still return, or the launch
    // that awaits it never finishes (M68 detail Play stayed busy).
    final player = SilentMenuMusicPlayer();
    final music = MenuMusicController(
      player: player,
      randomInt: (max) => 0,
      fadeIn: const Duration(milliseconds: 80),
      fadeOut: const Duration(milliseconds: 400),
    );
    await music.start();
    var duckDone = false;
    final duck = music.duck().then((_) => duckDone = true);
    await Future<void>.delayed(const Duration(milliseconds: 60));
    await music.unduck().timeout(const Duration(seconds: 2));
    await duck.timeout(const Duration(seconds: 2), onTimeout: () => false);
    expect(duckDone, isTrue);
    expect(music.isDucked, isFalse);
    expect(player.volumes.last, AudioPrefs.defaultMusicVolume);
    music.dispose();
  });

  test(
    'duck and unduck cut short mid-fade end playing at the user volume',
    () async {
      // Ally: launch ducks, return unducks mid-fade, then focus flickers
      // (lost and regained) mid-fade. A superseded duck's late pause left the
      // music silent after the unduck had resumed it.
      final player = SilentMenuMusicPlayer();
      final states = <String>[];
      final music = MenuMusicController(
        player: player,
        randomInt: (max) => 0,
        prefs: const AudioPrefs(musicVolume: 0.35),
        fadeIn: const Duration(milliseconds: 160),
        fadeOut: const Duration(milliseconds: 160),
        onState: states.add,
      );
      await music.start();
      expect(music.stateLabel, 'playing=true volume=0.35 ducked=false');

      final steps = <Future<void>>[music.duck()];
      await Future<void>.delayed(const Duration(milliseconds: 50));
      steps.add(music.unduck());
      await Future<void>.delayed(const Duration(milliseconds: 50));
      steps.add(music.duck());
      await Future<void>.delayed(const Duration(milliseconds: 50));
      steps.add(music.unduck());
      await Future.wait(steps).timeout(const Duration(seconds: 2));
      await Future<void>.delayed(const Duration(milliseconds: 250));

      expect(music.isDucked, isFalse);
      expect(player.playing, isTrue);
      expect(music.playerPlaying, isTrue);
      expect(music.outputVolume, closeTo(0.35, 1e-9));
      expect(player.volumes.last, closeTo(0.35, 1e-9));
      expect(music.stateLabel, 'playing=true volume=0.35 ducked=false');
      expect(states.last, music.stateLabel);

      // A full duck still pauses at 0.
      await music.duck();
      expect(player.playing, isFalse);
      expect(music.stateLabel, 'playing=false volume=0.00 ducked=true');
      music.dispose();
    },
  );

  test('an unduck during the duck pause leaves the music playing', () async {
    // CI detail smoke: the launch duck's fade finished and its pause was in
    // flight when focus came back; unduck resumed, then the late pause
    // landed and nothing resumed the unducked menu music.
    final player = _GatedPausePlayer();
    final music = MenuMusicController(
      player: player,
      randomInt: (max) => 0,
      prefs: const AudioPrefs(musicVolume: 0.35),
      fadeIn: Duration.zero,
      fadeOut: Duration.zero,
    );
    await music.start();
    player.gate = Completer<void>();
    final duck = music.duck(launch: true);
    await Future<void>.delayed(Duration.zero);
    expect(player.pauseStarted, isTrue);
    await music.unduck().timeout(const Duration(seconds: 2));
    player.gate!.complete();
    await duck.timeout(const Duration(seconds: 2));

    expect(music.isDucked, isFalse);
    expect(player.playing, isTrue);
    expect(music.stateLabel, 'playing=true volume=0.35 ducked=false');
    music.dispose();
  });

  test(
    'disabled music does not start and player errors are swallowed',
    () async {
      final player = _ThrowingPlayer();
      final music = MenuMusicController(
        player: player,
        randomInt: (max) => 0,
        prefs: const AudioPrefs(musicEnabled: false),
        fadeIn: Duration.zero,
        fadeOut: Duration.zero,
      );
      await music.start();
      expect(player.playAttempts, 0);
      await music.setEnabled(true);
      expect(player.playAttempts, 1);
      await music.duck();
      await music.unduck();
      await music.setVolume(0.5);
      await music.fadeOutAndStop();
      music.dispose();
    },
  );

  test('volume and enabled persist through the callback', () async {
    AudioPrefs? saved;
    final player = SilentMenuMusicPlayer();
    final music = MenuMusicController(
      player: player,
      randomInt: (max) => 0,
      fadeIn: Duration.zero,
      fadeOut: Duration.zero,
      persist: (prefs) async => saved = prefs,
    );
    await music.start();
    await music.setVolume(0.2);
    expect(saved?.musicVolume, 0.2);
    await music.setEnabled(false);
    expect(saved?.musicEnabled, isFalse);
    expect(player.pauseCount, greaterThan(0));
    music.dispose();
  });

  test('skipNext and togglePause notify and change playback', () async {
    final player = SilentMenuMusicPlayer();
    final music = MenuMusicController(
      player: player,
      randomInt: (max) => 0,
      fadeIn: Duration.zero,
      fadeOut: Duration.zero,
    );
    await music.start();
    expect(music.currentTitle, MenuPlaylist.titles.first);
    expect(music.isPlaying, isTrue);
    await music.togglePause();
    expect(music.isPlaying, isFalse);
    expect(player.pauseCount, 1);
    await music.togglePause();
    expect(music.isPlaying, isTrue);
    await music.skipNext();
    expect(music.currentIndex, 1);
    expect(music.currentTitle, MenuPlaylist.titles[1]);
    music.dispose();
  });
}

class _ThrowingPlayer implements MenuMusicPlayer {
  var playAttempts = 0;
  final _complete = StreamController<void>.broadcast();

  @override
  Stream<void> get onComplete => _complete.stream;

  @override
  Future<void> playAsset(String asset) async {
    playAttempts += 1;
    throw StateError('no device');
  }

  @override
  Future<void> playFile(String path) async {
    playAttempts += 1;
    throw StateError('no device');
  }

  @override
  Future<void> setVolume(double volume) async {
    throw StateError('no device');
  }

  @override
  Future<void> pause() async {
    throw StateError('no device');
  }

  @override
  Future<void> resume() async {
    throw StateError('no device');
  }

  @override
  Future<void> stop() async {
    throw StateError('no device');
  }

  @override
  Future<void> dispose() async {
    await _complete.close();
  }
}

class _GatedPausePlayer extends SilentMenuMusicPlayer {
  Completer<void>? gate;
  var pauseStarted = false;

  @override
  Future<void> pause() async {
    pauseStarted = true;
    final pending = gate;
    if (pending != null) {
      await pending.future;
    }
    await super.pause();
  }
}
