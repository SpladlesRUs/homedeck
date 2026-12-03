import 'package:homedeck/ui/branding.dart';
import 'package:material_ui/material_ui.dart';

/// Visible copy / UIA Name while Library Rescan all / store rescans run
/// (M58-core). Ally Test-UiaLabel uses ASCII three dots `...` (not U+2026).
const String kLibraryRescanningCopy = 'Rescanning libraries...';

/// Help line under [kLibraryRescanningCopy].
const String kLibraryRescanningHelp =
    'Scanning Steam and other stores — this can take a moment';

/// Compact in-Library busy banner so a multi-store Rescan all does not look
/// hung. Ally busy detect (after Invoke returns): Name exact/prefix
/// `Rescanning libraries...`, then Contains `Rescanning libraries`, then
/// AutomationId exact `library-rescanning` OR `library-rescanning-copy`.
/// Not an overlay — Esc / dock stay available.
class LibraryRescanningChrome extends StatelessWidget {
  const LibraryRescanningChrome({
    super.key,
    required this.metrics,
    this.padded = true,
    this.compact = false,
  });

  final HomeDeckMetrics metrics;

  /// When false, skip outer horizontal inset (folder / empty already pads).
  final bool padded;

  /// Tighter layout for Empty Library (centered column).
  final bool compact;

  @override
  Widget build(BuildContext context) {
    // Ally UIA (FIX3 steer): no excludeSemantics on busy root (dropped from
    // Descendants). Name = ASCII `Rescanning libraries...`. AutomationIds
    // `library-rescanning` (root) and `library-rescanning-copy` (title).
    final body = Semantics(
      key: const Key('library-rescanning'),
      identifier: 'library-rescanning',
      liveRegion: true,
      label: kLibraryRescanningCopy,
      container: true,
      explicitChildNodes: true,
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
            vertical: compact ? 12 * metrics.scale : 10 * metrics.scale,
          ),
          child: Row(
            mainAxisSize: compact ? MainAxisSize.min : MainAxisSize.max,
            children: [
              SizedBox(
                width: 18 * metrics.scale,
                height: 18 * metrics.scale,
                child: CircularProgressIndicator(
                  strokeWidth: 2.2 * metrics.scale,
                  color: HomeDeckColors.cyan,
                ),
              ),
              SizedBox(width: 10 * metrics.scale),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Title AutomationId for Ally check #3; excludeSemantics
                    // keeps Name = ASCII copy (child Text would otherwise
                    // duplicate-merge). Busy root above stays without
                    // excludeSemantics so the banner stays in Descendants.
                    Semantics(
                      key: const Key('library-rescanning-copy'),
                      identifier: 'library-rescanning-copy',
                      label: kLibraryRescanningCopy,
                      excludeSemantics: true,
                      child: Text(
                        kLibraryRescanningCopy,
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 13 * metrics.scale,
                        ),
                      ),
                    ),
                    SizedBox(height: 2 * metrics.scale),
                    Text(
                      kLibraryRescanningHelp,
                      style: TextStyle(
                        color: HomeDeckColors.muted,
                        fontWeight: FontWeight.w500,
                        fontSize: 12 * metrics.scale,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );

    if (!padded) {
      return body;
    }
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20 * metrics.scale,
        6 * metrics.scale,
        20 * metrics.scale,
        4 * metrics.scale,
      ),
      child: body,
    );
  }
}
