import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:homedeck/core/home_music.dart';
import 'package:homedeck/core/menu_playlist.dart';
import 'package:homedeck/core/models/audio_prefs.dart';
import 'package:homedeck/core/scan_trace.dart';

/// Platform playback. Implementations must not throw to the UI.
abstract class MenuMusicPlayer {
  Future<void> playAsset(String asset);

  Future<void> setVolume(double volume);

  Future<void> pause();

  Future<void> resume();

  Future<void> stop();

  Future<void> dispose();

  Stream<void> get onComplete;
}

/// Test double / fallback when native audio cannot load.
class SilentMenuMusicPlayer implements MenuMusicPlayer {
  SilentMenuMusicPlayer();

  final plays = <String>[];
  final volumes = <double>[];
  var pauseCount = 0;
  var resumeCount = 0;
  var stopCount = 0;
  var disposeCount = 0;
  var playing = false;
  final _complete = StreamController<void>.broadcast();

  void emitComplete() => _complete.add(null);

  @override
  Stream<void> get onComplete => _complete.stream;

  @override
  Future<void> playAsset(String asset) async {
    plays.add(asset);
    playing = true;
  }

  @override
  Future<void> setVolume(double volume) async {
    volumes.add(volume);
  }

  @override
  Future<void> pause() async {
    pauseCount += 1;
    playing = false;
  }

  @override
  Future<void> resume() async {
    resumeCount += 1;
    playing = true;
  }

  @override
  Future<void> stop() async {
    stopCount += 1;
    playing = false;
  }

  @override
  Future<void> dispose() async {
    disposeCount += 1;
    await _complete.close();
  }
}

/// Playlist runner: random start, sequential wrap, fade, duck, silent failures.
class MenuMusicController extends ChangeNotifier {
  MenuMusicController({
    required MenuMusicPlayer player,
    required int Function(int max) randomInt,
    this.tracks = MenuPlaylist.tracks,
    AudioPrefs prefs = const AudioPrefs(),
    this.fadeIn = const Duration(milliseconds: 800),
    this.fadeOut = const Duration(milliseconds: 400),
    this.launchGrace = const Duration(seconds: 6),
    Future<void> Function(AudioPrefs prefs)? persist,
    this.onState,
  }) : _player = player,
       _randomInt = randomInt,
       _prefs = prefs,
       _persist = persist;

  final MenuMusicPlayer _player;
  final int Function(int max) _randomInt;
  final List<String> tracks;
  final Duration fadeIn;
  final Duration fadeOut;

  /// After a launch duck, HomeDeck can still be in front while the game
  /// starts; the foreground poll leaves the duck alone this long.
  final Duration launchGrace;
  final Future<void> Function(AudioPrefs prefs)? _persist;

  /// [stateLabel] after every fade and player state change (runner
  /// `music-state` UIA peer).
  final void Function(String state)? onState;

  AudioPrefs _prefs;
  int _index = 0;
  var _started = false;
  var _ducked = false;
  var _playing = false;
  // Last play / resume / pause / stop the player accepted.
  var _playerPlaying = false;
  var _playerLoaded = false;
  // Bumped by every duck and unduck; a step superseded by the next one
  // stops (a late duck pause must not silence an unduck that resumed).
  var _duckGen = 0;
  DateTime? _launchDuckAt;
  // A Home music pick made while paused or ducked: the next resume plays
  // the picked track instead of resuming the old one.
  var _switchPending = false;
  var _disposed = false;
  Timer? _fade;
  Completer<void>? _fadeDone;
  StreamSubscription<void>? _completeSub;
  double _outputVolume = 0;

  AudioPrefs get prefs => _prefs;

  bool get musicEnabled => _prefs.musicEnabled;

  double get musicVolume => _prefs.musicVolume;

  /// M90 Settings "Home music": [kHomeMusicShuffle] or the looped track.
  int get homeTrack =>
      normalizeHomeTrack(_prefs.homeTrack, length: tracks.length);

  bool get _looping => homeTrack != kHomeMusicShuffle;

  int get currentIndex => _index;

  bool get isDucked => _ducked;

  bool get isPlaying => _playing && !_ducked && _prefs.musicEnabled;

  String get currentTitle => MenuPlaylist.titleAt(_index);

  bool get playerPlaying => _playerPlaying;

  double get outputVolume => _outputVolume;

  /// `playing=<bool> volume=<0-1> ducked=<bool>`.
  String get stateLabel =>
      'playing=$_playerPlaying volume=${_outputVolume.toStringAsFixed(2)} '
      'ducked=$_ducked';

  void _report(String event) {
    final state = stateLabel;
    ScanTrace.write('$event $state');
    onState?.call(state);
  }

  Future<void> start() async {
    if (_disposed || _started) {
      return;
    }
    _started = true;
    _completeSub = _player.onComplete.listen((_) {
      unawaited(_onComplete());
    });
    if (!_prefs.musicEnabled || tracks.isEmpty) {
      _report('music_start');
      return;
    }
    _index = _looping
        ? homeTrack
        : MenuPlaylist.startIndex(length: tracks.length, randomInt: _randomInt);
    await _playCurrent(fade: fadeIn);
  }

  /// Settings "Home music": Shuffle keeps the current track and walks on
  /// from it; a track plays now (after a short fade) and then loops. While
  /// music is off, paused or ducked the pick only takes effect on the next
  /// play / resume.
  Future<void> setHomeTrack(int pick) async {
    final next = normalizeHomeTrack(pick, length: tracks.length);
    if (_disposed || next == homeTrack) {
      return;
    }
    _prefs = _prefs.copyWith(homeTrack: next);
    if (next == kHomeMusicShuffle) {
      // A pending switch stays: the next resume plays [_index] (the track
      // the title already shows) and walks on from it.
      notifyListeners();
      await _save();
      return;
    }
    final audible = _started && _playing && !_ducked && _prefs.musicEnabled;
    if (next == _index && (audible || !_switchPending)) {
      _switchPending = false;
      notifyListeners();
      await _save();
      return;
    }
    _index = next;
    notifyListeners();
    await _save();
    if (!audible) {
      // Not started / disabled: start() and setEnabled() play [_index].
      // Paused / ducked: the resume plays it instead of the old track.
      _switchPending = _started && _playerLoaded;
      return;
    }
    _switchPending = false;
    await _fadeTo(0, fadeOut);
    if (_disposed || _index != next) {
      return;
    }
    if (_ducked || !_prefs.musicEnabled) {
      // Ducked or turned off during the fade: the old track is still
      // loaded, so the next resume must play the pick.
      _switchPending = true;
      return;
    }
    await _playCurrent(fade: fadeIn);
  }

  Future<void> setEnabled(bool enabled) async {
    if (_prefs.musicEnabled == enabled) {
      return;
    }
    _prefs = _prefs.copyWith(musicEnabled: enabled);
    notifyListeners();
    await _save();
    if (!enabled) {
      await _fadeTo(0, fadeOut);
      await _pausePlayer();
      _playing = false;
      return;
    }
    if (_ducked) {
      return;
    }
    if (_playing && !_switchPending) {
      await _resumePlayer();
      await _fadeTo(_prefs.musicVolume, fadeIn);
      return;
    }
    if (tracks.isEmpty) {
      return;
    }
    if (!_started) {
      await start();
      return;
    }
    await _playCurrent(fade: fadeIn);
  }

  Future<void> setVolume(double volume) async {
    final next = volume.clamp(0.0, 1.0);
    if (_prefs.musicVolume == next) {
      return;
    }
    _prefs = _prefs.copyWith(musicVolume: next);
    notifyListeners();
    await _save();
    if (!_prefs.musicEnabled || _ducked) {
      return;
    }
    _outputVolume = next;
    await _safe(() => _player.setVolume(next));
  }

  /// True for [launchGrace] after `duck(launch: true)`, until an unduck.
  bool get inLaunchGrace {
    final at = _launchDuckAt;
    return at != null && DateTime.now().difference(at) < launchGrace;
  }

  /// [launch]: a game was just started (starts [inLaunchGrace]).
  Future<void> duck({bool launch = false}) async {
    if (launch) {
      _launchDuckAt = DateTime.now();
    }
    if (_disposed || _ducked) {
      return;
    }
    _ducked = true;
    final gen = ++_duckGen;
    await _fadeTo(0, fadeOut);
    if (gen != _duckGen) {
      return;
    }
    await _pausePlayer();
    // An unduck that arrived while this pause was in flight has already
    // resumed; the pause landing after it left the menu silent and
    // unducked (detail smoke music_back_after_steam). Resume again, issued
    // after the pause completed so the player applies it last. Never waits
    // on anything but this pause, so a stuck pause still blocks nothing.
    if (gen != _duckGen && !_ducked && !_disposed && _prefs.musicEnabled) {
      await _resumePlayer();
    }
  }

  Future<void> unduck() async {
    if (_disposed || !_ducked) {
      return;
    }
    _ducked = false;
    _launchDuckAt = null;
    final gen = ++_duckGen;
    if (!_prefs.musicEnabled) {
      _report('music_unduck');
      return;
    }
    if (_switchPending && _playing) {
      await _playCurrent(fade: fadeIn);
      return;
    }
    await _resumePlayer();
    if (gen != _duckGen) {
      return;
    }
    await _fadeTo(_prefs.musicVolume, fadeIn);
  }

  Future<void> fadeOutAndStop() async {
    await _fadeTo(0, fadeOut);
    await _stopPlayer();
    _playing = false;
  }

  @override
  void dispose() {
    _disposed = true;
    _fade?.cancel();
    final fading = _fadeDone;
    if (fading != null && !fading.isCompleted) {
      fading.complete();
    }
    unawaited(_completeSub?.cancel());
    unawaited(_safe(() => _player.dispose()));
    super.dispose();
  }

  Future<void> _onComplete() async {
    if (_disposed || !_prefs.musicEnabled || tracks.isEmpty) {
      return;
    }
    // A chosen Home music track loops; Shuffle walks on.
    if (!_looping) {
      _index = MenuPlaylist.nextIndex(_index, tracks.length);
    }
    notifyListeners();
    await _playCurrent(fade: Duration.zero);
  }

  Future<void> skipNext() async {
    if (_disposed || tracks.isEmpty) {
      return;
    }
    _index = MenuPlaylist.nextIndex(_index, tracks.length);
    notifyListeners();
    await _playCurrent(fade: Duration.zero);
  }

  Future<void> togglePause() async {
    if (_disposed || !_prefs.musicEnabled) {
      return;
    }
    if (_playing && !_ducked) {
      await _pausePlayer();
      _playing = false;
      notifyListeners();
      return;
    }
    if (!_playing && !_started) {
      await start();
      return;
    }
    if (_switchPending) {
      notifyListeners();
      await _playCurrent(fade: fadeIn);
      return;
    }
    await _resumePlayer();
    _playing = true;
    notifyListeners();
  }

  Future<void> _playCurrent({required Duration fade}) async {
    final asset = tracks[_index];
    _playing = true;
    _switchPending = false;
    await _safe(() => _player.setVolume(0));
    _outputVolume = 0;
    if (await _safe(() => _player.playAsset(MenuPlaylist.playerAsset(asset)))) {
      _playerLoaded = true;
      _playerPlaying = true;
    }
    if (_ducked || !_prefs.musicEnabled) {
      await _pausePlayer();
      _playing = false;
      return;
    }
    await _fadeTo(_prefs.musicVolume, fade);
  }

  Future<void> _fadeTo(double target, Duration duration) async {
    _fade?.cancel();
    // A superseded fade still completes, or its caller (duck in the launch
    // path) never returns.
    final superseded = _fadeDone;
    if (superseded != null && !superseded.isCompleted) {
      superseded.complete();
      _report('music_fade_superseded');
    }
    _fadeDone = null;
    final from = _outputVolume;
    if (duration <= Duration.zero || from == target) {
      _outputVolume = target;
      await _safe(() => _player.setVolume(target));
      _report('music_fade_done');
      return;
    }
    const steps = 8;
    final step = Duration(microseconds: duration.inMicroseconds ~/ steps);
    final completer = Completer<void>();
    _fadeDone = completer;
    var i = 0;
    _fade = Timer.periodic(step, (timer) {
      i += 1;
      final t = (i / steps).clamp(0.0, 1.0);
      final volume = from + (target - from) * t;
      _outputVolume = volume;
      unawaited(_safe(() => _player.setVolume(volume)));
      if (i >= steps) {
        timer.cancel();
        if (!completer.isCompleted) {
          completer.complete();
          _report('music_fade_done');
        }
      }
    });
    await completer.future;
  }

  Future<void> _save() async {
    final persist = _persist;
    if (persist == null) {
      return;
    }
    try {
      await persist(_prefs);
    } catch (_) {}
  }

  Future<bool> _safe(Future<void> Function() action) async {
    try {
      await action();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _pausePlayer() async {
    if (await _safe(() => _player.pause())) {
      _playerPlaying = false;
    }
    _report('music_pause');
  }

  Future<void> _resumePlayer() async {
    if (await _safe(() => _player.resume())) {
      _playerPlaying = _playerLoaded;
    }
    _report('music_resume');
  }

  Future<void> _stopPlayer() async {
    if (await _safe(() => _player.stop())) {
      _playerPlaying = false;
    }
    _report('music_stop');
  }
}
