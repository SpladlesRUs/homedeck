import 'dart:math' as math;

import 'package:homedeck/core/appearance.dart';
import 'package:homedeck/core/home_layouts.dart';
import 'package:homedeck/core/library_controller.dart';
import 'package:homedeck/ui/app_tile.dart';
import 'package:homedeck/ui/appearance_scope.dart';
import 'package:homedeck/ui/branding.dart';
import 'package:homedeck/ui/library_view.dart';
import 'package:homedeck/ui/platform_folder.dart';
import 'package:material_ui/material_ui.dart';

/// M75 XMB Home: a cross of a horizontal category row (Home pins, Recents,
/// each Library folder, Settings) and the vertical list of the focused
/// category. Original HomeDeck visuals: rounded glyph chips in the accent
/// colour, cover thumbnails with the M71 selection ring.
class XmbHome extends StatelessWidget {
  const XmbHome({
    super.key,
    required this.controller,
    required this.metrics,
    required this.categories,
    required this.categoryIndex,
    required this.focusedId,
    required this.hoveredId,
    required this.focusNodeFor,
    required this.onFocus,
    required this.onHover,
    required this.onActivate,
    required this.onSelectCategory,
  });

  final LibraryController controller;
  final HomeDeckMetrics metrics;
  final List<XmbCategory> categories;
  final int categoryIndex;
  final String? focusedId;
  final String? hoveredId;
  final FocusNode Function(String id) focusNodeFor;
  final ValueChanged<String> onFocus;
  final ValueChanged<String?> onHover;
  final ValueChanged<XmbItem> onActivate;
  final ValueChanged<int> onSelectCategory;

  /// Rows built under the focused one (and [_above] above it).
  static const _below = 6;
  static const _above = 1;

  @override
  Widget build(BuildContext context) {
    final appearance = AppearanceScope.of(context);
    final scale = metrics.scale;
    final category = categories[categoryIndex];
    final itemIndex = math.max(0, category.indexOfId(focusedId));
    return LayoutBuilder(
      key: const Key('xmb-home'),
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final chip = 76 * scale;
        final step = chip + 34 * scale;
        // The focused category sits a fifth of the way in; the list hangs
        // under it.
        final anchorX = math.max(24 * scale, width * 0.2);
        final rowTop = 8 * scale;
        final listTop = rowTop + chip + 44 * scale;
        return Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            for (var c = 0; c < categories.length; c++)
              AnimatedPositioned(
                key: ValueKey('xmb-cat-${categories[c].id}'),
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                left: anchorX + (c - categoryIndex) * step - chip / 2,
                top: rowTop,
                width: chip,
                height: chip + 34 * scale,
                child: _CategoryChip(
                  category: categories[c],
                  focused: c == categoryIndex,
                  size: chip,
                  scale: scale,
                  accent: appearance.accent,
                  text: appearance.text,
                  onTap: () => onSelectCategory(c),
                ),
              ),
            Positioned(
              left: anchorX - chip / 2,
              right: 24 * scale,
              top: listTop,
              bottom: 0,
              child: _ItemList(
                key: ValueKey('xmb-list-${category.id}'),
                controller: controller,
                metrics: metrics,
                category: category,
                itemIndex: itemIndex,
                hoveredId: hoveredId,
                focusNodeFor: focusNodeFor,
                onFocus: onFocus,
                onHover: onHover,
                onActivate: onActivate,
                above: _above,
                below: _below,
              ),
            ),
          ],
        );
      },
    );
  }
}

IconData _glyph(XmbGlyph glyph) => switch (glyph) {
  XmbGlyph.home => Icons.home_rounded,
  XmbGlyph.recents => Icons.history_rounded,
  XmbGlyph.folder => Icons.folder_special_rounded,
  XmbGlyph.settings => Icons.tune_rounded,
};

class _CategoryChip extends StatelessWidget {
  const _CategoryChip({
    required this.category,
    required this.focused,
    required this.size,
    required this.scale,
    required this.accent,
    required this.text,
    required this.onTap,
  });

  final XmbCategory category;
  final bool focused;
  final double size;
  final double scale;
  final Color accent;
  final Color text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: focused,
      label: category.label,
      onTap: onTap,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: Column(
          children: [
            AnimatedScale(
              scale: focused ? 1 : 0.72,
              duration: const Duration(milliseconds: 160),
              child: Container(
                width: size,
                height: size,
                decoration: BoxDecoration(
                  color: focused
                      ? accent.withValues(alpha: 0.22)
                      : const Color(0x22FFFFFF),
                  borderRadius: BorderRadius.circular(size * 0.3),
                  border: Border.all(
                    color: focused ? accent : const Color(0x33FFFFFF),
                    width: focused ? 2.5 : 1,
                  ),
                  boxShadow: focused
                      ? [
                          BoxShadow(
                            color: accent.withValues(alpha: 0.45),
                            blurRadius: 18,
                          ),
                        ]
                      : null,
                ),
                child: Icon(
                  _glyph(category.glyph),
                  size: size * 0.52,
                  color: focused ? text : HomeDeckColors.muted,
                ),
              ),
            ),
            SizedBox(height: 6 * scale),
            AnimatedOpacity(
              opacity: focused ? 1 : 0,
              duration: const Duration(milliseconds: 160),
              child: Text(
                category.label,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.visible,
                style: TextStyle(
                  color: text,
                  fontWeight: FontWeight.w800,
                  fontSize: 15 * scale,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ItemList extends StatelessWidget {
  const _ItemList({
    super.key,
    required this.controller,
    required this.metrics,
    required this.category,
    required this.itemIndex,
    required this.hoveredId,
    required this.focusNodeFor,
    required this.onFocus,
    required this.onHover,
    required this.onActivate,
    required this.above,
    required this.below,
  });

  final LibraryController controller;
  final HomeDeckMetrics metrics;
  final XmbCategory category;
  final int itemIndex;
  final String? hoveredId;
  final FocusNode Function(String id) focusNodeFor;
  final ValueChanged<String> onFocus;
  final ValueChanged<String?> onHover;
  final ValueChanged<XmbItem> onActivate;
  final int above;
  final int below;

  @override
  Widget build(BuildContext context) {
    final items = category.items;
    final first = math.max(0, itemIndex - above);
    final last = math.min(items.length - 1, itemIndex + below);
    // Rows that do not fit are clipped, never an overflow.
    return SingleChildScrollView(
      physics: const NeverScrollableScrollPhysics(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = first; i <= last; i++)
            _ItemRow(
              key: ValueKey('xmb-item-${items[i].id}'),
              controller: controller,
              metrics: metrics,
              item: items[i],
              focused: i == itemIndex,
              before: i < itemIndex,
              hovered: hoveredId == items[i].id,
              focusNode: focusNodeFor(items[i].id),
              onFocus: () => onFocus(items[i].id),
              onHover: (hover) => onHover(hover ? items[i].id : null),
              onActivate: () => onActivate(items[i]),
            ),
          if (last < items.length - 1)
            Padding(
              padding: EdgeInsets.only(left: 8 * metrics.scale),
              child: Text(
                '+${items.length - 1 - last} more',
                style: TextStyle(
                  color: HomeDeckColors.muted,
                  fontWeight: FontWeight.w700,
                  fontSize: 12 * metrics.scale,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ItemRow extends StatelessWidget {
  const _ItemRow({
    super.key,
    required this.controller,
    required this.metrics,
    required this.item,
    required this.focused,
    required this.before,
    required this.hovered,
    required this.focusNode,
    required this.onFocus,
    required this.onHover,
    required this.onActivate,
  });

  final LibraryController controller;
  final HomeDeckMetrics metrics;
  final XmbItem item;
  final bool focused;
  final bool before;
  final bool hovered;
  final FocusNode focusNode;
  final VoidCallback onFocus;
  final ValueChanged<bool> onHover;
  final VoidCallback onActivate;

  @override
  Widget build(BuildContext context) {
    final appearance = AppearanceScope.of(context);
    final scale = metrics.scale;
    final thumb = (focused ? 104 : 58) * scale;
    final app = item.app;
    final collection = item.kind == XmbItemKind.collection
        ? controller.homeCollection(item.id)
        : null;
    final Widget face;
    if (collection != null) {
      // M86: a collection pinned to Home.
      face = HomeCollectionTile(
        key: ValueKey('xmb-tile-${item.id}'),
        title: collection.title,
        count: collection.apps.length,
        covers: collectionCoverFiles(controller, collection),
        metrics: metrics,
        focused: focused,
        hovered: hovered,
        selectOnFocusGain: false,
        showName: false,
        focusNode: focusNode,
        onActivate: onActivate,
        onFocus: () {
          if (context.mounted) {
            onFocus();
          }
        },
        onHover: onHover,
      );
    } else if (app != null) {
      face = AppTile(
        key: ValueKey('xmb-tile-${app.id}'),
        app: app,
        metrics: metrics,
        iconFile: controller.iconFile(app),
        coverFile: controller.artFor(app)?.artCover,
        hidden: controller.isHidden(app.id),
        focused: focused,
        hovered: hovered,
        moveMode: false,
        selectOnFocusGain: false,
        focusNode: focusNode,
        onActivate: onActivate,
        onFocus: () {
          // A queued accessibility event cannot revive a detached row after
          // leaving this column, tab or layout.
          if (context.mounted) {
            onFocus();
          }
        },
        onHover: onHover,
      );
    } else {
      face = Focus(
        focusNode: focusNode,
        // Like the game rows: a focus gain alone never selects (taps do).
        child: GestureDetector(
          onTap: () {
            onFocus();
            onActivate();
          },
          child: Semantics(
            button: true,
            label: item.title,
            child: TileFace(
              metrics: metrics,
              focused: focused,
              hovered: hovered,
              child: ColoredBox(
                color: const Color(0xFF1B2636),
                child: Icon(
                  _actionIcon(item.id),
                  color: appearance.text,
                  size: thumb * 0.45,
                ),
              ),
            ),
          ),
        ),
      );
    }
    return AnimatedOpacity(
      duration: const Duration(milliseconds: 160),
      opacity: before ? 0.45 : 1,
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: 5 * scale),
        child: Row(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              curve: Curves.easeOutCubic,
              width: thumb,
              height: thumb,
              child: face,
            ),
            SizedBox(width: 18 * scale),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: focused ? appearance.text : HomeDeckColors.muted,
                      fontWeight: focused ? FontWeight.w800 : FontWeight.w600,
                      fontSize: (focused ? 24 : 16) * scale,
                      shadows: const [
                        Shadow(blurRadius: 10, color: Colors.black54),
                      ],
                    ),
                  ),
                  if (focused && (app != null || collection != null))
                    Text(
                      app != null
                          ? platformBadgeLabel(app)
                          : 'Collection  ·  ${collection!.apps.length} games',
                      style: TextStyle(
                        color: HomeDeckColors.muted,
                        fontWeight: FontWeight.w700,
                        fontSize: 13 * scale,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

IconData _actionIcon(String id) => switch (xmbActionName(id)) {
  'settings' => Icons.settings_rounded,
  'layout' => Icons.view_carousel_rounded,
  'theme' => Icons.palette_rounded,
  'search' => Icons.search_rounded,
  'recents' => Icons.history_rounded,
  _ => Icons.circle,
};
