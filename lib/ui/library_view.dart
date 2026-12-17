import 'package:homedeck/core/art_file_image.dart';
import 'dart:async';
import 'dart:io';

import 'package:homedeck/core/generated_icon.dart';
import 'package:homedeck/core/grid_pager.dart';
import 'package:homedeck/core/library_controller.dart';
import 'package:homedeck/core/library_groups.dart';
import 'package:homedeck/core/models/app_record.dart';
import 'package:homedeck/core/models/game_source.dart';
import 'package:homedeck/ui/app_tile.dart';
import 'package:homedeck/ui/branding.dart';
import 'package:homedeck/ui/home_grid.dart';
import 'package:homedeck/ui/library_empty_view.dart';
import 'package:homedeck/ui/library_pin_home_hint.dart';
import 'package:homedeck/ui/library_rescanning_chrome.dart';
import 'package:homedeck/ui/menu_chrome.dart';
import 'package:homedeck/ui/platform_folder.dart';
import 'package:homedeck/ui/settled_art.dart';
import 'package:material_ui/material_ui.dart';

/// Settle delay before the folder hero crossfades. Tests set this to zero.
class FolderHero {
  static Duration settle = const Duration(milliseconds: 350);
}

/// Box art of a collection's first games (up to four), for its folder
/// tile and (M86) its Home tile.
List<File> collectionCoverFiles(
  LibraryController controller,
  LibrarySection section,
) {
  final covers = <File>[];
  for (final app in section.apps) {
    final file = controller.artFor(app)?.artCover ?? controller.iconFile(app);
    if (file != null) {
      covers.add(file);
      if (covers.length == 4) {
        break;
      }
    }
  }
  return covers;
}

class LibraryView extends StatelessWidget {
  const LibraryView({
    super.key,
    required this.controller,
    required this.metrics,
    required this.mode,
    required this.focusedId,
    required this.hoveredId,
    required this.onFocus,
    required this.onHover,
    required this.onLaunch,
    required this.onAdd,
    required this.onMode,
    required this.focusNodeFor,
    this.onEmptyAddGame,
    this.onRescanAll,
    this.onPinToHome,
    this.openFolderTitle,
    this.onOpenFolder,
    this.onCloseFolder,
    this.onPage,
    this.chipsFocused = false,
    this.moveMode = false,
    this.rescanning = false,
    this.reorderPickedId,
  });

  /// M86: the game carried while a collection is reordered.
  final String? reorderPickedId;

  final LibraryController controller;
  final HomeDeckMetrics metrics;
  final LibraryGroupMode mode;
  final String? focusedId;
  final String? hoveredId;
  final bool chipsFocused;
  final bool moveMode;
  final String? openFolderTitle;
  final ValueChanged<String> onFocus;
  final ValueChanged<String?> onHover;
  final ValueChanged<AppRecord> onLaunch;
  final VoidCallback onAdd;
  /// Empty chrome CTA — prefer Add sheet (menu Add game), not Windows OFN.
  final VoidCallback? onEmptyAddGame;
  final VoidCallback? onRescanAll;
  /// First-pin CTA when Home is empty (same as menu Add to Home / bare `H`).
  final VoidCallback? onPinToHome;
  final ValueChanged<LibraryGroupMode> onMode;
  final ValueChanged<String>? onOpenFolder;
  final VoidCallback? onCloseFolder;
  /// Page the visible grid (root folders or folder games) by -1 / +1.
  final ValueChanged<int>? onPage;
  final FocusNode Function(String id) focusNodeFor;

  /// M58-core: Rescan all / store scan busy chrome (not an Esc-blocking overlay).
  final bool rescanning;

  /// Library has records but Home still has zero pins — show M55 guidance.
  bool get _needsFirstPinHint =>
      onPinToHome != null &&
      controller.apps.isNotEmpty &&
      controller.home.lastOccupiedIndex < 0;

  List<File> _collectionCovers(LibrarySection section) =>
      collectionCoverFiles(controller, section);

  @override
  Widget build(BuildContext context) {
    final sections = controller.libraryFolders(mode);
    LibrarySection? open;
    if (openFolderTitle != null) {
      for (final section in sections) {
        if (section.title == openFolderTitle) {
          open = section;
          break;
        }
      }
    }
    // Body without busy chrome — banner is mounted on the Library shell so
    // Empty → folders / folder-interior rebuilds cannot drop AutomationId
    // `library-rescanning` while `_rescanAllBusy` (Ally M58 FIX3).
    final Widget body;
    if (open != null) {
      body = FolderInterior(
        // Shared games can occupy the same cell in two collections. Their
        // old callbacks must detach when the source folder/grouping changes,
        // rather than becoming live again on a return to that folder.
        key: ValueKey((mode, open.title)),
        section: open,
        controller: controller,
        metrics: metrics,
        focusedId: focusedId,
        hoveredId: hoveredId,
        onFocus: onFocus,
        onHover: onHover,
        onLaunch: onLaunch,
        onClose: onCloseFolder,
        onPage: onPage,
        focusNodeFor: focusNodeFor,
        showPinHomeHint: _needsFirstPinHint,
        onPinToHome: onPinToHome,
        pickedId: reorderPickedId,
      );
    } else if (controller.apps.isEmpty) {
      // Zero-record Library: clear empty chrome + CTA (M54), not silent blank.
      body = LibraryEmptyView(
        metrics: metrics,
        onAddGame: onEmptyAddGame ?? onAdd,
        onRescanAll: onRescanAll,
        rescanning: rescanning,
      );
    } else {
      body = Column(
        children: [
          if (moveMode)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'Move mode  ·  D-pad  ·  A to drop',
                key: const Key('move-mode-hint'),
                style: TextStyle(
                  color: HomeDeckColors.cyan,
                  fontWeight: FontWeight.w700,
                  fontSize: 13 * metrics.scale,
                ),
              ),
            ),
          if (_needsFirstPinHint)
            LibraryPinHomeHint(
              metrics: metrics,
              onAddToHome: onPinToHome!,
            ),
          Padding(
            padding: EdgeInsets.fromLTRB(
              20 * metrics.scale,
              10 * metrics.scale,
              20 * metrics.scale,
              4 * metrics.scale,
            ),
            child: _GroupChips(mode: mode, focused: chipsFocused, onMode: onMode),
          ),
          Expanded(
            child: _FolderGrid(
              sections: sections,
              metrics: metrics,
              focusedId: focusedId,
              hoveredId: hoveredId,
              moveMode: moveMode,
              onFocus: onFocus,
              onHover: onHover,
              onOpen: (title) {
                if (moveMode) {
                  return;
                }
                onOpenFolder?.call(title);
              },
              onAdd: onAdd,
              onPage: onPage,
              focusNodeFor: focusNodeFor,
              coversFor: _collectionCovers,
            ),
          ),
        ],
      );
    }

    // Keep the body's parent stable across busy transitions. Replacing
    // body with Column(body) remounts LibraryEmptyView; on busy -> empty,
    // the old view's dispose can hide the native rescan peer after the new
    // view has published it, leaving no control for the next Invoke.
    // The shared banner still spans Empty / root / folder interior.
    return Column(
      children: [
        if (rescanning) LibraryRescanningChrome(metrics: metrics),
        Expanded(key: const ValueKey('library-body'), child: body),
      ],
    );
  }
}

class _GroupChips extends StatelessWidget {
  const _GroupChips({
    required this.mode,
    required this.focused,
    required this.onMode,
  });

  final LibraryGroupMode mode;
  final bool focused;
  final ValueChanged<LibraryGroupMode> onMode;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        border: focused
            ? Border.all(color: HomeDeckColors.cyan.withValues(alpha: 0.7))
            : null,
      ),
      child: Row(
        children: [
          for (final value in LibraryGroupMode.values)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                key: Key('library-mode-${value.name}'),
                label: Text(value.label),
                selected: mode == value,
                onSelected: (_) => onMode(value),
              ),
            ),
          const Spacer(),
          const HintBadge(label: 'X'),
        ],
      ),
    );
  }
}

class _FolderGrid extends StatelessWidget {
  const _FolderGrid({
    required this.sections,
    required this.metrics,
    required this.focusedId,
    required this.hoveredId,
    required this.onFocus,
    required this.onHover,
    required this.onOpen,
    required this.onAdd,
    required this.focusNodeFor,
    required this.coversFor,
    this.onPage,
    this.moveMode = false,
  });

  final List<File> Function(LibrarySection section) coversFor;
  final List<LibrarySection> sections;
  final HomeDeckMetrics metrics;
  final String? focusedId;
  final String? hoveredId;
  final bool moveMode;
  final ValueChanged<String> onFocus;
  final ValueChanged<String?> onHover;
  final ValueChanged<String> onOpen;
  final VoidCallback onAdd;
  final ValueChanged<int>? onPage;
  final FocusNode Function(String id) focusNodeFor;

  @override
  Widget build(BuildContext context) {
    final columns = metrics.libraryFolderColumns;
    final rows = metrics.rows;
    final cells = <LibrarySection?>[...sections, null];
    final pager = GridPager(total: cells.length, columns: columns, rows: rows);
    final page = pager.pageOf(
      focusedId == addTileId
          ? cells.length - 1
          : sections.indexWhere(
              (section) => folderFocusId(section.title) == focusedId,
            ),
    );
    final first = pager.firstOn(page);
    return Padding(
      key: const Key('library-folders'),
      padding: EdgeInsets.fromLTRB(
        20 * metrics.scale,
        8 * metrics.scale,
        20 * metrics.scale,
        16 * metrics.scale,
      ),
      child: Column(
        children: [
          for (var row = 0; row < rows; row++) ...[
            if (row > 0) SizedBox(height: metrics.gap),
            Expanded(
              child: Row(
                children: [
                  for (var col = 0; col < columns; col++) ...[
                    if (col > 0) SizedBox(width: metrics.gap),
                    Expanded(
                      child: _cell(
                        cells,
                        first + row * columns + col,
                        pager.endOf(page),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
          if (pager.pageCount > 1)
            GridPageIndicator(
              keyPrefix: 'library',
              pager: pager,
              page: page,
              scale: metrics.scale,
              onPage: onPage,
              itemLabel: 'folders',
            ),
        ],
      ),
    );
  }

  Widget _cell(List<LibrarySection?> cells, int index, int end) {
    if (index >= end) {
      return const SizedBox.expand();
    }
    final section = cells[index];
    if (section == null) {
      return Padding(
        padding: EdgeInsets.fromLTRB(
          10 * metrics.scale,
          10 * metrics.scale,
          10 * metrics.scale,
          34 * metrics.scale,
        ),
        child: Builder(
          builder: (context) => AddTile(
            key: const ValueKey('tile-add'),
            metrics: metrics,
            focused: focusedId == addTileId,
            hovered: hoveredId == addTileId,
            focusNode: focusNodeFor(addTileId),
            onActivate: onAdd,
            onFocus: () {
              if (context.mounted) onFocus(addTileId);
            },
            onHover: (hover) => onHover(hover ? addTileId : null),
          ),
        ),
      );
    }
    final id = folderFocusId(section.title);
    // Keep the callback tied to this tile's lifetime, even if a later
    // root page or grouping has a folder with the same id.
    return Builder(
      key: ValueKey(id),
      builder: (context) => FolderTile(
        key: Key('folder-${slugForGroupTitle(section.title)}'),
        title: section.title,
        slug: slugForGroupTitle(section.title),
        count: section.apps.length,
        metrics: metrics,
        focused: focusedId == id,
        moveMode: moveMode,
        collection: section.isCollection,
        covers: section.isCollection ? coversFor(section) : const [],
        focusNode: focusNodeFor(id),
        onFocus: () {
          if (context.mounted) onFocus(id);
        },
        onHover: (hover) => onHover(hover ? id : null),
        onOpen: () => onOpen(section.title),
      ),
    );
  }
}

class FolderInterior extends StatefulWidget {
  const FolderInterior({
    super.key,
    required this.section,
    required this.controller,
    required this.metrics,
    required this.focusedId,
    required this.hoveredId,
    required this.onFocus,
    required this.onHover,
    required this.onLaunch,
    required this.focusNodeFor,
    this.onClose,
    this.onPage,
    this.showPinHomeHint = false,
    this.onPinToHome,
    this.pickedId,
  });

  /// M86: the game carried while this collection is reordered.
  final String? pickedId;

  final LibrarySection section;
  /// Page the game grid by -1 / +1 (page indicator chevrons).
  final ValueChanged<int>? onPage;
  final LibraryController controller;
  final HomeDeckMetrics metrics;
  final String? focusedId;
  final String? hoveredId;
  final ValueChanged<String> onFocus;
  final ValueChanged<String?> onHover;
  final ValueChanged<AppRecord> onLaunch;
  final FocusNode Function(String id) focusNodeFor;
  final VoidCallback? onClose;
  final bool showPinHomeHint;
  final VoidCallback? onPinToHome;

  @override
  State<FolderInterior> createState() => _FolderInteriorState();
}

class _FolderInteriorState extends State<FolderInterior> {
  String? _heroId;
  Timer? _settle;

  @override
  void initState() {
    super.initState();
    _queueHero(widget.focusedId);
  }

  @override
  void didUpdateWidget(FolderInterior oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusedId != widget.focusedId ||
        oldWidget.section.title != widget.section.title) {
      _queueHero(widget.focusedId);
    }
  }

  @override
  void dispose() {
    _settle?.cancel();
    super.dispose();
  }

  void _queueHero(String? id) {
    _settle?.cancel();
    if (FolderHero.settle == Duration.zero) {
      setState(() => _heroId = id);
      return;
    }
    _settle = Timer(FolderHero.settle, () {
      if (mounted) {
        setState(() => _heroId = id);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final apps = widget.section.apps;
    final columns = widget.metrics.insideFolderColumns;
    final rows = widget.metrics.rows;
    final pager = GridPager(total: apps.length, columns: columns, rows: rows);
    final page = pager.pageOf(
      apps.indexWhere((app) => app.id == widget.focusedId),
    );
    final first = pager.firstOn(page);
    AppRecord? heroApp;
    for (final app in apps) {
      if (app.id == _heroId) {
        heroApp = app;
        break;
      }
    }
    heroApp ??= apps.isEmpty ? null : apps.first;
    final color = backdropColorFor(heroApp?.id ?? widget.section.title);
    return Row(
      key: const Key('folder-interior'),
      children: [
        Expanded(
          flex: 45,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              24 * widget.metrics.scale,
              8 * widget.metrics.scale,
              8 * widget.metrics.scale,
              16 * widget.metrics.scale,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _FolderBreadcrumb(
                  title: widget.section.title,
                  scale: widget.metrics.scale,
                  onBack: widget.onClose,
                ),
                if (widget.showPinHomeHint && widget.onPinToHome != null)
                  LibraryPinHomeHint(
                    metrics: widget.metrics,
                    onAddToHome: widget.onPinToHome!,
                    padded: false,
                  ),
                if (widget.pickedId != null)
                  Padding(
                    padding: EdgeInsets.only(top: 4 * widget.metrics.scale),
                    child: Text(
                      'Reordering  ·  D-pad to move  ·  A: drop  ·  B: cancel',
                      key: const Key('collection-reorder-hint'),
                      style: TextStyle(
                        color: HomeDeckColors.cyan,
                        fontWeight: FontWeight.w800,
                        fontSize: 13 * widget.metrics.scale,
                      ),
                    ),
                  ),
                SizedBox(height: 10 * widget.metrics.scale),
                if (widget.section.isCollection && apps.isEmpty)
                  Text(
                    'No games yet. On any game, Start (or −) → '
                    'Add to collection.',
                    key: const Key('collection-empty'),
                    style: TextStyle(
                      color: HomeDeckColors.muted,
                      fontWeight: FontWeight.w600,
                      fontSize: 14 * widget.metrics.scale,
                    ),
                  ),
                Expanded(
                  child: Column(
                    children: [
                      for (var row = 0; row < rows; row++) ...[
                        if (row > 0) SizedBox(height: widget.metrics.gap),
                        Expanded(
                          child: Row(
                            children: [
                              for (var col = 0; col < columns; col++) ...[
                                if (col > 0)
                                  SizedBox(width: widget.metrics.gap),
                                Expanded(
                                  child: _tile(
                                    apps,
                                    first + row * columns + col,
                                    pager.endOf(page),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (pager.pageCount > 1)
                  GridPageIndicator(
                    keyPrefix: 'folder',
                    pager: pager,
                    page: page,
                    scale: widget.metrics.scale,
                    onPage: widget.onPage,
                  ),
              ],
            ),
          ),
        ),
        Expanded(
          flex: 55,
          child: _HeroPortrait(
            metrics: widget.metrics,
            app: heroApp,
            color: color,
            cover: heroApp == null
                ? null
                : widget.controller.artFor(heroApp)?.artCover,
          ),
        ),
      ],
    );
  }

  Widget _tile(List<AppRecord> apps, int index, int end) {
    if (index >= end) {
      return const SizedBox.expand();
    }
    final app = apps[index];
    // Capture the source surface; State.widget can already refer to a
    // different folder when a queued callback from this tile arrives.
    final onFocus = widget.onFocus;
    return Padding(
      padding: EdgeInsets.all(6 * widget.metrics.scale),
      child: Builder(
        key: ValueKey(app.id),
        builder: (context) => AppTile(
          key: ValueKey('tile-${app.id}'),
          app: app,
          metrics: widget.metrics,
          iconFile: widget.controller.iconFile(app),
          coverFile: widget.controller.artFor(app)?.artCover,
          hidden: widget.controller.isHidden(app.id),
          focused: widget.focusedId == app.id,
          hovered: widget.hoveredId == app.id,
          moveMode: widget.pickedId != null,
          picked: widget.pickedId == app.id,
          focusNode: widget.focusNodeFor(app.id),
          onActivate: () => widget.onLaunch(app),
          onFocus: () {
            if (context.mounted) onFocus(app.id);
          },
          onHover: (hover) => widget.onHover(hover ? app.id : null),
        ),
      ),
    );
  }
}

/// `‹  Page 2 of 5 · 10–18 of 42  ›` under a paged Library grid. The
/// chevrons page by one; the D-pad pages by walking off the last row.
class GridPageIndicator extends StatelessWidget {
  const GridPageIndicator({
    super.key,
    required this.keyPrefix,
    required this.pager,
    required this.page,
    required this.scale,
    this.onPage,
    this.itemLabel = 'games',
  });

  final String keyPrefix;
  final GridPager pager;
  final int page;
  final double scale;
  final ValueChanged<int>? onPage;
  final String itemLabel;

  @override
  Widget build(BuildContext context) {
    final first = pager.firstOn(page) + 1;
    final last = pager.endOf(page);
    Widget chevron(String id, IconData icon, int delta, bool enabled) {
      return Semantics(
        key: Key('$keyPrefix-page-$id'),
        button: true,
        enabled: enabled,
        label: delta < 0 ? 'Previous page' : 'Next page',
        onTap: enabled ? () => onPage?.call(delta) : null,
        child: GestureDetector(
          onTap: enabled ? () => onPage?.call(delta) : null,
          child: Icon(
            icon,
            size: 22 * scale,
            color: enabled ? Colors.white : HomeDeckColors.muted,
          ),
        ),
      );
    }

    return Padding(
      key: Key('$keyPrefix-page-indicator'),
      padding: EdgeInsets.only(top: 6 * scale),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          chevron(
            'prev',
            Icons.keyboard_arrow_up_rounded,
            -1,
            pager.hasPrevious(page),
          ),
          SizedBox(width: 10 * scale),
          Text(
            'Page ${page + 1} of ${pager.pageCount}  ·  '
            '$first–$last of ${pager.total} $itemLabel',
            key: Key('$keyPrefix-page-label'),
            style: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w700,
              fontSize: 12 * scale,
            ),
          ),
          SizedBox(width: 10 * scale),
          chevron(
            'next',
            Icons.keyboard_arrow_down_rounded,
            1,
            pager.hasNext(page),
          ),
        ],
      ),
    );
  }
}

class _FolderBreadcrumb extends StatelessWidget {
  const _FolderBreadcrumb({
    required this.title,
    required this.scale,
    this.onBack,
  });

  final String title;
  final double scale;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xCC0F1722),
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        key: const Key('library-folder-back'),
        onTap: onBack,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: 14 * scale,
            vertical: 7 * scale,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.chevron_left_rounded,
                color: Colors.white,
                size: 18 * scale,
              ),
              SizedBox(width: 4 * scale),
              Text(
                title,
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                  fontSize: 13 * scale,
                ),
              ),
              Text(
                '  ·  B',
                style: TextStyle(
                  color: HomeDeckColors.muted,
                  fontWeight: FontWeight.w600,
                  fontSize: 12 * scale,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Decode width for the folder's large portrait cover.
const heroCoverDecodeWidth = 720;

class _HeroPortrait extends StatelessWidget {
  const _HeroPortrait({
    required this.metrics,
    required this.color,
    this.app,
    this.cover,
  });

  final HomeDeckMetrics metrics;
  final AppRecord? app;
  final Color color;

  /// Real box art; null keeps the gradient + initial placeholder.
  final File? cover;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        8 * metrics.scale,
        20 * metrics.scale,
        32 * metrics.scale,
        24 * metrics.scale,
      ),
      // M84: swap the portrait only once folder focus has settled, with at
      // most one outgoing layer.
      child: SettledArt<({AppRecord? app, File? cover, Color color})>(
        settleKey: '${app?.id ?? 'none'}|${cover?.path}',
        data: (app: app, cover: cover, color: color),
        builder: (context, key, shown) => AnimatedSwitcher(
          duration: const Duration(milliseconds: 420),
          switchInCurve: Curves.easeOut,
          layoutBuilder: newestOutgoingLayout,
          child: Align(
            key: ValueKey(key),
            alignment: Alignment.center,
            child: AspectRatio(
              aspectRatio: 0.78,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(22),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            shown.color,
                            Color.lerp(shown.color, Colors.black, 0.4)!,
                          ],
                        ),
                      ),
                    ),
                    if (shown.cover case final File cover)
                      Image(
                        key: const Key('folder-hero-cover-art'),
                        image: artImage(cover, width: heroCoverDecodeWidth),
                        fit: BoxFit.cover,
                        gaplessPlayback: true,
                        errorBuilder: (_, _, _) => const SizedBox.shrink(),
                      )
                    else if (shown.app case final AppRecord app)
                      Center(
                        child: Text(
                          initialFor(app.displayName),
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                            fontSize: 88 * metrics.scale,
                            shadows: const [
                              Shadow(color: Color(0x88000000), blurRadius: 18),
                            ],
                          ),
                        ),
                      ),
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Color(0x00000000), Color(0x73000000)],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
