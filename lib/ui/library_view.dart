import 'package:homedeck/core/art_file_image.dart';

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:homedeck/core/generated_icon.dart';
import 'package:homedeck/core/grid_pager.dart';
import 'package:homedeck/core/library_controller.dart';
import 'package:homedeck/core/library_groups.dart';
import 'package:homedeck/core/models/app_record.dart';
import 'package:homedeck/core/models/game_source.dart';
import 'package:homedeck/core/motion.dart';
import 'package:homedeck/ui/app_tile.dart';
import 'package:homedeck/ui/branding.dart';
import 'package:homedeck/ui/face_button_scope.dart';
import 'package:homedeck/ui/home_grid.dart';
import 'package:homedeck/ui/library_empty_view.dart';
import 'package:homedeck/ui/library_pin_home_hint.dart';
import 'package:homedeck/ui/library_rescanning_chrome.dart';
import 'package:homedeck/ui/menu_chrome.dart';
import 'package:homedeck/ui/page_motion.dart';
import 'package:homedeck/ui/platform_folder.dart';
import 'package:homedeck/ui/settled_art.dart';
import 'package:material_ui/material_ui.dart';

/// Settle delay before the folder hero crossfades. Tests set this to zero
/// (which overrides every M95 "Art settle" value); otherwise the delay is
/// [folderHeroSettleFor] the Settings value (Standard = 350 ms).
class FolderHero {
  static Duration settle = const Duration(milliseconds: 350);

  static Duration settleFor(String artSettle) =>
      settle == Duration.zero ? Duration.zero : folderHeroSettleFor(artSettle);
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
      body = _FolderGrid(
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
        pageTransition: controller.state.pageTransition,
        motionContext: mode,
        header: [
          if (moveMode)
            Center(
              child: Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'Move mode  ·  D-pad  ·  '
                  '${FaceButtonScope.of(context).select} to drop',
                  key: const Key('move-mode-hint'),
                  style: TextStyle(
                    color: HomeDeckColors.cyan,
                    fontWeight: FontWeight.w700,
                    fontSize: 13 * metrics.scale,
                  ),
                ),
              ),
            ),
          if (_needsFirstPinHint)
            LibraryPinHomeHint(metrics: metrics, onAddToHome: onPinToHome!),
          RevealWhenSelected(
            selected: chipsFocused,
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                20 * metrics.scale,
                10 * metrics.scale,
                20 * metrics.scale,
                4 * metrics.scale,
              ),
              child: _GroupChips(
                mode: mode,
                focused: chipsFocused,
                onMode: onMode,
              ),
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
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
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
          // M91: the physical button that switches By console / By app.
          HintBadge(label: FaceButtonScope.of(context).x),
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
    this.header = const [],
    this.onPage,
    this.moveMode = false,
    this.pageTransition = kPageTransitionOff,
    this.motionContext,
  });

  /// M95 Settings "Page transition" and what the pages belong to (the
  /// grouping); a grouping switch never animates.
  final String pageTransition;
  final Object? motionContext;

  /// Chips and hints above the grid; they scroll with it when short.
  final List<Widget> header;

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
    final paged = pager.pageCount > 1;
    // Same geometry as the former Padding(Column[rows, indicator]): the
    // indicator is pinned under the scroll view, inside the same insets.
    final bottom = 16 * metrics.scale;
    return LibraryGridScroll(
      key: const Key('library-root-scroll'),
      header: header,
      // Rows whose folder art is taller than its caption.
      minFill:
          8 * metrics.scale +
          (paged ? 0 : bottom) +
          rows *
              (minLibraryFolderRowHeight(metrics) +
                  folderCaptionHeight(
                    metrics,
                    MediaQuery.textScalerOf(context),
                  ) -
                  36 * metrics.scale) +
          (rows - 1) * metrics.gap,
      fill: Padding(
        key: const Key('library-folders'),
        padding: EdgeInsets.fromLTRB(
          20 * metrics.scale,
          8 * metrics.scale,
          20 * metrics.scale,
          paged ? 0 : bottom,
        ),
        child: PageMotion(
          page: page,
          pages: pager.pageCount,
          label: 'library-root',
          style: pageTransition,
          context: motionContext,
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
          ],
        ),
        ),
      ),
      footer: paged
          ? Padding(
              padding: EdgeInsets.fromLTRB(
                20 * metrics.scale,
                0,
                20 * metrics.scale,
                bottom,
              ),
              child: GridPageIndicator(
                keyPrefix: 'library',
                pager: pager,
                page: page,
                scale: metrics.scale,
                onPage: onPage,
                itemLabel: 'folders',
              ),
            )
          : null,
    );
  }

  Widget _cell(List<LibrarySection?> cells, int index, int end) {
    if (index >= end) {
      return const SizedBox.expand();
    }
    final section = cells[index];
    if (section == null) {
      return RevealWhenSelected(
        selected: focusedId == addTileId,
        child: Padding(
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
        ),
      );
    }
    final id = folderFocusId(section.title);
    // Keep the callback tied to this tile's lifetime, even if a later
    // root page or grouping has a folder with the same id.
    return Builder(
      key: ValueKey(id),
      builder: (context) => RevealWhenSelected(
        selected: focusedId == id,
        child: FolderTile(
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
      ),
    );
  }
}

/// Root folder row floor: 44-px art over the fixed 36-px caption, plus the
/// tile's 10-px inset on each side. Art taller than the caption keeps the
/// tile's center on the art, not on the untappable inset beneath it; the
/// floor stays under the 74-px rows of a 1280×800 / 150% window.
double minLibraryFolderRowHeight(HomeDeckMetrics metrics) =>
    (44 + 20 + 36) * metrics.scale;

/// Folder game row floor: room for the platform badge and favorite star,
/// plus the 6-px cell inset on each side.
double minFolderGameRowHeight(HomeDeckMetrics metrics) =>
    (48 + 12) * metrics.scale;

/// A Library page (header + paged grid) that stays usable in short
/// viewports, like Details (#102) and Manage Media (#103).
///
/// While [fill] gets at least [minFill] it fills the rest of the viewport
/// exactly as a Column + Expanded would, with nothing to scroll and no clip.
/// Below that, [fill] keeps [minFill] and the page scrolls (clamped, no
/// overscroll stretch); [RevealWhenSelected] keeps the selection visible.
class LibraryGridScroll extends StatefulWidget {
  const LibraryGridScroll({
    super.key,
    required this.header,
    required this.fill,
    required this.minFill,
    this.footer,
  });

  final List<Widget> header;
  final Widget fill;
  final double minFill;

  /// Pinned under the scroll view (the page indicator), always on screen.
  final Widget? footer;

  @override
  State<LibraryGridScroll> createState() => _LibraryGridScrollState();
}

class _LibraryGridScrollState extends State<LibraryGridScroll> {
  // Clip only while there is something to scroll, so a fitting page keeps
  // its focus glow painting past the pane edge as before.
  bool _clip = true;
  final _controller = ScrollController();

  /// Fires whenever the viewport changes size (the dock showing or hiding,
  /// a window resize) so the selected [RevealWhenSelected] re-checks itself.
  final _viewportChanged = _ViewportChanged();
  double? _dimension;

  /// Offset and viewport height from before the viewport last shrank (the
  /// dock showing). When it grows back with the same selection and no user
  /// scroll in between, the page returns to exactly that layout.
  ({double dimension, double pixels})? _resting;

  @override
  void dispose() {
    _viewportChanged.dispose();
    _controller.dispose();
    super.dispose();
  }

  bool _onMetrics(ScrollMetricsNotification notification) {
    if (notification.depth != 0) {
      return false;
    }
    final metrics = notification.metrics;
    final clip = metrics.maxScrollExtent > 0;
    if (clip != _clip) {
      setState(() => _clip = clip);
    }
    final dimension = metrics.viewportDimension;
    final previous = _dimension;
    _dimension = dimension;
    var target = metrics.pixels;
    final resting = _resting;
    if (previous != null && dimension < previous) {
      _resting ??= (dimension: previous, pixels: metrics.pixels);
    } else if (resting != null && dimension >= resting.dimension) {
      _resting = null;
      target = resting.pixels;
    }
    // A taller window can leave the old offset past the new end; settle at
    // once instead of springing the page back.
    final clamped = target.clamp(
      metrics.minScrollExtent,
      metrics.maxScrollExtent,
    );
    final jumped = clamped != metrics.pixels && _controller.hasClients;
    if (jumped) {
      _controller.jumpTo(clamped);
    }
    if (previous != null && previous != dimension) {
      if (jumped) {
        // Measure the selection once the jump has been laid out.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            _viewportChanged.changed();
          }
        });
      } else {
        _viewportChanged.changed();
      }
    }
    return false;
  }

  bool _onUserScroll(UserScrollNotification notification) {
    if (notification.depth == 0) {
      _resting = null;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final scroll = NotificationListener<UserScrollNotification>(
      onNotification: _onUserScroll,
      child: NotificationListener<ScrollMetricsNotification>(
        onNotification: _onMetrics,
        child: ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(overscroll: false),
          child: _RevealScope(
            state: this,
            child: CustomScrollView(
              controller: _controller,
              physics: const ClampingScrollPhysics(),
              clipBehavior: _clip ? Clip.hardEdge : Clip.none,
              slivers: [
                for (final child in widget.header)
                  SliverToBoxAdapter(child: child),
                SliverLayoutBuilder(
                  builder: (context, constraints) => SliverToBoxAdapter(
                    child: SizedBox(
                      height: math.max(
                        constraints.viewportMainAxisExtent -
                            constraints.precedingScrollExtent,
                        widget.minFill,
                      ),
                      child: widget.fill,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    // Keep the scroll view at a fixed tree position whether or not there is
    // a footer, so paging in or out of a second page keeps its state.
    return Column(
      children: [
        Expanded(child: scroll),
        ?widget.footer,
      ],
    );
  }
}

class _ViewportChanged extends ChangeNotifier {
  void changed() => notifyListeners();
}

/// Lets [RevealWhenSelected] follow its [LibraryGridScroll]'s viewport.
class _RevealScope extends InheritedWidget {
  const _RevealScope({required this.state, required super.child});

  final _LibraryGridScrollState state;

  @override
  bool updateShouldNotify(_RevealScope oldWidget) => state != oldWidget.state;
}

/// Scrolls the enclosing [LibraryGridScroll] so a [selected] child is fully
/// visible after selection, paging, a window resize or the dock showing
/// (any change of the scroll viewport's size). Selection is owned by
/// HomeScreen, not Flutter focus, and only a clipped child moves the page,
/// so pointer scrolling and fitting layouts stay put.
class RevealWhenSelected extends StatefulWidget {
  const RevealWhenSelected({
    super.key,
    required this.selected,
    required this.child,
    this.paintScale = 1,
  }) : assert(paintScale >= 1);

  final bool selected;
  final Widget child;

  /// Reserve the settled focus lift even while its paint animation starts.
  /// Layout bounds alone omit this area outside the child's box.
  final double paintScale;

  @override
  State<RevealWhenSelected> createState() => _RevealWhenSelectedState();
}

class _RevealWhenSelectedState extends State<RevealWhenSelected> {
  Size? _viewport;
  _LibraryGridScrollState? _scroll;

  @override
  void initState() {
    super.initState();
    _reveal(selection: true);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scroll = context
        .dependOnInheritedWidgetOfExactType<_RevealScope>()
        ?.state;
    if (scroll != _scroll) {
      _scroll?._viewportChanged.removeListener(_onViewportChanged);
      _scroll = scroll?.._viewportChanged.addListener(_onViewportChanged);
    }
    final viewport = MediaQuery.sizeOf(context);
    if (_viewport != null && _viewport != viewport) {
      _reveal();
    }
    _viewport = viewport;
  }

  @override
  void didUpdateWidget(covariant RevealWhenSelected oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selected && !oldWidget.selected) {
      _reveal(selection: true);
    }
  }

  @override
  void dispose() {
    _scroll?._viewportChanged.removeListener(_onViewportChanged);
    super.dispose();
  }

  void _reveal({bool selection = false}) {
    if (!widget.selected) {
      return;
    }
    // A new selection owns the page from here: the dock hiding must not
    // put back an offset saved for the previous one.
    if (selection) {
      _scroll?._resting = null;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _ensureVisible());
  }

  /// The viewport reports its new size after layout, from a post-frame
  /// callback; check now, since no further frame may follow (the dock's
  /// last animation frame).
  void _onViewportChanged() => _ensureVisible();

  void _ensureVisible() {
    if (!mounted || !widget.selected) {
      return;
    }
    final scrollable = Scrollable.maybeOf(context);
    final box = context.findRenderObject();
    if (scrollable == null || box is! RenderBox || !box.hasSize) {
      return;
    }
    final position = scrollable.position;
    if (position.maxScrollExtent <= 0) {
      return;
    }
    // A controller move takes over from any pointer-scroll momentum.
    if (position.isScrollingNotifier.value) {
      position.jumpTo(position.pixels);
    }
    final viewport = scrollable.context.findRenderObject()! as RenderBox;
    final outset = box.size.height * (widget.paintScale - 1) / 2;
    final top = box.localToGlobal(Offset.zero, ancestor: viewport).dy - outset;
    final bottom = top + box.size.height + 2 * outset;
    // The scroll viewport clips scaled paint as well as layout. Move only
    // the missing extent, keeping fitting pages and saved offsets intact.
    final delta = top < 0 ? top : math.max(0.0, bottom - viewport.size.height);
    if (delta != 0) {
      position.jumpTo(
        (position.pixels + delta).clamp(
          position.minScrollExtent,
          position.maxScrollExtent,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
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
    final delay = FolderHero.settleFor(widget.controller.state.artSettle);
    if (delay == Duration.zero) {
      setState(() => _heroId = id);
      return;
    }
    _settle = Timer(delay, () {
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
            child: LibraryGridScroll(
              key: const Key('folder-interior-scroll'),
              minFill:
                  rows * minFolderGameRowHeight(widget.metrics) +
                  (rows - 1) * widget.metrics.gap,
              header: [
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: _FolderBreadcrumb(
                    title: widget.section.title,
                    scale: widget.metrics.scale,
                    onBack: widget.onClose,
                  ),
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
              ],
              // M95 Settings "Page transition": paint-only page motion.
              fill: PageMotion(
                page: page,
                pages: pager.pageCount,
                label: 'library-folder',
                style: widget.controller.state.pageTransition,
                child: Column(
                children: [
                  for (var row = 0; row < rows; row++) ...[
                    if (row > 0) SizedBox(height: widget.metrics.gap),
                    Expanded(
                      child: Row(
                        children: [
                          for (var col = 0; col < columns; col++) ...[
                            if (col > 0) SizedBox(width: widget.metrics.gap),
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
              footer: pager.pageCount > 1
                  ? GridPageIndicator(
                      keyPrefix: 'folder',
                      pager: pager,
                      page: page,
                      scale: widget.metrics.scale,
                      onPage: widget.onPage,
                    )
                  : null,
            ),
          ),
        ),
        Expanded(
          flex: 55,
          child: _HeroPortrait(
            metrics: widget.metrics,
            animate: widget.controller.state.animateHeroes,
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
        builder: (context) => RevealWhenSelected(
          selected: widget.focusedId == app.id,
          paintScale: TileFace.focusedScale,
          child: AppTile(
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
          // Narrow panes (the folder interior at 640 logical px) wrap the
          // label rather than pushing the next chevron off the pane.
          Flexible(
            child: Text(
              'Page ${page + 1} of ${pager.pageCount}  ·  '
              '$first–$last of ${pager.total} $itemLabel',
              key: Key('$keyPrefix-page-label'),
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w700,
                fontSize: 12 * scale,
              ),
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
              Flexible(
                child: Text(
                  title,
                  key: const Key('library-folder-title'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: 13 * scale,
                  ),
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
    this.animate = true,
  });

  final HomeDeckMetrics metrics;
  final AppRecord? app;
  final Color color;

  /// M95 Settings "Animate heroes": crossfade a new portrait (false: cut).
  final bool animate;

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
          // M95 "Animate heroes" off: the portrait switches at once.
          duration: animate
              ? const Duration(milliseconds: 420)
              : Duration.zero,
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
