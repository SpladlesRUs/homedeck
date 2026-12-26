import 'package:homedeck/core/art_file_image.dart';

import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';

import 'package:homedeck/core/generated_icon.dart';
import 'package:homedeck/ui/app_tile.dart';
import 'package:homedeck/ui/appearance_scope.dart';
import 'package:homedeck/ui/branding.dart';
import 'package:homedeck/ui/home_edit_bar.dart';
import 'package:material_ui/material_ui.dart';

/// Decode width for the full-bleed hero (Steam heroes are 3840 px wide).
const backdropHeroDecodeWidth = 1920;

/// M84: heroes are wide; a tall custom hero is still bounded to one screen.
const backdropHeroDecodeHeight = 1080;

class ArtBackdrop extends StatelessWidget {
  const ArtBackdrop({
    super.key,
    required this.color,
    this.imageFile,
    this.assetPath,
    this.heroFile,
    this.heroStrong = false,
  });

  final Color color;
  final File? imageFile;
  final String? assetPath;

  /// Focused game's real hero art (M65). Drawn full-bleed instead of the
  /// blurred [imageFile].
  final File? heroFile;

  /// Appearance → Heroes on: sharper, brighter hero.
  final bool heroStrong;

  @override
  Widget build(BuildContext context) {
    final appearance = AppearanceScope.of(context);
    final base = appearance.background;
    final gradient = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [color, base, Color.lerp(color, Colors.black, 0.45)!],
        ),
      ),
    );
    Widget? photo;
    if (imageFile != null) {
      // This fallback is heavily blurred. Reuse the tile's bounded decode
      // instead of decoding the full cover again during a focus crossfade.
      photo = Image(
        image: artImage(imageFile!, width: tileCoverDecodeWidth),
        fit: BoxFit.cover,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
        frameBuilder: (context, child, frame, sync) {
          if (frame == null && !sync) {
            return const SizedBox.shrink();
          }
          return child;
        },
      );
    } else if (assetPath != null) {
      photo = Image.asset(assetPath!, fit: BoxFit.cover);
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: base),
        gradient,
        if (heroFile != null)
          Opacity(
            opacity: heroStrong ? 0.82 : 0.55,
            child: ImageFiltered(
              enabled: !heroStrong,
              imageFilter: ui.ImageFilter.blur(sigmaX: 3, sigmaY: 3),
              child: Image(
                key: const Key('backdrop-hero-art'),
                image: artImage(
                  heroFile!,
                  width: backdropHeroDecodeWidth,
                  height: backdropHeroDecodeHeight,
                ),
                fit: BoxFit.cover,
                alignment: Alignment.topCenter,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
                frameBuilder: (context, child, frame, sync) {
                  if (frame == null && !sync) {
                    return const SizedBox.shrink();
                  }
                  return child;
                },
              ),
            ),
          )
        else if (photo != null)
          Opacity(
            opacity: 0.42,
            child: ImageFiltered(
              imageFilter: ui.ImageFilter.blur(sigmaX: 24, sigmaY: 24),
              child: Transform.scale(scale: 1.08, child: photo),
            ),
          ),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0x14000000), Color(0x42000000), Color(0x88000000)],
              stops: [0.0, 0.5, 1.0],
            ),
          ),
        ),
        // Appearance → Background opacity: how far the art is dimmed.
        if (appearance.backdropDim > 0)
          ColoredBox(
            key: const Key('backdrop-dim'),
            color: Colors.black.withValues(alpha: appearance.backdropDim),
          ),
      ],
    );
  }
}

/// Glass blur behind [child] (overlays, dock, glass panels). Every caller
/// shares the screen's one [BackdropGroup], so the backdrop is read once a
/// frame however many glass surfaces are up. Off → [child] alone.
class GlassBlur extends StatelessWidget {
  const GlassBlur({
    super.key,
    required this.child,
    this.borderRadius = BorderRadius.zero,
    this.enabled = true,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final sigma = AppearanceScope.of(context).blurSigma;
    if (!enabled || sigma <= 0) {
      return child;
    }
    return ClipRRect(
      borderRadius: borderRadius,
      child: BackdropFilter.grouped(
        filter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
        child: child,
      ),
    );
  }
}

class GlassPanel extends StatelessWidget {
  const GlassPanel({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final blur = AppearanceScope.of(context).blurSigma > 0;
    return GlassBlur(
      borderRadius: BorderRadius.circular(28),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: blur ? HomeDeckColors.glass : const Color(0xE6101824),
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: HomeDeckColors.glassEdge, width: 1.2),
        ),
        child: child,
      ),
    );
  }
}

class HintBadge extends StatelessWidget {
  const HintBadge({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: const Color(0xEE1C2836),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: const Color(0x66FFFFFF)),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w800,
          fontSize: 11,
          letterSpacing: 0.4,
        ),
      ),
    );
  }
}

class ProfileCluster extends StatelessWidget {
  const ProfileCluster({
    super.key,
    required this.metrics,
    this.extra = 2,
    this.onFriends,
  });

  final HomeDeckMetrics metrics;
  final int extra;
  final VoidCallback? onFriends;

  @override
  Widget build(BuildContext context) {
    final size = 34 * metrics.scale;
    final cluster = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: size * 1.7,
          height: size,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                left: size * 0.55,
                child: _AvatarCircle(
                  size: size * 0.9,
                  color: const Color(0xFF5B8DEF),
                  letter: 'K',
                ),
              ),
              Positioned(
                left: 0,
                child: Container(
                  width: size,
                  height: size,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 2),
                  ),
                  child: ClipOval(child: HomeDeckMark(size: size)),
                ),
              ),
            ],
          ),
        ),
        SizedBox(width: 8 * metrics.scale),
        Text(
          '+$extra',
          style: TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w800,
            fontSize: 13 * metrics.scale,
          ),
        ),
        SizedBox(width: 8 * metrics.scale),
        // LT badge stays display-only (iiSU chrome hint); open via cluster hit / F.
        const HintBadge(label: 'LT'),
      ],
    );
    if (onFriends == null) {
      return cluster;
    }
    return Semantics(
      key: const Key('friends-open-hit'),
      button: true,
      label: 'Open friends',
      // Ally UIA Invoke needs Semantics.onTap;
      // GestureDetector alone is Name-only.
      onTap: onFriends,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onFriends,
        child: cluster,
      ),
    );
  }
}

class _AvatarCircle extends StatelessWidget {
  const _AvatarCircle({
    required this.size,
    required this.color,
    required this.letter,
  });

  final double size;
  final Color color;
  final String letter;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: color,
        border: Border.all(color: Colors.white54, width: 2),
      ),
      alignment: Alignment.center,
      child: Text(
        letter,
        style: TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w800,
          fontSize: size * 0.42,
        ),
      ),
    );
  }
}

class HomeTopBar extends StatelessWidget {
  const HomeTopBar({
    super.key,
    required this.metrics,
    required this.title,
    required this.now,
    this.homeLayout = false,
    this.batteryPercent,
    this.fullscreen = false,
    this.pageCount,
    this.page,
    this.onSelectPage,
    this.onNotifications,
    this.onFriends,
    this.onEdit,
    this.editActive = false,
    this.editFocused = false,
    this.bellFocused = false,
    this.unreadNotifications = 0,
  });

  final HomeDeckMetrics metrics;
  final bool homeLayout;
  final String title;
  final DateTime now;
  final int? batteryPercent;
  final bool fullscreen;

  /// When set (Home tab), the centered pill shows page dots instead of [title].
  final int? pageCount;
  final int? page;
  final ValueChanged<int>? onSelectPage;
  final VoidCallback? onNotifications;
  final VoidCallback? onFriends;

  /// M79: Home pencil (null hides it), filled while editing, ringed while
  /// the D-pad is on it. [bellFocused]: the D-pad is on the bell.
  final VoidCallback? onEdit;
  final bool editActive;
  final bool editFocused;
  final bool bellFocused;

  /// M83: unread count shown as a badge on the bell (0 hides it).
  final int unreadNotifications;

  @override
  Widget build(BuildContext context) {
    // Enlarged small-client chrome needs a second band so status text and
    // the edit/bell targets remain visible without reducing the text scaler.
    final reflow =
        MediaQuery.textScalerOf(context).scale(14) > 14 &&
        ((homeLayout && MediaQuery.textScalerOf(context).scale(14) > 28) ||
            MediaQuery.sizeOf(context).width < (homeLayout ? 1100 : 900));
    if (reflow && homeLayout) {
      return Padding(
        padding: EdgeInsets.fromLTRB(
          metrics.padding,
          8 * metrics.scale,
          metrics.padding,
          8 * metrics.scale,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                ProfileCluster(metrics: metrics, onFriends: onFriends),
                const Spacer(),
                Flexible(
                  child: TitlePill(
                    title: title,
                    metrics: metrics,
                    pageCount: pageCount,
                    page: page,
                    onSelectPage: onSelectPage,
                  ),
                ),
                SizedBox(width: 8 * metrics.scale),
                const HintBadge(label: 'RT'),
                SizedBox(width: 8 * metrics.scale),
                ClipOval(child: HomeDeckMark(size: 32 * metrics.scale)),
              ],
            ),
            SizedBox(height: 4 * metrics.scale),
            SizedBox(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (onEdit != null) ...[
                    HomeEditButton(
                      metrics: metrics,
                      active: editActive,
                      focused: editFocused,
                      onTap: onEdit!,
                    ),
                    SizedBox(width: 8 * metrics.scale),
                  ],
                  Flexible(
                    child: StatusCluster(
                      reflow: true,
                      showTail: false,
                      metrics: metrics,
                      now: now,
                      batteryPercent: batteryPercent,
                      fullscreen: fullscreen,
                      onNotifications: onNotifications,
                      bellFocused: bellFocused,
                      unreadNotifications: unreadNotifications,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }
    final profile = ProfileCluster(metrics: metrics, onFriends: onFriends);
    final pill = TitlePill(
      title: title,
      metrics: metrics,
      pageCount: pageCount,
      page: page,
      onSelectPage: onSelectPage,
    );
    final status = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (onEdit != null) ...[
          HomeEditButton(
            metrics: metrics,
            active: editActive,
            focused: editFocused,
            onTap: onEdit!,
          ),
          SizedBox(width: 8 * metrics.scale),
        ],
        Flexible(
          child: StatusCluster(
            reflow: reflow,
            metrics: metrics,
            now: now,
            batteryPercent: batteryPercent,
            fullscreen: fullscreen,
            onNotifications: onNotifications,
            bellFocused: bellFocused,
            unreadNotifications: unreadNotifications,
          ),
        ),
      ],
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(
        metrics.padding,
        14 * metrics.scale,
        metrics.padding,
        8 * metrics.scale,
      ),
      child: TopBarBands(
        reflow: reflow,
        minHeight: (reflow ? 150 : 48) * metrics.scale,
        gap: 8 * metrics.scale,
        allowSecondBand: MediaQuery.textScalerOf(context).scale(14) > 14,
        children: [profile, pill, status],
      ),
    );
  }
}

/// Top bar layout: profile cluster left, title pill centered at the top and
/// status cluster right. Children are measured at their natural size and
/// the bar grows to fit them, so the centered title is never squeezed,
/// clipped or painted over by a side cluster.
///
/// Wide: one band of at least [minHeight] (the design height) with the side
/// clusters centered in it. With [allowSecondBand] (enlarged text), a status
/// cluster that would run into the pill moves to a right-aligned second band
/// beneath it. At normal text the geometry is unchanged.
///
/// [reflow] (enlarged text in a small client): profile and pill at the top,
/// status at the bottom right of a [minHeight] block, pushed lower when the
/// top row or the wrapped status would otherwise overlap.
class TopBarBands extends MultiChildRenderObjectWidget {
  const TopBarBands({
    super.key,
    required this.reflow,
    required this.minHeight,
    required this.gap,
    required this.allowSecondBand,
    required super.children,
  }) : assert(children.length == 3);

  final bool reflow;
  final double minHeight;
  final double gap;
  final bool allowSecondBand;

  @override
  RenderTopBarBands createRenderObject(BuildContext context) =>
      RenderTopBarBands(
        reflow: reflow,
        minHeight: minHeight,
        gap: gap,
        allowSecondBand: allowSecondBand,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    RenderTopBarBands renderObject,
  ) {
    renderObject
      ..reflow = reflow
      ..minHeight = minHeight
      ..gap = gap
      ..allowSecondBand = allowSecondBand;
  }
}

class _BandParentData extends ContainerBoxParentData<RenderBox> {}

class RenderTopBarBands extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _BandParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _BandParentData> {
  RenderTopBarBands({
    required bool reflow,
    required double minHeight,
    required double gap,
    required bool allowSecondBand,
  }) : _reflow = reflow,
       _minHeight = minHeight,
       _gap = gap,
       _allowSecondBand = allowSecondBand;

  bool _reflow;
  set reflow(bool value) {
    if (value != _reflow) {
      _reflow = value;
      markNeedsLayout();
    }
  }

  double _minHeight;
  set minHeight(double value) {
    if (value != _minHeight) {
      _minHeight = value;
      markNeedsLayout();
    }
  }

  double _gap;
  set gap(double value) {
    if (value != _gap) {
      _gap = value;
      markNeedsLayout();
    }
  }

  bool _allowSecondBand;
  set allowSecondBand(bool value) {
    if (value != _allowSecondBand) {
      _allowSecondBand = value;
      markNeedsLayout();
    }
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _BandParentData) {
      child.parentData = _BandParentData();
    }
  }

  static void _place(RenderBox child, double x, double y) =>
      (child.parentData! as _BandParentData).offset = Offset(x, y);

  @override
  void performLayout() {
    final width = constraints.maxWidth;
    final loose = BoxConstraints(maxWidth: width);
    final profile = firstChild!;
    final pill = childAfter(profile)!;
    final status = childAfter(pill)!;
    for (final child in [profile, pill, status]) {
      child.layout(loose, parentUsesSize: true);
    }
    final pillLeft = (width - pill.size.width) / 2;
    final statusLeft = width - status.size.width;
    final top = math.max(pill.size.height, profile.size.height);
    _place(pill, pillLeft, 0);
    final double height;
    if (_reflow) {
      _place(profile, 0, 0);
      final statusTop = math.max(
        _minHeight - status.size.height,
        top + _gap / 2,
      );
      _place(status, statusLeft, statusTop);
      height = statusTop + status.size.height;
    } else {
      final secondBand =
          _allowSecondBand &&
          (statusLeft < pillLeft + pill.size.width + _gap ||
              profile.size.width + _gap > pillLeft);
      final band = math.max(
        math.max(_minHeight, top),
        secondBand ? 0.0 : status.size.height,
      );
      _place(profile, 0, (band - profile.size.height) / 2);
      if (secondBand) {
        _place(status, statusLeft, band + _gap / 2);
        height = band + _gap / 2 + status.size.height;
      } else {
        _place(status, statusLeft, (band - status.size.height) / 2);
        height = band;
      }
    }
    size = constraints.constrain(Size(width, height));
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}

class TitlePill extends StatelessWidget {
  const TitlePill({
    super.key,
    required this.title,
    required this.metrics,
    this.pageCount,
    this.page,
    this.onSelectPage,
  });

  final String title;
  final HomeDeckMetrics metrics;

  /// Home WiiSU mode: page dots in the capsule (iiSU title-bar-off).
  final int? pageCount;
  final int? page;
  final ValueChanged<int>? onSelectPage;

  bool get _showPageDots =>
      pageCount != null && page != null && onSelectPage != null;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('title-pill'),
      padding: EdgeInsets.symmetric(
        horizontal: 22 * metrics.scale,
        vertical: 8 * metrics.scale,
      ),
      decoration: BoxDecoration(
        color: HomeDeckColors.pill,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0x33FFFFFF)),
      ),
      child: _showPageDots
          ? SubtlePageDots(
              count: pageCount!,
              page: page!,
              onSelect: onSelectPage!,
            )
          : Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: AppearanceScope.of(context).text,
                fontWeight: FontWeight.w700,
                fontSize: 16 * metrics.scale,
              ),
            ),
    );
  }
}

class StatusCluster extends StatelessWidget {
  const StatusCluster({
    super.key,
    required this.metrics,
    required this.now,
    this.batteryPercent,
    this.fullscreen = false,
    this.reflow = false,
    this.showTail = true,
    this.onNotifications,
    this.bellFocused = false,
    this.unreadNotifications = 0,
  });

  final HomeDeckMetrics metrics;
  final DateTime now;
  final int? batteryPercent;
  final bool fullscreen;
  final bool reflow;
  final bool showTail;
  final VoidCallback? onNotifications;

  /// M79: the Home chrome D-pad focus is on the bell.
  final bool bellFocused;

  /// M83: unread local notifications; a badge on the bell when > 0.
  final int unreadNotifications;

  @override
  Widget build(BuildContext context) {
    final time =
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    final date =
        '${now.month.toString().padLeft(2, '0')}/${now.day.toString().padLeft(2, '0')}';
    final glyph = Icon(
      unreadNotifications > 0
          ? Icons.notifications_rounded
          : Icons.notifications_none_rounded,
      color: Colors.white,
      size: 18 * metrics.scale,
    );
    final icon = unreadNotifications <= 0
        ? glyph
        : Stack(
            clipBehavior: Clip.none,
            children: [
              glyph,
              Positioned(
                right: -7 * metrics.scale,
                top: -6 * metrics.scale,
                child: Container(
                  key: const Key('notifications-badge'),
                  constraints: BoxConstraints(
                    minWidth: 15 * metrics.scale,
                    minHeight: 15 * metrics.scale,
                  ),
                  padding: EdgeInsets.symmetric(horizontal: 3 * metrics.scale),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFF5A5F),
                    borderRadius: BorderRadius.circular(8 * metrics.scale),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    unreadNotifications > 9 ? '9+' : '$unreadNotifications',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 10 * metrics.scale,
                      height: 1.1,
                    ),
                  ),
                ),
              ),
            ],
          );
    final bell = bellFocused
        ? Container(
            key: const Key('notifications-chrome-focus'),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: AppearanceScope.of(context).accent,
                width: 2.5,
              ),
            ),
            child: icon,
          )
        : icon;
    final children = <Widget>[
      Container(
        padding: EdgeInsets.symmetric(
          horizontal: 12 * metrics.scale,
          vertical: 6 * metrics.scale,
        ),
        decoration: BoxDecoration(
          color: HomeDeckColors.pill,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: const Color(0x33FFFFFF)),
        ),
        child: _statusLayout([
          if (onNotifications != null)
            Semantics(
              key: const Key('notifications-open-hit'),
              button: true,
              label: 'Open notifications',
              value: unreadNotifications > 0
                  ? '$unreadNotifications unread'
                  : null,
              // Ally UIA Invoke needs Semantics.onTap;
              // GestureDetector alone is Name-only.
              onTap: onNotifications,
              child: GestureDetector(onTap: onNotifications, child: bell),
            )
          else
            bell,
          SizedBox(width: 10 * metrics.scale),
          Text(
            time,
            style: TextStyle(
              color: AppearanceScope.of(context).text,
              fontWeight: FontWeight.w700,
              fontSize: 14 * metrics.scale,
            ),
          ),
          Text(
            '  |  $date',
            style: TextStyle(
              color: HomeDeckColors.muted,
              fontWeight: FontWeight.w600,
              fontSize: 14 * metrics.scale,
            ),
          ),
          if (batteryPercent != null) ...[
            SizedBox(width: 10 * metrics.scale),
            Icon(
              Icons.battery_full_rounded,
              color: Colors.white,
              size: 16 * metrics.scale,
            ),
            SizedBox(width: 2 * metrics.scale),
            Text(
              '$batteryPercent%',
              key: const Key('battery-percent'),
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w700,
                fontSize: 13 * metrics.scale,
              ),
            ),
          ],
          if (fullscreen) ...[
            SizedBox(width: 10 * metrics.scale),
            Text(
              'FULLSCREEN',
              key: const Key('fullscreen-badge'),
              style: TextStyle(
                color: AppearanceScope.of(context).accent,
                fontWeight: FontWeight.w800,
                fontSize: 11 * metrics.scale,
              ),
            ),
          ],
        ]),
      ),
      if (showTail) ...[
        SizedBox(width: 8 * metrics.scale),
        const HintBadge(label: 'RT'),
        SizedBox(width: 8 * metrics.scale),
        Container(
          width: 32 * metrics.scale,
          height: 32 * metrics.scale,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 2),
          ),
          child: ClipOval(child: HomeDeckMark(size: 32 * metrics.scale)),
        ),
      ],
    ];
    return reflow
        ? Wrap(
            spacing: 4 * metrics.scale,
            runSpacing: 4 * metrics.scale,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: children,
          )
        : Row(mainAxisSize: MainAxisSize.min, children: children);
  }

  Widget _statusLayout(List<Widget> children) => reflow
      ? Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: children)
      : Row(mainAxisSize: MainAxisSize.min, children: children);
}

/// One-shot slide-in when the tab dock remounts after idle/folder hide.
///
/// Kept as a [StatefulWidget] with a stable key so tab switches (setState
/// while the dock stays mounted) do not remount and restart an opacity
/// tween from 0 — that briefly drops Semantics and Ally UIA tab counts to 0.
/// Slide only (no Opacity) so tabs stay in the semantics tree for the
/// whole entrance.
class DockEntrance extends StatefulWidget {
  const DockEntrance({super.key, required this.child});

  final Widget child;

  @override
  State<DockEntrance> createState() => _DockEntranceState();
}

class _DockEntranceState extends State<DockEntrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
  )..forward();
  late final Animation<double> _t = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOutCubic,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _t,
      builder: (context, child) {
        return Transform.translate(
          offset: Offset(0, (1 - _t.value) * 14),
          child: child,
        );
      },
      child: widget.child,
    );
  }
}

class TabDock extends StatelessWidget {
  const TabDock({
    super.key,
    required this.metrics,
    required this.active,
    required this.onSelect,
    this.onSearch,
    this.blur = true,
  });

  final HomeDeckMetrics metrics;
  final HomeTab active;
  final ValueChanged<HomeTab> onSelect;
  final VoidCallback? onSearch;

  /// Glass blur behind the dock; off while an overlay already blurs it.
  final bool blur;

  @override
  Widget build(BuildContext context) {
    final items = <(HomeTab, IconData, String)>[
      (HomeTab.home, Icons.home_rounded, 'Home'),
      (HomeTab.games, Icons.sports_esports_rounded, 'Games'),
      (HomeTab.achievements, Icons.emoji_events_rounded, 'Achievements'),
      (HomeTab.friends, Icons.sentiment_satisfied_alt_rounded, 'Friends'),
      (HomeTab.allApps, Icons.apps_rounded, 'Library'),
    ];
    final appearance = AppearanceScope.of(context);
    final glass = blur && appearance.blurSigma > 0;
    final dock = Container(
      key: Key('dock-${active.name}'),
      padding: EdgeInsets.symmetric(
        horizontal: 14 * metrics.scale,
        vertical: 8 * metrics.scale,
      ),
      decoration: BoxDecoration(
        color: glass ? const Color(0x8815202E) : HomeDeckColors.dockFill,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: const Color(0x33FFFFFF)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const HintBadge(label: 'LB'),
          SizedBox(width: 10 * metrics.scale),
          for (final item in items)
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 8 * metrics.scale),
              child: Semantics(
                button: true,
                selected: active == item.$1,
                label: item.$3,
                child: GestureDetector(
                  key: Key('tab-${item.$1.name}'),
                  onTap: () => onSelect(item.$1),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        item.$2,
                        color: active == item.$1
                            ? appearance.text
                            : HomeDeckColors.muted,
                        size: metrics.dockSize * 0.62,
                      ),
                      SizedBox(height: 4 * metrics.scale),
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 140),
                        width: active == item.$1 ? 18 : 0,
                        height: 3,
                        decoration: BoxDecoration(
                          color: appearance.accent,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          SizedBox(width: 10 * metrics.scale),
          const HintBadge(label: 'RB'),
          if (onSearch != null) ...[
            SizedBox(width: 10 * metrics.scale),
            Semantics(
              key: const Key('search-open-hit'),
              button: true,
              label: 'Open search',
              // Ally UIA Invoke needs Semantics.onTap;
              // GestureDetector alone is Name-only.
              onTap: onSearch,
              child: GestureDetector(
                key: const Key('dock-search'),
                onTap: onSearch,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.search_rounded,
                      color: HomeDeckColors.muted,
                      size: metrics.dockSize * 0.55,
                    ),
                    SizedBox(height: 4 * metrics.scale),
                    const HintBadge(label: 'Y'),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
    return GlassBlur(
      enabled: glass,
      borderRadius: BorderRadius.circular(28),
      child: dock,
    );
  }
}

class CornerHints extends StatelessWidget {
  static double reservedHeight(BuildContext context, HomeDeckMetrics metrics) {
    final p = TextPainter(
      text: TextSpan(
        text: 'Ag',
        style: TextStyle(
          fontSize: 13 * metrics.scale,
          fontWeight: FontWeight.w700,
        ),
      ),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final height = p.height + 16 + 14 * metrics.scale;
    p.dispose();
    return height > 52 * metrics.scale ? height : 52 * metrics.scale;
  }

  const CornerHints({
    super.key,
    required this.metrics,
    required this.onBack,
    required this.onDetails,
    required this.onSelect,
    required this.onMenu,
  });

  final HomeDeckMetrics metrics;
  final VoidCallback onBack;
  final VoidCallback onDetails;
  final VoidCallback onSelect;
  final VoidCallback onMenu;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      color: Colors.white,
      fontWeight: FontWeight.w700,
      fontSize: 13 * metrics.scale,
    );
    return Stack(
      children: [
        Align(
          alignment: Alignment.bottomLeft,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              18 * metrics.scale,
              0,
              0,
              14 * metrics.scale,
            ),
            child: _HintPill(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  GestureDetector(
                    onTap: onBack,
                    child: Text('(B) Back', style: style),
                  ),
                  SizedBox(width: 14 * metrics.scale),
                  Semantics(
                    key: const Key('details-open-hit'),
                    button: true,
                    label: 'Open details',
                    // Ally UIA Invoke needs Semantics.onTap;
                    // GestureDetector alone is Name-only.
                    onTap: onDetails,
                    child: GestureDetector(
                      onTap: onDetails,
                      child: Text('(-) Details', style: style),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Align(
          alignment: Alignment.bottomRight,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              0,
              0,
              18 * metrics.scale,
              14 * metrics.scale,
            ),
            child: _HintPill(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  GestureDetector(
                    onTap: onSelect,
                    child: Text('(A) Select', style: style),
                  ),
                  SizedBox(width: 14 * metrics.scale),
                  Semantics(
                    key: const Key('menu-open-hit'),
                    button: true,
                    label: 'Open menu',
                    // Ally UIA Invoke needs Semantics.onTap;
                    // GestureDetector alone is Name-only.
                    onTap: onMenu,
                    child: GestureDetector(
                      onTap: onMenu,
                      child: Text('(+) Menu', style: style),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _HintPill extends StatelessWidget {
  const _HintPill({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0x99000000),
        borderRadius: BorderRadius.circular(12),
      ),
      child: child,
    );
  }
}

class SubtlePageDots extends StatelessWidget {
  const SubtlePageDots({
    super.key,
    required this.count,
    required this.page,
    required this.onSelect,
  });

  final int count;
  final int page;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    if (count <= 1) {
      return const SizedBox.shrink();
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < count; i++)
          GestureDetector(
            key: ValueKey('page-dot-$i'),
            onTap: () => onSelect(i),
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 4),
              width: i == page ? 8 : 6,
              height: i == page ? 8 : 6,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: i == page ? Colors.white : const Color(0x66FFFFFF),
              ),
            ),
          ),
      ],
    );
  }
}

class PlaceholderTab extends StatelessWidget {
  const PlaceholderTab({super.key, required this.title, required this.metrics});

  final String title;
  final HomeDeckMetrics metrics;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.hourglass_empty_rounded,
            color: HomeDeckColors.muted,
            size: 48 * metrics.scale,
          ),
          SizedBox(height: 12 * metrics.scale),
          Text(
            title,
            style: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w800,
              fontSize: 22 * metrics.scale,
            ),
          ),
          SizedBox(height: 6 * metrics.scale),
          Text(
            'Placeholder in milestone 1',
            style: TextStyle(
              color: HomeDeckColors.muted,
              fontSize: 14 * metrics.scale,
            ),
          ),
        ],
      ),
    );
  }
}

Color backdropColorFor(String? id) {
  if (id == null) {
    return HomeDeckColors.canvas;
  }
  return colorForKey(id);
}
