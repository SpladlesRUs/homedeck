import 'package:homedeck/core/art_file_image.dart';

import 'dart:io';

import 'package:homedeck/core/game_art.dart';
import 'package:homedeck/core/game_detail_info.dart';
import 'package:homedeck/core/models/app_record.dart';
import 'package:homedeck/core/models/game_source.dart';
import 'package:homedeck/core/models/tile_kind.dart';
import 'package:homedeck/ui/branding.dart';
import 'package:homedeck/ui/menu_chrome.dart';
import 'package:material_ui/material_ui.dart';

/// Actions on the M68 game detail page, in D-pad order.
/// M82 adds [settings] (per-game Game settings) after Manage Media.
enum GameDetailAction { play, pin, collection, media, settings, remove, back }

/// Store / source id shown on the page and in `game-detail-state`:
/// the storefront wire name for native games (inferred from the target
/// when the record has none), `rom` for emulated ones.
String gameSourceId(AppRecord app) {
  if (app.kind == TileKind.emulated) {
    return 'rom';
  }
  final store =
      app.store ??
      (app.targets.values.isEmpty
          ? Storefront.other
          : SourceInference.storeFor(app.targets.values.first));
  return store.wireName;
}

String _sourceLabel(AppRecord app) {
  if (app.kind == TileKind.emulated) {
    return 'ROM';
  }
  return Storefront.fromWire(gameSourceId(app)).label;
}

String _platformLabel(AppRecord app) {
  if (app.kind == TileKind.emulated) {
    return (app.console ?? ConsoleSystem.other).label;
  }
  return 'Windows';
}

/// `game-detail-state` UIA Name:
/// `game=<name> source=<store> pinned=<yes|no>`.
String gameDetailStatus(AppRecord app, {required bool pinned}) =>
    'game=${app.displayName} source=${gameSourceId(app)} '
    'pinned=${pinned ? 'yes' : 'no'}';

/// Path shown under "Install path": the store's install folder when known,
/// else the ROM / exe / shortcut / URI the tile launches.
String? gameDetailPath(AppRecord app, GameDetailInfo? info) {
  if (info?.installPath != null) {
    return info!.installPath;
  }
  final target = app.targets.values.isEmpty ? null : app.targets.values.first;
  if (target == null) {
    return null;
  }
  final rom = target.romPath;
  if (rom != null && rom.isNotEmpty) {
    return rom;
  }
  return target.value;
}

/// "3 h 20 min", "45 min", "under a minute".
String formatPlayTime(Duration value) {
  final hours = value.inHours;
  final minutes = value.inMinutes % 60;
  if (hours > 0) {
    return minutes > 0 ? '$hours h $minutes min' : '$hours h';
  }
  if (minutes > 0) {
    return '$minutes min';
  }
  return 'under a minute';
}

/// "Today, 14:05", "Yesterday, 09:30", "12 Mar 2026".
String formatLastPlayed(DateTime value, DateTime now) {
  final local = value.toLocal();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(local.year, local.month, local.day);
  final time =
      '${local.hour.toString().padLeft(2, '0')}:'
      '${local.minute.toString().padLeft(2, '0')}';
  final days = today.difference(day).inDays;
  if (days == 0) {
    return 'Today, $time';
  }
  if (days == 1) {
    return 'Yesterday, $time';
  }
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  return '${local.day} ${months[local.month - 1]} ${local.year}';
}

/// Full-screen game detail page (iiSU's − menu). Selection is driven by
/// HomeScreen's D-pad / arrows ([selected]); A runs it, B goes back. Taps
/// run an action directly.
class GameDetailPage extends StatelessWidget {
  const GameDetailPage({
    super.key,
    required this.app,
    required this.pinned,
    required this.selected,
    required this.scale,
    required this.now,
    required this.onAction,
    this.art,
    this.icon,
    this.info,
    this.lastPlayed,
    this.playTime,
    this.heroStrong = false,
  });

  final AppRecord app;
  final bool pinned;
  final GameDetailAction selected;
  final double scale;
  final DateTime now;
  final ValueChanged<GameDetailAction> onAction;

  /// Resolved art (M65), or null while pending.
  final GameArt? art;

  /// Tile icon used as the cover when there is no box art.
  final File? icon;

  /// Off-thread store facts (install folder, store play stats).
  final GameDetailInfo? info;

  /// Last played / total play time from any source; null when unknown.
  final DateTime? lastPlayed;
  final Duration? playTime;
  final bool heroStrong;

  @override
  Widget build(BuildContext context) {
    final cover = art?.artCover ?? icon;
    final path = gameDetailPath(app, info);
    return Material(
      key: const Key('game-detail-page'),
      color: HomeDeckColors.canvasDeep,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ArtBackdrop(
            color: backdropColorFor(app.id),
            heroFile: art?.heroFile,
            heroStrong: heroStrong,
          ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: [Color(0xE60E141E), Color(0x660E141E)],
              ),
            ),
          ),
          SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                56 * scale,
                48 * scale,
                56 * scale,
                36 * scale,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  _Cover(file: cover, app: app, scale: scale),
                  SizedBox(width: 44 * scale),
                  Expanded(child: _body(path)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _body(String? path) {
    final muted = TextStyle(
      color: HomeDeckColors.muted,
      fontWeight: FontWeight.w600,
      fontSize: 15 * scale,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (art?.logo case final String logo)
          SizedBox(
            height: 64 * scale,
            child: Image(
              key: const Key('game-detail-logo'),
              image: ResizeImage(ArtFileImage(File(logo)), width: 600),
              alignment: Alignment.centerLeft,
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
          ),
        Text(
          app.displayName,
          key: const Key('game-detail-title'),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w800,
            fontSize: 40 * scale,
            height: 1.1,
          ),
        ),
        SizedBox(height: 14 * scale),
        Wrap(
          spacing: 10 * scale,
          runSpacing: 8 * scale,
          children: [
            _Chip(
              key: const Key('game-detail-source'),
              label: _sourceLabel(app),
              scale: scale,
            ),
            _Chip(
              key: const Key('game-detail-platform'),
              label: _platformLabel(app),
              scale: scale,
            ),
            if (pinned)
              _Chip(
                key: const Key('game-detail-pinned'),
                label: 'On Home',
                scale: scale,
                accent: true,
              ),
          ],
        ),
        SizedBox(height: 22 * scale),
        _Fact(
          key: const Key('game-detail-last-played'),
          label: 'Last played',
          value: lastPlayed == null
              ? 'Not yet'
              : formatLastPlayed(lastPlayed!, now),
          scale: scale,
        ),
        if (playTime != null)
          _Fact(
            key: const Key('game-detail-play-time'),
            label: 'Play time',
            value: formatPlayTime(playTime!),
            scale: scale,
          ),
        if (path != null)
          _Fact(
            key: const Key('game-detail-path'),
            label: 'Install path',
            value: path,
            scale: scale,
          ),
        SizedBox(height: 28 * scale),
        Wrap(
          spacing: 14 * scale,
          runSpacing: 12 * scale,
          children: [
            for (final action in GameDetailAction.values)
              _ActionButton(
                key: Key('game-detail-action-${action.name}'),
                label: switch (action) {
                  GameDetailAction.play => 'Play',
                  GameDetailAction.pin =>
                    pinned ? 'Unpin from Home' : 'Pin to Home',
                  GameDetailAction.collection => 'Add to collection',
                  GameDetailAction.media => 'Manage Media',
                  GameDetailAction.settings => 'Game settings',
                  GameDetailAction.remove => 'Remove from Library',
                  GameDetailAction.back => 'Back',
                },
                icon: switch (action) {
                  GameDetailAction.play => Icons.play_arrow_rounded,
                  GameDetailAction.pin =>
                    pinned ? Icons.push_pin : Icons.push_pin_outlined,
                  GameDetailAction.collection =>
                    Icons.collections_bookmark_outlined,
                  GameDetailAction.media => Icons.image_outlined,
                  GameDetailAction.settings => Icons.tune_rounded,
                  GameDetailAction.remove => Icons.delete_outline_rounded,
                  GameDetailAction.back => Icons.arrow_back_rounded,
                },
                primary: action == GameDetailAction.play,
                danger: action == GameDetailAction.remove,
                selected: action == selected,
                scale: scale,
                onTap: () => onAction(action),
              ),
          ],
        ),
        SizedBox(height: 18 * scale),
        Text('A Select  ·  B Back  ·  D-pad Move', style: muted),
      ],
    );
  }
}

class _Cover extends StatelessWidget {
  const _Cover({required this.file, required this.app, required this.scale});

  final File? file;
  final AppRecord app;
  final double scale;

  @override
  Widget build(BuildContext context) {
    final width = 260 * scale;
    final initial = app.displayName.isEmpty
        ? '?'
        : app.displayName.characters.first.toUpperCase();
    return Container(
      key: const Key('game-detail-cover'),
      width: width,
      height: width * 1.5,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: backdropColorFor(app.id),
        borderRadius: BorderRadius.circular(18 * scale),
        border: Border.all(color: HomeDeckColors.glassEdge, width: 2),
        boxShadow: const [BoxShadow(color: Color(0x88000000), blurRadius: 24)],
      ),
      child: file == null
          ? Center(
              child: Text(
                initial,
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  fontSize: 96 * scale,
                ),
              ),
            )
          : Image(
              image: ResizeImage(
                ArtFileImage(file!),
                width: 520,
                policy: ResizeImagePolicy.fit,
              ),
              fit: BoxFit.cover,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({
    super.key,
    required this.label,
    required this.scale,
    this.accent = false,
  });

  final String label;
  final double scale;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: accent ? HomeDeckColors.cyan : HomeDeckColors.pill,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: HomeDeckColors.glassEdge),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: 14 * scale,
          vertical: 6 * scale,
        ),
        child: Text(
          label,
          style: TextStyle(
            color: accent ? HomeDeckColors.canvasDeep : HomeDeckColors.ink,
            fontWeight: FontWeight.w700,
            fontSize: 14 * scale,
          ),
        ),
      ),
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact({
    super.key,
    required this.label,
    required this.value,
    required this.scale,
  });

  final String label;
  final String value;
  final double scale;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: 8 * scale),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 140 * scale,
            child: Text(
              label,
              style: TextStyle(
                color: HomeDeckColors.muted,
                fontWeight: FontWeight.w600,
                fontSize: 15 * scale,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: HomeDeckColors.ink,
                fontWeight: FontWeight.w700,
                fontSize: 15 * scale,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    super.key,
    required this.label,
    required this.icon,
    required this.selected,
    required this.scale,
    required this.onTap,
    this.primary = false,
    this.danger = false,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final bool primary;
  final bool danger;
  final double scale;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fill = selected
        ? (danger ? HomeDeckColors.danger : HomeDeckColors.cyan)
        : (primary ? const Color(0x337AE7FF) : HomeDeckColors.pill);
    final ink = selected
        ? (danger ? Colors.white : HomeDeckColors.canvasDeep)
        : (danger ? HomeDeckColors.danger : HomeDeckColors.ink);
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          padding: EdgeInsets.symmetric(
            horizontal: 22 * scale,
            vertical: 12 * scale,
          ),
          decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected ? Colors.white : HomeDeckColors.glassEdge,
              width: selected ? 3 : 1,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: ink, size: 22 * scale),
              SizedBox(width: 8 * scale),
              Text(
                label,
                style: TextStyle(
                  color: ink,
                  fontWeight: FontWeight.w800,
                  fontSize: 16 * scale,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
