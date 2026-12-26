import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/gamepad.dart';
import 'package:homedeck/core/models/home_deck_state.dart';
import 'package:homedeck/core/right_stick.dart';

class _Source implements GamepadSource {
  GamepadHandler? handler;

  @override
  bool get isConnected => true;

  @override
  void start(GamepadHandler onButton) => handler = onButton;

  @override
  void stop() => handler = null;

  @override
  void resync() {}
}

void main() {
  test('dead zone: a resting or drifting stick never pages', () {
    expect(rightStickDirection(0, 0), isNull);
    expect(rightStickDirection(kRightStickDeadzone, 0), isNull);
    expect(rightStickDirection(0, -kRightStickDeadzone), isNull);
    expect(rightStickDirection(20000, 20000), isNull);
  });

  test('a push past the dead zone maps to one direction; the stronger '
      'axis wins on a diagonal', () {
    expect(rightStickDirection(0, 32767), GamepadButton.rsUp);
    expect(rightStickDirection(0, -32768), GamepadButton.rsDown);
    expect(rightStickDirection(-32768, 0), GamepadButton.rsLeft);
    expect(rightStickDirection(32767, 0), GamepadButton.rsRight);
    expect(rightStickDirection(30000, -26000), GamepadButton.rsRight);
    expect(rightStickDirection(26000, -30000), GamepadButton.rsDown);
    // A perfect diagonal pages vertically (one page, not two).
    expect(rightStickDirection(30000, 30000), GamepadButton.rsUp);
  });

  test('page delta: Down / Right next, Up / Left previous, others 0', () {
    expect(rightStickPageDelta(GamepadButton.rsDown), 1);
    expect(rightStickPageDelta(GamepadButton.rsRight), 1);
    expect(rightStickPageDelta(GamepadButton.rsUp), -1);
    expect(rightStickPageDelta(GamepadButton.rsLeft), -1);
    for (final button in GamepadButton.values) {
      expect(isRightStickButton(button), rightStickPageDelta(button) != 0);
    }
    expect(rightStickPageDelta(GamepadButton.dpadDown), 0);
    expect(rightStickPageDelta(GamepadButton.rb), 0);
  });

  test('repeater: one press per push, a slow repeat while held, a new '
      'direction is a new push, centring ends the hold', () {
    final repeater = RightStickRepeater();
    final t0 = DateTime(2026, 12, 26, 12);
    DateTime at(int ms) => t0.add(Duration(milliseconds: ms));

    expect(repeater.poll(null, at(0)), isNull);
    expect(repeater.poll(GamepadButton.rsDown, at(0)), GamepadButton.rsDown);
    expect(repeater.poll(GamepadButton.rsDown, at(16)), isNull);
    expect(repeater.poll(GamepadButton.rsDown, at(449)), isNull);
    expect(repeater.poll(GamepadButton.rsDown, at(450)), GamepadButton.rsDown);
    expect(repeater.poll(GamepadButton.rsDown, at(700)), isNull);
    expect(repeater.poll(GamepadButton.rsDown, at(710)), GamepadButton.rsDown);
    // New direction: an immediate press, and its own first-repeat wait.
    expect(repeater.poll(GamepadButton.rsUp, at(720)), GamepadButton.rsUp);
    expect(repeater.poll(GamepadButton.rsUp, at(900)), isNull);
    // Centre, then push again: an immediate press.
    expect(repeater.poll(null, at(910)), isNull);
    expect(repeater.poll(GamepadButton.rsUp, at(920)), GamepadButton.rsUp);
  });

  test('repeater: a stick still held after a resume never pages until it '
      'is centred and pushed again', () {
    final repeater = RightStickRepeater();
    final t0 = DateTime(2026, 12, 26, 12);
    repeater.hold(GamepadButton.rsRight);
    expect(repeater.poll(GamepadButton.rsRight, t0), isNull);
    expect(
      repeater.poll(GamepadButton.rsRight, t0.add(const Duration(seconds: 5))),
      isNull,
    );
    expect(repeater.poll(null, t0.add(const Duration(seconds: 6))), isNull);
    expect(
      repeater.poll(GamepadButton.rsRight, t0.add(const Duration(seconds: 7))),
      GamepadButton.rsRight,
    );
    repeater.reset();
    expect(
      repeater.poll(GamepadButton.rsRight, t0.add(const Duration(seconds: 7))),
      GamepadButton.rsRight,
    );
  });

  test('RightStickGamepad drops the stick while off, reads the setting on '
      'every press, and passes every other button', () {
    final source = _Source();
    var enabled = true;
    final seen = <GamepadButton>[];
    final pad = RightStickGamepad(source, enabled: () => enabled);
    pad.start(seen.add);

    source.handler!(GamepadButton.rsDown);
    source.handler!(GamepadButton.a);
    enabled = false;
    source.handler!(GamepadButton.rsDown);
    source.handler!(GamepadButton.rsLeft);
    source.handler!(GamepadButton.dpadDown);
    source.handler!(GamepadButton.b);
    enabled = true;
    source.handler!(GamepadButton.rsUp);

    expect(seen, [
      GamepadButton.rsDown,
      GamepadButton.a,
      GamepadButton.dpadDown,
      GamepadButton.b,
      GamepadButton.rsUp,
    ]);
    expect(pad.isConnected, isTrue);
    pad.stop();
    expect(source.handler, isNull);
  });

  test('state JSON: on by default and not written; off is written and read '
      'back; a missing or odd value is on', () {
    const state = HomeDeckState();
    expect(state.rightStickPaging, isTrue);
    expect(state.toJson().containsKey('rightStickPaging'), isFalse);

    final off = state.copyWith(rightStickPaging: false);
    expect(off.toJson()['rightStickPaging'], isFalse);
    expect(HomeDeckState.fromJson(off.toJson()).rightStickPaging, isFalse);
    expect(off == state, isFalse);
    expect(off.copyWith(rightStickPaging: true), state);

    expect(HomeDeckState.fromJson(const {}).rightStickPaging, isTrue);
    expect(
      HomeDeckState.fromJson(const {'rightStickPaging': 'no'}).rightStickPaging,
      isTrue,
    );
  });

  test('peer names', () {
    expect(rightStickRowName(true), 'Right stick pages: On');
    expect(rightStickRowName(false), 'Right stick pages: Off');
    expect(rightStickStatus(true), 'paging=on last=none');
    expect(
      rightStickStatus(false, last: 'library-folder page=2/4'),
      'paging=off last=library-folder page=2/4',
    );
  });
}
