import 'package:homedeck/ui/branding.dart';
import 'package:homedeck/ui/intents.dart';
import 'package:material_ui/material_ui.dart';

/// Empty-state / help copy for the Background opacity panel (M30 Semantics).
const String kBackgroundOpacityHelpCopy =
    'Background opacity is a stub. The labeled values save an integer '
    'preference (0–100) only — wallpaper dimming is not wired yet. Matches '
    'iiSU Appearance default of 25%.';

/// Allowed stub values for [BackgroundOpacityPanel] (persisted preference).
const List<int> kBackgroundOpacityOptions = <int>[0, 25, 50, 75, 100];

/// Lightweight Background opacity panel (iiSU Appearance chrome).
/// Preference stub only — no wallpaper opacity rendering.
class BackgroundOpacityPanel extends StatelessWidget {
  const BackgroundOpacityPanel({
    super.key,
    required this.scale,
    required this.onClose,
    required this.opacity,
    required this.onSelect,
  });

  final double scale;
  final VoidCallback onClose;
  final int opacity;
  final ValueChanged<int> onSelect;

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
                key: const Key('background-opacity-panel'),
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
                                'Background opacity',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 22 * scale,
                                ),
                              ),
                            ),
                            Semantics(
                              key: const Key('background-opacity-close'),
                              button: true,
                              label: 'Close background opacity',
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
                          key: const Key('background-opacity-help'),
                          container: true,
                          label: kBackgroundOpacityHelpCopy,
                          excludeSemantics: true,
                          child: Text(
                            kBackgroundOpacityHelpCopy,
                            style: TextStyle(
                              color: HomeDeckColors.muted,
                              fontWeight: FontWeight.w600,
                              fontSize: 15 * scale,
                            ),
                          ),
                        ),
                        SizedBox(height: 20 * scale),
                        for (final option in kBackgroundOpacityOptions)
                          ListTile(
                            key: Key('background-opacity-$option'),
                            title: Text(
                              '$option%',
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                                fontSize: 15 * scale,
                              ),
                            ),
                            trailing: opacity == option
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
