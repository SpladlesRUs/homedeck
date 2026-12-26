/// M93 Settings "Right stick pages" (iiSU Settings → Input: right stick is
/// Scroll). The right stick turns whole pages where HomeDeck pages: the
/// Library root and every folder grid, the Standard Home pages and the
/// Carousel row. Down / Right is the next page, Up / Left the previous one;
/// the row and column stay. It never launches, never switches tabs and does
/// nothing at the first / last page. On by default (iiSU's default);
/// turning it off makes the right stick do nothing.
///
/// XInput reads the stick ([rightStickDirection], [RightStickRepeater]) and
/// reports it as [GamepadButton.rsUp] … [GamepadButton.rsRight]; the
/// Settings value is applied once where presses enter the app
/// ([RightStickGamepad]).
library;

import 'package:homedeck/core/gamepad.dart';

/// Stick deflection (of ±32767) that counts as a push. Higher than the
/// left stick's so a resting or drifting right stick never pages.
const int kRightStickDeadzone = 24000;

/// Hold time before a held stick pages again, then the repeat interval.
/// Slower than the D-pad (380 / 120 ms): each repeat moves a whole page.
const Duration kRightStickFirstRepeat = Duration(milliseconds: 450);
const Duration kRightStickRepeat = Duration(milliseconds: 260);

/// True for the four right-stick directions.
bool isRightStickButton(GamepadButton button) =>
    button == GamepadButton.rsUp ||
    button == GamepadButton.rsDown ||
    button == GamepadButton.rsLeft ||
    button == GamepadButton.rsRight;

/// Page delta for a right-stick direction: +1 for Down / Right, -1 for Up /
/// Left, 0 for any other button.
int rightStickPageDelta(GamepadButton button) => switch (button) {
  GamepadButton.rsDown || GamepadButton.rsRight => 1,
  GamepadButton.rsUp || GamepadButton.rsLeft => -1,
  _ => 0,
};

/// The right-stick direction for raw XInput axes ([x] right-positive, [y]
/// up-positive), or null inside the dead zone. The stronger axis wins, so a
/// diagonal push pages once, not twice.
GamepadButton? rightStickDirection(int x, int y) {
  final ax = x.abs();
  final ay = y.abs();
  if (ax <= kRightStickDeadzone && ay <= kRightStickDeadzone) {
    return null;
  }
  if (ay >= ax) {
    return y > 0 ? GamepadButton.rsUp : GamepadButton.rsDown;
  }
  return x > 0 ? GamepadButton.rsRight : GamepadButton.rsLeft;
}

/// Turns polled stick directions into presses: one on a push, then repeats
/// while held ([kRightStickFirstRepeat], then every [kRightStickRepeat]).
/// A new direction is a new push; centring the stick ends the hold.
class RightStickRepeater {
  GamepadButton? _held;
  DateTime? _nextAt;

  /// Forget any hold (resume / disconnect): the next push is a new press.
  void reset() {
    _held = null;
    _nextAt = null;
  }

  /// Treat [direction] as already held with no repeat (after a resume): it
  /// pages only after the stick is centred and pushed again.
  void hold(GamepadButton? direction) {
    _held = direction;
    _nextAt = null;
  }

  /// Record the current poll; returns the press to deliver, if any.
  GamepadButton? poll(GamepadButton? direction, DateTime now) {
    if (direction == null) {
      reset();
      return null;
    }
    if (direction != _held) {
      _held = direction;
      _nextAt = now.add(kRightStickFirstRepeat);
      return direction;
    }
    final next = _nextAt;
    if (next != null && !now.isBefore(next)) {
      _nextAt = now.add(kRightStickRepeat);
      return direction;
    }
    return null;
  }
}

/// Wraps the controller and drops right-stick presses while Settings
/// "Right stick pages" is off (read on every press, so a change applies at
/// once). Every other button passes through.
class RightStickGamepad implements GamepadSource {
  RightStickGamepad(this.source, {required this.enabled});

  final GamepadSource source;

  /// The saved Settings value, read on each press.
  final bool Function() enabled;

  @override
  bool get isConnected => source.isConnected;

  @override
  void start(GamepadHandler onButton) {
    source.start((button) {
      if (isRightStickButton(button) && !enabled()) {
        return;
      }
      onButton(button);
    });
  }

  @override
  void stop() => source.stop();

  @override
  void resync() => source.resync();
}

/// `On` / `Off` for the Settings row value.
String rightStickValueLabel(bool on) => on ? 'On' : 'Off';

/// UIA Name of the `settings-right-stick` peer, e.g.
/// `Right stick pages: On`.
String rightStickRowName(bool on) =>
    'Right stick pages: ${rightStickValueLabel(on)}';

/// UIA Name of the `right-stick-state` peer, e.g.
/// `paging=on last=library-folder page=2/5`: the setting, and the last
/// right-stick page turn HomeDeck made ([last] `none` until one happens).
String rightStickStatus(bool on, {String last = 'none'}) =>
    'paging=${on ? 'on' : 'off'} last=$last';
