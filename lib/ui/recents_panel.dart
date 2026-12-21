import 'package:homedeck/ui/app_tile.dart';
import 'package:homedeck/core/art_file_image.dart';

import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:homedeck/core/models/app_record.dart';
import 'package:homedeck/ui/branding.dart';
import 'package:homedeck/ui/intents.dart';
import 'package:homedeck/ui/menu_chrome.dart';
import 'package:material_ui/material_ui.dart';

/// Empty-state copy for the Recents / app drawer slide-over.
const String kRecentsEmptyCopy = 'No recent apps';

/// `recents-state` UIA Name: `count=<n> first=<name>` (M67).
String recentsStatus(List<AppRecord> recents) =>
    'count=${recents.length} first=${recents.isEmpty ? '' : recents.first.displayName}';

/// Recents / app-drawer slide-over (iiSU "jump back in"). Lists recently
/// launched library games, most recent first, with their cover art.
/// [selected] is driven by HomeScreen's D-pad / arrows; A / Enter launches
/// it through the normal launch path ([onLaunch]); a tap selects and
/// launches.
class RecentsPanel extends StatelessWidget {
  const RecentsPanel({
    super.key,
    required this.scale,
    required this.onClose,
    this.apps = const <AppRecord>[],
    this.selected = 0,
    this.coverFor,
    this.onLaunch,
  });

  final double scale;
  final VoidCallback onClose;
  final List<AppRecord> apps;
  final int selected;
  final File? Function(AppRecord app)? coverFor;
  final ValueChanged<AppRecord>? onLaunch;

  @override
  Widget build(BuildContext context) {
    return Actions(
      actions: {
        DismissOverlayIntent: CallbackAction<DismissOverlayIntent>(
          onInvoke: (_) {
            onClose();
            return null;
          },
        ),
      },
      child: Focus(
        autofocus: true,
        child: Material(
          color: Colors.black.withValues(alpha: 0.45),
          child: Align(
            alignment: Alignment.centerRight,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: 420 * scale,
                minWidth: 320 * scale,
              ),
              child: Material(
                key: const Key('recents-drawer'),
                color: const Color(0xFF1B2433),
                elevation: 8,
                shape: const RoundedRectangleBorder(
                  borderRadius: BorderRadius.horizontal(
                    left: Radius.circular(24),
                  ),
                  side: BorderSide(color: HomeDeckColors.cyan, width: 2),
                ),
                child: SafeArea(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      22 * scale,
                      20 * scale,
                      22 * scale,
                      18 * scale,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Recents',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 22 * scale,
                                ),
                              ),
                            ),
                            Semantics(
                              key: const Key('recents-close'),
                              button: true,
                              label: 'Close recents',
                              onTap: onClose,
                              child: GestureDetector(
                                onTap: onClose,
                                child: Text(
                                  'Close · B',
                                  style: TextStyle(
                                    color: HomeDeckColors.muted,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13 * scale,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        SizedBox(height: 16 * scale),
                        Expanded(
                          child: apps.isEmpty
                              ? Center(
                                  child: Semantics(
                                    key: const Key('recents-empty'),
                                    container: true,
                                    label: kRecentsEmptyCopy,
                                    excludeSemantics: true,
                                    child: Text(
                                      kRecentsEmptyCopy,
                                      style: TextStyle(
                                        color: HomeDeckColors.muted,
                                        fontWeight: FontWeight.w600,
                                        fontSize: 15 * scale,
                                      ),
                                    ),
                                  ),
                                )
                              : _RecentsList(
                                  apps: apps,
                                  selected: selected.clamp(0, apps.length - 1),
                                  scale: scale,
                                  coverFor: coverFor,
                                  onLaunch: onLaunch,
                                ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RecentsList extends StatefulWidget {
  const _RecentsList({
    required this.apps,
    required this.selected,
    required this.scale,
    this.coverFor,
    this.onLaunch,
  });

  final List<AppRecord> apps;
  final int selected;
  final double scale;
  final File? Function(AppRecord app)? coverFor;
  final ValueChanged<AppRecord>? onLaunch;

  @override
  State<_RecentsList> createState() => _RecentsListState();
}

class _RecentsListState extends State<_RecentsList> {
  final _keys = <int, GlobalKey>{};
  Size? _viewportSize;
  TextScaler? _textScaler;

  GlobalKey _keyFor(int index) => _keys.putIfAbsent(index, GlobalKey.new);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final size = MediaQuery.sizeOf(context);
    final textScaler = MediaQuery.textScalerOf(context);
    if (_viewportSize != size || _textScaler != textScaler) {
      _viewportSize = size;
      _textScaler = textScaler;
      _reveal();
    }
  }

  @override
  void didUpdateWidget(covariant _RecentsList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selected != widget.selected ||
        oldWidget.scale != widget.scale ||
        oldWidget.apps != widget.apps) {
      _reveal();
    }
  }

  void _reveal() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final context = _keys[widget.selected]?.currentContext;
      if (context != null && context.mounted) {
        // Use the latest selection after layout; rapid moves and resizes
        // must not leave competing scroll animations targeting old rows.
        Scrollable.ensureVisible(context, alignment: 0.5);
      }
    });
  }

  double _retainedOffset(ScrollMetrics position) {
    final row = _keys[widget.selected]?.currentContext?.findRenderObject();
    if (row is! _RecentGeometryBox || !row.hasSize) return position.pixels;
    final viewport = RenderAbstractViewport.of(row);
    final top = viewport.getOffsetToReveal(row, 0, rect: row.bounds).offset;
    final bottom = viewport.getOffsetToReveal(row, 1, rect: row.bounds).offset;
    if (bottom > top) return position.pixels;
    return position.pixels.clamp(bottom, top);
  }

  @override
  Widget build(BuildContext context) {
    final scale = widget.scale;
    return SingleChildScrollView(
      physics: _RetainRecentSelection(offsetFor: _retainedOffset),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var index = 0; index < widget.apps.length; index++)
            _RecentGeometry(
              key: _keyFor(index),
              child: _RecentRow(
                index: index,
                app: widget.apps[index],
                selected: index == widget.selected,
                scale: scale,
                cover: widget.coverFor?.call(widget.apps[index]),
                onTap: widget.onLaunch == null
                    ? null
                    : () => widget.onLaunch!(widget.apps[index]),
              ),
            ),
        ],
      ),
    );
  }
}

class _RecentGeometry extends SingleChildRenderObjectWidget {
  const _RecentGeometry({super.key, required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RecentGeometryBox();
}

class _RecentGeometryBox extends RenderProxyBox {
  Rect bounds = Rect.zero;

  @override
  void performLayout() {
    super.performLayout();
    // Capture during our own layout, where reading size is permitted.
    bounds = Offset.zero & size;
  }
}

/// Correct during viewport layout, before paint, even when a resize arrives
/// while the scroll position is already being corrected or is out of range.
/// Default range-maintaining physics can defer those cases to a ballistic
/// activity, leaving the selected row clipped until that activity finishes.
class _RetainRecentSelection extends ScrollPhysics {
  const _RetainRecentSelection({required this.offsetFor, super.parent});

  final double Function(ScrollMetrics) offsetFor;

  @override
  _RetainRecentSelection applyTo(ScrollPhysics? ancestor) =>
      _RetainRecentSelection(
        offsetFor: offsetFor,
        parent: buildParent(ancestor),
      );

  @override
  double adjustPositionForNewDimensions({
    required ScrollMetrics oldPosition,
    required ScrollMetrics newPosition,
    required bool isScrolling,
    required double velocity,
  }) =>
      offsetFor(newPosition)
          .clamp(newPosition.minScrollExtent, newPosition.maxScrollExtent);
}

class _RecentRow extends StatelessWidget {
  const _RecentRow({
    required this.index,
    required this.app,
    required this.selected,
    required this.scale,
    this.cover,
    this.onTap,
  });

  final int index;
  final AppRecord app;
  final bool selected;
  final double scale;
  final File? cover;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final coverWidth = 54 * scale;
    final coverHeight = 72 * scale;
    final face = Container(
      width: coverWidth,
      height: coverHeight,
      color: backdropColorFor(app.id),
      alignment: Alignment.center,
      child: Text(
        app.displayName.isEmpty ? '?' : app.displayName[0].toUpperCase(),
        style: TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w800,
          fontSize: 22 * scale,
        ),
      ),
    );
    final file = cover;
    return Semantics(
      key: Key('recents-line-$index'),
      button: true,
      selected: selected,
      label: app.displayName,
      onTap: onTap,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          margin: EdgeInsets.symmetric(vertical: 4 * scale),
          padding: EdgeInsets.all(8 * scale),
          decoration: BoxDecoration(
            color: selected
                ? HomeDeckColors.cyan.withValues(alpha: 0.18)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? HomeDeckColors.cyan : Colors.transparent,
              width: 2,
            ),
          ),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: SizedBox(
                  width: coverWidth,
                  height: coverHeight,
                  child: file == null
                      ? face
                      : Image(
                          image: artImage(file, width: tileCoverDecodeWidth),
                          fit: BoxFit.cover,
                          gaplessPlayback: true,
                          errorBuilder: (_, _, _) => face,
                        ),
                ),
              ),
              SizedBox(width: 14 * scale),
              Expanded(
                child: Text(
                  app.displayName,
                  key: Key('recents-title-$index'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                    fontSize: 15 * scale,
                  ),
                ),
              ),
              if (selected)
                Text(
                  'A',
                  style: TextStyle(
                    color: HomeDeckColors.cyan,
                    fontWeight: FontWeight.w800,
                    fontSize: 13 * scale,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
