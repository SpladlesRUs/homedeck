/// M78: decides when HomeDeck has really come back from a launched game, so
/// achievements are re-read once per launch, on the real return.
///
/// Fed one foreground sample per poll tick (about 1 s) while armed. Focus
/// and lifecycle events are not trusted on their own: on the Ally a Steam
/// launch often flaps HomeDeck back to the front for a second while Steam
/// starts the game (Ally FAIL @ fa3b896), and Steam's own windows
/// (steamwebhelper.exe) can hold the front for seconds before the game's
/// window appears (Ally FAIL @ 886456b). A return is confirmed only after
///  1. a window of another process — not HomeDeck, not Steam's client or
///     overlay, not the shell — was in front for [gameTicks] consecutive
///     samples (Steam / shell samples are neutral: they neither add to nor
///     reset that count; a HomeDeck sample resets it), and then
///  2. HomeDeck was in front for [frontTicks] consecutive samples (any
///     other sample in between restarts the count).
/// A tracked process exit confirms at once, game seen or not, so a return
/// is never lost for `.exe` / `.lnk` launches.
class LaunchReturnTracker {
  LaunchReturnTracker({this.gameTicks = 2, this.frontTicks = 3});

  final int gameTicks;
  final int frontTicks;

  bool _armed = false;
  bool _gameSeen = false;
  int _game = 0;
  int _front = 0;
  String? _gameExe;

  /// A launch is waiting for its return.
  bool get armed => _armed;

  /// A game window (not HomeDeck, Steam or the shell) has been in front.
  bool get gameSeen => _gameSeen;

  /// Exe of the window that made [gameSeen] true (for the trace).
  String? get gameExe => _gameExe;

  /// A launch succeeded: start waiting (restarts any earlier wait).
  void arm() {
    _armed = true;
    _gameSeen = false;
    _game = 0;
    _front = 0;
    _gameExe = null;
  }

  void disarm() {
    _armed = false;
    _gameSeen = false;
    _game = 0;
    _front = 0;
    _gameExe = null;
  }

  /// One poll sample. Returns true exactly when the return is confirmed.
  bool sample(ForegroundKind kind, {String? exe}) {
    if (!_armed) {
      return false;
    }
    switch (kind) {
      case ForegroundKind.neutral:
        // Steam starting the game, the shell, nothing in front: no
        // evidence either way. HomeDeck is not in front, though.
        _front = 0;
        return false;
      case ForegroundKind.game:
        _front = 0;
        _game++;
        if (_game >= gameTicks && !_gameSeen) {
          _gameSeen = true;
          _gameExe = exe;
        }
        return false;
      case ForegroundKind.homeDeck:
        _game = 0;
        if (!_gameSeen) {
          // In front before the game ever was: the launch press, a Steam
          // start-up flap, or a launch that never showed a window.
          return false;
        }
        _front++;
        return _front >= frontTicks;
    }
  }

  /// A tracked game process exited (exe / lnk launches): the return is
  /// real even if no game sample was taken.
  bool exited() => _armed;
}

/// What owns the foreground window, for [LaunchReturnTracker].
enum ForegroundKind { homeDeck, neutral, game }

/// Steam's own processes: client, web UI, service, overlay, crash reporter.
/// Their windows are in front while Steam starts a game (or shows an
/// update / error), so they never count as the game.
const Set<String> steamClientExes = {
  'steam.exe',
  'steamwebhelper.exe',
  'steamservice.exe',
  'gameoverlayui.exe',
  'gameoverlayui64.exe',
  'steamerrorreporter.exe',
  'steamerrorreporter64.exe',
  'steamsysinfo.exe',
};

/// Classifies one foreground sample: HomeDeck itself, neutral (Steam's
/// client windows, the shell / desktop / lock screen, or unknown), or a
/// game (any other process).
ForegroundKind classifyForeground({
  required bool self,
  bool shell = false,
  String? exe,
}) {
  if (self) {
    return ForegroundKind.homeDeck;
  }
  final name = exe?.trim().toLowerCase() ?? '';
  if (shell || name.isEmpty || steamClientExes.contains(name)) {
    return ForegroundKind.neutral;
  }
  return ForegroundKind.game;
}
