import 'package:homedeck/ui/branding.dart';
import 'package:material_ui/material_ui.dart';

/// Visible copy while Library Rescan all / store rescans run (M58-core).
const String kLibraryRescanningCopy = 'Rescanning libraries\u2026';

/// Help line under [kLibraryRescanningCopy].
const String kLibraryRescanningHelp =
    'Scanning Steam and other stores — this can take a moment';

/// Compact in-Library busy banner so a multi-store Rescan all does not look
/// hung. Ally UIA AutomationId is `library-rescanning` via
/// [Semantics.identifier] (Key alone is not reliable on Windows). Not an
/// overlay — Esc / dock stay available.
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
    // Ally UIA: expose AutomationId (identifier) + Name. Widget Key alone is
    // not a reliable Windows AutomationId (same pattern as TileMenu rows).
    final body = Semantics(
      key: const Key('library-rescanning'),
      identifier: 'library-rescanning',
      container: true,
      label: kLibraryRescanningCopy,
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
