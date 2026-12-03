import 'package:homedeck/ui/branding.dart';
import 'package:material_ui/material_ui.dart';

/// Visible empty-state copy when Library has zero records (M54).
const String kLibraryEmptyCopy = 'No games in Library yet';

/// Help line under [kLibraryEmptyCopy].
const String kLibraryEmptyHelp =
    'Add a game or rescan Steam and other stores';

/// Primary CTA label for zero-record Library.
const String kLibraryEmptyCtaLabel = 'Add game';

/// Secondary CTA label — existing Rescan all import path.
const String kLibraryEmptyRescanLabel = 'Rescan all';

/// Library tab empty chrome when there are zero apps — not a silent blank
/// list. CTAs open existing Add game / Rescan all flows (no new WH_KEYBOARD_LL).
class LibraryEmptyView extends StatelessWidget {
  const LibraryEmptyView({
    super.key,
    required this.metrics,
    required this.onAddGame,
    this.onRescanAll,
    this.rescanning = false,
  });

  final HomeDeckMetrics metrics;
  final VoidCallback onAddGame;
  final VoidCallback? onRescanAll;

  /// M58-core: hide CTAs while Library shell shows busy banner (rescanning
  /// chrome mounts above this view so Empty → folders cannot drop it).
  final bool rescanning;

  @override
  Widget build(BuildContext context) {
    // explicitChildNodes so empty-copy Semantics is not swallowed by the
    // title merge (Ally UIA / M30 pattern).
    return Semantics(
      key: const Key('library-empty'),
      label: 'Library',
      explicitChildNodes: true,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.apps_rounded,
              color: HomeDeckColors.muted,
              size: 48 * metrics.scale,
            ),
            SizedBox(height: 12 * metrics.scale),
            Text(
              'Library',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w800,
                fontSize: 22 * metrics.scale,
              ),
            ),
            SizedBox(height: 6 * metrics.scale),
            Semantics(
              key: const Key('library-empty-copy'),
              label: kLibraryEmptyCopy,
              excludeSemantics: true,
              child: Text(
                kLibraryEmptyCopy,
                style: TextStyle(
                  color: HomeDeckColors.muted,
                  fontWeight: FontWeight.w600,
                  fontSize: 14 * metrics.scale,
                ),
              ),
            ),
            SizedBox(height: 4 * metrics.scale),
            Text(
              kLibraryEmptyHelp,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: HomeDeckColors.muted,
                fontWeight: FontWeight.w500,
                fontSize: 13 * metrics.scale,
              ),
            ),
            // Busy banner lives on LibraryView shell (M58 FIX3). Hide CTAs
            // while rescanning so Rescan cannot double-fire.
            if (!rescanning) ...[
              SizedBox(height: 18 * metrics.scale),
              // Ally UIA (M59 FIX2): one Semantics node owns identifier +
              // button + label + onTap. GestureDetector is hit-only
              // (excludeFromSemantics) so it cannot spawn a second Invokable
              // without AutomationId. Windows still needs
              // AccessibilityMode::IAccessibleEx (main.cpp) for identifier →
              // AutomationId; Dart alone left AID empty @ 232aed0.
              Semantics(
                key: const Key('library-empty-cta'),
                identifier: 'library-empty-cta',
                container: true,
                button: true,
                label: kLibraryEmptyCtaLabel,
                onTap: onAddGame,
                excludeSemantics: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  excludeFromSemantics: true,
                  onTap: onAddGame,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: HomeDeckColors.cyanDeep,
                      borderRadius: BorderRadius.circular(20 * metrics.scale),
                    ),
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: 22 * metrics.scale,
                        vertical: 12 * metrics.scale,
                      ),
                      child: Text(
                        kLibraryEmptyCtaLabel,
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 15 * metrics.scale,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (onRescanAll != null) ...[
                SizedBox(height: 10 * metrics.scale),
                Semantics(
                  key: const Key('library-empty-rescan'),
                  identifier: 'library-empty-rescan',
                  container: true,
                  button: true,
                  label: kLibraryEmptyRescanLabel,
                  onTap: onRescanAll,
                  excludeSemantics: true,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    excludeFromSemantics: true,
                    onTap: onRescanAll,
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: 12 * metrics.scale,
                        vertical: 8 * metrics.scale,
                      ),
                      child: Text(
                        kLibraryEmptyRescanLabel,
                        style: TextStyle(
                          color: HomeDeckColors.cyan,
                          fontWeight: FontWeight.w700,
                          fontSize: 14 * metrics.scale,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}
