import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/appearance.dart';
import 'package:homedeck/core/models/appearance_prefs.dart';
import 'package:homedeck/core/window_mode.dart';
import 'package:homedeck/ui/appearance_scope.dart';
import 'package:homedeck/ui/branding.dart';
import 'package:homedeck/ui/settings_stub.dart';
import 'package:material_ui/material_ui.dart';

HomeDeckAppearance _look(ThemePreset preset) => HomeDeckAppearance(
  prefs: AppearancePrefs(
    preset: preset.id,
    accent: preset.accent,
    background: preset.background,
    text: preset.text,
  ),
);

void main() {
  for (final preset in kThemePresets) {
    testWidgets('Settings labels read on the panel (${preset.id})', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final look = _look(preset);
      await tester.pumpWidget(
        MaterialApp(
          theme: homeDeckTheme(look),
          builder: (context, child) =>
              AppearanceScope(appearance: look, child: child!),
          home: SettingsStub(
            windowMode: MemoryWindowModeController(),
            scale: 1,
            onClose: () {},
            onToggleFullscreen: () {},
            onToggleBorderless: () {},
            onRunSetup: () {},
            onScanSteam: () {},
            steamScanMessage: 'Found 3 Steam games',
            onClearRecents: () {},
            recentsCount: 2,
          ),
        ),
      );
      await tester.pump();

      final panel = find.byKey(const Key('settings-panel'));
      final background = tester.widget<Material>(panel).color!;
      expect(background.a, 1.0, reason: 'panel must be opaque');

      final labels = find.descendant(
        of: panel,
        matching: find.byType(RichText),
      );
      var checked = 0;
      for (final element in labels.evaluate()) {
        final onButton = find
            .ancestor(
              of: find.byWidget(element.widget),
              matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
            )
            .evaluate()
            .isNotEmpty;
        if (onButton) {
          continue;
        }
        final text = (element.widget as RichText).text;
        final color = text.style?.color;
        if (color == null || text.toPlainText().trim().isEmpty) {
          continue;
        }
        final ratio = contrastRatio(color.withValues(alpha: 1), background);
        expect(
          ratio,
          greaterThanOrEqualTo(kMinTextContrast),
          reason:
              '"${text.toPlainText()}" ${hexColor(color.toARGB32())} on '
              '${hexColor(background.toARGB32())} is ${ratio.toStringAsFixed(2)}:1',
        );
        checked++;
      }
      expect(checked, greaterThan(10));
    });
  }

  test('panel colours keep AA contrast for every swatch pairing', () {
    for (final bg in kBackgroundSwatches) {
      for (final fg in kTextSwatches) {
        for (final accent in kAccentSwatches) {
          final look = HomeDeckAppearance(
            prefs: AppearancePrefs(
              preset: 'custom',
              accent: accent,
              background: bg,
              text: fg,
            ),
          );
          for (final color in [
            look.panelText,
            look.panelMuted,
            look.panelHeading,
          ]) {
            expect(
              contrastRatio(color, look.panel),
              greaterThanOrEqualTo(kMinTextContrast),
            );
          }
        }
      }
    }
  });

  test('readableOn falls back when the preferred colour is too close', () {
    const white = Color(0xFFFFFFFF);
    expect(readableOn(white, const Color(0xFFF4F7FB)), isNot(white));
    expect(
      contrastRatio(readableOn(white, const Color(0xFFF4F7FB)), white),
      greaterThanOrEqualTo(kMinTextContrast),
    );
    const dark = Color(0xFF0E141E);
    expect(readableOn(dark, const Color(0xFFF4F7FB)), const Color(0xFFF4F7FB));
  });
}
