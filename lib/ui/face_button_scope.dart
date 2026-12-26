import 'package:homedeck/core/face_buttons.dart';
import 'package:material_ui/material_ui.dart';

/// M91: which physical face buttons the on-screen hints name (Settings
/// "Swap A/B and X/Y"). HomeDeckApp provides it; widgets built without one
/// (tests, previews) get the standard Xbox layout.
class FaceButtonScope extends InheritedWidget {
  const FaceButtonScope({
    super.key,
    required this.swapped,
    required super.child,
  });

  final bool swapped;

  static FaceButtonLabels of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<FaceButtonScope>();
    return FaceButtonLabels.of(swapped: scope?.swapped ?? false);
  }

  @override
  bool updateShouldNotify(FaceButtonScope oldWidget) =>
      oldWidget.swapped != swapped;
}
