import 'package:homedeck/ui/branding.dart';
import 'package:homedeck/ui/intents.dart';
import 'package:material_ui/material_ui.dart';

/// Empty-state / help copy for the Font selection panel (M30 Semantics).
const String kFontSelectionHelpCopy =
    'Font selection is a stub. System, Cal Sans, and Rounded are labels only '
    '— picking a row saves a preference string and does not change the real '
    'app typography. No custom font loading or asset packs.';

/// Allowed stub values for [FontSelectionPanel] (persisted preference).
const List<String> kFontSelectionOptions = <String>[
  'system',
  'cal-sans',
  'rounded',
];

/// Display labels for [kFontSelectionOptions] (iiSU Appearance chrome).
const Map<String, String> kFontSelectionLabels = <String, String>{
  'system': 'System',
  'cal-sans': 'Cal Sans',
  'rounded': 'Rounded',
};

/// Lightweight Font selection panel (iiSU Appearance chrome).
/// Preference stub only — no font loading or typography changes.
class FontSelectionPanel extends StatelessWidget {
  const FontSelectionPanel({
    super.key,
    required this.scale,
    required this.onClose,
    required this.selected,
    required this.onSelect,
  });

  final double scale;
  final VoidCallback onClose;
  final String selected;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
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
          color: Colors.black.withValues(alpha: 0.45),
          child: Align(
            alignment: Alignment.centerRight,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: 420 * scale,
                minWidth: 320 * scale,
              ),
              child: Material(
                key: const Key('font-selection-panel'),
                color: const Color(0xFF1B2433),
                elevation: 8,
                shape: const RoundedRectangleBorder(
                  borderRadius: BorderRadius.horizontal(
                    left: Radius.circular(24),
                  ),
                  side: BorderSide(color: HomeDeckColors.cyan, width: 2),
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
                                'Font selection',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 22 * scale,
                                ),
                              ),
                            ),
                            Semantics(
                              key: const Key('font-selection-close'),
                              button: true,
                              label: 'Close font selection',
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
                          key: const Key('font-selection-help'),
                          container: true,
                          label: kFontSelectionHelpCopy,
                          excludeSemantics: true,
                          child: Text(
                            kFontSelectionHelpCopy,
                            style: TextStyle(
                              color: HomeDeckColors.muted,
                              fontWeight: FontWeight.w600,
                              fontSize: 15 * scale,
                            ),
                          ),
                        ),
                        SizedBox(height: 20 * scale),
                        for (final option in kFontSelectionOptions)
                          ListTile(
                            key: Key('font-selection-$option'),
                            title: Text(
                              kFontSelectionLabels[option]!,
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                                fontSize: 15 * scale,
                              ),
                            ),
                            trailing: selected == option
                                ? const Icon(
                                    Icons.check,
                                    color: HomeDeckColors.cyan,
                                  )
                                : null,
                            onTap: () => onSelect(option),
                          ),
                        const Spacer(),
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
