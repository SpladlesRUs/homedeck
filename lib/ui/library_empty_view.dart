import 'dart:io';

import 'package:homedeck/platform/windows_native_bridge.dart';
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
class LibraryEmptyView extends StatefulWidget {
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
  State<LibraryEmptyView> createState() => _LibraryEmptyViewState();
}

class _LibraryEmptyViewState extends State<LibraryEmptyView> {
  @override
  void initState() {
    super.initState();
    _syncEmptyRescanPeer();
  }

  @override
  void didUpdateWidget(covariant LibraryEmptyView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.onRescanAll != widget.onRescanAll ||
        oldWidget.rescanning != widget.rescanning) {
      _syncEmptyRescanPeer();
    }
  }

  @override
  void dispose() {
    _setEmptyRescanPeer(false);
    super.dispose();
  }

  bool get _peerShouldShow =>
      widget.onRescanAll != null && !widget.rescanning;

  void _syncEmptyRescanPeer() => _setEmptyRescanPeer(_peerShouldShow);

  void _setEmptyRescanPeer(bool visible) {
    if (!Platform.isWindows) {
      return;
    }
    // Fire-and-forget — peer is Ally Assist; failures must not block UI.
    // ignore: discarded_futures
    WindowsNativeBridge.setEmptyRescanPeer(visible: visible);
  }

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
              size: 48 * widget.metrics.scale,
            ),
            SizedBox(height: 12 * widget.metrics.scale),
            Text(
              'Library',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w800,
                fontSize: 22 * widget.metrics.scale,
              ),
            ),
            SizedBox(height: 6 * widget.metrics.scale),
            Semantics(
              key: const Key('library-empty-copy'),
              label: kLibraryEmptyCopy,
              excludeSemantics: true,
              child: Text(
                kLibraryEmptyCopy,
                style: TextStyle(
                  color: HomeDeckColors.muted,
                  fontWeight: FontWeight.w600,
                  fontSize: 14 * widget.metrics.scale,
                ),
              ),
            ),
            SizedBox(height: 4 * widget.metrics.scale),
            Text(
              kLibraryEmptyHelp,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: HomeDeckColors.muted,
                fontWeight: FontWeight.w500,
                fontSize: 13 * widget.metrics.scale,
              ),
            ),
            // Busy banner lives on LibraryView shell (M58 FIX3). Hide CTAs
            // while rescanning so Rescan cannot double-fire.
            if (!widget.rescanning) ...[
              SizedBox(height: 18 * widget.metrics.scale),
              // Keep Dart Semantics Invokable for Name fallback + widget
              // tests. Real Ally AutomationId comes from the native HWND
              // peer (see _syncEmptyRescanPeer) — Flutter Semantics.identifier
              // never reaches System.Windows.Automation AutomationId on Ally X
              // even with AccessibilityMode::IAccessibleEx (@ cae5652).
              Semantics(
                key: const Key('library-empty-cta'),
                identifier: 'library-empty-cta',
                container: true,
                button: true,
                label: kLibraryEmptyCtaLabel,
                onTap: widget.onAddGame,
                excludeSemantics: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  excludeFromSemantics: true,
                  onTap: widget.onAddGame,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: HomeDeckColors.cyanDeep,
                      borderRadius:
                          BorderRadius.circular(20 * widget.metrics.scale),
                    ),
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: 22 * widget.metrics.scale,
                        vertical: 12 * widget.metrics.scale,
                      ),
                      child: Text(
                        kLibraryEmptyCtaLabel,
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 15 * widget.metrics.scale,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (widget.onRescanAll != null) ...[
                SizedBox(height: 10 * widget.metrics.scale),
                // Visual CTA only. Ally Invokes the native HWND peer
                // (AutomationId=library-empty-rescan). A Flutter Semantics
                // Button/InvokePattern here duals the peer (Ally FIX4 FAIL
                // @ 46ac830: stock Name=`Rescan all` + native peer coexist).
                ExcludeSemantics(
                  child: GestureDetector(
                    key: const Key('library-empty-rescan'),
                    behavior: HitTestBehavior.opaque,
                    onTap: widget.onRescanAll,
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: 12 * widget.metrics.scale,
                        vertical: 8 * widget.metrics.scale,
                      ),
                      child: Text(
                        kLibraryEmptyRescanLabel,
                        style: TextStyle(
                          color: HomeDeckColors.cyan,
                          fontWeight: FontWeight.w700,
                          fontSize: 14 * widget.metrics.scale,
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
