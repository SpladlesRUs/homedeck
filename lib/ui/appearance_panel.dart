import 'package:homedeck/core/appearance.dart';
import 'package:homedeck/core/models/appearance_prefs.dart';
import 'package:homedeck/core/models/home_deck_state.dart';
import 'package:homedeck/ui/appearance_scope.dart';
import 'package:homedeck/ui/branding.dart';
import 'package:homedeck/ui/intents.dart';
import 'package:material_ui/material_ui.dart';

/// The Appearance panels opened from the Customize (+) menu.
enum AppearancePanelKind {
  themeEditor('theme-editor', 'Theme editor'),
  layout('layout-selection', 'Layout selection'),
  font('font-selection', 'Font selection'),
  glassBlur('glass-blur', 'Glass blur'),
  selectionGradient('selection-gradient', 'Selection gradient'),
  heroes('heroes', 'Heroes'),
  platformIcons('platform-icons', 'Platform icons'),
  backgroundOpacity('background-opacity', 'Background opacity'),
  dynamicBorders('dynamic-borders', 'Dynamic Borders');

  const AppearancePanelKind(this.keyPrefix, this.title);

  /// Widget key prefix (`<prefix>-panel`, `-help`, `-close`, `-<row>`).
  final String keyPrefix;
  final String title;

  String get help => switch (this) {
    themeEditor =>
      'Pick a preset, or set the accent, background and text colours one by '
          'one. Changes show at once and are saved.',
    layout =>
      'Standard is the HomeDeck grid. Carousel and XMB layouts are coming '
          'soon and cannot be picked yet.',
    font =>
      'Fonts ship with HomeDeck: System (Segoe UI), Cal Sans and Rounded '
          '(Nunito). The whole interface switches at once.',
    glassBlur =>
      'Frosted glass behind menus, panels and the tab dock. Strength is '
          'capped so the Ally keeps a smooth frame rate.',
    selectionGradient =>
      'How the focus ring around the selected tile looks: an animated sweep, '
          'a still two-colour gradient or one solid colour.',
    heroes =>
      'The focused game\'s hero art fills the background. It comes from local '
          'Steam and GOG Galaxy files or a cover/hero image in HomeDeck\'s art '
          'folder; games without art keep the colour backdrop. Off shows a '
          'soft, dimmed hero; on shows it sharp and bright.',
    platformIcons =>
      'Show a small store or console badge (Steam, Epic, SNES…) in the corner '
          'of every game tile.',
    backgroundOpacity =>
      'How much the hero backdrop behind Home and Library is dimmed. 0% shows '
          'the art at full strength; 100% hides it.',
    dynamicBorders =>
      'The focus ring takes the main colour of the focused game\'s art. '
          'Colours are worked out in the background and remembered.',
  };
}

/// One line of an Appearance panel.
class AppearanceRow {
  const AppearanceRow({
    required this.id,
    required this.label,
    this.value,
    this.swatch,
    this.checked = false,
    this.enabled = true,
  });

  /// Key suffix and action id.
  final String id;
  final String label;

  /// Current value shown on the right (`On`, `Medium`, `#7AE7FF`).
  final String? value;
  final Color? swatch;

  /// Option rows: this option is the saved one.
  final bool checked;

  /// False for "coming soon" rows.
  final bool enabled;
}

String _onOff(bool value) => value ? 'On' : 'Off';

List<AppearanceRow> appearanceRows(
  AppearancePanelKind kind,
  HomeDeckState state,
) {
  final prefs = state.appearance;
  switch (kind) {
    case AppearancePanelKind.themeEditor:
      return [
        for (final preset in kThemePresets)
          AppearanceRow(
            id: 'preset-${preset.id}',
            label: preset.label,
            swatch: Color(preset.accent),
            checked: prefs.preset == preset.id,
          ),
        AppearanceRow(
          id: 'accent',
          label: 'Accent',
          value: hexColor(prefs.accent),
          swatch: Color(prefs.accent),
        ),
        AppearanceRow(
          id: 'background',
          label: 'Background',
          value: hexColor(prefs.background),
          swatch: Color(prefs.background),
        ),
        AppearanceRow(
          id: 'text',
          label: 'Text',
          value: hexColor(prefs.text),
          swatch: Color(prefs.text),
        ),
      ];
    case AppearancePanelKind.layout:
      return const [
        AppearanceRow(id: 'standard', label: 'Standard', checked: true),
        AppearanceRow(
          id: 'carousel',
          label: 'Carousel',
          value: 'Coming soon',
          enabled: false,
        ),
        AppearanceRow(
          id: 'xmb',
          label: 'XMB',
          value: 'Coming soon',
          enabled: false,
        ),
      ];
    case AppearancePanelKind.font:
      return [
        for (final id in kFontOptions)
          AppearanceRow(
            id: id,
            label: kFontLabels[id]!,
            checked: state.fontSelection == id,
          ),
      ];
    case AppearancePanelKind.glassBlur:
      return [
        AppearanceRow(
          id: 'toggle',
          label: 'Glass blur',
          value: _onOff(state.glassBlur),
          checked: state.glassBlur,
        ),
        AppearanceRow(
          id: 'strength',
          label: 'Strength',
          value: blurStrengthLabel(prefs.blurStrength),
          enabled: state.glassBlur,
        ),
      ];
    case AppearancePanelKind.selectionGradient:
      return [
        for (final style in AppearancePrefs.selectionStyles)
          AppearanceRow(
            id: style,
            label: kSelectionStyleLabels[style]!,
            checked: prefs.selectionStyle == style,
          ),
        AppearanceRow(
          id: 'start',
          label: 'Start colour',
          value: prefs.selectionStart == AppearancePrefs.followAccent
              ? 'Accent'
              : hexColor(prefs.selectionStart),
          swatch: HomeDeckAppearance(prefs: prefs).ringStart,
        ),
        AppearanceRow(
          id: 'end',
          label: 'End colour',
          value: hexColor(prefs.selectionEnd),
          swatch: Color(prefs.selectionEnd),
          enabled: prefs.selectionStyle != 'solid',
        ),
      ];
    case AppearancePanelKind.heroes:
      return [
        AppearanceRow(
          id: 'toggle',
          label: 'Heroes',
          value: _onOff(state.heroesEnabled),
          checked: state.heroesEnabled,
        ),
      ];
    case AppearancePanelKind.platformIcons:
      return [
        AppearanceRow(
          id: 'toggle',
          label: 'Platform badges',
          value: _onOff(state.darkModePlatformIcons),
          checked: state.darkModePlatformIcons,
        ),
      ];
    case AppearancePanelKind.backgroundOpacity:
      return [
        for (final option in kBackgroundOpacityOptions)
          AppearanceRow(
            id: '$option',
            label: '$option%',
            checked: state.backgroundOpacity == option,
          ),
      ];
    case AppearancePanelKind.dynamicBorders:
      return [
        AppearanceRow(
          id: 'toggle',
          label: 'Dynamic Borders',
          value: _onOff(state.dynamicBorders),
          checked: state.dynamicBorders,
        ),
      ];
  }
}

/// The edit for row [rowId]: [delta] 0 is A / Enter / tap, ±1 is D-pad
/// right / left. Null when the row does nothing (disabled, option rows on
/// left / right).
HomeDeckState? applyAppearanceRow(
  HomeDeckState state,
  AppearancePanelKind kind,
  String rowId,
  int delta,
) {
  final row = appearanceRows(kind, state).where((row) => row.id == rowId);
  if (row.isEmpty || !row.first.enabled) {
    return null;
  }
  final prefs = state.appearance;
  final step = delta < 0 ? -1 : 1;
  HomeDeckState custom(AppearancePrefs next) =>
      state.copyWith(appearance: next.copyWith(preset: 'custom'));
  switch (kind) {
    case AppearancePanelKind.themeEditor:
      if (rowId.startsWith('preset-')) {
        if (delta != 0) {
          return null;
        }
        final id = rowId.substring('preset-'.length);
        return applyThemePreset(
          state,
          kThemePresets.firstWhere((preset) => preset.id == id),
        );
      }
      return switch (rowId) {
        'accent' => custom(
          prefs.copyWith(accent: cycle(kAccentSwatches, prefs.accent, step)),
        ),
        'background' => custom(
          prefs.copyWith(
            background: cycle(kBackgroundSwatches, prefs.background, step),
          ),
        ),
        'text' => custom(
          prefs.copyWith(text: cycle(kTextSwatches, prefs.text, step)),
        ),
        _ => null,
      };
    case AppearancePanelKind.layout:
      return delta == 0 ? state.copyWith(layoutSelection: 'standard') : null;
    case AppearancePanelKind.font:
      return delta == 0 ? state.copyWith(fontSelection: rowId) : null;
    case AppearancePanelKind.glassBlur:
      if (rowId == 'toggle') {
        return state.copyWith(glassBlur: !state.glassBlur);
      }
      return state.copyWith(
        appearance: prefs.copyWith(
          blurStrength: cycle(kBlurStrengths, prefs.blurStrength, step),
        ),
      );
    case AppearancePanelKind.selectionGradient:
      return switch (rowId) {
        'start' => state.copyWith(
          appearance: prefs.copyWith(
            selectionStart: cycle(kRingSwatches, prefs.selectionStart, step),
          ),
        ),
        'end' => state.copyWith(
          appearance: prefs.copyWith(
            selectionEnd: cycle(
              kRingSwatches.skip(1).toList(),
              prefs.selectionEnd,
              step,
            ),
          ),
        ),
        _ =>
          delta == 0
              ? state.copyWith(
                  appearance: prefs.copyWith(selectionStyle: rowId),
                )
              : null,
      };
    case AppearancePanelKind.heroes:
      return state.copyWith(heroesEnabled: !state.heroesEnabled);
    case AppearancePanelKind.platformIcons:
      return state.copyWith(
        darkModePlatformIcons: !state.darkModePlatformIcons,
      );
    case AppearancePanelKind.backgroundOpacity:
      return delta == 0
          ? state.copyWith(backgroundOpacity: int.parse(rowId))
          : null;
    case AppearancePanelKind.dynamicBorders:
      return state.copyWith(dynamicBorders: !state.dynamicBorders);
  }
}

/// Side panel for one [AppearancePanelKind]. The D-pad moves [selected]
/// (owned by the Home screen), left / right change the row, A applies it.
class AppearancePanel extends StatelessWidget {
  const AppearancePanel({
    super.key,
    required this.kind,
    required this.state,
    required this.selected,
    required this.scale,
    required this.onClose,
    required this.onActivate,
  });

  final AppearancePanelKind kind;
  final HomeDeckState state;
  final int selected;
  final double scale;
  final VoidCallback onClose;

  /// Row tapped / Invoked (same as A on it).
  final ValueChanged<int> onActivate;

  @override
  Widget build(BuildContext context) {
    final appearance = AppearanceScope.of(context);
    final rows = appearanceRows(kind, state);
    final prefix = kind.keyPrefix;
    return Actions(
      actions: {
        DismissOverlayIntent: CallbackAction<DismissOverlayIntent>(
          onInvoke: (_) {
            onClose();
            return null;
          },
        ),
      },
      child: Focus(
        autofocus: true,
        child: Material(
          color: Colors.black.withValues(
            alpha: appearance.blurSigma > 0 ? 0.3 : 0.45,
          ),
          child: Align(
            alignment: Alignment.centerRight,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: 420 * scale,
                minWidth: 320 * scale,
              ),
              child: Material(
                key: Key('$prefix-panel'),
                color: HomeDeckColors.canvas,
                elevation: 8,
                shape: RoundedRectangleBorder(
                  borderRadius: const BorderRadius.horizontal(
                    left: Radius.circular(24),
                  ),
                  side: BorderSide(color: appearance.accent, width: 2),
                ),
                child: SafeArea(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      22 * scale,
                      20 * scale,
                      22 * scale,
                      18 * scale,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                kind.title,
                                style: TextStyle(
                                  color: appearance.text,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 22 * scale,
                                ),
                              ),
                            ),
                            Semantics(
                              key: Key('$prefix-close'),
                              button: true,
                              label: 'Close ${kind.title.toLowerCase()}',
                              onTap: onClose,
                              child: GestureDetector(
                                onTap: onClose,
                                child: Text(
                                  'Close · B',
                                  style: TextStyle(
                                    color: HomeDeckColors.muted,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13 * scale,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        SizedBox(height: 16 * scale),
                        Semantics(
                          key: Key('$prefix-help'),
                          container: true,
                          label: kind.help,
                          excludeSemantics: true,
                          child: Text(
                            kind.help,
                            style: TextStyle(
                              color: HomeDeckColors.muted,
                              fontWeight: FontWeight.w600,
                              fontSize: 15 * scale,
                            ),
                          ),
                        ),
                        SizedBox(height: 16 * scale),
                        Expanded(
                          child: SingleChildScrollView(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                for (var i = 0; i < rows.length; i++)
                                  _RowTile(
                                    key: Key('$prefix-${rows[i].id}'),
                                    row: rows[i],
                                    selected: i == selected,
                                    scale: scale,
                                    accent: appearance.accent,
                                    text: appearance.text,
                                    onTap: () => onActivate(i),
                                  ),
                              ],
                            ),
                          ),
                        ),
                        Text(
                          '↑↓ choose · ←→ change · A apply · B close',
                          style: TextStyle(
                            color: HomeDeckColors.muted,
                            fontWeight: FontWeight.w600,
                            fontSize: 12 * scale,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RowTile extends StatelessWidget {
  const _RowTile({
    super.key,
    required this.row,
    required this.selected,
    required this.scale,
    required this.accent,
    required this.text,
    required this.onTap,
  });

  final AppearanceRow row;
  final bool selected;
  final double scale;
  final Color accent;
  final Color text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = row.enabled ? text : HomeDeckColors.muted;
    final label = [
      row.label,
      if (row.value != null) row.value!,
      if (row.checked) 'selected',
    ].join(', ');
    return Semantics(
      button: true,
      enabled: row.enabled,
      selected: selected,
      label: label,
      onTap: row.enabled ? onTap : null,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: row.enabled ? onTap : null,
        child: Container(
          margin: EdgeInsets.only(bottom: 6 * scale),
          padding: EdgeInsets.symmetric(
            horizontal: 12 * scale,
            vertical: 10 * scale,
          ),
          decoration: BoxDecoration(
            color: selected ? accent.withValues(alpha: 0.16) : null,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? accent : const Color(0x22FFFFFF),
              width: selected ? 2 : 1,
            ),
          ),
          child: Row(
            children: [
              if (row.swatch != null) ...[
                Container(
                  width: 18 * scale,
                  height: 18 * scale,
                  decoration: BoxDecoration(
                    color: row.swatch,
                    shape: BoxShape.circle,
                    border: Border.all(color: const Color(0x88FFFFFF)),
                  ),
                ),
                SizedBox(width: 10 * scale),
              ],
              Expanded(
                child: Text(
                  row.label,
                  style: TextStyle(
                    color: color,
                    fontWeight: FontWeight.w700,
                    fontSize: 15 * scale,
                  ),
                ),
              ),
              if (row.value != null)
                Text(
                  row.value!,
                  style: TextStyle(
                    color: row.enabled ? HomeDeckColors.muted : color,
                    fontWeight: FontWeight.w700,
                    fontSize: 13 * scale,
                  ),
                ),
              if (row.checked) ...[
                SizedBox(width: 8 * scale),
                Icon(Icons.check, color: accent, size: 18 * scale),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
