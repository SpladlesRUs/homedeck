import 'dart:math' as math;
import 'package:homedeck/core/focus_diagnostics.dart';

import 'package:homedeck/core/menu_music.dart';
import 'package:homedeck/core/menu_playlist.dart';
import 'package:homedeck/ui/app_tile.dart';
import 'package:homedeck/ui/branding.dart';
import 'package:material_ui/material_ui.dart';

const nowPlayingId = '__homedeck_nowplaying__';

bool isNowPlayingId(String id) => id == nowPlayingId;

class NowPlayingTile extends StatefulWidget {
  const NowPlayingTile({
    super.key,
    required this.metrics,
    required this.music,
    required this.focused,
    required this.focusNode,
    required this.onFocus,
    required this.onActivate,
  });

  final HomeDeckMetrics metrics;
  final MenuMusicController? music;
  final bool focused;
  final FocusNode focusNode;
  final VoidCallback onFocus;
  final VoidCallback onActivate;

  @override
  State<NowPlayingTile> createState() => _NowPlayingTileState();
}

class _NowPlayingTileState extends State<NowPlayingTile>
    with SingleTickerProviderStateMixin {
  late final AnimationController _motion;

  @override
  void initState() {
    super.initState();
    _motion = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 10),
    )..repeat();
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final diagnosticCreation = FocusDiagnostics.generation;
    final music = widget.music;
    final title = music?.currentTitle ?? 'Menu music';
    final playing = music?.isPlaying ?? false;
    final enabled = music?.musicEnabled ?? false;
    final index = music?.currentIndex ?? 0;
    final total = MenuPlaylist.tracks.length;
    final n = total == 0 ? 0 : (index % total) + 1;
    final scale = widget.metrics.scale;
    final titleStyle = TextStyle(
      color: Colors.white,
      fontWeight: FontWeight.w800,
      fontSize: 28 * scale,
      height: 1.15,
    );
    return Focus(
      focusNode: widget.focusNode,
      onFocusChange: (hasFocus) {
        if (hasFocus) {
          FocusDiagnostics.note('passive_np', node: widget.focusNode.hashCode, created: diagnosticCreation);
          widget.onFocus();
        }
      },
      child: GestureDetector(
        onTap: () {
          FocusDiagnostics.note('tap_np', node: widget.focusNode.hashCode);
          widget.focusNode.requestFocus();
          widget.onFocus();
          widget.onActivate();
        },
        child: Semantics(
          label: 'Now playing $title',
          button: true,
          child: TileFace(
            metrics: widget.metrics,
            focused: widget.focused,
            hovered: false,
            child: AnimatedBuilder(
              animation: _motion,
              builder: (context, child) {
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment(-1 + _motion.value * 2, -1),
                          end: Alignment(1 - _motion.value * 2, 1),
                          colors: const [
                            Color(0xFF142033),
                            Color(0xFF1C3A52),
                            Color(0xFF2A2450),
                            Color(0xFF123044),
                          ],
                        ),
                      ),
                    ),
                    CustomPaint(painter: _MenuWavePainter(t: _motion.value)),
                    ?child,
                  ],
                );
              },
              // Content does not depend on the motion; keep it (and its
              // text measurement) out of the per-frame rebuild.
              child: LayoutBuilder(
                builder: (context, outer) {
                  final compact =
                      MediaQuery.textScalerOf(context).scale(14) > 14;
                  double inset(double value) => compact
                      ? math.min(value * scale, outer.maxWidth * 0.08)
                      : value * scale;
                  return Padding(
                    padding: EdgeInsets.fromLTRB(
                      inset(22),
                      inset(20),
                      inset(22),
                      inset(16),
                    ),
                    child: LayoutBuilder(
                      builder: (context, box) {
                        final labelStyle = TextStyle(
                          color: HomeDeckColors.muted,
                          fontWeight: FontWeight.w700,
                          fontSize: 13 * scale,
                        );
                        final subtitleStyle = TextStyle(
                          color: HomeDeckColors.cyan,
                          fontWeight: FontWeight.w700,
                          fontSize: 14 * scale,
                        );
                        final indexStyle = TextStyle(
                          color: HomeDeckColors.muted,
                          fontWeight: FontWeight.w600,
                          fontSize: 13 * scale,
                        );
                        double line(TextStyle style) =>
                            _lineHeight(context, style);
                        final fit = NowPlayingFit.of(
                          size: box.biggest,
                          scale: scale,
                          labelLine: line(labelStyle),
                          titleLine: line(titleStyle),
                          subtitleLine: line(subtitleStyle),
                          indexLine: line(indexStyle),
                        );
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (box.maxHeight >= line(labelStyle) &&
                                box.maxHeight >= 22 * scale &&
                                box.maxWidth >= 22 * scale)
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Flexible(
                                    child: Text(
                                      enabled ? 'Now playing' : 'Last played',
                                      key: const Key('now-playing-label'),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: labelStyle,
                                    ),
                                  ),
                                  Icon(
                                    Icons.music_note_rounded,
                                    color: HomeDeckColors.cyan.withValues(
                                      alpha: 0.85,
                                    ),
                                    size: 22 * scale,
                                  ),
                                ],
                              ),
                            if (fit.titleLines > 0) ...[
                              SizedBox(height: fit.titleGap),
                              Text(
                                title,
                                key: const Key('now-playing-title'),
                                maxLines: fit.titleLines,
                                overflow: TextOverflow.ellipsis,
                                style: titleStyle,
                              ),
                            ],
                            if (fit.subtitle) ...[
                              SizedBox(height: 8 * scale),
                              Text(
                                'HomeDeck Menu Music',
                                key: const Key('now-playing-subtitle'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: subtitleStyle,
                              ),
                            ],
                            if (fit.index) ...[
                              SizedBox(height: 4 * scale),
                              Text(
                                '$n / $total',
                                key: const Key('now-playing-index'),
                                maxLines: 1,
                                style: indexStyle,
                              ),
                            ],
                            const Spacer(),
                            if (fit.control > 0)
                              Row(
                                children: [
                                  _ControlButton(
                                    key: const Key('now-playing-toggle'),
                                    icon: playing
                                        ? Icons.pause_rounded
                                        : Icons.play_arrow_rounded,
                                    extent: fit.control,
                                    size: fit.controlIcon,
                                    onPressed: () => music?.togglePause(),
                                  ),
                                  SizedBox(width: 8 * scale),
                                  _ControlButton(
                                    key: const Key('now-playing-next'),
                                    icon: Icons.skip_next_rounded,
                                    extent: fit.control,
                                    size: fit.controlIcon,
                                    onPressed: () => music?.skipNext(),
                                  ),
                                ],
                              ),
                          ],
                        );
                      },
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Rendered height of one line of [style] in this context.
double _lineHeight(BuildContext context, TextStyle style) {
  final painter = TextPainter(
    text: TextSpan(
      text: 'Ag',
      style: DefaultTextStyle.of(context).style.merge(style),
    ),
    textDirection: TextDirection.ltr,
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: 1,
  )..layout();
  final height = painter.height;
  painter.dispose();
  return height;
}

/// How the Now playing content fits a tile's padded content box.
///
/// [TileFace] is square, so a short Home (logical 640x400, more so with the
/// Jump back in strip) leaves less room than the rows' fixed heights at the
/// 0.72 metrics-scale floor. When everything fits this is the original
/// layout: three title lines, subtitle, index and full-size controls. When
/// it does not, the header and controls stay, controls shrink only to the
/// box, and then the title keeps the whole lines that fit (1-3, ellipsis on
/// overflow) before the subtitle and then the index line. The full title
/// stays in the tile's semantics label and the top bar.
@visibleForTesting
class NowPlayingFit {
  const NowPlayingFit({
    required this.titleGap,
    required this.titleLines,
    required this.subtitle,
    required this.index,
    required this.control,
    required this.controlIcon,
  });

  factory NowPlayingFit.of({
    required Size size,
    required double scale,
    required double labelLine,
    required double titleLine,
    required double subtitleLine,
    required double indexLine,
  }) {
    const epsilon = 0.001;
    final header = math.max(labelLine, 22 * scale);
    final icon = 36 * scale;
    final natural = icon + 16;
    final height = size.height.isFinite ? size.height : double.infinity;
    final width = size.width.isFinite ? size.width : double.infinity;
    final control = math
        .min(natural, math.min((width - 8 * scale) / 2, height - header))
        .clamp(0.0, natural)
        .toDouble();
    final controlIcon = control >= natural ? icon : control * icon / natural;
    final middle = height - header - control;
    final gap = 12 * scale;
    final sub = 8 * scale + subtitleLine;
    final idx = 4 * scale + indexLine;
    if (titleLine <= 0 || !middle.isFinite) {
      return NowPlayingFit(
        titleGap: gap,
        titleLines: 3,
        subtitle: true,
        index: true,
        control: control,
        controlIcon: controlIcon,
      );
    }
    final subtitle = middle + epsilon >= gap + titleLine + sub;
    final index = subtitle && middle + epsilon >= gap + titleLine + sub + idx;
    final extras = (subtitle ? sub : 0) + (index ? idx : 0);
    final titleGap = math.max(0.0, math.min(gap, middle - extras - titleLine));
    final lines = ((middle - extras - titleGap + epsilon) / titleLine)
        .floor()
        .clamp(0, 3);
    return NowPlayingFit(
      titleGap: titleGap,
      titleLines: lines,
      subtitle: subtitle,
      index: index,
      control: control,
      controlIcon: controlIcon,
    );
  }

  final double titleGap;
  final int titleLines;
  final bool subtitle;
  final bool index;

  /// Control button side; 0 hides the controls.
  final double control;
  final double controlIcon;
}

class _ControlButton extends StatelessWidget {
  const _ControlButton({
    super.key,
    required this.icon,
    required this.size,
    required this.extent,
    required this.onPressed,
  });

  final IconData icon;
  final double size;
  final double extent;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withValues(alpha: 0.12),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onPressed,
        child: SizedBox(
          width: extent,
          height: extent,
          child: Icon(icon, color: Colors.white, size: size),
        ),
      ),
    );
  }
}

class _MenuWavePainter extends CustomPainter {
  _MenuWavePainter({required this.t});

  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    for (var i = 0; i < 3; i++) {
      final path = Path()..moveTo(0, size.height);
      final base = size.height * (0.42 + i * 0.16);
      final amp = 16.0 + i * 6;
      final phase = t * math.pi * 2 + i * 1.2;
      for (var x = 0.0; x <= size.width; x += 6) {
        final y = base + math.sin((x / size.width) * math.pi * 2 + phase) * amp;
        path.lineTo(x, y);
      }
      path
        ..lineTo(size.width, size.height)
        ..close();
      canvas.drawPath(
        path,
        Paint()
          ..color = Color.lerp(
            HomeDeckColors.cyan,
            HomeDeckColors.purple,
            i / 3,
          )!.withValues(alpha: 0.10 + i * 0.03),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _MenuWavePainter oldDelegate) =>
      oldDelegate.t != t;
}
