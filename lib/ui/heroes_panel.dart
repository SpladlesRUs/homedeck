import 'package:homedeck/ui/branding.dart';
import 'package:homedeck/ui/intents.dart';
import 'package:material_ui/material_ui.dart';

/// Empty-state / help copy for the Heroes panel (M30 Semantics).
const String kHeroesHelpCopy =
    'The focused game\'s hero art fills the background. It comes from local '
    'Steam and GOG Galaxy files or a cover/hero image in HomeDeck\'s art '
    'folder; games without art keep the colour backdrop. Off shows a soft, '
    'dimmed hero; on shows it sharp and bright.';

/// Lightweight Heroes panel (iiSU Appearance chrome). The toggle switches
/// the backdrop hero between soft (off) and sharp (on); see `ArtBackdrop`.
class HeroesPanel extends StatelessWidget {
  const HeroesPanel({
    super.key,
    required this.scale,
    required this.onClose,
    required this.enabled,
    required this.onToggle,
  });

  final double scale;
  final VoidCallback onClose;
  final bool enabled;
  final VoidCallback onToggle;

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
                key: const Key('heroes-panel'),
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
                                'Heroes',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 22 * scale,
                                ),
                              ),
                            ),
                            Semantics(
                              key: const Key('heroes-close'),
                              button: true,
                              label: 'Close heroes',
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
                          key: const Key('heroes-help'),
                          container: true,
                          label: kHeroesHelpCopy,
                          excludeSemantics: true,
                          child: Text(
                            kHeroesHelpCopy,
                            style: TextStyle(
                              color: HomeDeckColors.muted,
                              fontWeight: FontWeight.w600,
                              fontSize: 15 * scale,
                            ),
                          ),
                        ),
                        SizedBox(height: 20 * scale),
                        ListTile(
                          key: const Key('heroes-toggle'),
                          title: Text(
                            'Heroes',
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                              fontSize: 15 * scale,
                            ),
                          ),
                          trailing: enabled
                              ? const Icon(
                                  Icons.check,
                                  color: HomeDeckColors.cyan,
                                )
                              : null,
                          onTap: onToggle,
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
