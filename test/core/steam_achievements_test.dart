import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/models/app_platform.dart';
import 'package:homedeck/core/models/app_record.dart';
import 'package:homedeck/core/models/launch_target.dart';
import 'package:homedeck/core/models/tile_kind.dart';
import 'package:homedeck/core/off_thread.dart';
import 'package:homedeck/core/png_encoder.dart';
import 'package:homedeck/core/steam_achievements.dart';
import 'package:homedeck/ui/game_detail_page.dart' show formatUnlockTime;
import 'package:path/path.dart' as p;

import '../helpers/binary_kv.dart';

AppRecord _steamApp(String appId, String name) => AppRecord(
  id: 'rec-$appId',
  displayName: name,
  position: 0,
  kind: TileKind.native,
  targets: {
    AppPlatform.windows: LaunchTarget(
      platform: AppPlatform.windows,
      kind: LaunchTargetKind.windowsUri,
      value: 'steam://rungameid/$appId',
    ),
  },
);

AppRecord _exeApp(String name) => AppRecord(
  id: 'rec-$name',
  displayName: name,
  position: 0,
  kind: TileKind.native,
  targets: {
    AppPlatform.windows: LaunchTarget(
      platform: AppPlatform.windows,
      kind: LaunchTargetKind.windowsExecutable,
      value: r'C:\Games\game.exe',
    ),
  },
);

/// Fixture icons: 4×4 PNGs (the decoder sniffs content, not the `.jpg`).
Uint8List _icon(int shade) => encodePngRgba(
  Uint8List.fromList([
    for (var i = 0; i < 16; i++) ...[shade, 255 - shade, 128, 255],
  ]),
  4,
  4,
);

/// Every file of the synthetic fixture Steam root, relative path → bytes.
Map<String, List<int>> fixtureTree() => {
  for (final entry in AchievementFixtures.files.entries) entry.key: entry.value,
  'appcache/librarycache/${AchievementFixtures.alpha}/ach_first.jpg': _icon(40),
  'appcache/librarycache/${AchievementFixtures.alpha}/ach_second.jpg': _icon(
    90,
  ),
  'appcache/librarycache/${AchievementFixtures.alpha}/ach_locked_gray.jpg':
      _icon(128),
  // Flat (older) librarycache layout.
  'appcache/librarycache/bravo_one.jpg': _icon(200),
  'userdata/${AchievementFixtures.account}/config/localconfig.vdf':
      AchievementFixtures.localConfig.codeUnits,
};

void writeFixture(String steam) {
  for (final entry in fixtureTree().entries) {
    final file = File(p.joinAll([steam, ...entry.key.split('/')]));
    file.parent.createSync(recursive: true);
    file.writeAsBytesSync(entry.value);
  }
}

void main() {
  group('binary KeyValues', () {
    test('round-trips nested maps, strings, ints and floats', () {
      final bytes = encodeBinaryKeyValues({
        'root': {
          'name': 'Ünïcode ✓',
          'count': -5,
          'ratio': 0.5,
          'child': {'empty': ''},
        },
      });
      final tree = parseBinaryKeyValues(bytes);
      final root = tree['root']! as Map<String, Object?>;
      expect(root['name'], 'Ünïcode ✓');
      expect(root['count'], -5);
      expect(root['ratio'], 0.5);
      expect((root['child']! as Map)['empty'], '');
    });

    test('reads uint64 / int64 values', () {
      final bytes = BytesBuilder()
        ..addByte(0x07)
        ..add('big'.codeUnits)
        ..addByte(0)
        ..add(
          (ByteData(
            8,
          )..setInt64(0, 1 << 40, Endian.little)).buffer.asUint8List(),
        )
        ..addByte(0x08);
      expect(parseBinaryKeyValues(bytes.toBytes())['big'], 1 << 40);
    });

    test('truncated, unknown-type and empty input', () {
      final good = encodeBinaryKeyValues(AchievementFixtures.alphaSchema);
      expect(
        () => parseBinaryKeyValues(Uint8List.sublistView(good, 0, 40)),
        throwsFormatException,
      );
      expect(
        () => parseBinaryKeyValues(Uint8List.fromList([0x09, 0x41, 0x00])),
        throwsFormatException,
      );
      expect(parseBinaryKeyValues(Uint8List(0)), isEmpty);
    });
  });

  group('library cache and display', () {
    test('parses nested achievement entries; garbage is empty', () {
      final parsed = parseLibraryCacheAchievements(
        AchievementFixtures.alphaLibraryCache,
      );
      expect(parsed.keys, containsAll(['ACH_THIRD', 'ACH_LOCKED']));
      expect(
        parsed['ACH_THIRD']!.unlockedAt,
        AchievementFixtures.thirdClientUnlock,
      );
      expect(parsed['ACH_THIRD']!.image, endsWith('ach_third.jpg'));
      expect(parsed['ACH_LOCKED']!.unlockedAt, 0);
      expect(parseLibraryCacheAchievements('not json'), isEmpty);
      expect(parseLibraryCacheAchievements('[["friends", {}]]'), isEmpty);
      expect(
        parseLibraryCacheAchievements(
          '{"achievements": {"data": [{"strID": "X", "rtUnlocked": "42"}]}}',
        )['X']!.unlockedAt,
        42,
      );
    });

    test('percent rounds to nearest like Steam', () {
      GameAchievements game(int unlocked, int total) => GameAchievements(
        appId: '1',
        items: [
          for (var i = 0; i < total; i++)
            Achievement(
              id: 'A$i',
              name: 'A$i',
              description: '',
              hidden: false,
              unlocked: i < unlocked,
            ),
        ],
      );
      expect(game(6, 34).percent, 18); // 17.6
      expect(game(8, 50).percent, 16);
      expect(game(1, 3).percent, 33); // 33.3
      expect(game(2, 3).percent, 67); // 66.7
      expect(game(1, 200).percent, 1); // 0.5 rounds up
      expect(game(0, 5).percent, 0);
      expect(game(5, 5).percent, 100);
    });

    test('unlock time reads like Steam, in local time', () {
      expect(
        formatUnlockTime(DateTime(2026, 7, 30, 19, 48)),
        'Jul 30, 2026 @ 7:48pm',
      );
      expect(
        formatUnlockTime(DateTime(2026, 1, 2, 0, 5)),
        'Jan 2, 2026 @ 12:05am',
      );
      expect(
        formatUnlockTime(DateTime(2026, 12, 9, 12, 0)),
        'Dec 9, 2026 @ 12:00pm',
      );
      // Seconds round to the nearest minute, like the Steam client.
      expect(
        formatUnlockTime(DateTime(2026, 7, 30, 22, 22, 30)),
        'Jul 30, 2026 @ 10:23pm',
      );
      expect(
        formatUnlockTime(DateTime(2026, 7, 30, 22, 22, 29)),
        'Jul 30, 2026 @ 10:22pm',
      );
      expect(
        formatUnlockTime(DateTime(2026, 12, 31, 23, 59, 45)),
        'Jan 1, 2027 @ 12:00am',
      );
      // UTC input is shown in the machine's local time.
      final utc = DateTime.utc(2026, 7, 30, 19, 48);
      expect(formatUnlockTime(utc), formatUnlockTime(utc.toLocal()));
    });
  });

  group('schema and stats', () {
    test('schema lists only achievement bitfields, localised', () {
      final defs = parseAchievementSchema(AchievementFixtures.alphaSchema);
      expect(defs.map((d) => d.apiName), [
        'ACH_FIRST',
        'ACH_SECOND',
        'ACH_THIRD',
        'ACH_LOCKED',
        'ACH_SECRET',
      ]);
      expect(defs.first.name, 'First Steps');
      expect(defs.first.description, 'Finish the tutorial');
      expect(defs.first.icon, 'ach_first.jpg');
      expect(defs.first.iconGray, 'ach_first_gray.jpg');
      expect(defs.last.hidden, isTrue);
      expect(defs.every((d) => d.statId == '1'), isTrue);
      final german = parseAchievementSchema(
        AchievementFixtures.alphaSchema,
        language: 'german',
      );
      expect(german.first.name, 'First Steps (de)');
      // No German description: English fallback.
      expect(german.first.description, 'Finish the tutorial');
    });

    test('string type and plain display strings', () {
      final defs = parseAchievementSchema(AchievementFixtures.bravoSchema);
      expect(defs.map((d) => d.name), ['Bravo One', 'Bravo Two']);
      expect(defs.first.statId, '5');
      expect(defs.last.icon, isNull);
    });

    test('schema without stats is empty', () {
      expect(
        parseAchievementSchema({
          '1': {'gamename': 'x'},
        }),
        isEmpty,
      );
      expect(parseAchievementSchema(const {}), isEmpty);
    });

    test('progress reads bits and unlock times', () {
      final progress = parseAchievementProgress(AchievementFixtures.alphaStats);
      expect(progress.unlocked('1', 0), isTrue);
      expect(progress.unlocked('1', 2), isTrue);
      expect(progress.unlocked('1', 3), isFalse);
      expect(progress.unlocked('9', 0), isFalse);
      expect(progress.unlockedAt('1', 2), DateTime.utc(2026, 4, 2, 12));
      expect(progress.unlockedAt('1', 3), isNull);
    });

    test('bit 31 counts as unlocked (signed int32 on disk)', () {
      final progress = parseAchievementProgress({
        'cache': {
          '1': {'data': -0x80000000},
        },
      });
      expect(progress.unlocked('1', 31), isTrue);
      expect(progress.unlocked('1', 0), isFalse);
    });
  });

  group('readSteamAchievementsSync', () {
    late Directory temp;
    late String steam;

    setUp(() {
      temp = Directory.systemTemp.createTempSync('homedeck_ach_');
      steam = p.join(temp.path, 'Steam');
      writeFixture(steam);
    });

    tearDown(() => temp.deleteSync(recursive: true));

    test('fixture games: counts, order, icons, hidden, last played', () {
      final result = readSteamAchievementsSync(
        [
          AchievementFixtures.alpha,
          AchievementFixtures.bravo,
          AchievementFixtures.charlie,
        ],
        roots: [p.join(temp.path, 'missing'), steam],
      );
      final alpha = result[AchievementFixtures.alpha]!;
      expect(alpha.total, 5);
      expect(alpha.unlocked, 3);
      expect(alpha.percent, 60);
      expect(alpha.recent.map((a) => a.id), [
        'ACH_THIRD',
        'ACH_SECOND',
        'ACH_FIRST',
      ]);
      expect(alpha.ordered.map((a) => a.id).toList().sublist(3), [
        'ACH_LOCKED',
        'ACH_SECRET',
      ]);
      final first = alpha.items.firstWhere((a) => a.id == 'ACH_FIRST');
      expect(first.iconPath, endsWith('ach_first.jpg'));
      final third = alpha.items.firstWhere((a) => a.id == 'ACH_THIRD');
      expect(third.iconPath, isNull, reason: 'Steam has not cached it');
      final locked = alpha.items.firstWhere((a) => a.id == 'ACH_LOCKED');
      expect(locked.unlocked, isFalse);
      expect(locked.iconPath, endsWith('ach_locked_gray.jpg'));
      final secret = alpha.items.firstWhere((a) => a.id == 'ACH_SECRET');
      expect(secret.secret, isTrue);
      expect(secret.shownName, 'Hidden achievement');
      expect(secret.shownDescription, isNot(contains('hidden room')));
      expect(alpha.lastPlayed, DateTime.utc(2026, 4, 2, 18));

      final bravo = result[AchievementFixtures.bravo]!;
      expect((bravo.unlocked, bravo.total), (1, 2));
      expect(bravo.recent.single.iconPath, endsWith('bravo_one.jpg'));
      expect(bravo.lastPlayed, DateTime.utc(2026, 5, 10, 18));

      final charlie = result[AchievementFixtures.charlie]!;
      expect(charlie.hasData, isFalse);
      expect(charlie.lastPlayed, isNull);
    });

    test('unlock time follows the Steam client (library cache), stats '
        'file is the fallback', () {
      final alpha = readSteamAchievementsSync(
        [AchievementFixtures.alpha],
        roots: [steam],
      )[AchievementFixtures.alpha]!;
      DateTime? at(String id) =>
          alpha.items.firstWhere((a) => a.id == id).unlockedAt;
      // Library cache wins where it has a time (stats file: 2026-04-02).
      expect(
        at('ACH_THIRD'),
        DateTime.fromMillisecondsSinceEpoch(
          AchievementFixtures.thirdClientUnlock * 1000,
          isUtc: true,
        ),
      );
      expect(at('ACH_THIRD')!.isUtc, isTrue);
      // Not in the library cache: the stats file's per-bit time.
      expect(at('ACH_FIRST'), DateTime.utc(2026, 3, 1, 12));
      expect(at('ACH_SECOND'), DateTime.utc(2026, 3, 5, 12));
      // Locked stays without a time even if the cache lists it.
      expect(at('ACH_LOCKED'), isNull);
      expect(alpha.recent.first.id, 'ACH_THIRD');
      expect(alpha.diagnostics, contains('times_json=1 times_bin=2'));
      expect(alpha.diagnostics, contains('time_diff=1'));
    });

    test('icons in librarycache subfolders and appcache/stats are found', () {
      final nested = File(
        p.join(
          steam,
          'appcache',
          'librarycache',
          AchievementFixtures.alpha,
          'a1b2',
          'ach_third.jpg',
        ),
      )..parent.createSync(recursive: true);
      nested.writeAsBytesSync(_icon(10));
      File(p.join(steam, 'appcache', 'stats', 'bravo_two_gray.jpg'))
          .writeAsBytesSync(_icon(20));
      final result = readSteamAchievementsSync(
        [AchievementFixtures.alpha, AchievementFixtures.bravo],
        roots: [steam],
      );
      final third = result[AchievementFixtures.alpha]!.items.firstWhere(
        (a) => a.id == 'ACH_THIRD',
      );
      expect(third.iconPath, nested.path);
      // BRAVO_TWO has no schema icon: still no file.
      final two = result[AchievementFixtures.bravo]!.items.last;
      expect(two.iconPath, isNull);
    });

    test('newest account stats file wins', () {
      final stats = p.join(steam, 'appcache', 'stats');
      final other =
          File(
            p.join(stats, 'UserGameStats_99_${AchievementFixtures.alpha}.bin'),
          )..writeAsBytesSync(
            encodeBinaryKeyValues({
              'cache': {
                '1': {'data': 0x1F},
              },
            }),
          );
      other.setLastModifiedSync(DateTime.now().add(const Duration(hours: 1)));
      final alpha = readSteamAchievementsSync(
        [AchievementFixtures.alpha],
        roots: [steam],
      )[AchievementFixtures.alpha]!;
      expect(alpha.unlocked, 5);
    });

    test('corrupt schema is no data; corrupt stats is all locked', () {
      final stats = p.join(steam, 'appcache', 'stats');
      File(
        p.join(stats, 'UserGameStatsSchema_${AchievementFixtures.bravo}.bin'),
      ).writeAsBytesSync([0x00, 0x41, 0x42]);
      File(
        p.join(
          stats,
          'UserGameStats_${AchievementFixtures.account}_'
          '${AchievementFixtures.alpha}.bin',
        ),
      ).writeAsBytesSync([0x02, 0x64]);
      final result = readSteamAchievementsSync(
        [AchievementFixtures.alpha, AchievementFixtures.bravo],
        roots: [steam],
      );
      expect(result[AchievementFixtures.bravo]!.hasData, isFalse);
      final alpha = result[AchievementFixtures.alpha]!;
      expect((alpha.unlocked, alpha.total), (0, 5));
    });

    test('missing stats file: schema shows, everything locked', () {
      File(
        p.join(
          steam,
          'appcache',
          'stats',
          'UserGameStats_${AchievementFixtures.account}_'
              '${AchievementFixtures.bravo}.bin',
        ),
      ).deleteSync();
      final bravo = readSteamAchievementsSync(
        [AchievementFixtures.bravo],
        roots: [steam],
      )[AchievementFixtures.bravo]!;
      expect((bravo.unlocked, bravo.total), (0, 2));
    });

    test('no Steam cache at all: every game is no data', () {
      final result = readSteamAchievementsSync(
        [AchievementFixtures.alpha],
        roots: [p.join(temp.path, 'nowhere')],
      );
      expect(result[AchievementFixtures.alpha]!.hasData, isFalse);
    });
  });

  group('AchievementsLoader and overview', () {
    late Directory temp;
    late String steam;

    setUp(() {
      temp = Directory.systemTemp.createTempSync('homedeck_ach_loader_');
      steam = p.join(temp.path, 'Steam');
      writeFixture(steam);
    });

    tearDown(() => temp.deleteSync(recursive: true));

    test('refresh reads Steam games only; request reads one', () async {
      final loader = AchievementsLoader(
        offThread: runInline,
        steamRoots: [steam],
      );
      final apps = [
        _steamApp(AchievementFixtures.alpha, 'Achievement Alpha'),
        _steamApp(AchievementFixtures.charlie, 'Achievement Charlie'),
        _exeApp('Local'),
      ];
      expect(loader.forApp(apps[2]), isNull);
      loader.request(apps[0]);
      await Future<void>.delayed(Duration.zero);
      expect(loader.forApp(apps[0])!.unlocked, 3);
      loader.refresh(apps);
      expect(loader.busy, isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(loader.busy, isFalse);
      expect(loader.loadedAll, isTrue);
      expect(loader.forApp(apps[1])!.hasData, isFalse);
      expect(loader.forApp(apps[2]), isNull);
      loader.dispose();
    });

    test('a refresh during a read is queued and replaces the data', () async {
      final loader = AchievementsLoader(
        offThread: runInline,
        steamRoots: [steam],
      );
      final alpha = _steamApp(AchievementFixtures.alpha, 'Achievement Alpha');
      final bravo = _steamApp(AchievementFixtures.bravo, 'Achievement Bravo');
      loader.refresh([alpha]);
      loader.refresh([alpha, bravo]);
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(loader.busy, isFalse);
      expect(loader.forApp(bravo)!.unlocked, 1);
      loader.dispose();
    });

    test('overview sorts by last played and merges recent unlocks', () {
      final data = readSteamAchievementsSync(
        [
          AchievementFixtures.alpha,
          AchievementFixtures.bravo,
          AchievementFixtures.charlie,
        ],
        roots: [steam],
      );
      final apps = [
        _steamApp(AchievementFixtures.charlie, 'Achievement Charlie'),
        _steamApp(AchievementFixtures.alpha, 'Achievement Alpha'),
        _steamApp(AchievementFixtures.bravo, 'Achievement Bravo'),
        _exeApp('Local'),
      ];
      final overview = buildAchievementsOverview(apps, (id) => data[id]);
      expect(overview.games.map((g) => g.appId), [
        AchievementFixtures.bravo,
        AchievementFixtures.alpha,
        AchievementFixtures.charlie,
      ]);
      expect(overview.recent.map((r) => r.achievement.id), [
        'ACH_THIRD',
        'BRAVO_ONE',
        'ACH_SECOND',
        'ACH_FIRST',
      ]);
      // HomeDeck's own Recents can move a game up.
      final bumped = buildAchievementsOverview(
        apps,
        (id) => data[id],
        lastPlayed: (app) => app.displayName == 'Achievement Charlie'
            ? DateTime.utc(2026, 6)
            : null,
      );
      expect(bumped.games.first.appId, AchievementFixtures.charlie);
      expect(
        achievementsStatus(
          overview,
          focusAppId: AchievementFixtures.bravo,
          recentColumn: false,
          loading: false,
        ),
        'tab=open games=3 recent=4 focus=900002 col=games state=ready',
      );
      expect(
        gameAchievementsStatus(
          AchievementFixtures.alpha,
          data[AchievementFixtures.alpha],
          sectionOpen: true,
        ),
        'game=900001 unlocked=3 total=5 state=ready section=open',
      );
      expect(
        gameAchievementsStatus('1', null, sectionOpen: false),
        'game=1 unlocked=0 total=0 state=loading section=closed',
      );
    });
  });

  test('committed smoke fixtures match the generator', () {
    // The CI smoke copies test/fixtures/steam_achievements into a fixture
    // Steam root. Regenerate with HOMEDECK_REGEN_ACHIEVEMENT_FIXTURES=1.
    final root = p.join('test', 'fixtures', 'steam_achievements');
    final regen =
        Platform.environment['HOMEDECK_REGEN_ACHIEVEMENT_FIXTURES'] == '1';
    for (final entry in fixtureTree().entries) {
      final file = File(p.joinAll([root, ...entry.key.split('/')]));
      if (regen) {
        file.parent.createSync(recursive: true);
        file.writeAsBytesSync(entry.value);
      }
      expect(file.existsSync(), isTrue, reason: entry.key);
      expect(file.readAsBytesSync(), entry.value, reason: entry.key);
    }
  });
}
