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
                  height: 36 * metrics.scale,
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

class _CoverMosaic extends StatelessWidget {
  const _CoverMosaic({required this.covers});

  final List<File> covers;

  Widget _image(File file) => Image(
    image: ResizeImage(
      ArtFileImage(file),
      width: 256,
      policy: ResizeImagePolicy.fit,
    ),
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
