import 'package:homedeck/core/art_file_image.dart';

import 'dart:io';

import 'package:homedeck/core/generated_icon.dart';
import 'package:homedeck/ui/app_tile.dart';
import 'package:homedeck/ui/branding.dart';
import 'package:material_ui/material_ui.dart';

/// Hook for Tre's original per-console PNGs. Returns null until those land.
String? platformIconAsset(String slug) {
  // Reserved path: assets/branding/platforms/$slug.png
  return null;
}

class FolderTile extends StatelessWidget {
  const FolderTile({
    super.key,
    required this.title,
    required this.slug,
    required this.count,
    required this.metrics,
    required this.focused,
    required this.focusNode,
    required this.onFocus,
    required this.onHover,
    required this.onOpen,
    this.moveMode = false,
    this.collection = false,
    this.covers = const [],
  });

  /// M73 named collection: a bookmark badge and its games' [covers].
  final bool collection;

  /// Box art of the collection's first games (up to four): one fills the
  /// tile, four make a 2×2 grid.
  final List<File> covers;

  final String title;
  final String slug;
  final int count;
  final HomeDeckMetrics metrics;
  final bool focused;
  final bool moveMode;
  final FocusNode focusNode;
  final VoidCallback onFocus;
  final ValueChanged<bool> onHover;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final color = colorForKey(slug);
    final asset = platformIconAsset(slug);
    final captionSize = 12 * metrics.scale;
    return Focus(
      focusNode: focusNode,
      onFocusChange: (hasFocus) {
        if (hasFocus) {
          onFocus();
        }
      },
      child: MouseRegion(
        onEnter: (_) => onHover(true),
        onExit: (_) => onHover(false),
        child: GestureDetector(
          onTap: () {
            focusNode.requestFocus();
            onFocus();
            onOpen();
          },
          child: Semantics(
            label: title,
            button: true,
            // Ally UIA SetFocus / Invoke open the folder like a pointer tap.
            onDidGainAccessibilityFocus: onFocus,
            onTap: () {
              onFocus();
              onOpen();
            },
            child: Column(
              children: [
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.all(10 * metrics.scale),
                    child: TileFace(
                      metrics: metrics,
                      focused: focused || (moveMode && focused),
                      hovered: false,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [
                                  color,
                                  Color.lerp(color, Colors.black, 0.35)!,
                                ],
                              ),
                            ),
                          ),
                          if (covers.isNotEmpty)
                            _CoverMosaic(covers: covers)
                          else if (asset != null)
                            Image.asset(asset, fit: BoxFit.cover)
                          else
                            Center(
                              child: Text(
                                title.isEmpty ? '?' : title[0].toUpperCase(),
                                style: TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 32 * metrics.scale,
                                ),
                              ),
                            ),
                          if (collection)
                            Positioned(
                              key: const Key('folder-collection-badge'),
                              right: 6 * metrics.scale,
                              top: 6 * metrics.scale,
                              child: Icon(
                                Icons.collections_bookmark_rounded,
                                color: HomeDeckColors.cyan,
                                size: 20 * metrics.scale,
                                shadows: const [
                                  Shadow(
                                    color: Color(0xAA000000),
                                    blurRadius: 6,
                                  ),
                                ],
                              ),
                            ),
                          if (moveMode && focused)
                            Center(
                              child: Icon(
                                Icons.open_with_rounded,
                                color: HomeDeckColors.cyan,
                                size: 28 * metrics.scale,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                SizedBox(
                  height: folderCaptionHeight(
                    metrics,
                    MediaQuery.textScalerOf(context),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: captionSize,
                            height: 1.1,
                          ),
                        ),
                        Text(
                          '$count',
                          style: TextStyle(
                            color: HomeDeckColors.muted,
                            fontWeight: FontWeight.w600,
                            fontSize: 11 * metrics.scale,
                            height: 1.1,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Reserve both scaled caption lines without reducing accessible text.
double folderCaptionHeight(HomeDeckMetrics metrics, TextScaler scaler) =>
    ((1.1 * scaler.scale(12 * metrics.scale)).ceilToDouble() +
            (1.1 * scaler.scale(11 * metrics.scale)).ceilToDouble())
        .clamp(36 * metrics.scale, double.infinity);

class _CoverMosaic extends StatelessWidget {
  const _CoverMosaic({required this.covers});

  final List<File> covers;

  Widget _image(File file) => Image(
    image: artImage(file, width: tileCoverDecodeWidth),
    fit: BoxFit.cover,
    gaplessPlayback: true,
    errorBuilder: (_, _, _) => const SizedBox.shrink(),
  );

  @override
  Widget build(BuildContext context) {
    if (covers.length < 4) {
      return SizedBox.expand(
        key: const Key('folder-collection-cover'),
        child: _image(covers.first),
      );
    }
    return Column(
      key: const Key('folder-collection-mosaic'),
      children: [
        for (var row = 0; row < 2; row++)
          Expanded(
            child: Row(
              children: [
                for (var col = 0; col < 2; col++)
                  Expanded(
                    child: SizedBox.expand(
                      child: _image(covers[row * 2 + col]),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// M86: a collection pinned to Home (Standard grid, Carousel row, XMB Home
/// column). The same face as the Library folder tile, square like a game
/// tile: its games' box art (one cover, or a 2×2 mosaic of the first
/// four, all through the bounded `artImage()` path), the collection badge
/// and its name on a band at the bottom.
class HomeCollectionTile extends StatelessWidget {
  const HomeCollectionTile({
    super.key,
    required this.title,
    required this.count,
    required this.covers,
    required this.metrics,
    required this.focused,
    required this.hovered,
    required this.onActivate,
    required this.onFocus,
    required this.onHover,
    this.focusNode,
    this.moveMode = false,
    this.picked = false,
    this.selectOnFocusGain = true,
    this.showName = true,
  });

  final String title;
  final int count;
  final List<File> covers;
  final HomeDeckMetrics metrics;
  final bool focused;
  final bool hovered;
  final FocusNode? focusNode;
  final VoidCallback onActivate;
  final VoidCallback onFocus;
  final ValueChanged<bool> onHover;

  /// M79 Home edit mode outline; [picked]: the tile being carried.
  final bool moveMode;
  final bool picked;

  /// As [AppTile.selectOnFocusGain] (false on Carousel / XMB rows).
  final bool selectOnFocusGain;

  /// The name band (off where the layout prints the name beside it).
  final bool showName;

  @override
  Widget build(BuildContext context) {
    final color = colorForKey('collection:$title');
    final base = TileFace(
      metrics: metrics,
      focused: focused,
      hovered: hovered,
      child: Stack(
        fit: StackFit.expand,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [color, Color.lerp(color, Colors.black, 0.35)!],
              ),
            ),
          ),
          if (covers.isNotEmpty)
            _CoverMosaic(covers: covers)
          else
            Center(
              child: Icon(
                Icons.collections_bookmark_rounded,
                color: Colors.white70,
                size: 36 * metrics.scale,
              ),
            ),
          Positioned(
            key: const Key('home-collection-badge'),
            right: 6 * metrics.scale,
            top: 6 * metrics.scale,
            child: Icon(
              Icons.collections_bookmark_rounded,
              color: HomeDeckColors.cyan,
              size: 20 * metrics.scale,
              shadows: const [Shadow(color: Color(0xAA000000), blurRadius: 6)],
            ),
          ),
          if (showName)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                padding: EdgeInsets.symmetric(
                  horizontal: 8 * metrics.scale,
                  vertical: 5 * metrics.scale,
                ),
                color: const Color(0xB0000000),
                child: Text(
                  '$title  ·  $count',
                  key: const Key('home-collection-name'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 12 * metrics.scale,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
    final Widget visual = !moveMode
        ? base
        : Transform.scale(
            scale: picked ? 1.06 : 1,
            child: Container(
              key: Key(picked ? 'tile-picked' : 'tile-edit-outline'),
              foregroundDecoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14 * metrics.scale),
                border: Border.all(
                  color: picked ? HomeDeckColors.cyan : Colors.white54,
                  width: picked ? 4 : 1.5,
                ),
              ),
              child: base,
            ),
          );
    return Focus(
      focusNode: focusNode,
      onFocusChange: (hasFocus) {
        if (hasFocus && !focused && selectOnFocusGain) {
          onFocus();
        }
      },
      child: Builder(
        builder: (context) => MouseRegion(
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
              label: 'Collection $title',
              button: true,
              onDidGainAccessibilityFocus: onFocus,
              child: visual,
            ),
          ),
        ),
      ),
    );
  }
}
