import 'package:homedeck/ui/app_tile.dart';
import 'package:homedeck/core/art_file_image.dart';

import 'dart:io';

import 'package:homedeck/core/models/app_record.dart';
import 'package:homedeck/core/recents.dart';
import 'package:homedeck/ui/appearance_scope.dart';
import 'package:homedeck/ui/branding.dart';
import 'package:homedeck/ui/menu_chrome.dart';
import 'package:material_ui/material_ui.dart';

/// Games shown in the Home "Jump back in" strip (M76).
const int kJumpBackCapacity = 5;

/// The strip's games: the first [kJumpBackCapacity] Recents still in the
/// library, most recent first ([recentApps] is already in that order).
List<AppRecord> jumpBackApps(List<AppRecord> recentApps) =>
    recentApps.length <= kJumpBackCapacity
    ? recentApps
    : recentApps.sublist(0, kJumpBackCapacity);

/// `jump-back-state` UIA Name:
/// `count=<n> focus=<id|none> order=<name>|<name>…` (M76).
String jumpBackStatus(List<AppRecord> apps, String? focusedId) =>
    'count=${apps.length} focus=${focusedId ?? 'none'} '
    'order=${apps.map((app) => app.displayName).join('|')}';

/// When the game was last played: the tracked session end, else the launch.
DateTime lastPlayedOf(RecentEntry entry) => entry.endedAt ?? entry.launchedAt;

/// Short "last played" line for a strip card.
String formatJumpBackPlayed(DateTime value, DateTime now) {
  final local = value.toLocal();
  final diff = now.difference(local);
  if (diff.inMinutes < 1) {
    return 'Just now';
  }
  if (diff.inMinutes < 60) {
    return '${diff.inMinutes} min ago';
  }
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(local.year, local.month, local.day);
  final days = today.difference(day).inDays;
  if (days == 0) {
    return '${diff.inHours} h ago';
  }
  if (days == 1) {
    return 'Yesterday';
  }
  if (days < 7) {
    return '$days days ago';
  }
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  return '${local.day} ${months[local.month - 1]}';
}

/// Home "Jump back in" strip (iiSU parity, M76): the last played games with
/// cover art and when they were played, the most recent one larger.
///
/// Self-contained so any Home layout can place it: it draws nothing about
/// focus traversal itself. The owner drives [focusedIndex] (null = the
/// strip is not focused) from its D-pad handling and gets taps through
/// [onActivate]. Renders nothing when [apps] is empty.
class JumpBackStrip extends StatelessWidget {
  const JumpBackStrip({
    super.key,
    required this.apps,
    required this.scale,
    required this.now,
    this.entries = const <RecentEntry>[],
    this.focusedIndex,
    this.coverFor,
    this.iconFor,
    this.onActivate,
  });

  final List<AppRecord> apps;
  final double scale;
  final DateTime now;

  /// Recents entries (any order) for the last-played line.
  final List<RecentEntry> entries;
  final int? focusedIndex;
  final File? Function(AppRecord app)? coverFor;
  final File? Function(AppRecord app)? iconFor;
  final ValueChanged<AppRecord>? onActivate;

  /// Height the strip wants at [scale] (label + cards).
  static double heightFor(double scale) => 150 * scale;

  double _height(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    if (scaler.scale(14) <= 28) return heightFor(scale);
    double line(double size, FontWeight weight, [double? height]) {
      final p = TextPainter(
        text: TextSpan(
          text: 'Ag',
          style: DefaultTextStyle.of(context).style.merge(
            TextStyle(
              fontSize: size * scale,
              fontWeight: weight,
              height: height,
            ),
          ),
        ),
        textDirection: Directionality.of(context),
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      final h = p.height;
      p.dispose();
      return h;
    }

    final needed =
        line(15, FontWeight.w800) +
        6 * scale +
        line(15, FontWeight.w800, 1.15) +
        line(12.5, FontWeight.w600) +
        10 * scale +
        4;
    return (needed > heightFor(scale) ? needed : heightFor(scale)) + 4 * scale;
  }

  @override
  Widget build(BuildContext context) {
    if (apps.isEmpty) {
      return const SizedBox.shrink();
    }
    final look = AppearanceScope.of(context);
    final byId = {for (final entry in entries) entry.id: entry};
    return Semantics(
      key: const Key('jump-back-strip'),
      container: true,
      label: 'Jump back in',
      child: SizedBox(
        height: _height(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.only(left: 4 * scale, bottom: 6 * scale),
              child: Text(
                'Jump back in',
                style: TextStyle(
                  color: look.text,
                  fontWeight: FontWeight.w800,
                  fontSize: 15 * scale,
                ),
              ),
            ),
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (var i = 0; i < apps.length; i++) ...[
                    if (i > 0) SizedBox(width: 10 * scale),
                    Expanded(
                      flex: i == 0 ? 7 : 5,
                      child: FractionallySizedBox(
                        alignment: Alignment.bottomCenter,
                        heightFactor: i == 0 ? 1 : 0.82,
                        child: _JumpBackCard(
                          index: i,
                          app: apps[i],
                          large: i == 0,
                          focused: focusedIndex == i,
                          scale: scale,
                          accent: look.accent,
                          played: _playedLine(byId[apps[i].id]),
                          cover: coverFor?.call(apps[i]),
                          icon: iconFor?.call(apps[i]),
                          onTap: onActivate == null
                              ? null
                              : () => onActivate!(apps[i]),
                        ),
                      ),
                    ),
                  ],
                  // Keep cards a steady size with fewer than five games.
                  for (var i = apps.length; i < kJumpBackCapacity; i++) ...[
                    SizedBox(width: 10 * scale),
                    const Expanded(flex: 5, child: SizedBox.shrink()),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _playedLine(RecentEntry? entry) =>
      entry == null ? '' : formatJumpBackPlayed(lastPlayedOf(entry), now);
}

class _JumpBackCard extends StatelessWidget {
  const _JumpBackCard({
    required this.index,
    required this.app,
    required this.large,
    required this.focused,
    required this.scale,
    required this.accent,
    required this.played,
    this.cover,
    this.icon,
    this.onTap,
  });

  final int index;
  final AppRecord app;
  final bool large;
  final bool focused;
  final double scale;
  final Color accent;
  final String played;
  final File? cover;
  final File? icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final face = Container(
      color: backdropColorFor(app.id),
      alignment: Alignment.center,
      child: Text(
        app.displayName.isEmpty ? '?' : app.displayName[0].toUpperCase(),
        style: TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w800,
          fontSize: (large ? 30 : 22) * scale,
        ),
      ),
    );
    final file = cover ?? icon;
    final art = file == null
        ? face
        : Image(
            // Same bounds as the Library tile: one decode / texture per cover.
            image: artImage(file, width: tileCoverDecodeWidth),
            fit: BoxFit.cover,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => face,
          );
    return Semantics(
      key: Key('jump-back-item-$index'),
      button: true,
      selected: focused,
      label: app.displayName,
      onTap: onTap,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          key: focused ? const Key('jump-back-focus-ring') : null,
          duration: const Duration(milliseconds: 120),
          padding: EdgeInsets.all(
            (MediaQuery.textScalerOf(context).scale(14) > 28 ? 3 : 6) * scale,
          ),
          decoration: BoxDecoration(
            color: focused
                ? accent.withValues(alpha: 0.22)
                : Colors.black.withValues(alpha: 0.28),
            borderRadius: BorderRadius.circular(14 * scale),
            border: Border.all(
              color: focused ? accent : Colors.white.withValues(alpha: 0.10),
              width: focused ? 3 * scale : 1,
            ),
            boxShadow: focused
                ? [
                    BoxShadow(
                      color: accent.withValues(alpha: 0.45),
                      blurRadius: 14 * scale,
                    ),
                  ]
                : null,
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final coverHeight = constraints.maxHeight;
              // Reserve the last-played line before choosing title lines. The
              // full name stays on the card semantics even when ellipsized.
              final textScaler = MediaQuery.textScalerOf(context);
              double line(double size, FontWeight weight, [double? height]) {
                final p = TextPainter(
                  text: TextSpan(
                    text: 'Ag',
                    style: DefaultTextStyle.of(context).style.merge(
                      TextStyle(
                        fontSize: size * scale,
                        fontWeight: weight,
                        height: height,
                      ),
                    ),
                  ),
                  textDirection: Directionality.of(context),
                  textScaler: textScaler,
                  maxLines: 1,
                )..layout();
                final h = p.height;
                p.dispose();
                return h;
              }

              final playedHeight = played.isEmpty
                  ? 0.0
                  : line(large ? 12.5 : 11, FontWeight.w600) + 4 * scale;
              final titleLines =
                  ((coverHeight - playedHeight) /
                          line(large ? 15 : 12.5, FontWeight.w800, 1.15))
                      .floor()
                      .clamp(1, large ? 3 : 2);
              final coverWidth = (coverHeight * 0.75).clamp(
                0.0,
                constraints.maxWidth * 0.55,
              );
              return Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8 * scale),
                    child: SizedBox(
                      width: coverWidth,
                      height: coverHeight,
                      child: art,
                    ),
                  ),
                  SizedBox(width: 8 * scale),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Flexible(
                          child: Text(
                            app.displayName,
                            key: Key('jump-back-title-$index'),
                            maxLines: textScaler.scale(14) <= 14
                                ? (large ? 3 : 2)
                                : titleLines,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                              fontSize: (large ? 15 : 12.5) * scale,
                              height: 1.15,
                            ),
                          ),
                        ),
                        if (played.isNotEmpty) ...[
                          SizedBox(height: 4 * scale),
                          Text(
                            played,
                            key: Key('jump-back-played-$index'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: HomeDeckColors.muted,
                              fontWeight: FontWeight.w600,
                              fontSize: (large ? 12.5 : 11) * scale,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
