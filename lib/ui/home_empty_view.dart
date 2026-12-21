import 'package:homedeck/ui/branding.dart';
import 'package:material_ui/material_ui.dart';

/// Visible empty-state copy when Home has zero pins (M52).
const String kHomeEmptyCopy = 'No games pinned yet';

/// Help line under [kHomeEmptyCopy].
const String kHomeEmptyHelp = 'Open Library to add or pin a game';

/// Primary CTA label for zero-pin Home.
const String kHomeEmptyCtaLabel = 'Open Library';

/// Home tab empty chrome when there are zero pins — not a silent black grid.
/// CTA opens the existing Library dock tab (no new WH_KEYBOARD_LL keys).
class HomeEmptyView extends StatelessWidget {
  const HomeEmptyView({
    super.key,
    required this.metrics,
    required this.onOpenLibrary,
  });

  final HomeDeckMetrics metrics;
  final VoidCallback onOpenLibrary;

  @override
  Widget build(BuildContext context) {
    // explicitChildNodes so empty-copy Semantics is not swallowed by the
    // title merge (Ally UIA / M30 pattern).
    return Semantics(
      key: const Key('home-empty'),
      label: 'Home',
      explicitChildNodes: true,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Keep the CTA visible when enlarged chrome leaves little height.
            // Only the explanatory content scrolls; its text scale is retained.
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.home_rounded,
                      color: HomeDeckColors.muted,
                      size: 48 * metrics.scale,
                    ),
                    SizedBox(height: 12 * metrics.scale),
                    Text(
                      'Home',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 22 * metrics.scale,
                      ),
                    ),
                    SizedBox(height: 6 * metrics.scale),
                    Semantics(
                      key: const Key('home-empty-copy'),
                      label: kHomeEmptyCopy,
                      excludeSemantics: true,
                      child: Text(
                        kHomeEmptyCopy,
                        style: TextStyle(
                          color: HomeDeckColors.muted,
                          fontWeight: FontWeight.w600,
                          fontSize: 14 * metrics.scale,
                        ),
                      ),
                    ),
                    SizedBox(height: 4 * metrics.scale),
                    Text(
                      kHomeEmptyHelp,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: HomeDeckColors.muted,
                        fontWeight: FontWeight.w500,
                        fontSize: 13 * metrics.scale,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SizedBox(height: 18 * metrics.scale),
            Semantics(
              key: const Key('home-empty-cta'),
              button: true,
              label: kHomeEmptyCtaLabel,
              onTap: onOpenLibrary,
              child: FilledButton(
                onPressed: onOpenLibrary,
                style: FilledButton.styleFrom(
                  backgroundColor: HomeDeckColors.cyanDeep,
                  foregroundColor: Colors.white,
                  padding: EdgeInsets.symmetric(
                    horizontal: 22 * metrics.scale,
                    vertical: 12 * metrics.scale,
                  ),
                ),
                child: Text(
                  kHomeEmptyCtaLabel,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 15 * metrics.scale,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
