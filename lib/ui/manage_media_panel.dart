import 'package:homedeck/ui/branding.dart';
import 'package:homedeck/ui/intents.dart';
import 'package:material_ui/material_ui.dart';

/// Help copy for the Manage Media panel (M30 Semantics).
///
/// Local artwork only: no scrapers, network calls, or third-party API keys.
const String kManageMediaHelpCopy =
    'Artwork comes from files already saved with each game. Missing art '
    'stays a generated tile. Select a game and open Details → Manage Media '
    'to choose or reset its cover, hero, logo and icon. Pictures, Downloads '
    'and recent folders are available with the controller.';

/// Lightweight Manage Media panel (iiSU Customize Platforms chrome).
/// Help copy plus an optional hints stub — no artwork fetch or replace.
class ManageMediaPanel extends StatelessWidget {
  const ManageMediaPanel({
    super.key,
    required this.scale,
    required this.onClose,
    required this.hintsEnabled,
    required this.onToggleHints,
  });

  final double scale;
  final VoidCallback onClose;
  final bool hintsEnabled;
  final VoidCallback onToggleHints;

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
                key: const Key('manage-media-panel'),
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
                                'Manage Media',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 22 * scale,
                                ),
                              ),
                            ),
                            Semantics(
                              key: const Key('manage-media-close'),
                              button: true,
                              label: 'Close manage media',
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
                          key: const Key('manage-media-help'),
                          container: true,
                          label: kManageMediaHelpCopy,
                          excludeSemantics: true,
                          child: Text(
                            kManageMediaHelpCopy,
                            style: TextStyle(
                              color: HomeDeckColors.muted,
                              fontWeight: FontWeight.w600,
                              fontSize: 15 * scale,
                            ),
                          ),
                        ),
                        SizedBox(height: 20 * scale),
                        ListTile(
                          key: const Key('manage-media-toggle'),
                          title: Text(
                            'Show media hints',
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                              fontSize: 15 * scale,
                            ),
                          ),
                          trailing: hintsEnabled
                              ? const Icon(
                                  Icons.check,
                                  color: HomeDeckColors.cyan,
                                )
                              : null,
                          onTap: onToggleHints,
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
