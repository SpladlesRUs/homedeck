import 'package:homedeck/core/appearance.dart';
import 'package:material_ui/material_ui.dart';

/// Live Appearance settings for every widget under the app.
class AppearanceScope extends InheritedWidget {
  const AppearanceScope({
    super.key,
    required this.appearance,
    required super.child,
  });

  final HomeDeckAppearance appearance;

  /// Defaults when no scope is mounted (isolated widget tests).
  static HomeDeckAppearance of(BuildContext context) {
    return context
            .dependOnInheritedWidgetOfExactType<AppearanceScope>()
            ?.appearance ??
        const HomeDeckAppearance();
  }

  @override
  bool updateShouldNotify(AppearanceScope oldWidget) =>
      oldWidget.appearance != appearance;
}

/// Dynamic borders: the focused game's art colour, or null.
class DynamicBorderScope extends InheritedWidget {
  const DynamicBorderScope({
    super.key,
    required this.color,
    required super.child,
  });

  final Color? color;

  static Color? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<DynamicBorderScope>()?.color;

  @override
  bool updateShouldNotify(DynamicBorderScope oldWidget) =>
      oldWidget.color != color;
}
