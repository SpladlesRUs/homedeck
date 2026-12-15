import 'dart:math' as math;

import 'package:homedeck/core/appearance.dart';
import 'package:homedeck/core/home_layouts.dart';
import 'package:homedeck/core/library_controller.dart';
import 'package:homedeck/core/models/app_record.dart';
import 'package:homedeck/ui/app_tile.dart';
import 'package:homedeck/ui/appearance_scope.dart';
import 'package:homedeck/ui/branding.dart';
import 'package:homedeck/ui/library_view.dart';
import 'package:homedeck/ui/platform_folder.dart';
import 'package:material_ui/material_ui.dart';

/// M75 Carousel Home: the pinned games as one row of large box-art tiles.
/// The focused tile is bigger and sits in the centre; its title is under
/// it. The hero backdrop behind is drawn by Home (same as Standard).
/// Only the tiles near the focus are built, so a long row stays cheap.
class CarouselHome extends StatelessWidget {
  const CarouselHome({
    super.key,
    required this.controller,
    required this.metrics,
    required this.pins,
    required this.focusedId,
    required this.hoveredId,
    required this.focusNodeFor,
    required this.onFocus,
    required this.onHover,
    required this.onLaunch,
    this.header,
    this.ringOnRow = true,
    this.onOpenCollection,
  });

  final LibraryController controller;
  final HomeDeckMetrics metrics;

  /// Home pins in slot order: games and (M86) collections.
  final List<HomePin> pins;

  /// M86: A / a tap on a collection (its slot id).
  final ValueChanged<String>? onOpenCollection;
  final String? focusedId;
  final String? hoveredId;
  final FocusNode Function(String id) focusNodeFor;
  final ValueChanged<String> onFocus;
  final ValueChanged<String?> onHover;
  final ValueChanged<AppRecord> onLaunch;

  /// M76 "Jump back in" strip shown above the row (null hides it).
  final Widget? header;

  /// False while a strip card has focus: the row keeps its position but
  /// shows no ring.
  final bool ringOnRow;

  /// Tiles built on each side of the focused one.
  static const reach = 4;

  /// Focused tile size relative to the others.
  static const focusScale = 1.45;

  @override
  Widget build(BuildContext context) {
    final appearance = AppearanceScope.of(context);
    final apps = pins;
    final focused = math.max(0, apps.indexWhere((pin) => pin.id == focusedId));
    final pin = apps.isEmpty ? null : apps[focused];
    final scale = metrics.scale;
    return Column(
      key: const Key('carousel-home'),
      children: [
        if (header != null) ...[header!, SizedBox(height: 6 * scale)],
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              final height = constraints.maxHeight;
              final base = math.min(height / focusScale * 0.86, width / 6.2);
              final big = base * focusScale;
              final gap = 22 * scale;
              final centerX = width / 2;
              final centerY = height / 2;
              final first = math.max(0, focused - reach);
              final last = math.min(apps.length - 1, focused + reach);
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  for (var i = first; i <= last; i++)
                    _positioned(
                      index: i,
                      focused: focused,
                      base: base,
                      big: big,
                      gap: gap,
                      centerX: centerX,
                      centerY: centerY,
                    ),
                ],
              );
            },
          ),
        ),
        SizedBox(height: 10 * scale),
        if (pin != null) ...[
          Text(
            pin.title,
            key: const Key('carousel-title'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: appearance.text,
              fontWeight: FontWeight.w800,
              fontSize: 30 * scale,
              shadows: const [Shadow(blurRadius: 12, color: Colors.black54)],
            ),
          ),
          SizedBox(height: 4 * scale),
          Text(
            '${pin.app != null ? platformBadgeLabel(pin.app!) : 'Collection  ·  ${pin.collection!.apps.length} games'}'
            '  ·  ${focused + 1} / ${apps.length}',
            key: const Key('carousel-subtitle'),
            style: TextStyle(
              color: HomeDeckColors.muted,
              fontWeight: FontWeight.w700,
              fontSize: 15 * scale,
            ),
          ),
        ],
        SizedBox(height: 8 * scale),
        Text(
          'D-pad move  ·  LB / RB jump  ·  A play  ·  − details',
          style: TextStyle(
            color: HomeDeckColors.muted,
            fontWeight: FontWeight.w600,
            fontSize: 12 * scale,
          ),
        ),
        SizedBox(height: 6 * scale),
      ],
    );
  }

  Widget _positioned({
    required int index,
    required int focused,
    required double base,
    required double big,
    required double gap,
    required double centerX,
    required double centerY,
  }) {
    final pin = pins[index];
    final isFocused = index == focused;
    final offset = index - focused;
    final size = isFocused ? big : base;
    // Neighbours sit a gap away from the focused tile's edge.
    final double left;
    if (offset == 0) {
      left = centerX - big / 2;
    } else if (offset > 0) {
      left = centerX + big / 2 + gap + (offset - 1) * (base + gap);
    } else {
      left = centerX - big / 2 + offset * (base + gap);
    }
    final distance = offset.abs();
    final app = pin.app;
    final collection = pin.collection;
    final Widget tile;
    if (app == null) {
      tile = HomeCollectionTile(
        key: ValueKey('carousel-tile-${pin.id}'),
        title: collection!.title,
        count: collection.apps.length,
        covers: collectionCoverFiles(controller, collection),
        metrics: metrics,
        focused: isFocused && ringOnRow,
        hovered: hoveredId == pin.id,
        selectOnFocusGain: false,
        showName: false,
        focusNode: focusNodeFor(pin.id),
        onActivate: () => onOpenCollection?.call(pin.id),
        onFocus: () => onFocus(pin.id),
        onHover: (hover) => onHover(hover ? pin.id : null),
      );
    } else {
      tile = AppTile(
        key: ValueKey('carousel-tile-${app.id}'),
        app: app,
        metrics: metrics,
        iconFile: controller.iconFile(app),
        coverFile: controller.artFor(app)?.artCover,
        hidden: controller.isHidden(app.id),
        focused: isFocused && ringOnRow,
        hovered: hoveredId == app.id,
        moveMode: false,
        selectOnFocusGain: false,
        focusNode: focusNodeFor(app.id),
        onActivate: () => onLaunch(app),
        onFocus: () => onFocus(app.id),
        onHover: (hover) => onHover(hover ? app.id : null),
      );
    }
    return AnimatedPositioned(
      key: ValueKey('carousel-slot-${pin.id}'),
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      left: left,
      top: centerY - size / 2,
      width: size,
      height: size,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 180),
        opacity: distance <= 1 ? 1 : (distance == 2 ? 0.8 : 0.55),
        child: tile,
      ),
    );
  }
}
