import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/face_buttons.dart';
import 'package:homedeck/core/gamepad.dart';
import 'package:homedeck/core/models/home_deck_state.dart';

void main() {
  test('swap off leaves every button alone', () {
    for (final button in GamepadButton.values) {
      expect(swapFaceButton(button, on: false), button);
    }
  });

  test('swap on trades A/B and X/Y only', () {
    expect(swapFaceButton(GamepadButton.a, on: true), GamepadButton.b);
    expect(swapFaceButton(GamepadButton.b, on: true), GamepadButton.a);
    expect(swapFaceButton(GamepadButton.x, on: true), GamepadButton.y);
    expect(swapFaceButton(GamepadButton.y, on: true), GamepadButton.x);
    const untouched = {
      GamepadButton.a,
      GamepadButton.b,
      GamepadButton.x,
      GamepadButton.y,
    };
    for (final button in GamepadButton.values) {
      if (!untouched.contains(button)) {
        expect(swapFaceButton(button, on: true), button, reason: '$button');
      }
    }
  });

  test('FaceButtonGamepad reads the setting on every press', () {
    final source = MemoryGamepadSource();
    var swapped = false;
    final pad = FaceButtonGamepad(source, swapped: () => swapped);
    final seen = <GamepadButton>[];
    pad.start(seen.add);

    source.emit(GamepadButton.a);
    swapped = true;
    source.emit(GamepadButton.a);
    source.emit(GamepadButton.y);
    source.emit(GamepadButton.start);
    swapped = false;
    source.emit(GamepadButton.b);
    expect(seen, [
      GamepadButton.a,
      GamepadButton.b,
      GamepadButton.x,
      GamepadButton.start,
      GamepadButton.b,
    ]);

    expect(pad.isConnected, isTrue);
    pad.resync();
    expect(source.resyncCount, 1);
    pad.stop();
    source.emit(GamepadButton.a);
    expect(seen, hasLength(5));
  });

  test('labels name the physical button for each job', () {
    const off = FaceButtonLabels.standard;
    expect([off.select, off.back, off.x, off.y], ['A', 'B', 'X', 'Y']);
    final on = FaceButtonLabels.of(swapped: true);
    expect([on.select, on.back, on.x, on.y], ['B', 'A', 'Y', 'X']);
    expect(faceButtonsRowName(false), 'Swap A/B and X/Y: Off');
    expect(faceButtonsRowName(true), 'Swap A/B and X/Y: On');
    expect(
      faceButtonsStatus(false),
      'swap=off select=A back=B search=Y group=X',
    );
    expect(faceButtonsStatus(true), 'swap=on select=B back=A search=X group=Y');
  });

  test('state: off by default and not written; on round-trips', () {
    const initial = HomeDeckState();
    expect(initial.swapFaceButtons, isFalse);
    expect(initial.toJson().containsKey('swapFaceButtons'), isFalse);

    final on = initial.copyWith(swapFaceButtons: true);
    expect(on.toJson()['swapFaceButtons'], isTrue);
    final back = HomeDeckState.fromJson(on.toJson());
    expect(back.swapFaceButtons, isTrue);
    expect(back, on);
    expect(back.hashCode, on.hashCode);
    expect(on == initial, isFalse);

    // A garbled value is off.
    final garbled = Map<String, Object?>.of(initial.toJson())
      ..['swapFaceButtons'] = 'yes';
    expect(HomeDeckState.fromJson(garbled).swapFaceButtons, isFalse);
    // copyWith without the field keeps it.
    expect(on.copyWith(showJumpBack: false).swapFaceButtons, isTrue);
  });
}
