import 'package:homedeck/ui/branding.dart';
import 'package:material_ui/material_ui.dart';

/// Visible first-pin guidance when Library has records but Home has zero pins
/// (M55). Completes Empty Home → Open Library → Rescan/Add → pin.
const String kLibraryPinHomeCopy = 'No games on Home yet';

/// Help line under [kLibraryPinHomeCopy].
const String kLibraryPinHomeHelp = 'Focus a game, then pin it with Add to Home';

/// CTA label — same path as menu / Details Add to Home and bare `H`.
const String kLibraryPinHomeCtaLabel = 'Add to Home';

/// Compact in-Library banner when Home is empty and Library is not.
/// CTA wires to existing [PinFocusedToHomeIntent] / `_pinFocusedToHome`.
class LibraryPinHomeHint extends StatelessWidget {
  const LibraryPinHomeHint({
    super.key,
    required this.metrics,
    required this.onAddToHome,
    this.padded = true,
  });

  final HomeDeckMetrics metrics;
  final VoidCallback onAddToHome;

  /// When false, skip outer horizontal inset (folder interior already pads).
  final bool padded;

  @override
  Widget build(BuildContext context) {
    // explicitChildNodes so copy Semantics is not swallowed (Ally UIA / M30).
    return Semantics(
      key: const Key('library-pin-home'),
      label: 'Pin to Home',
      explicitChildNodes: true,
      child: Padding(
        padding: padded
            ? EdgeInsets.fromLTRB(
                20 * metrics.scale,
                6 * metrics.scale,
                20 * metrics.scale,
                4 * metrics.scale,
              )
            : EdgeInsets.symmetric(vertical: 4 * metrics.scale),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: const Color(0xCC0F1722),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: HomeDeckColors.cyan.withValues(alpha: 0.45),
            ),
          ),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: 14 * metrics.scale,
              vertical: 10 * metrics.scale,
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final stacked =
                    constraints.maxWidth <
                    MediaQuery.textScalerOf(context).scale(400 * metrics.scale);
                return Flex(
                  direction: stacked ? Axis.vertical : Axis.horizontal,
                  crossAxisAlignment: stacked
                      ? CrossAxisAlignment.start
                      : CrossAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.push_pin_outlined,
                      color: HomeDeckColors.cyan,
                      size: 20 * metrics.scale,
                    ),
                    SizedBox(
                      width: stacked ? 0 : 10 * metrics.scale,
                      height: stacked ? 10 * metrics.scale : 0,
                    ),
                    Flexible(
                      flex: stacked ? 0 : 1,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Semantics(
                            key: const Key('library-pin-home-copy'),
                            label: kLibraryPinHomeCopy,
                            excludeSemantics: true,
                            child: Text(
                              kLibraryPinHomeCopy,
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                                fontSize: 13 * metrics.scale,
                              ),
                            ),
                          ),
                          SizedBox(height: 2 * metrics.scale),
                          Text(
                            kLibraryPinHomeHelp,
                            style: TextStyle(
                              color: HomeDeckColors.muted,
                              fontWeight: FontWeight.w500,
                              fontSize: 12 * metrics.scale,
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(
                      width: stacked ? 0 : 10 * metrics.scale,
                      height: stacked ? 10 * metrics.scale : 0,
                    ),
                    // ExcludeFocus: CTA must not steal tile focus before pin
                    // (Ally UIA Invoke / tap would clear Shortcuts focus).
                    // excludeSemantics: one UIA button with onTap (M30/M52).
                    ExcludeFocus(
                      child: Semantics(
                        key: const Key('library-pin-home-cta'),
                        button: true,
                        label: kLibraryPinHomeCtaLabel,
                        excludeSemantics: true,
                        onTap: onAddToHome,
                        child: FilledButton(
                          onPressed: onAddToHome,
                          style: FilledButton.styleFrom(
                            backgroundColor: HomeDeckColors.cyanDeep,
                            foregroundColor: Colors.white,
                            padding: EdgeInsets.symmetric(
                              horizontal: 14 * metrics.scale,
                              vertical: 8 * metrics.scale,
                            ),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          child: Text(
                            kLibraryPinHomeCtaLabel,
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 13 * metrics.scale,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
