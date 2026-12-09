import 'package:homedeck/core/gamepad.dart';

/// One real [GamepadSource] shared by screens that swap in a single frame
/// (first-run setup ↔ Home). The incoming screen's `start` runs before the
/// outgoing screen's `stop`, so each screen gets its own [view] and a view's
/// `stop` only detaches that view.
class SharedGamepad {
  SharedGamepad(this.source);

  final GamepadSource source;
  _GamepadView? _active;
  bool _started = false;

  GamepadSource view() => _GamepadView(this);

  void _attach(_GamepadView view) {
    _active = view;
    if (!_started) {
      _started = true;
      source.start((button) => _active?.handler?.call(button));
    }
  }

  void _detach(_GamepadView view) {
    if (!identical(_active, view)) {
      return;
    }
    _active = null;
    _started = false;
    source.stop();
  }
}

class _GamepadView implements GamepadSource {
  _GamepadView(this._owner);

  final SharedGamepad _owner;
  GamepadHandler? handler;

  @override
  bool get isConnected => _owner.source.isConnected;

  @override
  void start(GamepadHandler onButton) {
    handler = onButton;
    _owner._attach(this);
  }

  @override
  void stop() {
    handler = null;
    _owner._detach(this);
  }

  @override
  void resync() => _owner.source.resync();
}
