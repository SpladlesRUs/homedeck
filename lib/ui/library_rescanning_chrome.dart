import 'dart:io';

import 'package:homedeck/platform/windows_native_bridge.dart';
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
///
/// On Windows, mount/unmount also shows/hides the native
/// `library-rescanning` HWND peer (M59 FIX4–FIX6 / M60 FIX4; MethodChannel
/// WS_VISIBLE pre-create + native min-hold on Invoke; HoldTimer and
/// WM_GETOBJECT Destroy+suppress at empty rest; no late EMPTY_RESCAN Reveal)
/// so Ally can see busy even when Flutter Semantics lags the native
/// empty-rescan Invoke return.
class LibraryRescanningChrome extends StatefulWidget {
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
  State<LibraryRescanningChrome> createState() =>
      _LibraryRescanningChromeState();
}

class _LibraryRescanningChromeState extends State<LibraryRescanningChrome> {
  @override
  void initState() {
    super.initState();
    _setRescanningPeer(true);
  }

  @override
  void dispose() {
    _setRescanningPeer(false);
    super.dispose();
  }

  void _setRescanningPeer(bool visible) {
    if (!Platform.isWindows) {
      return;
    }
    // Fire-and-forget — peer is Ally Assist; failures must not block UI.
    // ignore: discarded_futures
    WindowsNativeBridge.setLibraryRescanningPeer(visible: visible);
  }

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
            horizontal: 14 * widget.metrics.scale,
            vertical: widget.compact
                ? 12 * widget.metrics.scale
                : 10 * widget.metrics.scale,
          ),
          child: Row(
            mainAxisSize:
                widget.compact ? MainAxisSize.min : MainAxisSize.max,
            children: [
              SizedBox(
                width: 18 * widget.metrics.scale,
                height: 18 * widget.metrics.scale,
                child: CircularProgressIndicator(
                  strokeWidth: 2.2 * widget.metrics.scale,
                  color: HomeDeckColors.cyan,
                ),
              ),
              SizedBox(width: 10 * widget.metrics.scale),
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
                          fontSize: 13 * widget.metrics.scale,
                        ),
                      ),
                    ),
                    SizedBox(height: 2 * widget.metrics.scale),
                    Text(
                      kLibraryRescanningHelp,
                      style: TextStyle(
                        color: HomeDeckColors.muted,
                        fontWeight: FontWeight.w500,
                        fontSize: 12 * widget.metrics.scale,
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

    if (!widget.padded) {
      return body;
    }
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20 * widget.metrics.scale,
        6 * widget.metrics.scale,
        20 * widget.metrics.scale,
        4 * widget.metrics.scale,
      ),
      child: body,
    );
  }
}
