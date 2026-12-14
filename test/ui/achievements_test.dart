import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/game_detail_info.dart';
import 'package:homedeck/core/gamepad.dart';
import 'package:homedeck/core/models/app_platform.dart';
import 'package:homedeck/core/models/launch_target.dart';
import 'package:homedeck/core/off_thread.dart';
import 'package:homedeck/core/steam_achievements.dart';
import 'package:homedeck/ui/home_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../helpers/binary_kv.dart';
import '../helpers/test_harness.dart';

/// Committed synthetic Steam root (see steam_achievements_test.dart).
final _fixture = p.join(
  Directory.current.path,
  'test',
  'fixtures',
  'steam_achievements',
);

LaunchTarget _steam(String appId) => LaunchTarget(
  platform: AppPlatform.windows,
  kind: LaunchTargetKind.windowsUri,
  value: 'steam://rungameid/$appId',
);

void _setUp(WidgetTester tester, {List<String>? roots}) {
  tester.view.physicalSize = const Size(1280, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  GameDetailInfoLoader.defaultOffThread = runInline;
  AchievementsLoader.defaultOffThread = runInline;
  AchievementsLoader.defaultSteamRoots = roots ?? [_fixture];
  addTearDown(() {
    GameDetailInfoLoader.defaultOffThread = runInIsolate;
    AchievementsLoader.defaultOffThread = runInIsolate;
    AchievementsLoader.defaultSteamRoots = null;
  });
}

Future<Harness> _steamLibrary(
  WidgetTester tester, {
  bool withLocal = true,
}) async {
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
    await harness.controller.addRecord(
      displayName: 'Achievement Charlie',
      target: _steam(AchievementFixtures.charlie),
    );
    if (withLocal) {
      await harness.controller.addRecord(
        displayName: 'Local Game',
        target: windowsTarget(p.join(harness.directory.path, 'local.exe')),
        pinToHome: true,
        homeSlot: 1,
      );
    }
  });
  return harness;
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.runAsync(() => Future<void>.delayed(Duration.zero));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

Future<void> _openTab(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
  await _settle(tester);
}

Future<void> _afterConfirm(WidgetTester tester) => tester.runAsync(
  () => Future<void>.delayed(const Duration(milliseconds: 500)),
);

bool _rowSelected(WidgetTester tester, String key) {
  final semantics = tester.widget<Semantics>(
    find
        .descendant(of: find.byKey(Key(key)), matching: find.byType(Semantics))
        .first,
  );
  return semantics.properties.selected ?? false;
}

void main() {
  testWidgets('tab lists Steam games by last played with recent unlocks; '
      'D-pad walks both columns; A opens the detail section; B returns', (
    tester,
  ) async {
    _setUp(tester);
    final harness = await _steamLibrary(tester);
    await pumpHomeDeck(tester, harness);
    await _openTab(tester);

    expect(find.byKey(const Key('achievements-tab')), findsOneWidget);
    expect(find.byKey(const Key('achievements-empty')), findsNothing);
    // Bravo (played May) above Alpha (April) above Charlie (never).
    final bravoY = tester
        .getTopLeft(find.byKey(const Key('achievements-game-900002')))
        .dy;
    final alphaY = tester
        .getTopLeft(find.byKey(const Key('achievements-game-900001')))
        .dy;
    final charlieY = tester
        .getTopLeft(find.byKey(const Key('achievements-game-900003')))
        .dy;
    expect(bravoY < alphaY && alphaY < charlieY, isTrue);
    expect(find.text('3 / 5  ·  60%'), findsOneWidget);
    expect(find.text('1 / 2  ·  50%'), findsOneWidget);
    expect(find.text('No achievement data'), findsOneWidget);
    expect(find.text('Local Game'), findsNothing);
    expect(find.text('Third Time'), findsOneWidget);
    expect(
      HomeScreen.achievementsPeerStatus,
      'tab=open games=3 recent=4 focus=900002 col=games state=ready',
    );
    expect(_rowSelected(tester, 'achievements-game-900002'), isTrue);

    await sendArrow(tester, LogicalKeyboardKey.arrowDown);
    expect(_rowSelected(tester, 'achievements-game-900001'), isTrue);
    expect(HomeScreen.achievementsPeerStatus, contains('focus=900001'));
    await sendArrow(tester, LogicalKeyboardKey.arrowLeft);
    expect(HomeScreen.achievementsPeerStatus, contains('col=recent'));
    expect(_rowSelected(tester, 'achievements-recent-0'), isTrue);
    await sendArrow(tester, LogicalKeyboardKey.arrowDown);
    expect(HomeScreen.achievementsPeerStatus, contains('focus=900001'));
    await sendArrow(tester, LogicalKeyboardKey.arrowRight);
    expect(HomeScreen.achievementsPeerStatus, contains('col=games'));

    final launches = harness.adapter.launched.length;
    harness.gamepad.emit(GamepadButton.a);
    await _settle(tester);
    expect(find.byKey(const Key('game-detail-page')), findsOneWidget);
    expect(
      find.byKey(const Key('game-detail-achievements-section')),
      findsOneWidget,
    );
    expect(
      HomeScreen.gameAchievementsPeerStatus,
      'game=900001 unlocked=3 total=5 state=ready section=open',
    );
    expect(HomeScreen.achievementsPeerStatus, '');
    // Newest unlock first; locked greyed; hidden keeps its secret.
    Finder inSection(Finder f) => find.descendant(
      of: find.byKey(const Key('game-detail-achievements-section')),
      matching: f,
    );
    expect(inSection(find.text('Third Time')), findsOneWidget);
    expect(
      tester.getTopLeft(inSection(find.text('Third Time'))).dy <
          tester.getTopLeft(inSection(find.text('First Steps'))).dy,
      isTrue,
    );
    expect(inSection(find.text('Hidden achievement')), findsOneWidget);
    expect(find.text('The Secret'), findsNothing);
    expect(
      find.byKey(const Key('achievement-icon-ACH_LOCKED-locked')),
      findsOneWidget,
    );
    expect(find.byType(ColorFiltered), findsWidgets);
    await sendArrow(tester, LogicalKeyboardKey.arrowDown);
    expect(_rowSelected(tester, 'game-detail-achievement-1'), isTrue);
    // A in the section does nothing (no launch).
    await _afterConfirm(tester);
    harness.gamepad.emit(GamepadButton.a);
    await _settle(tester);
    expect(harness.adapter.launched, hasLength(launches));

    harness.gamepad.emit(GamepadButton.b);
    await _settle(tester);
    expect(find.byKey(const Key('game-detail-page')), findsNothing);
    expect(find.byKey(const Key('achievements-tab')), findsOneWidget);
    expect(HomeScreen.gameAchievementsPeerStatus, '');
    expect(HomeScreen.achievementsPeerStatus, contains('focus=900001'));
    expect(harness.adapter.launched, hasLength(launches));
  });

  testWidgets('detail page from a tile: summary, Achievements action opens '
      'the section, B back to the page then the tile', (tester) async {
    _setUp(tester);
    final harness = await _steamLibrary(tester);
    await pumpHomeDeck(tester, harness);

    await sendArrow(tester, LogicalKeyboardKey.arrowRight);
    harness.gamepad.emit(GamepadButton.back);
    await _settle(tester);
    expect(find.byKey(const Key('game-detail-page')), findsOneWidget);
    expect(find.byKey(const Key('game-detail-achievements')), findsOneWidget);
    expect(find.text('3 / 5 unlocked  ·  60%'), findsOneWidget);
    expect(
      HomeScreen.gameAchievementsPeerStatus,
      'game=900001 unlocked=3 total=5 state=ready section=closed',
    );
    expect(find.byKey(const Key('game-detail-action-achievements')), findsOne);

    // Play, Pin, Collection, Media, Remove, Achievements.
    for (var i = 0; i < 5; i++) {
      await sendArrow(tester, LogicalKeyboardKey.arrowRight);
    }
    harness.gamepad.emit(GamepadButton.a);
    await _settle(tester);
    expect(
      find.byKey(const Key('game-detail-achievements-section')),
      findsOneWidget,
    );
    expect(HomeScreen.gameAchievementsPeerStatus, endsWith('section=open'));

    harness.gamepad.emit(GamepadButton.b);
    await _settle(tester);
    expect(find.byKey(const Key('game-detail-page')), findsOneWidget);
    expect(
      find.byKey(const Key('game-detail-achievements-section')),
      findsNothing,
    );
    expect(HomeScreen.gameAchievementsPeerStatus, endsWith('section=closed'));
    harness.gamepad.emit(GamepadButton.b);
    await _settle(tester);
    expect(find.byKey(const Key('game-detail-page')), findsNothing);
  });

  testWidgets('non-Steam detail page is unchanged (no achievements)', (
    tester,
  ) async {
    _setUp(tester);
    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness, count: 2);
    await pumpHomeDeck(tester, harness);
    await tester.tap(find.byKey(const ValueKey('tile-app-1')));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.minus);
    await _settle(tester);
    expect(find.byKey(const Key('game-detail-page')), findsOneWidget);
    expect(find.byKey(const Key('game-detail-achievements')), findsNothing);
    expect(
      find.byKey(const Key('game-detail-action-achievements')),
      findsNothing,
    );
    expect(HomeScreen.gameAchievementsPeerStatus, '');
  });

  testWidgets('missing Steam cache: rows say No achievement data; corrupt '
      'cache is not an error', (tester) async {
    final temp = Directory.systemTemp.createTempSync('homedeck_ach_corrupt_');
    addTearDown(() => temp.deleteSync(recursive: true));
    final stats = Directory(p.join(temp.path, 'appcache', 'stats'))
      ..createSync(recursive: true);
    File(
      p.join(
        stats.path,
        'UserGameStatsSchema_${AchievementFixtures.alpha}.bin',
      ),
    ).writeAsBytesSync([0x00, 0x31, 0x00, 0x01]);
    _setUp(tester, roots: [temp.path]);
    final harness = await _steamLibrary(tester, withLocal: false);
    await pumpHomeDeck(tester, harness);
    await _openTab(tester);
    expect(find.text('No achievement data'), findsNWidgets(3));
    expect(find.byKey(const Key('achievements-recent-empty')), findsOneWidget);
    expect(
      HomeScreen.achievementsPeerStatus,
      startsWith('tab=open games=3 recent=0'),
    );
  });

  testWidgets('no Steam games: the empty chrome stays', (tester) async {
    _setUp(tester);
    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness, count: 2);
    await pumpHomeDeck(tester, harness);
    await _openTab(tester);
    expect(find.byKey(const Key('achievements-empty')), findsOneWidget);
    expect(find.text('No achievements yet'), findsOneWidget);
    expect(
      HomeScreen.achievementsPeerStatus,
      'tab=open games=0 recent=0 focus=none col=games state=ready',
    );
    // A on the empty tab launches nothing.
    final launches = harness.adapter.launched.length;
    harness.gamepad.emit(GamepadButton.a);
    await _settle(tester);
    expect(harness.adapter.launched, hasLength(launches));
  });
}
