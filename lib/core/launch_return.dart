/// M78: decides when HomeDeck has really come back from a launched game, so
/// achievements are re-read once per launch, on the real return.
///
/// Fed one foreground sample per poll tick (about 1 s) while armed. Focus
/// and lifecycle events are not trusted on their own: on the Ally a Steam
/// launch often flaps HomeDeck back to the front for a second while Steam
/// starts the game (Ally FAIL @ fa3b896: `src=lifecycle` 4 s after the
/// dispatch consumed the one return, and the real return 16 s later
/// arrived with no focus event at all). A return is confirmed only after
///  1. HomeDeck was away for [awayTicks] consecutive samples (the game, or
///     Steam, really had the front), and then
///  2. HomeDeck was in front for [frontTicks] consecutive samples (not a
///     flap: any away sample in between restarts the count).
/// A tracked process exit confirms at once.
class LaunchReturnTracker {
  LaunchReturnTracker({this.awayTicks = 2, this.frontTicks = 3});

  final int awayTicks;
  final int frontTicks;

  bool _armed = false;
  bool _gameSeen = false;
  int _away = 0;
  int _front = 0;

  /// A launch is waiting for its return.
  bool get armed => _armed;

  /// HomeDeck has been away long enough for the game to have been in front.
  bool get gameSeen => _gameSeen;

  /// A launch succeeded: start waiting (restarts any earlier wait).
  void arm() {
    _armed = true;
    _gameSeen = false;
    _away = 0;
    _front = 0;
  }

  void disarm() {
    _armed = false;
    _gameSeen = false;
    _away = 0;
    _front = 0;
  }

  /// One poll sample. Returns true exactly when the return is confirmed;
  /// the caller then [disarm]s once it has refreshed (or keeps it armed to
  /// retry on the next sample, e.g. while a scan is busy).
  bool sample({required bool front}) {
    if (!_armed) {
      return false;
    }
    if (!front) {
      _front = 0;
      _away++;
      if (_away >= awayTicks) {
        _gameSeen = true;
      }
      return false;
    }
    _away = 0;
    if (!_gameSeen) {
      // In front before the game ever was: the launch press itself or a
      // start-up flap. Keep waiting.
      return false;
    }
    _front++;
    return _front >= frontTicks;
  }

  /// A tracked game process exited (exe / lnk launches): the return is
  /// real even if no away sample was taken.
  bool exited() => _armed;
}
