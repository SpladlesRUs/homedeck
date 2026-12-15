import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/achievement_notify.dart';
import 'package:homedeck/core/models/app_platform.dart';
import 'package:homedeck/core/models/app_record.dart';
import 'package:homedeck/core/models/launch_target.dart';
import 'package:homedeck/core/models/tile_kind.dart';
import 'package:homedeck/core/off_thread.dart';
import 'package:homedeck/core/steam_achievements.dart';
import 'package:path/path.dart' as p;

import '../helpers/binary_kv.dart';

/// Committed synthetic Steam root (see steam_achievements_test.dart).
final _fixture = p.join(
  Directory.current.path,
  'test',
  'fixtures',
  'steam_achievements',
);

Achievement _a(
  String id, {
  bool unlocked = false,
  bool hidden = false,
  int? day,
}) => Achievement(
  id: id,
  name: 'Name $id',
  description: 'Desc $id',
  hidden: hidden,
  unlocked: unlocked,
  unlockedAt: day == null ? null : DateTime.utc(2026, 12, day),
);

GameAchievements _game(String appId, List<Achievement> items) =>
    GameAchievements(appId: appId, items: items);

void main() {
  group('diffAchievementSnapshot', () {
    test('a game never seen seeds silently, even with unlocks', () {
      final diff = diffAchievementSnapshot({}, {
        '1': _game('1', [_a('A', unlocked: true, day: 1), _a('B')]),
        '2': _game('2', [_a('C')]),
      });
      expect(diff.news, isEmpty);
      expect(diff.seeded, ['1', '2']);
      expect(diff.changed, isTrue);
      expect(diff.next, {
        '1': {'A'},
        '2': <String>{},
      });
    });

    test('new unlocks since the snapshot are reported newest first', () {
      final diff = diffAchievementSnapshot(
        {
          '1': {'A'},
        },
        {
          '1': _game('1', [
            _a('A', unlocked: true, day: 1),
            _a('B', unlocked: true, day: 3),
            _a('C', unlocked: true, day: 5),
            _a('D'),
          ]),
        },
      );
      expect(diff.seeded, isEmpty);
      expect(diff.news, hasLength(1));
      expect(diff.news.single.appId, '1');
      expect(diff.news.single.count, 2);
      expect(diff.news.single.newest.id, 'C');
      expect([for (final a in diff.news.single.unlocks) a.id], ['C', 'B']);
      expect(diff.next['1'], {'A', 'B', 'C'});
    });

    test('nothing new: unchanged, nothing reported', () {
      final diff = diffAchievementSnapshot(
        {
          '1': {'A'},
        },
        {
          '1': _game('1', [_a('A', unlocked: true, day: 1), _a('B')]),
        },
      );
      expect(diff.news, isEmpty);
      expect(diff.changed, isFalse);
    });

    test('the snapshot only grows: a read showing everything locked (corrupt '
        'stats) does not make the same unlocks post again later', () {
      var snapshot = <String, Set<String>>{
        '1': {'A', 'B'},
      };
      final locked = diffAchievementSnapshot(snapshot, {
        '1': _game('1', [_a('A'), _a('B')]),
      });
      expect(locked.news, isEmpty);
      expect(locked.next['1'], {'A', 'B'});
      snapshot = locked.next;
      final back = diffAchievementSnapshot(snapshot, {
        '1': _game('1', [
          _a('A', unlocked: true, day: 1),
          _a('B', unlocked: true, day: 2),
        ]),
      });
      expect(back.news, isEmpty);
    });

    test('games with no data neither seed nor drop their snapshot', () {
      final diff = diffAchievementSnapshot(
        {
          '1': {'A'},
        },
        {'1': _game('1', const []), '2': _game('2', const [])},
      );
      expect(diff.seeded, isEmpty);
      expect(diff.news, isEmpty);
      expect(diff.changed, isFalse);
      expect(diff.next, {
        '1': {'A'},
      });
    });

    test('a game missing from the read keeps its snapshot', () {
      final diff = diffAchievementSnapshot(
        {
          '1': {'A'},
          '2': {'C'},
        },
        {
          '1': _game('1', [_a('A', unlocked: true, day: 1)]),
        },
      );
      expect(diff.next.keys, containsAll(['1', '2']));
    });

    test('an unlocked hidden achievement carries its real name; locked '
        'hidden ones are never reported', () {
      final diff = diffAchievementSnapshot(
        {'1': <String>{}},
        {
          '1': _game('1', [
            _a('SECRET', unlocked: true, hidden: true, day: 2),
            _a('SECRET2', hidden: true),
          ]),
        },
      );
      final news = diff.news.single;
      expect(news.count, 1);
      expect(news.newest.id, 'SECRET');
      expect(news.newest.shownName, 'Name SECRET');
    });
  });

  group('snapshot file', () {
    test('round-trips and treats bad text as empty', () {
      final text = encodeAchievementSnapshot({
        '2': {'B', 'A'},
        '1': <String>{},
      });
      expect(jsonDecode(text), {
        'version': 1,
        'games': {
          '1': <String>[],
          '2': ['A', 'B'],
        },
      });
      expect(parseAchievementSnapshot(text), {
        '1': <String>{},
        '2': {'A', 'B'},
      });
      expect(parseAchievementSnapshot('not json'), isEmpty);
      expect(parseAchievementSnapshot('{"version":2,"games":{}}'), isEmpty);
    });
  });

  group('readAchievementsBatchSync (fixture Steam root)', () {
    late Directory dir;
    late String snapshot;
    late String overlay;
    const ids = [
      AchievementFixtures.alpha,
      AchievementFixtures.bravo,
      AchievementFixtures.charlie,
    ];

    setUp(() {
      dir = Directory.systemTemp.createTempSync('ach_notify_');
      snapshot = p.join(dir.path, 'achievement_snapshot.json');
      overlay = p.join(dir.path, 'unlocks.json');
    });
    tearDown(() => dir.deleteSync(recursive: true));

    AchievementsBatch read() => readAchievementsBatchSync(
      ids,
      roots: [_fixture],
      snapshotPath: snapshot,
      overlayPath: overlay,
    );

    test('fresh profile seeds silently; a new unlock posts once; a restart '
        '(re-read from the file) does not repost', () {
      final first = read();
      expect(first.compared, isTrue);
      expect(first.news, isEmpty);
      // Charlie has no schema: not seeded.
      expect(first.seeded, [
        AchievementFixtures.alpha,
        AchievementFixtures.bravo,
      ]);
      expect(first.snapshotGames, 2);
      expect(File(snapshot).existsSync(), isTrue);

      expect(read().news, isEmpty, reason: 'nothing new');

      File(overlay).writeAsStringSync(
        jsonEncode({
          AchievementFixtures.alpha: ['ACH_SECRET'],
        }),
      );
      final unlocked = read();
      expect(unlocked.news, hasLength(1));
      final news = unlocked.news.single;
      expect(news.appId, AchievementFixtures.alpha);
      expect(news.count, 1);
      // Hidden, now unlocked: the real name.
      expect(news.newest.name, 'The Secret');
      expect(news.newest.shownName, 'The Secret');

      // Same overlay, next refresh / next session: nothing again.
      expect(read().news, isEmpty);
      expect(read().news, isEmpty);
    });

    test('{"unlock": n} unlocks the first n locked in schema order', () {
      read(); // seed
      File(overlay).writeAsStringSync(
        jsonEncode({
          AchievementFixtures.alpha: {'unlock': 2},
          AchievementFixtures.bravo: {'unlock': 1},
        }),
      );
      final batch = read();
      expect(batch.news.map((n) => n.appId), [
        AchievementFixtures.alpha,
        AchievementFixtures.bravo,
      ]);
      expect(batch.news.first.count, 2);
      expect(batch.news.first.unlocks.map((a) => a.id).toSet(), {
        'ACH_LOCKED',
        'ACH_SECRET',
      });
      expect(batch.games[AchievementFixtures.alpha]!.unlocked, 5);
    });

    test('no snapshot path: no comparison', () {
      final batch = readAchievementsBatchSync(ids, roots: [_fixture]);
      expect(batch.compared, isFalse);
      expect(batch.news, isEmpty);
      expect(batch.games[AchievementFixtures.alpha]!.unlocked, 3);
    });

    test('a snapshot that cannot be written posts nothing (retried on the '
        'next refresh, never reposted after a restart)', () {
      read(); // seed
      File(overlay).writeAsStringSync(
        jsonEncode({
          AchievementFixtures.alpha: {'unlock': 1},
        }),
      );
      // Make the snapshot path a directory: the rename fails.
      File(snapshot).deleteSync();
      Directory(snapshot).createSync();
      // With no readable file the read seeds (empty snapshot) but cannot
      // save, so nothing is reported.
      final failed = read();
      expect(failed.saved, isFalse);
      expect(failed.news, isEmpty);
    });
  });

  test('AchievementsLoader hands each batch and its why to onBatch; a '
      'queued refresh keeps a notifying why over tab', () async {
    final dir = Directory.systemTemp.createTempSync('ach_loader_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final calls = <String>[];
    final loader = AchievementsLoader(
      offThread: runInline,
      steamRoots: [_fixture],
      snapshotPath: p.join(dir.path, 'snap.json'),
      onBatch: (batch, why) => calls.add(
        '$why seeded=${batch.seeded.length} new=${batch.news.length}',
      ),
    );
    addTearDown(loader.dispose);
    final apps = [
      for (final id in [AchievementFixtures.alpha, AchievementFixtures.bravo])
        AppRecord(
          id: 'rec-$id',
          displayName: id,
          position: 0,
          kind: TileKind.native,
          targets: {
            AppPlatform.windows: LaunchTarget(
              platform: AppPlatform.windows,
              kind: LaunchTargetKind.windowsUri,
              value: 'steam://rungameid/$id',
            ),
          },
        ),
    ];
    loader.refresh(apps, why: 'tab');
    loader.refresh(apps, why: 'rescan'); // queued behind the running read
    loader.refresh(apps); // a later tab ask keeps the queued rescan
    await pumpEventQueue();
    expect(calls, ['tab seeded=2 new=0', 'rescan seeded=0 new=0']);
  });

  test('status line', () {
    expect(
      achievementNotifyStatus(
        snapshotGames: 3,
        seeded: 3,
        posted: 1,
        last: '900001:1',
        why: 'rescan',
        saved: true,
      ),
      'snapshot=3 seeded=3 posted=1 last=900001:1 why=rescan save=ok',
    );
  });
}
