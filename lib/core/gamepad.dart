/// Buttons HomeDeck actually handles. Mapped from XInput and from keyboard.
enum GamepadButton {
  a,
  b,
  x,
  y,
  lb,
  rb,
  lt,
  rt,
  start,
  back,
  dpadUp,
  dpadDown,
  dpadLeft,
  dpadRight,
  // M93 right stick (Settings "Right stick pages"): page turns.
  rsUp,
  rsDown,
  rsLeft,
  rsRight,
}

typedef GamepadHandler = void Function(GamepadButton button);

/// OS-agnostic gamepad. Widgets talk to this, never to XInput.
abstract class GamepadSource {
  bool get isConnected;

  void start(GamepadHandler onButton);

  void stop();

  /// M74 after a resume: forget held buttons and poll again from scratch,
  /// so a pad that slept (or reconnected) neither repeats nor misses.
  void resync();
}

/// Tests and non-Windows hosts. Call [emit] to simulate a press.
class MemoryGamepadSource implements GamepadSource {
  GamepadHandler? _handler;
  bool connected;

  MemoryGamepadSource({this.connected = false});

  @override
  bool get isConnected => connected;

  @override
  void start(GamepadHandler onButton) {
    _handler = onButton;
  }

  @override
  void stop() {
    _handler = null;
  }

  var resyncCount = 0;

  @override
  void resync() {
    resyncCount += 1;
  }

  void emit(GamepadButton button) {
    connected = true;
    _handler?.call(button);
  }
}

class IdleGamepadSource implements GamepadSource {
  @override
  bool get isConnected => false;

  @override
  void start(GamepadHandler onButton) {}

  @override
  void stop() {}

  @override
  void resync() {}
}
