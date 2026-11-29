import 'package:homedeck/ui/branding.dart';
import 'package:homedeck/ui/intents.dart';
import 'package:material_ui/material_ui.dart';

/// Empty-state / help copy for the Layout selection panel (M30 Semantics).
const String kLayoutSelectionHelpCopy =
    'Layout selection is a stub. Standard, Carousel, and XMB are labels only '
    '— picking a row saves a preference string and does not change the real '
    'Home layout engine.';

/// Allowed stub values for [LayoutSelectionPanel] (persisted preference).
const List<String> kLayoutSelectionOptions = <String>[
  'standard',
  'carousel',
  'xmb',
];

/// Display labels for [kLayoutSelectionOptions] (iiSU Customize chrome).
const Map<String, String> kLayoutSelectionLabels = <String, String>{
  'standard': 'Standard',
  'carousel': 'Carousel',
  'xmb': 'XMB',
};

/// Lightweight Layout selection panel (iiSU Customize chrome).
/// Preference stub only — no carousel/XMB rendering.
class LayoutSelectionPanel extends StatelessWidget {
  const LayoutSelectionPanel({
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
                key: const Key('layout-selection-panel'),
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
                                'Layout selection',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 22 * scale,
                                ),
                              ),
                            ),
                            Semantics(
                              key: const Key('layout-selection-close'),
                              button: true,
                              label: 'Close layout selection',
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
                          key: const Key('layout-selection-help'),
                          container: true,
                          label: kLayoutSelectionHelpCopy,
                          excludeSemantics: true,
                          child: Text(
                            kLayoutSelectionHelpCopy,
                            style: TextStyle(
                              color: HomeDeckColors.muted,
                              fontWeight: FontWeight.w600,
                              fontSize: 15 * scale,
                            ),
                          ),
                        ),
                        SizedBox(height: 20 * scale),
                        for (final option in kLayoutSelectionOptions)
                          ListTile(
                            key: Key('layout-selection-$option'),
                            title: Text(
                              kLayoutSelectionLabels[option]!,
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
