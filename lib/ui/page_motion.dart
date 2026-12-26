import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:homedeck/core/motion.dart';

/// M95 Settings "Page transition" around one paged grid (Standard Home,
/// the Library root, a folder interior).
///
/// When [page] changes while [context] stays the same, the grid plays the
/// chosen [style] for [kPageTransitionDuration]: Slide moves it in from the
/// side it was paged toward, Pop scales it up from 92 %; both fade in from
/// 40 %. Off (and a changed [context]: another folder, grouping or Home
/// layout) shows the new page at once.
///
/// The motion is paint-only. Layout, hit testing, semantics / UIA rectangles
/// and `localToGlobal` always see the settled page, so focus reveal,
/// viewport containment and every geometry gate measure the final layout
/// even mid-transition, and the tree (focus nodes, tile state) is the same
/// with or without motion — there is never an outgoing copy of the page.
class PageMotion extends StatefulWidget {
  const PageMotion({
    super.key,
    required this.page,
    required this.style,
    required this.child,
    this.context,
    this.label = '',
    this.pages = 0,
  });

  /// Called after the frame on which any transition starts, with e.g.
  /// `home page=2/3` and the style played (HomeScreen's `motion-state`
  /// peer). Set and cleared by HomeScreen.
  static void Function(String where, String style)? onPlayed;

  /// Current page index.
  final int page;

  /// [kPageTransitionOff], [kPageTransitionSlide] or [kPageTransitionPop].
  final String style;

  /// What the pages belong to; a change here never animates.
  final Object? context;

  /// Where the pages are (`home`, `library-root`, `library-folder`) and
  /// how many there are, for [onPlayed].
  final String label;
  final int pages;

  final Widget child;

  @override
  State<PageMotion> createState() => _PageMotionState();
}

class _PageMotionState extends State<PageMotion>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: kPageTransitionDuration,
    value: 1,
  );

  /// +1 when the new page came from the right (paged forward), -1 back.
  double _direction = 1;
  String _playing = kPageTransitionOff;

  @override
  void didUpdateWidget(PageMotion oldWidget) {
    super.didUpdateWidget(oldWidget);
    final style = normalizePageTransition(widget.style);
    if (style != normalizePageTransition(oldWidget.style)) {
      // A new choice applies to the next page turn; finish any motion now.
      _controller.value = 1;
    }
    if (widget.page == oldWidget.page ||
        widget.context != oldWidget.context ||
        style == kPageTransitionOff) {
      return;
    }
    _direction = widget.page > oldWidget.page ? 1 : -1;
    _playing = style;
    _controller.forward(from: 0);
    final where = '${widget.label} page=${widget.page + 1}/${widget.pages}';
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        PageMotion.onPlayed?.call(where, style);
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _PaintMotion(
    progress: _controller,
    style: _playing,
    direction: _direction,
    child: widget.child,
  );
}

class _PaintMotion extends SingleChildRenderObjectWidget {
  const _PaintMotion({
    required this.progress,
    required this.style,
    required this.direction,
    super.child,
  });

  final Animation<double> progress;
  final String style;
  final double direction;

  @override
  RenderPageMotion createRenderObject(BuildContext context) =>
      RenderPageMotion(progress: progress, style: style, direction: direction);

  @override
  void updateRenderObject(BuildContext context, RenderPageMotion renderObject) {
    renderObject
      ..progress = progress
      ..style = style
      ..direction = direction;
  }
}

/// Paints its child moved / scaled / faded for a page transition without
/// changing its layout, hit testing or paint transform (see [PageMotion]).
class RenderPageMotion extends RenderProxyBox {
  RenderPageMotion({
    required Animation<double> progress,
    required String style,
    required double direction,
  }) : _progress = progress,
       _style = style,
       _direction = direction;

  Animation<double> _progress;
  set progress(Animation<double> value) {
    if (identical(value, _progress)) {
      return;
    }
    if (attached) {
      _progress.removeListener(_tick);
      value.addListener(_tick);
    }
    _progress = value;
    _tick();
  }

  String _style;
  set style(String value) {
    if (value != _style) {
      _style = value;
      _tick();
    }
  }

  double _direction;
  set direction(double value) {
    if (value != _direction) {
      _direction = value;
      markNeedsPaint();
    }
  }

  /// True while a transition is mid-way (read by tests).
  bool get moving => _style != kPageTransitionOff && _progress.value < 1;

  bool _wasMoving = false;

  void _tick() {
    final now = moving;
    if (now != _wasMoving) {
      _wasMoving = now;
      markNeedsCompositingBitsUpdate();
    }
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _wasMoving = moving;
    _progress.addListener(_tick);
  }

  @override
  void detach() {
    _progress.removeListener(_tick);
    super.detach();
  }

  /// Settled pages need no layer; a moving one gets an offset / scale and an
  /// opacity layer around the child's own paint.
  @override
  bool get alwaysNeedsCompositing => child != null && _wasMoving;

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child == null) {
      return;
    }
    if (!_wasMoving) {
      layer = null;
      context.paintChild(child, offset);
      return;
    }
    final t = Curves.easeOutCubic.transform(_progress.value.clamp(0.0, 1.0));
    final alpha = (255 * (0.4 + 0.6 * t)).round().clamp(0, 255);
    final Matrix4 transform;
    if (_style == kPageTransitionPop) {
      final scale = 0.92 + 0.08 * t;
      final center = size.center(Offset.zero);
      transform = Matrix4.identity()
        ..translateByDouble(center.dx, center.dy, 0, 1)
        ..scaleByDouble(scale, scale, 1, 1)
        ..translateByDouble(-center.dx, -center.dy, 0, 1);
    } else {
      final dx = _direction * size.width * 0.08 * (1 - t);
      transform = Matrix4.translationValues(dx, 0, 0);
    }
    layer = context.pushOpacity(
      offset,
      alpha,
      (context, offset) => context.pushTransform(
        needsCompositing,
        offset,
        transform,
        (context, offset) => context.paintChild(child, offset),
      ),
      oldLayer: layer as OpacityLayer?,
    );
  }
}
