import 'dart:async';

import 'package:flutter/widgets.dart';

/// How long focus must rest on a game before its hero / backdrop / folder
/// portrait starts to crossfade in (M84).
const artSettleDelay = Duration(milliseconds: 120);

/// Builds [builder] with the [data] captured when [settleKey] last stayed
/// unchanged for [delay] (M84).
///
/// A fast D-pad sweep changes the focused game every repeat. Each change
/// used to start a new full-screen hero decode, a texture upload and a new
/// AnimatedSwitcher layer (blurred, faded) on the very next frame — several
/// in flight at once on the Ally. Here a new key only takes effect once focus
/// has settled; while the key is unchanged, fresh [data] (colour, appearance
/// toggles) passes straight through. The first build is immediate.
class SettledArt<T> extends StatefulWidget {
  const SettledArt({
    super.key,
    required this.settleKey,
    required this.data,
    required this.builder,
    this.delay = artSettleDelay,
  });

  final Object? settleKey;
  final T data;
  final Duration delay;
  final Widget Function(BuildContext context, Object? settleKey, T data)
  builder;

  @override
  State<SettledArt<T>> createState() => _SettledArtState<T>();
}

class _SettledArtState<T> extends State<SettledArt<T>> {
  late Object? _key = widget.settleKey;
  late T _data = widget.data;
  Timer? _timer;
  Object? _timerKey;

  @override
  void didUpdateWidget(SettledArt<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = widget.settleKey;
    if (next == _key) {
      // Back on the shown game (or nothing moved): no pending swap.
      _timer?.cancel();
      _timer = null;
      _timerKey = null;
      _data = widget.data;
      return;
    }
    if (_timer != null && _timerKey == next) {
      return;
    }
    _timer?.cancel();
    _timerKey = next;
    if (widget.delay == Duration.zero) {
      _settle();
      return;
    }
    _timer = Timer(widget.delay, () {
      if (mounted) {
        setState(_settle);
      }
    });
  }

  void _settle() {
    _timer = null;
    _timerKey = null;
    _key = widget.settleKey;
    _data = widget.data;
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _key, _data);
}

/// AnimatedSwitcher layout that keeps only the newest outgoing child (M84):
/// a return to a game mid-fade never stacks more than two full-screen art
/// layers. Older outgoing layers leave the tree; their images stay owned by
/// the image cache / the raster thread's own references, never disposed by
/// us while a frame may still use them.
Widget newestOutgoingLayout(Widget? current, List<Widget> previous) => Stack(
  alignment: Alignment.center,
  children: [if (previous.isNotEmpty) previous.last, ?current],
);
