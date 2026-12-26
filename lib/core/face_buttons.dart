/// M91 Settings "Swap A/B and X/Y" (iiSU Settings → Input). When on, the
/// controller's face buttons trade places: the physical B button selects
/// and the physical A button goes back (the Nintendo-style layout), and
/// physical X / Y trade Search and the Library By console / By app switch.
///
/// Only controller (XInput) presses are remapped, once, where they enter
/// the app ([FaceButtonGamepad]); keyboard Enter / Esc / Y / X and the
/// UIA peers keep their meaning. On-screen hints name the physical button
/// that does the job ([FaceButtonLabels]).
library;

import 'package:homedeck/core/gamepad.dart';

/// [button] as the app should see it with the swap [on]: A ↔ B, X ↔ Y,
/// every other button unchanged.
GamepadButton swapFaceButton(GamepadButton button, {required bool on}) {
  if (!on) {
    return button;
  }
  return switch (button) {
    GamepadButton.a => GamepadButton.b,
    GamepadButton.b => GamepadButton.a,
    GamepadButton.x => GamepadButton.y,
    GamepadButton.y => GamepadButton.x,
    _ => button,
  };
}

/// Wraps the real controller and applies [swapFaceButton] with the
/// current Settings value (read on every press, so a change applies to the
/// very next press without restarting the source).
class FaceButtonGamepad implements GamepadSource {
  FaceButtonGamepad(this.source, {required this.swapped});

  final GamepadSource source;

  /// The saved Settings value, read on each press.
  final bool Function() swapped;

  @override
  bool get isConnected => source.isConnected;

  @override
  void start(GamepadHandler onButton) {
    source.start((button) => onButton(swapFaceButton(button, on: swapped())));
  }

  @override
  void stop() => source.stop();

  @override
  void resync() => source.resync();
}

/// Physical button names for the on-screen hints.
class FaceButtonLabels {
  const FaceButtonLabels._(this.swapped);

  /// Labels for the swap [on] / off.
  static const FaceButtonLabels standard = FaceButtonLabels._(false);
  static const FaceButtonLabels swappedLayout = FaceButtonLabels._(true);

  static FaceButtonLabels of({required bool swapped}) =>
      swapped ? swappedLayout : standard;

  final bool swapped;

  /// Select / open / launch.
  String get select => swapped ? 'B' : 'A';

  /// Back / close.
  String get back => swapped ? 'A' : 'B';

  /// Library By console / By app; Notifications dismiss.
  String get x => swapped ? 'Y' : 'X';

  /// Global Search.
  String get y => swapped ? 'X' : 'Y';
}

/// `On` / `Off` for the Settings row value.
String faceButtonsValueLabel(bool swapped) => swapped ? 'On' : 'Off';

/// UIA Name of the `settings-swap-buttons` peer, e.g.
/// `Swap A/B and X/Y: On`.
String faceButtonsRowName(bool swapped) =>
    'Swap A/B and X/Y: ${faceButtonsValueLabel(swapped)}';

/// UIA Name of the `face-buttons-state` peer, e.g.
/// `swap=on select=B back=A search=X group=Y`: which physical button does
/// each job right now (the same letters the hints show).
String faceButtonsStatus(bool swapped) {
  final labels = FaceButtonLabels.of(swapped: swapped);
  return 'swap=${swapped ? 'on' : 'off'} select=${labels.select} '
      'back=${labels.back} search=${labels.y} group=${labels.x}';
}
