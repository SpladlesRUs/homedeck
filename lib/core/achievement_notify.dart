import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:homedeck/core/steam_achievements.dart';

// M85: "achievement unlocked" notifications, offline.
//
// Each batch achievements read (M78) is compared with a persisted per-game
// snapshot of the unlocked Steam api names
// (`<support>/achievement_snapshot.json`). A game the snapshot has never
// seen is seeded silently; a game it has seen reports the api names that
// are unlocked now and were not in the snapshot. The snapshot only grows
// (union), so the same unlock never posts twice: not after a restart, not
// after a corrupt or half-written Steam stats file reads "everything
// locked" for one refresh, not after a stats reset. The diff and the write
// run inside the existing off-thread read (no extra isolate hop, no IO on
// the UI isolate).

/// App id → unlocked api names.
typedef AchievementSnapshot = Map<String, Set<String>>;

/// One game's unlocks since its last snapshot, newest first. Every item is
/// unlocked, so hidden ones carry their real name.
@immutable
class AchievementUnlockNews {
  const AchievementUnlockNews({required this.appId, required this.unlocks});

  final String appId;
  final List<Achievement> unlocks;

  int get count => unlocks.length;
  Achievement get newest => unlocks.first;
}

/// Result of [diffAchievementSnapshot].
@immutable
class AchievementSnapshotDiff {
  const AchievementSnapshotDiff({
    required this.next,
    required this.news,
    required this.seeded,
    required this.changed,
  });

  /// Snapshot to persist.
  final AchievementSnapshot next;

  /// Games with new unlocks, by app id.
  final List<AchievementUnlockNews> news;

  /// Games seen for the first time (seeded, nothing posted), by app id.
  final List<String> seeded;

  /// [next] differs from the previous snapshot.
  final bool changed;
}

/// Compares [current] (one batch read) with [previous]. Games with no data
/// (no schema, unreadable) are left as they were: they neither seed nor
/// report. Games not in [current] keep their snapshot (a removed game that
/// comes back is compared, not re-seeded).
AchievementSnapshotDiff diffAchievementSnapshot(
  AchievementSnapshot previous,
  Map<String, GameAchievements> current,
) {
  final next = <String, Set<String>>{
    for (final entry in previous.entries) entry.key: {...entry.value},
  };
  final news = <AchievementUnlockNews>[];
  final seeded = <String>[];
  var changed = false;
  final ids = current.keys.toList()..sort();
  for (final id in ids) {
    final game = current[id]!;
    if (!game.hasData) {
      continue;
    }
    final unlocked = game.recent; // unlocked only, newest first
    final known = previous[id];
    if (known == null) {
      next[id] = {for (final a in unlocked) a.id};
      seeded.add(id);
      changed = true;
      continue;
    }
    final fresh = [
      for (final a in unlocked)
        if (!known.contains(a.id)) a,
    ];
    if (fresh.isEmpty) {
      continue;
    }
    next[id] = {...known, for (final a in fresh) a.id};
    news.add(AchievementUnlockNews(appId: id, unlocks: fresh));
    changed = true;
  }
  return AchievementSnapshotDiff(
    next: next,
    news: news,
    seeded: seeded,
    changed: changed,
  );
}

/// Parses `achievement_snapshot.json` text. Anything unreadable is an
/// empty snapshot (every game then seeds silently: never a burst of
/// notifications).
AchievementSnapshot parseAchievementSnapshot(String text) {
  try {
    final decoded = jsonDecode(text);
    if (decoded is! Map || decoded['version'] != 1) {
      return {};
    }
    final games = decoded['games'];
    if (games is! Map) {
      return {};
    }
    return {
      for (final entry in games.entries)
        if (entry.key is String && entry.value is List)
          entry.key as String: {
            for (final name in entry.value as List)
              if (name is String) name,
          },
    };
  } catch (_) {
    return {};
  }
}

String encodeAchievementSnapshot(AchievementSnapshot snapshot) {
  final ids = snapshot.keys.toList()..sort();
  return jsonEncode({
    'version': 1,
    'games': {for (final id in ids) id: (snapshot[id]!.toList()..sort())},
  });
}

/// One batch read plus its snapshot comparison (M85).
@immutable
class AchievementsBatch {
  const AchievementsBatch({
    required this.games,
    this.news = const [],
    this.seeded = const [],
    this.snapshotGames = 0,
    this.saved = true,
    this.compared = false,
  });

  final Map<String, GameAchievements> games;
  final List<AchievementUnlockNews> news;
  final List<String> seeded;

  /// Games in the snapshot after this batch.
  final int snapshotGames;

  /// The snapshot write succeeded (or nothing needed writing). When false
  /// [news] is empty: posting without a saved snapshot could repost after a
  /// restart, so the next refresh tries again.
  final bool saved;

  /// A snapshot path was given and the comparison ran.
  final bool compared;
}

/// Reads [ids] like [readSteamAchievementsSync], applies the
/// `HOMEDECK_ACHIEVEMENTS_UNLOCKS` overlay ([overlayPath]) and, with a
/// [snapshotPath], diffs against and updates the snapshot. Blocking IO —
/// run off the UI isolate.
AchievementsBatch readAchievementsBatchSync(
  List<String> ids, {
  List<String>? roots,
  String? snapshotPath,
  String? overlayPath,
}) {
  var games = readSteamAchievementsSync(ids, roots: roots);
  if (overlayPath != null && overlayPath.isNotEmpty) {
    games = applyUnlockOverlayFile(games, overlayPath);
  }
  if (snapshotPath == null || snapshotPath.isEmpty) {
    return AchievementsBatch(games: games);
  }
  AchievementSnapshot previous = {};
  try {
    final file = File(snapshotPath);
    if (file.existsSync()) {
      previous = parseAchievementSnapshot(file.readAsStringSync());
    }
  } catch (_) {
    // Locked / unreadable: treat as empty (seeds, never posts).
  }
  final diff = diffAchievementSnapshot(previous, games);
  var saved = true;
  if (diff.changed) {
    saved = _writeSnapshot(snapshotPath, encodeAchievementSnapshot(diff.next));
  }
  return AchievementsBatch(
    games: games,
    news: saved ? diff.news : const [],
    seeded: saved ? diff.seeded : const [],
    snapshotGames: (saved ? diff.next : previous).length,
    saved: saved,
    compared: true,
  );
}

bool _writeSnapshot(String path, String json) {
  for (var attempt = 0; attempt < 5; attempt++) {
    try {
      final file = File(path);
      file.parent.createSync(recursive: true);
      final temp = File('$path.tmp');
      temp.writeAsStringSync(json, flush: true);
      temp.renameSync(path);
      return true;
    } on FileSystemException {
      // Sharing violation (AV / indexer): brief back-off, then retry.
      sleep(Duration(milliseconds: 10 << attempt));
    }
  }
  return false;
}

/// Test hook (`HOMEDECK_ACHIEVEMENTS_UNLOCKS`): a JSON file that marks
/// extra achievements unlocked on top of what Steam reports, so a harness
/// can make "a new unlock" without playing. Per app id either a list of
/// api names, or `{"unlock": n}` for the first n locked achievements in
/// schema order (works on a real Steam library without knowing the
/// names). Overlay unlocks are timed at the file's modification time.
/// Missing or bad file: [games] unchanged.
Map<String, GameAchievements> applyUnlockOverlayFile(
  Map<String, GameAchievements> games,
  String path,
) {
  try {
    final file = File(path);
    if (!file.existsSync()) {
      return games;
    }
    return applyUnlockOverlay(
      games,
      jsonDecode(file.readAsStringSync()),
      at: file.lastModifiedSync().toUtc(),
    );
  } catch (_) {
    return games;
  }
}

Map<String, GameAchievements> applyUnlockOverlay(
  Map<String, GameAchievements> games,
  Object? overlay, {
  required DateTime at,
}) {
  if (overlay is! Map) {
    return games;
  }
  final out = {...games};
  for (final entry in overlay.entries) {
    final game = games[entry.key];
    if (game == null || !game.hasData) {
      continue;
    }
    final value = entry.value;
    final Set<String> wanted;
    if (value is List) {
      wanted = {
        for (final name in value)
          if (name is String) name,
      };
    } else if (value is Map && value['unlock'] is int) {
      wanted = game.items
          .where((a) => !a.unlocked)
          .take(value['unlock'] as int)
          .map((a) => a.id)
          .toSet();
    } else {
      continue;
    }
    if (wanted.isEmpty) {
      continue;
    }
    out[entry.key] = GameAchievements(
      appId: game.appId,
      lastPlayed: game.lastPlayed,
      diagnostics: '${game.diagnostics} overlay=${wanted.length}',
      items: [
        for (final a in game.items)
          if (!a.unlocked && wanted.contains(a.id))
            Achievement(
              id: a.id,
              name: a.name,
              description: a.description,
              hidden: a.hidden,
              unlocked: true,
              unlockedAt: at,
              iconPath: a.iconPath,
            )
          else
            a,
      ],
    );
  }
  return out;
}

/// `achievement-notify-state` UIA Name (x slot 180), e.g.
/// `snapshot=3 seeded=3 posted=1 last=900001:1 why=rescan save=ok`.
String achievementNotifyStatus({
  required int snapshotGames,
  required int seeded,
  required int posted,
  required String? last,
  required String why,
  required bool saved,
}) =>
    'snapshot=$snapshotGames seeded=$seeded posted=$posted '
    'last=${last ?? 'none'} why=$why save=${saved ? 'ok' : 'failed'}';
