import 'package:homedeck/core/focus_diagnostics.dart';
import 'package:homedeck/core/art_file_image.dart';

import 'dart:io';
import 'dart:math' as math;

import 'package:homedeck/core/appearance.dart';
import 'package:homedeck/core/generated_icon.dart';
import 'package:homedeck/core/models/app_record.dart';
import 'package:homedeck/ui/appearance_scope.dart';
import 'package:homedeck/ui/branding.dart';
import 'package:material_ui/material_ui.dart';

/// Decode width for tile covers: Steam's 600x900 art is downscaled on the
/// engine's decode thread so a page of tiles stays small in the image cache.
const tileCoverDecodeWidth = 360;

/// Decode bound for tile icons (exe icons are at most 256 px).
const tileIconDecodeSide = 256;

class AppTile extends StatelessWidget {
  const AppTile({
    super.key,
    required this.app,
    required this.metrics,
    required this.focused,
    required this.hovered,
    required this.moveMode,
    required this.onActivate,
    required this.onFocus,
    required this.onHover,
    this.iconFile,
    this.coverFile,
    this.autofocus = false,
    this.focusNode,
    this.onDragStarted,
    this.onDroppedOn,
    this.selectOnFocusGain = true,
    this.picked = false,
    this.hidden = false,
    this.homeBadge = false,
    this.homeFace = false,
  });

  final AppRecord app;

  /// M79: this tile is being carried in Home edit mode ([moveMode]).
  final bool picked;

  /// M82: a hidden game shown because of "Show hidden games": dimmed, with
  /// a hidden badge.
  final bool hidden;
  final bool homeBadge;
  final bool homeFace;

  /// False on M75 Carousel / XMB rows: a FocusNode that gains focus on its
  /// own (Flutter restoring focus to a node the same game shares with
  /// another column) must not move Home's selection. Taps and UIA focus
  /// still select.
  final bool selectOnFocusGain;
  final HomeDeckMetrics metrics;
  final bool focused;
  final bool hovered;
  final bool moveMode;
  final bool autofocus;
  final FocusNode? focusNode;
  final File? iconFile;

  /// Real box art (M65); drawn over the icon / generated face when set.
  final File? coverFile;
  final VoidCallback onActivate;
  final VoidCallback onFocus;
  final ValueChanged<bool> onHover;
  final VoidCallback? onDragStarted;
  final ValueChanged<String>? onDroppedOn;

  @override
  Widget build(BuildContext context) {
    var badgeWidth = 0.0;
    if (homeFace && AppearanceScope.of(context).platformIcons) {
      final p = TextPainter(
        text: TextSpan(
          text: platformBadgeLabel(app),
          style: DefaultTextStyle.of(context).style.merge(
            const TextStyle(
              fontSize: 9,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.5,
            ),
          ),
        ),
        textScaler: MediaQuery.textScalerOf(context),
        textDirection: Directionality.of(context),
        maxLines: 1,
      )..layout();
      badgeWidth = p.width + 18;
      p.dispose();
    }
    final base = TileFace(
      minContentWidth: badgeWidth,
      wide: homeBadge,
      metrics: metrics,
      focused: focused,
      hovered: hovered,
      child: Opacity(
        opacity: hidden ? 0.5 : 1,
        child: Stack(
          fit: StackFit.expand,
          children: [
            _InitialFace(name: app.displayName, color: colorForKey(app.id)),
            if (coverFile != null)
              Image(
                key: const ValueKey('tile-cover-art'),
                image: artImage(coverFile!, width: tileCoverDecodeWidth),
                fit: BoxFit.cover,
                gaplessPlayback: true,
                frameBuilder: (context, child, frame, sync) {
                  if (frame == null && !sync) {
                    return const SizedBox.shrink();
                  }
                  return child;
                },
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              )
            else if (iconFile != null)
              Image(
                // M84: extracted icons are small, but a user-picked icon
                // override can be any size; bound it like every other art.
                image: artImage(iconFile!, width: tileIconDecodeSide),
                fit: BoxFit.cover,
                gaplessPlayback: true,
                frameBuilder: (context, child, frame, sync) {
                  if (frame == null && !sync) {
                    return const SizedBox.shrink();
                  }
                  return child;
                },
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            if (AppearanceScope.of(context).platformIcons)
              Positioned(
                left: homeBadge ? 2 : 6,
                bottom: homeBadge ? 2 : 6,
                child: PlatformBadge(
                  label: platformBadgeLabel(app),
                  compact: homeBadge,
                ),
              ),
            if (hidden)
              Positioned(
                key: const ValueKey('tile-hidden-badge'),
                top: 6,
                left: 6,
                child: Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: HomeDeckColors.canvasDeep.withValues(alpha: 0.85),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(
                    Icons.visibility_off_rounded,
                    color: HomeDeckColors.ink,
                    size: 16,
                  ),
                ),
              ),
            if (app.favorite)
              const Positioned(
                top: 6,
                right: 6,
                child: Icon(
                  Icons.star_rounded,
                  color: HomeDeckColors.gold,
                  size: 16,
                ),
              ),
          ],
        ),
      ),
    );
    // M79 Home edit mode: every tile gets an outline; the carried one is
    // lifted with a thick accent border.
    final Widget visual = !moveMode
        ? base
        : Transform.scale(
            scale: picked ? 1.06 : 1,
            child: Container(
              key: Key(picked ? 'tile-picked' : 'tile-edit-outline'),
              foregroundDecoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14 * metrics.scale),
                border: Border.all(
                  color: picked
                      ? AppearanceScope.of(context).accent
                      : Colors.white54,
                  width: picked ? 4 : 1.5,
                ),
              ),
              decoration: picked
                  ? BoxDecoration(
                      borderRadius: BorderRadius.circular(14 * metrics.scale),
                      boxShadow: const [
                        BoxShadow(color: Colors.black54, blurRadius: 18),
                      ],
                    )
                  : null,
              child: base,
            ),
          );

    return Focus(
      focusNode: focusNode,
      autofocus: autofocus,
      onFocusChange: (hasFocus) {
        if (hasFocus) FocusDiagnostics.note('passive_game', node: focusNode.hashCode);
        if (hasFocus && !focused && selectOnFocusGain) {
          onFocus();
        }
      },
      child: Builder(
        builder: (context) {
          return MouseRegion(
            onEnter: (_) => onHover(true),
            onExit: (_) => onHover(false),
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              onTap: () {
                FocusDiagnostics.note('tap_game', node: focusNode.hashCode);
                Focus.of(context).requestFocus();
                onFocus();
                onActivate();
              },
              child: Semantics(
                label: app.displayName,
                button: true,
                // Ally UIA SetFocus must update app focus id (bare H / CTA).
                onDidGainAccessibilityFocus: () {
                  FocusDiagnostics.note('accessibility_game', node: focusNode.hashCode);
                  onFocus();
                },
                child: LongPressDraggable<String>(
                  data: app.id,
                  onDragStarted: onDragStarted,
                  feedback: Opacity(
                    opacity: 0.9,
                    child: SizedBox(width: 96, height: 96, child: visual),
                  ),
                  childWhenDragging: Opacity(opacity: 0.35, child: visual),
                  child: DragTarget<String>(
                    onWillAcceptWithDetails: (details) =>
                        details.data != app.id,
                    onAcceptWithDetails: (details) =>
                        onDroppedOn?.call(details.data),
                    builder: (context, _, _) => visual,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class AddTile extends StatelessWidget {
  const AddTile({
    super.key,
    required this.metrics,
    required this.focused,
    required this.hovered,
    required this.onActivate,
    required this.onFocus,
    required this.onHover,
    this.autofocus = false,
    this.focusNode,
  });

  final HomeDeckMetrics metrics;
  final bool focused;
  final bool hovered;
  final bool autofocus;
  final FocusNode? focusNode;
  final VoidCallback onActivate;
  final VoidCallback onFocus;
  final ValueChanged<bool> onHover;

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: focusNode,
      autofocus: autofocus,
      onFocusChange: (hasFocus) {
        if (hasFocus && !focused) {
          onFocus();
        }
      },
      child: Builder(
        builder: (context) {
          return MouseRegion(
            onEnter: (_) => onHover(true),
            onExit: (_) => onHover(false),
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              onTap: () {
                Focus.of(context).requestFocus();
                onFocus();
                onActivate();
              },
              child: Semantics(
                label: 'Add app',
                button: true,
                child: TileFace(
                  metrics: metrics,
                  focused: focused,
                  hovered: hovered,
                  child: ColoredBox(
                    color: const Color(0x33263A52),
                    child: Icon(
                      Icons.add_rounded,
                      size: 36 * metrics.scale,
                      color: AppearanceScope.of(context).accent,
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class EmptySlot extends StatelessWidget {
  const EmptySlot({
    super.key,
    required this.metrics,
    this.focused = false,
    this.hovered = false,
    this.moveMode = false,
    this.autofocus = false,
    this.focusNode,
    this.onActivate,
    this.onFocus,
    this.onHover,
  });

  final HomeDeckMetrics metrics;
  final bool focused;
  final bool hovered;
  final bool moveMode;
  final bool autofocus;
  final FocusNode? focusNode;
  final VoidCallback? onActivate;
  final VoidCallback? onFocus;
  final ValueChanged<bool>? onHover;

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: focusNode,
      autofocus: autofocus,
      onFocusChange: (hasFocus) {
        if (hasFocus) {
          onFocus?.call();
        }
      },
      child: Builder(
        builder: (context) {
          return MouseRegion(
            onEnter: (_) => onHover?.call(true),
            onExit: (_) => onHover?.call(false),
            cursor: onActivate == null
                ? MouseCursor.defer
                : SystemMouseCursors.click,
            child: GestureDetector(
              onTap: () {
                Focus.of(context).requestFocus();
                onFocus?.call();
                onActivate?.call();
              },
              child: Semantics(
                label: 'Empty slot',
                button: true,
                child: TileFace(
                  metrics: metrics,
                  focused: focused || moveMode && focused,
                  hovered: hovered,
                  child: ColoredBox(
                    color: HomeDeckColors.tileEmpty,
                    child: moveMode && focused
                        ? Icon(
                            Icons.open_with_rounded,
                            color: AppearanceScope.of(context).accent,
                            size: 22 * metrics.scale,
                          )
                        : const SizedBox.expand(),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class TileFace extends StatefulWidget {
  const TileFace({
    super.key,
    required this.metrics,
    required this.focused,
    required this.hovered,
    required this.child,
    this.wide = false,
    this.minContentWidth = 0,
  });

  /// Enlarged Home cells retain their width when height limits the face.
  final bool wide;
  final double minContentWidth;

  /// Lift when keyboard / gamepad / mouse focus lands on a tile.
  static const focusedScale = 1.08;

  /// Soft hover lift for mouse-over without focus.
  static const hoveredScale = 1.03;

  /// Default (HomeDeck preset, Sweep) colours of the animated focus ring.
  static List<Color> get focusRingColors =>
      const HomeDeckAppearance().ringColors();

  final HomeDeckMetrics metrics;
  final bool focused;
  final bool hovered;
  final Widget child;

  @override
  State<TileFace> createState() => TileFaceState();
}

class TileFaceState extends State<TileFace>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spin;

  @override
  void initState() {
    super.initState();
    _spin = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    );
  }

  /// Only the Sweep ring style animates.
  bool _sweep = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sweep = AppearanceScope.of(context).selectionStyle == 'sweep';
    _syncSpin();
  }

  @override
  void didUpdateWidget(TileFace oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncSpin();
  }

  void _syncSpin() {
    final run = widget.focused && _sweep;
    if (run && !_spin.isAnimating) {
      _spin.repeat();
    } else if (!run && _spin.isAnimating) {
      _spin.stop();
      _spin.reset();
    }
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @visibleForTesting
  AnimationController get spinController => _spin;

  @override
  Widget build(BuildContext context) {
    final focused = widget.focused;
    final appearance = AppearanceScope.of(context);
    final dynamicColor = appearance.dynamicBorders && focused
        ? DynamicBorderScope.of(context)
        : null;
    final ringColors = appearance.ringColors(dynamic: dynamicColor);
    final glow = ringColors.first;
    final sweep = appearance.selectionStyle == 'sweep';
    final scale = focused
        ? TileFace.focusedScale
        : (widget.hovered ? TileFace.hoveredScale : 1.0);
    final radius = 14 * widget.metrics.scale;
    final ring = 3.5 * widget.metrics.scale;
    return LayoutBuilder(
      builder: (context, constraints) {
        final side = math.min(constraints.maxWidth, constraints.maxHeight);
        return Center(
          child: AnimatedScale(
            scale: scale,
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOutCubic,
            child: AnimatedBuilder(
              animation: _spin,
              builder: (context, child) {
                // Gentle glow pulse so the ring reads as alive, not a still outline.
                final pulse = 0.5 + 0.5 * math.sin(_spin.value * math.pi * 2);
                return Container(
                  key: focused
                      ? const ValueKey('tile-focus-ring')
                      : const ValueKey('tile-face-calm'),
                  width: widget.wide
                      ? constraints.maxWidth
                      : math.min(
                          constraints.maxWidth,
                          math.max(side, widget.minContentWidth),
                        ),
                  height: side,
                  padding: EdgeInsets.all(focused ? ring : 0),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(radius + ring),
                    gradient: !focused
                        ? null
                        : sweep
                        ? SweepGradient(
                            transform: GradientRotation(
                              _spin.value * math.pi * 2,
                            ),
                            colors: ringColors,
                          )
                        : LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: ringColors,
                          ),
                    boxShadow: focused
                        ? [
                            BoxShadow(
                              color: glow.withValues(
                                alpha: 0.38 + pulse * 0.28,
                              ),
                              blurRadius: 12 + pulse * 8,
                              spreadRadius: 1,
                            ),
                            BoxShadow(
                              color: ringColors.last.withValues(
                                alpha: 0.12 + pulse * 0.16,
                              ),
                              blurRadius: 10,
                            ),
                          ]
                        : const [],
                  ),
                  child: child,
                );
              },
              child: ClipRRect(
                borderRadius: BorderRadius.circular(radius),
                child: widget.child,
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Store / console badge in a tile corner (Appearance → Platform icons).
class PlatformBadge extends StatelessWidget {
  const PlatformBadge({super.key, required this.label, this.compact = false});

  final String label;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('tile-platform-badge'),
      padding: EdgeInsets.symmetric(horizontal: 5, vertical: compact ? 0 : 2),
      decoration: BoxDecoration(
        color: const Color(0xCC0F1722),
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: const Color(0x55FFFFFF)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w800,
          fontSize: 9,
          // Keep the requested font size while removing surplus line leading
          // from short Home cells; raster tests guard the actual glyph ink.
          height: compact ? 1 : null,
          letterSpacing: 0.5,
        ),
      ),
    );
  }
}

class _InitialFace extends StatelessWidget {
  const _InitialFace({required this.name, required this.color});

  final String name;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [color, Color.lerp(color, Colors.black, 0.25)!],
        ),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Text(
            initialFor(name),
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w800,
              fontSize: 48,
            ),
          ),
        ),
      ),
    );
  }
}
