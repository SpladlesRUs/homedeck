import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/launch_return.dart';

void main() {
  test('start-up flap does not count; the real return does, once', () {
    final t = LaunchReturnTracker()..arm();
    // Launch press: still in front.
    expect(t.sample(front: true), isFalse);
    // Steam takes the front for a second, HomeDeck flaps back (Ally
    // FAIL @ fa3b896), then the game takes over.
    expect(t.sample(front: false), isFalse);
    expect(t.sample(front: true), isFalse);
    expect(t.gameSeen, isFalse);
    for (var i = 0; i < 12; i++) {
      expect(t.sample(front: false), isFalse);
    }
    expect(t.gameSeen, isTrue);
    // Game exits; HomeDeck front again (with or without a focus event).
    expect(t.sample(front: true), isFalse);
    expect(t.sample(front: true), isFalse);
    expect(t.sample(front: true), isTrue);
    t.disarm();
    expect(t.sample(front: true), isFalse);
  });

  test('a flap after the game was seen restarts the front count', () {
    final t = LaunchReturnTracker()..arm();
    t
      ..sample(front: false)
      ..sample(front: false);
    expect(t.gameSeen, isTrue);
    expect(t.sample(front: true), isFalse);
    expect(t.sample(front: true), isFalse);
    expect(t.sample(front: false), isFalse); // game back in front
    expect(t.sample(front: true), isFalse);
    expect(t.sample(front: true), isFalse);
    expect(t.sample(front: true), isTrue);
  });

  test('unarmed never confirms; exit confirms only while armed', () {
    final t = LaunchReturnTracker();
    expect(t.sample(front: false), isFalse);
    expect(t.sample(front: true), isFalse);
    expect(t.exited(), isFalse);
    t.arm();
    expect(t.exited(), isTrue);
  });
}
