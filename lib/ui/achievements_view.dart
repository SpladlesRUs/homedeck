import 'dart:io';

import 'package:homedeck/core/art_file_image.dart';
import 'package:homedeck/core/models/app_record.dart';
import 'package:homedeck/core/steam_achievements.dart';
import 'package:homedeck/ui/branding.dart';
import 'package:homedeck/ui/game_detail_page.dart' show formatUnlockTime;
import 'package:homedeck/ui/menu_chrome.dart' show backdropColorFor;
import 'package:material_ui/material_ui.dart';

/// Most rows shown at once in each column; fewer when the column is
/// shorter (see [achievementsRowsThatFit]). The window follows the focus.
const int kAchievementsVisibleGames = 6;
const int kAchievementsVisibleRecent = 5;

/// Fixed row heights (before scale), margin included, so the number of
/// rows that fit is exact and the focused row is never clipped.
const double kAchievementsGameRowExtent = 80;
const double kAchievementsRecentRowExtent = 88;
const double _kRowGap = 8;

/// Whole rows of [extent] that fit in [height] (at least 1, at most [max]).
int achievementsRowsThatFit(double height, double extent, int max) {
  if (!height.isFinite || extent <= 0) {
    return max;
  }
  return (height / extent).floor().clamp(1, max);
}

/// First row of a [visible]-row window that keeps [focus] on screen with a
/// row of context above it where possible.
int achievementsWindowStart(int focus, int count, int visible) {
  if (count <= visible || focus < 0) {
    return 0;
  }
  return (focus - 1).clamp(0, count - visible);
}

/// Dock Achievements (Trophies) tab. M78: Steam achievements read offline
/// from the local Steam cache — recent unlocks across games on the left,
/// per-game progress (most recently played first) on the right. Focus is
/// driven by HomeScreen's D-pad; A opens the game's detail achievements
/// section. Without Steam data the empty chrome stays.
class AchievementsView extends StatelessWidget {
  const AchievementsView({
    super.key,
    required this.metrics,
    this.overview = AchievementsOverview.empty,
    this.loading = false,
    this.focusAppId,
    this.recentColumn = false,
    this.recentIndex = 0,
    this.now,
    this.iconFor,
    this.onOpenGame,
  });

  final HomeDeckMetrics metrics;
  final AchievementsOverview overview;

  /// A Steam read is running (or has not finished once).
  final bool loading;

  /// Focused game row (Steam app id) when [recentColumn] is false.
  final String? focusAppId;

  /// Focus is in the "Recent unlocks" column, on row [recentIndex].
  final bool recentColumn;
  final int recentIndex;
  final DateTime? now;

  /// Tile icon / cover for a game row.
  final File? Function(AppRecord app)? iconFor;

  /// Tap on a row (same as A on it).
  final void Function(AppRecord app)? onOpenGame;

  @override
  Widget build(BuildContext context) {
    // explicitChildNodes so the empty-copy Semantics label is not swallowed
    // by the tab title merge (Ally UIA needs Name to contain empty copy).
    return Semantics(
      key: const Key('achievements-tab'),
      label: 'Achievements',
      explicitChildNodes: true,
      child: overview.games.isEmpty ? _empty() : _content(),
    );
  }

  Widget _empty() {
    final copy = loading
        ? 'Reading Steam achievements…'
        : 'No achievements yet';
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.emoji_events_rounded,
            color: HomeDeckColors.muted,
            size: 48 * metrics.scale,
          ),
          SizedBox(height: 12 * metrics.scale),
          Text(
            'Achievements',
            style: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w800,
              fontSize: 22 * metrics.scale,
            ),
          ),
          SizedBox(height: 6 * metrics.scale),
          Semantics(
            key: Key(loading ? 'achievements-loading' : 'achievements-empty'),
            label: copy,
            excludeSemantics: true,
            child: Text(
              copy,
              style: TextStyle(
                color: HomeDeckColors.muted,
                fontWeight: FontWeight.w600,
                fontSize: 14 * metrics.scale,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _content() {
    final s = metrics.scale;
    return Padding(
      padding: EdgeInsets.fromLTRB(48 * s, 96 * s, 48 * s, 120 * s),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 5,
            child: LayoutBuilder(
              builder: (context, box) => _clipped(_recentColumn(box.maxHeight)),
            ),
          ),
          SizedBox(width: 32 * s),
          Expanded(
            flex: 6,
            child: LayoutBuilder(
              builder: (context, box) => _clipped(_gamesColumn(box.maxHeight)),
            ),
          ),
        ],
      ),
    );
  }

  /// Safety net only: the row count is fitted to the height, so nothing
  /// should reach the bottom edge.
  Widget _clipped(Widget column) => SingleChildScrollView(
    physics: const NeverScrollableScrollPhysics(),
    child: column,
  );

  Widget _heading(String text, String trailing) {
    final s = metrics.scale;
    return Padding(
      padding: EdgeInsets.only(bottom: 12 * s),
      child: Row(
        children: [
          Text(
            text,
            style: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w800,
              fontSize: 22 * s,
            ),
          ),
          const Spacer(),
          Text(
            trailing,
            style: TextStyle(
              color: HomeDeckColors.muted,
              fontWeight: FontWeight.w600,
              fontSize: 14 * s,
            ),
          ),
        ],
      ),
    );
  }

  /// Heading row (22 px title + 12 px gap) and the games footer.
  double get _headingExtent => 44 * metrics.scale;
  double get _footerExtent => 32 * metrics.scale;

  Widget _recentColumn(double height) {
    final recent = overview.recent;
    final visible = achievementsRowsThatFit(
      height - _headingExtent,
      kAchievementsRecentRowExtent * metrics.scale,
      kAchievementsVisibleRecent,
    );
    final start = achievementsWindowStart(
      recentColumn ? recentIndex : 0,
      recent.length,
      visible,
    );
    final end = (start + visible).clamp(0, recent.length);
    return Column(
      key: const Key('achievements-recent'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _heading('Recent unlocks', loading ? 'Refreshing…' : ''),
        if (recent.isEmpty)
          Text(
            'No unlocks yet',
            key: const Key('achievements-recent-empty'),
            style: TextStyle(
              color: HomeDeckColors.muted,
              fontWeight: FontWeight.w600,
              fontSize: 15 * metrics.scale,
            ),
          ),
        for (var i = start; i < end; i++)
          _RecentRow(
            key: Key('achievements-recent-$i'),
            row: recent[i],
            selected: recentColumn && i == recentIndex,
            scale: metrics.scale,
            now: now ?? DateTime.now(),
            onTap: () => onOpenGame?.call(recent[i].app),
          ),
      ],
    );
  }

  Widget _gamesColumn(double height) {
    final games = overview.games;
    final focus = games.indexWhere((g) => g.appId == focusAppId);
    final visible = achievementsRowsThatFit(
      height - _headingExtent - _footerExtent,
      kAchievementsGameRowExtent * metrics.scale,
      kAchievementsVisibleGames,
    );
    final start = achievementsWindowStart(
      recentColumn ? 0 : focus,
      games.length,
      visible,
    );
    final end = (start + visible).clamp(0, games.length);
    return Column(
      key: const Key('achievements-games'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _heading(
          // M97: signed-in RetroAchievements rows join the list.
          games.any((g) => g.data.sourceLabel != null)
              ? 'Games'
              : 'Steam games',
          games.length > visible
              ? '${focus < 0 ? 1 : focus + 1} of ${games.length}'
              : '',
        ),
        for (var i = start; i < end; i++)
          _GameRow(
            key: Key('achievements-game-${games[i].appId}'),
            row: games[i],
            icon: iconFor?.call(games[i].app),
            selected: !recentColumn && games[i].appId == focusAppId,
            scale: metrics.scale,
            onTap: () => onOpenGame?.call(games[i].app),
          ),
        SizedBox(height: 8 * metrics.scale),
        Text(
          'A Open  ·  D-pad Move  ·  LB / RB Tabs',
          maxLines: 1,
          style: TextStyle(
            color: HomeDeckColors.muted,
            fontWeight: FontWeight.w600,
            fontSize: 13 * metrics.scale,
          ),
        ),
      ],
    );
  }
}

BoxDecoration _rowDecoration(bool selected, double scale) => BoxDecoration(
  color: selected ? const Color(0x337AE7FF) : HomeDeckColors.pill,
  borderRadius: BorderRadius.circular(16 * scale),
  border: Border.all(
    color: selected ? Colors.white : HomeDeckColors.glassEdge,
    width: selected ? 3 : 1,
  ),
);

class _RecentRow extends StatelessWidget {
  const _RecentRow({
    super.key,
    required this.row,
    required this.selected,
    required this.scale,
    required this.now,
    required this.onTap,
  });

  final AchievementsRecentRow row;
  final bool selected;
  final double scale;
  final DateTime now;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final a = row.achievement;
    final when = a.unlockedAt == null ? '' : formatUnlockTime(a.unlockedAt!);
    return Semantics(
      button: true,
      selected: selected,
      label: '${a.name}, ${row.app.displayName}',
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          height: (kAchievementsRecentRowExtent - _kRowGap) * scale,
          margin: EdgeInsets.only(bottom: _kRowGap * scale),
          padding: EdgeInsets.symmetric(
            horizontal: 10 * scale,
            vertical: 6 * scale,
          ),
          decoration: _rowDecoration(selected, scale),
          child: Row(
            children: [
              AchievementIcon(achievement: a, size: 48 * scale),
              SizedBox(width: 12 * scale),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      a.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 16 * scale,
                      ),
                    ),
                    Text(
                      a.description,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: HomeDeckColors.ink,
                        fontWeight: FontWeight.w600,
                        fontSize: 13 * scale,
                      ),
                    ),
                    Text(
                      when.isEmpty
                          ? row.app.displayName
                          : '${row.app.displayName}  ·  $when',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: HomeDeckColors.muted,
                        fontWeight: FontWeight.w600,
                        fontSize: 12 * scale,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GameRow extends StatelessWidget {
  const _GameRow({
    super.key,
    required this.row,
    required this.icon,
    required this.selected,
    required this.scale,
    required this.onTap,
  });

  final AchievementsGameRow row;
  final File? icon;
  final bool selected;
  final double scale;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final data = row.data;
    final progress = data.hasData
        ? '${data.unlocked} / ${data.total}  ·  ${data.percent}%'
        : 'No achievement data';
    final source = data.sourceLabel;
    final summary = source == null ? progress : '$progress  ·  $source';
    return Semantics(
      button: true,
      selected: selected,
      label: '${row.app.displayName}, $summary',
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          height: (kAchievementsGameRowExtent - _kRowGap) * scale,
          margin: EdgeInsets.only(bottom: _kRowGap * scale),
          padding: EdgeInsets.symmetric(
            horizontal: 10 * scale,
            vertical: 6 * scale,
          ),
          decoration: _rowDecoration(selected, scale),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10 * scale),
                child: SizedBox(
                  width: 44 * scale,
                  height: 44 * scale,
                  child: icon == null
                      ? ColoredBox(
                          color: backdropColorFor(row.app.id),
                          child: Icon(
                            Icons.sports_esports_rounded,
                            color: Colors.white,
                            size: 24 * scale,
                          ),
                        )
                      : Image(
                          image: artImage(icon!, width: 96, height: 96),
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => const SizedBox.shrink(),
                        ),
                ),
              ),
              SizedBox(width: 12 * scale),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      row.app.displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 16 * scale,
                      ),
                    ),
                    // M97: where the progress comes from, under the title
                    // (the trailing count keeps its width).
                    if (source != null)
                      Text(
                        source,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: HomeDeckColors.muted,
                          fontWeight: FontWeight.w600,
                          fontSize: 12 * scale,
                        ),
                      ),
                    SizedBox(height: 4 * scale),
                    if (data.hasData)
                      AchievementProgressBar(
                        unlocked: data.unlocked,
                        total: data.total,
                        scale: scale,
                      ),
                  ],
                ),
              ),
              SizedBox(width: 12 * scale),
              Text(
                progress,
                style: TextStyle(
                  color: data.hasData
                      ? HomeDeckColors.ink
                      : HomeDeckColors.muted,
                  fontWeight: FontWeight.w700,
                  fontSize: 14 * scale,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Thin unlocked / total bar.
class AchievementProgressBar extends StatelessWidget {
  const AchievementProgressBar({
    super.key,
    required this.unlocked,
    required this.total,
    required this.scale,
  });

  final int unlocked;
  final int total;
  final double scale;

  @override
  Widget build(BuildContext context) {
    final fraction = total == 0 ? 0.0 : unlocked / total;
    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: SizedBox(
        height: 6 * scale,
        child: Stack(
          fit: StackFit.expand,
          children: [
            const ColoredBox(color: Color(0x33FFFFFF)),
            FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: fraction.clamp(0.0, 1.0),
              child: const ColoredBox(color: HomeDeckColors.cyan),
            ),
          ],
        ),
      ),
    );
  }
}

/// An achievement's icon: Steam's cached file when there is one, else a
/// trophy glyph. Locked ones are greyed (Steam's grey icon, or a
/// desaturated colour icon).
class AchievementIcon extends StatelessWidget {
  const AchievementIcon({
    super.key,
    required this.achievement,
    required this.size,
  });

  final Achievement achievement;
  final double size;

  static const _grey = ColorFilter.matrix(<double>[
    0.2126, 0.7152, 0.0722, 0, 0, //
    0.2126, 0.7152, 0.0722, 0, 0, //
    0.2126, 0.7152, 0.0722, 0, 0, //
    0, 0, 0, 0.55, 0,
  ]);

  @override
  Widget build(BuildContext context) {
    final path = achievement.iconPath;
    final fallback = ColoredBox(
      color: achievement.unlocked
          ? const Color(0x557AE7FF)
          : const Color(0x22FFFFFF),
      child: Icon(
        achievement.secret
            ? Icons.lock_outline_rounded
            : Icons.emoji_events_rounded,
        color: achievement.unlocked ? Colors.white : HomeDeckColors.muted,
        size: size * 0.55,
      ),
    );
    Widget child = path == null || achievement.secret
        ? fallback
        : Image(
            image: artImage(File(path), width: 128, height: 128),
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => fallback,
          );
    if (!achievement.unlocked && path != null && !achievement.secret) {
      child = ColorFiltered(colorFilter: _grey, child: child);
    }
    return ClipRRect(
      key: Key(
        'achievement-icon-${achievement.id}'
        '-${achievement.unlocked ? 'unlocked' : 'locked'}',
      ),
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(width: size, height: size, child: child),
    );
  }
}
