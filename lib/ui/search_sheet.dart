import 'package:homedeck/ui/app_tile.dart';
import 'package:homedeck/core/art_file_image.dart';

import 'dart:io';

import 'package:homedeck/core/global_search.dart';
import 'package:homedeck/core/library_controller.dart';
import 'package:homedeck/ui/branding.dart';
import 'package:homedeck/ui/on_screen_keyboard.dart';
import 'package:material_ui/material_ui.dart';

/// Global Search (Y). Input is routed here by HomeScreen (D-pad, A/B/X/Y,
/// LB/RB, `-`, physical keys and the runner hook) through [session]; this
/// widget only draws it and handles pointer taps.
class GlobalSearchSheet extends StatefulWidget {
  const GlobalSearchSheet({
    super.key,
    required this.session,
    required this.controller,
    required this.scale,
    required this.onClose,
    required this.onActivate,
    this.onRunRecent,
    this.onRemoveRecent,
    this.onPickChip,
    this.onClearFilter,
  });

  final SearchSession session;
  final LibraryController controller;
  final double scale;
  final VoidCallback onClose;

  /// Launch / open the hit (A, Enter, tap).
  final ValueChanged<SearchHit> onActivate;

  /// M80: tap on recent row `index` (re-runs its query).
  final ValueChanged<int>? onRunRecent;

  /// M80: the remove button on recent row `index`.
  final ValueChanged<int>? onRemoveRecent;

  /// M87: tap on filter chip `index` (0 = All).
  final ValueChanged<int>? onPickChip;

  /// M87: the header's filter pill (clears the filter).
  final VoidCallback? onClearFilter;

  @override
  State<GlobalSearchSheet> createState() => _GlobalSearchSheetState();
}

class _GlobalSearchSheetState extends State<GlobalSearchSheet> {
  final _scroll = ScrollController();
  final _focusedChipKey = GlobalKey();

  SearchSession get _session => widget.session;
  double get _rowExtent => 64 * widget.scale;

  @override
  void initState() {
    super.initState();
    _session.addListener(_onSession);
  }

  @override
  void didUpdateWidget(GlobalSearchSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.session, widget.session)) {
      oldWidget.session.removeListener(_onSession);
      widget.session.addListener(_onSession);
    }
  }

  @override
  void dispose() {
    _session.removeListener(_onSession);
    _scroll.dispose();
    super.dispose();
  }

  void _onSession() {
    if (!mounted) {
      return;
    }
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) => _revealFocused());
  }

  void _revealFocused() {
    if (!mounted) {
      return;
    }
    if (_session.chipsFocused) {
      final chip = _focusedChipKey.currentContext;
      if (chip != null) {
        Scrollable.ensureVisible(chip, alignment: 0.5);
      }
      return;
    }
    if (!_scroll.hasClients) {
      return;
    }
    final index = _session.recentMode
        ? _session.recentIndex
        : _session.resultIndex;
    final top = index * _rowExtent;
    final bottom = top + _rowExtent;
    final position = _scroll.position;
    double? target;
    if (top < position.pixels) {
      target = top;
    } else if (bottom > position.pixels + position.viewportDimension) {
      target = bottom - position.viewportDimension;
    }
    if (target != null) {
      _scroll.jumpTo(target.clamp(0, position.maxScrollExtent));
    }
  }

  @override
  Widget build(BuildContext context) {
    final scale = widget.scale;
    final hits = _session.results;
    final keyboard = _session.keyboardVisible;
    final recentMode = _session.recentMode;
    final chips = _session.chipsFocused;
    final filtered = _session.filter != null;
    return Material(
      color: Colors.black.withValues(alpha: 0.45),
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 880,
            maxHeight: keyboard ? 760 : 640,
          ),
          child: Material(
            key: const Key('global-search'),
            color: const Color(0xFF1B2433),
            elevation: 8,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(28),
              side: const BorderSide(color: HomeDeckColors.cyan, width: 2),
            ),
            child: Padding(
              padding: EdgeInsets.all(22 * scale),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _queryBox(scale),
                  if (_session.filters.isNotEmpty) ...[
                    SizedBox(height: 8 * scale),
                    _chipRow(scale),
                  ],
                  SizedBox(height: 8 * scale),
                  Text(
                    keyboard
                        ? recentMode
                              ? 'A type   Y space   LB/RB recent searches   '
                                    'B hide keyboard'
                              : 'A type   X delete   Y space   '
                                    'LB/RB results   B hide keyboard'
                        : chips
                        ? 'A pick filter   ◀ ▶ filters   X clear filter   '
                              'B back to results'
                        : recentMode
                        ? 'A search again   X remove   Y keyboard   '
                              'LB/RB filter   B close'
                        : 'A open   − details   Y keyboard   '
                              'LB/RB filter   X delete   '
                              '${filtered ? 'B clear filter' : 'B close'}',
                    key: const Key('search-hints'),
                    style: TextStyle(
                      color: HomeDeckColors.muted,
                      fontSize: 12 * scale,
                    ),
                  ),
                  SizedBox(height: 8 * scale),
                  if (recentMode)
                    Padding(
                      padding: EdgeInsets.only(bottom: 4 * scale),
                      child: Text(
                        'Recent searches',
                        key: const Key('search-recent-heading'),
                        style: TextStyle(
                          color: HomeDeckColors.muted,
                          fontSize: 13 * scale,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  Expanded(
                    child: recentMode
                        ? ListView.builder(
                            key: const Key('search-recent-list'),
                            controller: _scroll,
                            itemExtent: _rowExtent,
                            itemCount: _session.recent.length,
                            itemBuilder: (context, index) => _recentRow(
                              _session.recent[index],
                              index,
                              scale,
                            ),
                          )
                        : hits.isEmpty
                        ? const Center(child: Text('No matches'))
                        : ListView.builder(
                            key: const Key('search-results'),
                            controller: _scroll,
                            itemExtent: _rowExtent,
                            itemCount: hits.length,
                            itemBuilder: (context, index) =>
                                _hitRow(hits[index], index, scale),
                          ),
                  ),
                  if (keyboard) ...[
                    SizedBox(height: 10 * scale),
                    _keyboard(scale),
                  ],
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: widget.onClose,
                      child: const Text('Close  ·  B'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _queryBox(double scale) {
    final query = _session.query;
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: 14 * scale,
        vertical: 12 * scale,
      ),
      decoration: BoxDecoration(
        color: HomeDeckColors.canvasDeep,
        borderRadius: BorderRadius.circular(14 * scale),
        border: Border.all(color: HomeDeckColors.glassEdge),
      ),
      child: Row(
        children: [
          const Icon(Icons.search_rounded, color: HomeDeckColors.muted),
          SizedBox(width: 10 * scale),
          Expanded(
            child: Text(
              query.isEmpty
                  ? _session.filter == null
                        ? 'Search games, apps, folders and collections'
                        : 'Search ${_session.filter!.label}'
                  : '$query▏',
              key: const Key('search-query'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: query.isEmpty
                    ? HomeDeckColors.muted
                    : HomeDeckColors.ink,
                fontSize: 18 * scale,
              ),
            ),
          ),
          if (_session.filter case final filter?)
            Padding(
              padding: EdgeInsets.only(right: 10 * scale),
              child: Semantics(
                button: true,
                label: 'Filter ${filter.label}, clear',
                child: GestureDetector(
                  key: const Key('search-filter-pill'),
                  behavior: HitTestBehavior.opaque,
                  onTap: widget.onClearFilter,
                  child: Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: 10 * scale,
                      vertical: 4 * scale,
                    ),
                    decoration: BoxDecoration(
                      color: HomeDeckColors.cyanDeep.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(20 * scale),
                      border: Border.all(color: HomeDeckColors.cyan),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.filter_alt_rounded,
                          color: HomeDeckColors.ink,
                          size: 16 * scale,
                        ),
                        SizedBox(width: 4 * scale),
                        Text(
                          filter.label,
                          style: TextStyle(
                            color: HomeDeckColors.ink,
                            fontSize: 13 * scale,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        SizedBox(width: 4 * scale),
                        Icon(
                          Icons.close_rounded,
                          color: HomeDeckColors.ink,
                          size: 14 * scale,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          Text(
            _session.recentMode ? '' : '${_session.results.length}',
            key: const Key('search-count'),
            style: TextStyle(color: HomeDeckColors.muted, fontSize: 14 * scale),
          ),
        ],
      ),
    );
  }

  /// M87: All + one chip per store / platform. D-pad Up from the first row
  /// reaches it (keyboard hidden); a tap picks a chip.
  Widget _chipRow(double scale) {
    final filters = _session.filters;
    final active = _session.filter;
    final rowFocused = _session.chipsFocused;
    Widget chip(int index, String label, bool selected) {
      final focused = rowFocused && index == _session.chipIndex;
      return Padding(
        key: focused ? _focusedChipKey : null,
        padding: EdgeInsets.only(right: 8 * scale),
        child: Semantics(
          button: true,
          selected: selected,
          label: 'Filter $label',
          child: GestureDetector(
            key: Key('search-chip-$index'),
            behavior: HitTestBehavior.opaque,
            onTap: () => widget.onPickChip?.call(index),
            child: Container(
              padding: EdgeInsets.symmetric(
                horizontal: 12 * scale,
                vertical: 6 * scale,
              ),
              decoration: BoxDecoration(
                color: selected
                    ? HomeDeckColors.cyanDeep.withValues(alpha: 0.45)
                    : HomeDeckColors.canvasDeep,
                borderRadius: BorderRadius.circular(18 * scale),
                border: Border.all(
                  color: focused
                      ? HomeDeckColors.cyan
                      : selected
                      ? HomeDeckColors.cyanDeep
                      : HomeDeckColors.glassEdge,
                  width: focused ? 2 : 1,
                ),
              ),
              child: Text(
                label,
                style: TextStyle(
                  color: selected || focused
                      ? HomeDeckColors.ink
                      : HomeDeckColors.muted,
                  fontSize: 13 * scale,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return SizedBox(
      height: 34 * scale,
      child: SingleChildScrollView(
        key: const Key('search-chips'),
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            chip(0, 'All', active == null),
            for (var i = 0; i < filters.length; i++)
              chip(i + 1, filters[i].label, filters[i] == active),
          ],
        ),
      ),
    );
  }

  Widget _hitRow(SearchHit hit, int index, double scale) {
    final focused = index == _session.resultIndex && !_session.chipsFocused;
    final app = hit.coverApp;
    final File? cover = app == null
        ? null
        : widget.controller.artFor(app)?.artCover ??
              widget.controller.iconFile(app);
    return Semantics(
      selected: focused,
      button: true,
      label: hit.title,
      child: GestureDetector(
        key: Key('search-hit-${hit.id}'),
        behavior: HitTestBehavior.opaque,
        onTap: () {
          _session.focusResult(index);
          widget.onActivate(hit);
        },
        child: Container(
          margin: EdgeInsets.symmetric(vertical: 3 * scale),
          padding: EdgeInsets.symmetric(horizontal: 10 * scale),
          decoration: BoxDecoration(
            color: focused
                ? HomeDeckColors.cyanDeep.withValues(alpha: 0.22)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(12 * scale),
            border: Border.all(
              color: focused ? HomeDeckColors.cyan : Colors.transparent,
              width: 2,
            ),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 40 * scale,
                height: 52 * scale,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(6 * scale),
                  child: _thumb(hit, cover, scale),
                ),
              ),
              SizedBox(width: 12 * scale),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      hit.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: HomeDeckColors.ink,
                        fontSize: 16 * scale,
                        fontWeight: focused ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                    Text(
                      hit.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: HomeDeckColors.muted,
                        fontSize: 12 * scale,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                hit.kindLabel,
                style: TextStyle(
                  color: HomeDeckColors.muted,
                  fontSize: 12 * scale,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _recentRow(String query, int index, double scale) {
    final focused = index == _session.recentIndex && !_session.chipsFocused;
    return Semantics(
      selected: focused,
      button: true,
      label: 'Recent search $query',
      child: GestureDetector(
        key: Key('search-recent-$index'),
        behavior: HitTestBehavior.opaque,
        onTap: () => widget.onRunRecent?.call(index),
        child: Container(
          margin: EdgeInsets.symmetric(vertical: 3 * scale),
          padding: EdgeInsets.symmetric(horizontal: 10 * scale),
          decoration: BoxDecoration(
            color: focused
                ? HomeDeckColors.cyanDeep.withValues(alpha: 0.22)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(12 * scale),
            border: Border.all(
              color: focused ? HomeDeckColors.cyan : Colors.transparent,
              width: 2,
            ),
          ),
          child: Row(
            children: [
              Icon(
                Icons.history_rounded,
                color: HomeDeckColors.muted,
                size: 24 * scale,
              ),
              SizedBox(width: 14 * scale),
              Expanded(
                child: Text(
                  query,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: HomeDeckColors.ink,
                    fontSize: 16 * scale,
                    fontWeight: focused ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ),
              if (focused)
                Padding(
                  padding: EdgeInsets.only(right: 8 * scale),
                  child: Text(
                    'X remove',
                    style: TextStyle(
                      color: HomeDeckColors.muted,
                      fontSize: 12 * scale,
                    ),
                  ),
                ),
              ExcludeFocus(
                child: IconButton(
                  key: Key('search-recent-remove-$index'),
                  tooltip: 'Remove',
                  iconSize: 20 * scale,
                  onPressed: widget.onRemoveRecent == null
                      ? null
                      : () => widget.onRemoveRecent!(index),
                  icon: const Icon(
                    Icons.close_rounded,
                    color: HomeDeckColors.muted,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _thumb(SearchHit hit, File? cover, double scale) {
    Widget placeholder() => ColoredBox(
      color: HomeDeckColors.deepIndigo,
      child: Icon(
        hit.isCollection
            ? Icons.collections_bookmark_rounded
            : hit.isFolder
            ? Icons.folder_rounded
            : Icons.sports_esports_rounded,
        color: HomeDeckColors.muted,
        size: 22 * scale,
      ),
    );
    if (cover == null) {
      return placeholder();
    }
    return Image(
      // Same bounds as the Library tile (M84): results reuse the tile's
      // decode instead of starting a second one per focus change.
      image: artImage(cover, width: tileCoverDecodeWidth),
      key: Key('search-thumb-${hit.id}'),
      fit: BoxFit.cover,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => placeholder(),
    );
  }

  Widget _keyboard(double scale) => OnScreenKeyboard(
    keyPrefix: 'search',
    row: _session.keyRow,
    col: _session.keyCol,
    scale: scale,
    onTap: _session.pressAt,
  );
}
