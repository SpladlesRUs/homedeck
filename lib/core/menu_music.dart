import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:homedeck/core/home_music.dart';
import 'package:homedeck/core/menu_playlist.dart';
import 'package:homedeck/core/models/audio_prefs.dart';
import 'package:homedeck/core/scan_trace.dart';

/// Platform playback. Implementations must not throw to the UI.
abstract class MenuMusicPlayer {
  Future<void> playAsset(String asset);

  /// M92 "Custom music": play the user's audio file at [path]. Unlike
  /// [playAsset] a failure (missing file, no codec) must throw so the
  /// controller can fall back to the playlist.
  Future<void> playFile(String path);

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

  /// M92: files passed to [playFile], in order.
  final files = <String>[];

  /// M92: [playFile] throws for these paths (a file with no codec).
  final failFiles = <String>{};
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
  Future<void> playFile(String path) async {
    files.add(path);
    if (failFiles.contains(path)) {
      throw StateError('cannot play $path');
    }
    plays.add(path);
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
    bool Function(String path)? fileExists,
  }) : _player = player,
       _randomInt = randomInt,
       _prefs = prefs,
       _persist = persist,
       _fileExists = fileExists ?? _defaultFileExists;

  static bool _defaultFileExists(String path) {
    try {
      return File(path).existsSync();
    } on FileSystemException {
      return false;
    }
  }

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

  final bool Function(String path) _fileExists;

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
  // M92: the source is the custom file (not playlist track [_index]).
  var _custom = false;
  // M92: the custom file last failed to play (missing / no codec); the
  // playlist plays instead until a new pick or file.
  var _customFailed = false;
  // Bumped by every source switch; a fade superseded by a newer switch
  // stops.
  var _sourceGen = 0;
  var _disposed = false;
  Timer? _fade;
  Completer<void>? _fadeDone;
  StreamSubscription<void>? _completeSub;
  double _outputVolume = 0;

  AudioPrefs get prefs => _prefs;

  bool get musicEnabled => _prefs.musicEnabled;

  double get musicVolume => _prefs.musicVolume;

  /// M90 Settings "Home music": [kHomeMusicShuffle], the looped track, or
  /// (M92) [kHomeMusicCustom].
  int get homeTrack => normalizeHomePick(
    _prefs.homeTrack,
    length: tracks.length,
    hasCustom: _prefs.hasCustomMusic,
  );

  /// M92 Settings "Custom music": the user's audio file, or null.
  String? get customMusic => _prefs.hasCustomMusic ? _prefs.customMusic : null;

  /// M92: the custom file is the current source (playing, paused or about
  /// to play).
  bool get playingCustom => _custom;

  /// M92: the custom file could not be played; the playlist plays instead.
  bool get customFailed => _customFailed;

  int get currentIndex => _index;

  bool get isDucked => _ducked;

  bool get isPlaying => _playing && !_ducked && _prefs.musicEnabled;

  String get currentTitle => _custom && customMusic != null
      ? customMusicName(customMusic!)
      : MenuPlaylist.titleAt(_index);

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
    final pick = homeTrack;
    _custom = pick == kHomeMusicCustom;
    // A custom pick keeps a random playlist start as its fallback.
    _index = pick >= 0
        ? pick
        : MenuPlaylist.startIndex(length: tracks.length, randomInt: _randomInt);
    await _playCurrent(fade: fadeIn);
    // The first source is chosen: titles and peers read it.
    if (!_disposed) {
      notifyListeners();
    }
  }

  /// Settings "Home music": Shuffle keeps the current track and walks on
  /// from it; a track (or, M92, the custom file) plays now (after a short
  /// fade) and then loops. While music is off, paused or ducked the pick
  /// only takes effect on the next play / resume.
  Future<void> setHomeTrack(int pick) async {
    final next = normalizePickFor(pick);
    if (_disposed || next == homeTrack) {
      return;
    }
    _prefs = _prefs.copyWith(homeTrack: next);
    if (next == kHomeMusicCustom) {
      _customFailed = false;
    }
    await _switchSource(next);
  }

  /// [pick] normalized against this playlist and the custom file.
  int normalizePickFor(int pick) => normalizeHomePick(
    pick,
    length: tracks.length,
    hasCustom: _prefs.hasCustomMusic,
  );

  /// M92 Settings "Custom music": [path] becomes the custom file and the
  /// Home music pick; it plays now (or on the next play / resume) and
  /// loops.
  Future<void> setCustomMusic(String path) async {
    if (_disposed || path.isEmpty) {
      return;
    }
    final changed = path != _prefs.customMusic;
    _prefs = _prefs.copyWith(customMusic: path, homeTrack: kHomeMusicCustom);
    _customFailed = false;
    await _switchSource(kHomeMusicCustom, force: changed);
  }

  /// M92: forget the custom file. A custom pick becomes Shuffle; when the
  /// file is the current source the playlist track [currentIndex] takes
  /// over at once.
  Future<void> clearCustomMusic() async {
    if (_disposed || !_prefs.hasCustomMusic) {
      return;
    }
    _prefs = _prefs.copyWith(clearCustomMusic: true);
    _customFailed = false;
    if (!_custom) {
      notifyListeners();
      await _save();
      return;
    }
    await _switchSource(_index, force: true);
  }

  bool _isSource(int pick) =>
      pick == kHomeMusicCustom ? _custom : (!_custom && _index == pick);

  /// Make [pick] (a track or [kHomeMusicCustom]) the source. [force]
  /// replays even when it already is (a new custom file).
  Future<void> _switchSource(int pick, {bool force = false}) async {
    if (pick == kHomeMusicShuffle) {
      // A pending switch stays: the next resume plays the current source
      // (the one the title already shows) and walks on from it.
      notifyListeners();
      await _save();
      return;
    }
    final audible = _started && _playing && !_ducked && _prefs.musicEnabled;
    if (!force && _isSource(pick) && (audible || !_switchPending)) {
      _switchPending = false;
      notifyListeners();
      await _save();
      return;
    }
    if (pick == kHomeMusicCustom) {
      _custom = true;
    } else {
      _custom = false;
      _index = pick;
    }
    final gen = ++_sourceGen;
    notifyListeners();
    await _save();
    if (!audible) {
      // Not started / disabled: start() and setEnabled() play the source.
      // Paused / ducked: the resume plays it instead of the old one.
      _switchPending = _started && _playerLoaded;
      return;
    }
    _switchPending = false;
    await _fadeTo(0, fadeOut);
    if (_disposed || gen != _sourceGen) {
      return;
    }
    if (_ducked || !_prefs.musicEnabled) {
      // Ducked or turned off during the fade: the old source is still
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
    final pick = homeTrack;
    if (pick == kHomeMusicCustom && !_customFailed) {
      // M92: the custom file loops.
      _custom = true;
    } else if (pick >= 0) {
      // A chosen Home music track (or the one Skip moved to) loops.
      _custom = false;
    } else if (_custom) {
      // Shuffle picked while the custom file played: the playlist resumes
      // at the track the custom pick replaced.
      _custom = false;
    } else {
      // Shuffle (or a custom file that cannot play) walks on.
      _index = MenuPlaylist.nextIndex(_index, tracks.length);
    }
    notifyListeners();
    await _playCurrent(fade: Duration.zero);
  }

  Future<void> skipNext() async {
    if (_disposed || tracks.isEmpty) {
      return;
    }
    _custom = false;
    _sourceGen += 1;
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
    _playing = true;
    _switchPending = false;
    await _safe(() => _player.setVolume(0));
    _outputVolume = 0;
    var loaded = false;
    final custom = _custom ? customMusic : null;
    if (custom != null) {
      final gen = _sourceGen;
      loaded =
          _fileExists(custom) && await _safe(() => _player.playFile(custom));
      if (_disposed ||
          gen != _sourceGen ||
          !_custom ||
          customMusic != custom) {
        // Superseded while the file was opening (removed, replaced, Skip):
        // the newer switch owns the player. Its stop can make this open
        // throw, which is not a file failure (CI #124 @ 354d1e8: remove
        // during the loop restart left failed=true).
        return;
      }
      if (loaded) {
        _customFailed = false;
        ScanTrace.write('music_custom_play');
      } else {
        // Missing file or no codec: the playlist plays instead (the pick
        // and the file stay saved for the next start).
        _custom = false;
        _customFailed = true;
        ScanTrace.write('music_custom_failed');
        notifyListeners();
      }
    } else {
      _custom = false;
    }
    if (!loaded) {
      final asset = tracks[_index];
      loaded = await _safe(
        () => _player.playAsset(MenuPlaylist.playerAsset(asset)),
      );
    }
    if (loaded) {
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
