import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/game_detail_info.dart';
import 'package:homedeck/core/gamepad.dart';
import 'package:homedeck/core/models/app_platform.dart';
import 'package:homedeck/core/models/launch_target.dart';
import 'package:homedeck/core/notifications.dart';
import 'package:homedeck/core/off_thread.dart';
import 'package:homedeck/core/steam_achievements.dart';
import 'package:homedeck/platform/windows_native_bridge.dart';
import 'package:homedeck/ui/game_detail_page.dart';
import 'package:homedeck/ui/home_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../helpers/binary_kv.dart';
import '../helpers/test_harness.dart';

/// M85 widget tests: achievement-unlocked notifications from the snapshot
/// diff, and A on one opening the game's Trophies section.

final _fixture = p.join(
  Directory.current.path,
  'test',
  'fixtures',
  'steam_achievements',
);

DateTime _inputTime = DateTime(2026, 12, 15);

LaunchTarget _steam(String appId) => LaunchTarget(
  platform: AppPlatform.windows,
  kind: LaunchTargetKind.windowsUri,
  value: 'steam://rungameid/$appId',
);

late Directory _dir;
late String _snapshot;
late String _overlay;
var _front = true;

void _setUp(WidgetTester tester) {
  tester.view.physicalSize = const Size(1280, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  _dir = Directory.systemTemp.createTempSync('m85_');
  _snapshot = p.join(_dir.path, 'achievement_snapshot.json');
  _overlay = p.join(_dir.path, 'unlocks.json');
  GameDetailInfoLoader.defaultOffThread = runInline;
  AchievementsLoader.defaultOffThread = runInline;
  AchievementsLoader.defaultSteamRoots = [_fixture];
  AchievementsLoader.defaultSnapshotPath = _snapshot;
  AchievementsLoader.defaultOverlayPath = _overlay;
  _front = true;
  HomeScreen.isForeground = () async => _front;
  HomeScreen.foregroundProcess = () async => null;
  HomeScreen.returnPoll = const Duration(milliseconds: 100);
  addTearDown(() {
    GameDetailInfoLoader.defaultOffThread = runInIsolate;
    AchievementsLoader.defaultOffThread = runInIsolate;
    AchievementsLoader.defaultSteamRoots = null;
    AchievementsLoader.defaultSnapshotPath = null;
    AchievementsLoader.defaultOverlayPath = null;
    HomeScreen.isForeground = WindowsNativeBridge.isForeground;
    HomeScreen.foregroundProcess = WindowsNativeBridge.foregroundProcess;
    HomeScreen.returnPoll = const Duration(seconds: 1);
    _dir.deleteSync(recursive: true);
  });
}

Future<Harness> _library(WidgetTester tester) async {
  final harness = await createHarnessForWidgets(tester);
  await tester.runAsync(() async {
    await harness.controller.addRecord(
      displayName: 'Achievement Alpha',
      target: _steam(AchievementFixtures.alpha),
      pinToHome: true,
      homeSlot: 0,
    );
    await harness.controller.addRecord(
      displayName: 'Achievement Bravo',
      target: _steam(AchievementFixtures.bravo),
    );
  });
  return harness;
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.runAsync(() => Future<void>.delayed(Duration.zero));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

Future<void> _ticks(WidgetTester tester, int n) async {
  for (var i = 0; i < n; i++) {
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
  }
}

Future<void> _press(
  WidgetTester tester,
  Harness harness,
  GamepadButton button,
) async {
  _inputTime = _inputTime.add(const Duration(seconds: 1));
  harness.gamepad.emit(button);
  await _settle(tester);
}

/// Launch Alpha from its Home tile, the game takes the front, then HomeDeck
/// is back: one confirmed return (`why=resume`).
Future<void> _launchAndReturn(WidgetTester tester, Harness harness) async {
  await tester.tap(find.byKey(const ValueKey('tile-app-1')));
  await tester.pump();
  final before = harness.adapter.launched.length;
  await _press(tester, harness, GamepadButton.a);
  expect(harness.adapter.launched.length, before + 1);
  _front = false;
  await _ticks(tester, 5);
  _front = true;
  await _ticks(tester, 6);
}

void _unlock(Map<String, Object?> overlay) =>
    File(_overlay).writeAsStringSync(jsonEncode(overlay));

List<HomeDeckNotification> _achievementEntries(Harness harness) => [
  for (final entry in harness.controller.notifications.entries)
    if (entry.kind == NotificationKind.achievementUnlocked) entry,
];

void main() {
  setUp(() {
    _inputTime = DateTime(2026, 12, 15);
    HomeScreen.confirmationClock = () => _inputTime;
  });
  tearDown(() => HomeScreen.confirmationClock = DateTime.now);

  testWidgets('fresh profile seeds silently; a new unlock posts once after a '
      'launch return; another return does not repost; A opens the Trophies '
      'section', (tester) async {
    _setUp(tester);
    final harness = await _library(tester);
    await pumpHomeDeck(tester, harness);

    // First return of the session, tab never opened: the read still runs
    // and seeds every game silently.
    await _launchAndReturn(tester, harness);
    expect(_achievementEntries(harness), isEmpty);
    expect(File(_snapshot).existsSync(), isTrue);
    expect(
      HomeScreen.achievementNotifyPeerStatus,
      'snapshot=2 seeded=2 posted=0 last=none why=resume save=ok',
    );

    // A hidden achievement unlocks while the game runs.
    _unlock({
      AchievementFixtures.alpha: ['ACH_SECRET'],
    });
    await _launchAndReturn(tester, harness);
    final posted = _achievementEntries(harness);
    expect(posted, hasLength(1));
    expect(posted.single.title, 'Achievement Alpha: 1 new achievement');
    // Unlocked hidden achievement: real name.
    expect(posted.single.detail, 'Newest: The Secret');
    expect(
      HomeScreen.achievementNotifyPeerStatus,
      'snapshot=2 seeded=2 posted=1 last=${AchievementFixtures.alpha}:1 '
      'why=resume save=ok',
    );
    // Quiet: nothing opened, only the badge.
    expect(find.byKey(const Key('notifications-panel')), findsNothing);
    expect(find.byKey(const Key('game-detail-page')), findsNothing);
    expect(find.byKey(const Key('notifications-badge')), findsOneWidget);

    // Same unlocks on the next return: nothing new.
    await _launchAndReturn(tester, harness);
    expect(_achievementEntries(harness), hasLength(1));

    // Open the bell, A on the entry: the game's Trophies section.
    await tester.sendKeyEvent(LogicalKeyboardKey.keyT);
    await _settle(tester);
    expect(find.byKey(const Key('notifications-panel')), findsOneWidget);
    expect(find.text('Achievement Alpha: 1 new achievement'), findsOneWidget);
    await _press(tester, harness, GamepadButton.a);
    expect(find.byKey(const Key('notifications-panel')), findsNothing);
    expect(find.byKey(const Key('game-detail-page')), findsOneWidget);
    expect(
      HomeScreen.gameAchievementsPeerStatus,
      'game=${AchievementFixtures.alpha} unlocked=4 total=5 state=ready '
      'section=open',
    );
    expect(find.text('The Secret'), findsWidgets);
  });

  testWidgets('a restart (new screen, same snapshot file) does not repost; '
      'the tab read absorbs without posting', (tester) async {
    _setUp(tester);
    // Previous session: seeded, then Alpha's secret was already notified.
    File(_snapshot).writeAsStringSync(
      jsonEncode({
        'version': 1,
        'games': {
          AchievementFixtures.alpha: [
            'ACH_FIRST',
            'ACH_SECOND',
            'ACH_THIRD',
            'ACH_SECRET',
          ],
          AchievementFixtures.bravo: ['BRAVO_ONE'],
        },
      }),
    );
    _unlock({
      AchievementFixtures.alpha: ['ACH_SECRET'],
      AchievementFixtures.bravo: ['BRAVO_TWO'],
    });
    final harness = await _library(tester);
    await pumpHomeDeck(tester, harness);
    // Opening the tab reads: Bravo Two is new, but the user is looking at
    // the trophies: no post (absorbed into the snapshot).
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await _settle(tester);
    expect(_achievementEntries(harness), isEmpty);
    expect(HomeScreen.achievementNotifyPeerStatus, contains('posted=0'));
    expect(HomeScreen.achievementNotifyPeerStatus, contains('why=tab'));
    await tester.tap(find.byKey(const Key('tab-home')));
    await _settle(tester);
    await _launchAndReturn(tester, harness);
    expect(_achievementEntries(harness), isEmpty);
    expect(
      HomeScreen.achievementNotifyPeerStatus,
      'snapshot=2 seeded=0 posted=0 last=none why=resume save=ok',
    );
  });

  /// M85 Ally gate 4: B from a notification-opened Trophies section closes
  /// it onto the page (Achievements action), B again returns to where the
  /// bell was opened.
  Future<void> notificationBackPaths(
    WidgetTester tester,
    Harness harness, {
    required Key returnTile,
    required bool inFolder,
  }) async {
    harness.controller.notifications.achievementUnlocked(
      'app-1',
      'Achievement Alpha',
      count: 1,
      newest: 'The Secret',
    );
    await _settle(tester);
    // (A tap on a tile in the harness launches it; count from here.)
    final launches = harness.adapter.launched.length;
    await tester.sendKeyEvent(LogicalKeyboardKey.keyT);
    await _settle(tester);
    await _press(tester, harness, GamepadButton.a);
    expect(find.byKey(const Key('game-detail-page')), findsOneWidget);
    expect(HomeScreen.gameAchievementsPeerStatus, endsWith('section=open'));
    expect(harness.adapter.launched, hasLength(launches));

    await _press(tester, harness, GamepadButton.b);
    expect(
      find.byKey(const Key('game-detail-page')),
      findsOneWidget,
      reason: 'first B closes the section onto the page',
    );
    expect(HomeScreen.gameAchievementsPeerStatus, endsWith('section=closed'));
    expect(
      tester.widget<GameDetailPage>(find.byType(GameDetailPage)).selected,
      GameDetailAction.achievements,
    );

    await _press(tester, harness, GamepadButton.b);
    await tester.pump();
    expect(find.byKey(const Key('game-detail-page')), findsNothing);
    expect(
      find.byKey(const Key('folder-interior')),
      inFolder ? findsOneWidget : findsNothing,
    );
    expect(focusOn(tester, returnTile), isTrue);
    expect(harness.adapter.launched, hasLength(launches));
  }

  testWidgets('from Home: B closes the notification-opened section onto the '
      'page, B again returns to the focused Home tile', (tester) async {
    _setUp(tester);
    final harness = await _library(tester);
    await pumpHomeDeck(tester, harness);
    await tester.tap(find.byKey(const ValueKey('tile-app-1')));
    await tester.pump();
    expect(focusOn(tester, const ValueKey('tile-app-1')), isTrue);
    await notificationBackPaths(
      tester,
      harness,
      returnTile: const ValueKey('tile-app-1'),
      inFolder: false,
    );
  });

  testWidgets('from a Library folder: B closes the section onto the page, B '
      'again returns to the same folder and tile', (tester) async {
    _setUp(tester);
    final harness = await _library(tester);
    await pumpHomeDeck(tester, harness);
    await tester.tap(find.byKey(const Key('tab-allApps')));
    await _settle(tester);
    await tester.tap(find.byKey(const Key('folder-native')));
    await _settle(tester);
    expect(find.byKey(const Key('folder-interior')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('tile-app-2')));
    await tester.pump();
    expect(focusOn(tester, const ValueKey('tile-app-2')), isTrue);
    await notificationBackPaths(
      tester,
      harness,
      returnTile: const ValueKey('tile-app-2'),
      inFolder: true,
    );
  });

  testWidgets('a game whose page is gone: A on its entry opens the Trophies '
      'tab', (tester) async {
    _setUp(tester);
    final harness = await _library(tester);
    await pumpHomeDeck(tester, harness);
    harness.controller.notifications.achievementUnlocked(
      'missing-game',
      'Old Game',
      count: 2,
      newest: 'Gone',
    );
    await _settle(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyT);
    await _settle(tester);
    expect(find.text('Old Game: 2 new achievements'), findsOneWidget);
    await _press(tester, harness, GamepadButton.a);
    expect(find.byKey(const Key('game-detail-page')), findsNothing);
    expect(HomeScreen.achievementsPeerStatus, startsWith('tab=open'));
  });
}
