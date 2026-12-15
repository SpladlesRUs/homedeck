import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/game_art.dart';
import 'package:homedeck/core/game_art_cache.dart';
import 'package:homedeck/core/game_detail_info.dart';
import 'package:homedeck/core/gamepad.dart';
import 'package:homedeck/core/models/app_platform.dart';
import 'package:homedeck/core/models/launch_target.dart';
import 'package:homedeck/core/off_thread.dart';
import 'package:homedeck/core/steam_achievements.dart';
import 'package:homedeck/ui/game_detail_page.dart';
import 'package:homedeck/platform/windows_native_bridge.dart';
import 'package:homedeck/ui/home_screen.dart';
import 'package:homedeck/ui/branding.dart';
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
  int extraSteam = 0,
  GameArtCache? art,
}) async {
  final harness = await createHarnessForWidgets(tester, art: art);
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
    for (var i = 1; i <= extraSteam; i++) {
      await harness.controller.addRecord(
        displayName: 'Zz Steam ${i.toString().padLeft(2, '0')}',
        target: _steam('${910000 + i}'),
      );
    }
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

/// [row] is fully inside the column / section clip and the screen.
void _expectFullyVisible(WidgetTester tester, Finder row, String reason) {
  expect(row, findsOneWidget, reason: reason);
  final rect = tester.getRect(row);
  final clip = tester.getRect(
    find.ancestor(of: row, matching: find.byType(SingleChildScrollView)).first,
  );
  final screen =
      Offset.zero & tester.view.physicalSize / tester.view.devicePixelRatio;
  expect(
    rect.top >= clip.top - 0.5 && rect.bottom <= clip.bottom + 0.5,
    isTrue,
    reason: '$reason: row $rect outside clip $clip',
  );
  expect(
    rect.bottom <= screen.bottom + 0.5,
    isTrue,
    reason: '$reason: row $rect below screen $screen',
  );
}

void _allyView(WidgetTester tester, double dpr) {
  tester.view.physicalSize = const Size(1920, 1080);
  tester.view.devicePixelRatio = dpr;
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
    // Newest unlock: Alpha's Third Time (Steam client time, Jul 30).
    expect(HomeScreen.achievementsPeerStatus, contains('focus=900001'));
    await sendArrow(tester, LogicalKeyboardKey.arrowDown);
    expect(HomeScreen.achievementsPeerStatus, contains('focus=900002'));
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

    // Play, Pin, Collection, Media, Game settings, Remove, Achievements.
    for (var i = 0; i < 6; i++) {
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

  for (final dpr in [1.0, 1.25, 1.5]) {
    testWidgets('Ally 1920x1080 at ${dpr}x: the focused last game row is '
        'fully visible', (tester) async {
      _setUp(tester);
      _allyView(tester, dpr);
      final harness = await _steamLibrary(tester, extraSteam: 12);
      await pumpHomeDeck(tester, harness);
      await _openTab(tester);
      expect(HomeScreen.achievementsPeerStatus, contains('games=15'));
      for (var i = 0; i < 16; i++) {
        await sendArrow(tester, LogicalKeyboardKey.arrowDown);
        final focus = RegExp(r'focus=(\d+)')
            .firstMatch(HomeScreen.achievementsPeerStatus)!
            .group(1)!;
        _expectFullyVisible(
          tester,
          find.byKey(Key('achievements-game-$focus')),
          'step $i focus $focus',
        );
      }
      expect(HomeScreen.achievementsPeerStatus, contains('focus=910012'));
      await sendArrow(tester, LogicalKeyboardKey.arrowLeft);
      for (var i = 0; i < 4; i++) {
        await sendArrow(tester, LogicalKeyboardKey.arrowDown);
      }
      _expectFullyVisible(
        tester,
        find.byKey(const Key('achievements-recent-3')),
        'last recent row',
      );
    });

    testWidgets('Ally 1920x1080 at ${dpr}x: the detail section shows the '
        'focused last achievement in full', (tester) async {
      _allyView(tester, dpr);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final app = await tester.runAsync(() async {
        final h = await createHarness();
        return h.controller.addRecord(
          displayName: 'Big Game',
          target: _steam('920001'),
        );
      });
      final items = [
        for (var i = 0; i < 40; i++)
          Achievement(
            id: 'A$i',
            name: 'Achievement $i',
            description: 'Do thing $i',
            hidden: i.isOdd,
            unlocked: i < 10,
            unlockedAt: i < 10 ? DateTime.utc(2026, 7, 30, 19, 48) : null,
          ),
      ];
      final size = tester.view.physicalSize / dpr;
      for (final index in [0, 20, 39]) {
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(size: size),
              child: GameDetailPage(
                app: app!,
                pinned: false,
                selected: GameDetailAction.achievements,
                scale: HomeDeckMetrics.of(size).scale,
                now: DateTime(2026, 8),
                onAction: (_) {},
                achievements: GameAchievements(appId: '920001', items: items),
                achievementsOpen: true,
                achievementIndex: index,
              ),
            ),
          ),
        );
        _expectFullyVisible(
          tester,
          find.byKey(Key('game-detail-achievement-$index')),
          'detail row $index',
        );
      }
    });
  }

  testWidgets('game-achievements-state hides under Manage Media and comes '
      'back after B', (tester) async {
    _setUp(tester);
    final temp = Directory.systemTemp.createTempSync('homedeck_ach_media_');
    final root = p.join(temp.path, 'art');
    HomeScreen.mediaFolders = [temp.path];
    addTearDown(() {
      HomeScreen.mediaFolders = null;
      try {
        temp.deleteSync(recursive: true);
      } on FileSystemException {
        // Windows image handle.
      }
    });
    final harness = await _steamLibrary(
      tester,
      art: GameArtCache(
        customRoot: root,
        discoverRoots: () => ArtRoots(customRoot: root),
      ),
    );
    await pumpHomeDeck(tester, harness);
    await sendArrow(tester, LogicalKeyboardKey.arrowRight);
    harness.gamepad.emit(GamepadButton.back);
    await _settle(tester);
    expect(HomeScreen.gameAchievementsPeerStatus, contains('game=900001'));
    await tester.tap(find.byKey(const Key('game-detail-action-media')));
    await _settle(tester);
    expect(find.byKey(const Key('game-media-panel')), findsOneWidget);
    expect(HomeScreen.gameAchievementsPeerStatus, '');
    harness.gamepad.emit(GamepadButton.b);
    await _settle(tester);
    expect(find.byKey(const Key('game-media-panel')), findsNothing);
    expect(find.byKey(const Key('game-detail-page')), findsOneWidget);
    expect(
      HomeScreen.gameAchievementsPeerStatus,
      'game=900001 unlocked=3 total=5 state=ready section=closed',
    );
  });

  testWidgets('a Steam start-up flap does not consume the return; the real '
      'return refreshes exactly once (resume → pause → game → exit → resume)', (
    tester,
  ) async {
    _setUp(tester);
    var reads = 0;
    Future<R> counting<R>(R Function() computation) async {
      reads++;
      return computation();
    }

    AchievementsLoader.defaultOffThread = counting;
    var front = true;
    HomeScreen.isForeground = () async => front;
    // No exe info: the tracker falls back to HomeDeck in front or not
    // (the runner is not attached in widget tests, even on Windows).
    HomeScreen.foregroundProcess = () async => null;
    HomeScreen.returnPoll = const Duration(milliseconds: 100);
    addTearDown(() {
      HomeScreen.isForeground = WindowsNativeBridge.isForeground;
      HomeScreen.foregroundProcess = WindowsNativeBridge.foregroundProcess;
      HomeScreen.returnPoll = const Duration(seconds: 1);
    });
    final harness = await _steamLibrary(tester);
    await pumpHomeDeck(tester, harness);
    await _openTab(tester);
    expect(reads, 1);
    await tester.tap(find.byKey(const Key('tab-home')));
    await _settle(tester);

    Future<void> launchAlpha() async {
      await tester.tap(find.byKey(const ValueKey('tile-app-1')));
      await tester.pump();
      await _afterConfirm(tester);
      final before = harness.adapter.launched.length;
      harness.gamepad.emit(GamepadButton.a);
      await _settle(tester);
      expect(harness.adapter.launched.length, before + 1);
    }

    Future<void> ticks(int n) async {
      for (var i = 0; i < n; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pump();
      }
    }

    void lifecycle(AppLifecycleState state) =>
        tester.binding.handleAppLifecycleStateChanged(state);

    await launchAlpha();
    // Steam takes the front briefly...
    front = false;
    lifecycle(AppLifecycleState.inactive);
    await ticks(1);
    // ...HomeDeck resumes for a moment while Steam starts the game (the
    // Ally flap: `src=lifecycle` at +4 s)...
    front = true;
    lifecycle(AppLifecycleState.resumed);
    harness.windowMode.emitFocus(true);
    await ticks(1);
    expect(reads, 1, reason: 'the flap must not refresh');
    // ...then the game is in front for a while.
    front = false;
    lifecycle(AppLifecycleState.inactive);
    harness.windowMode.emitFocus(false);
    await ticks(10);
    expect(reads, 1, reason: 'no refresh while the game is in front');
    // Game exits; HomeDeck is back, here with no focus event at all (the
    // Ally's real return).
    front = true;
    await ticks(2);
    expect(reads, 1, reason: 'not before HomeDeck has settled in front');
    await ticks(2);
    expect(reads, 2, reason: 'the real return refreshes');
    // A later resume / focus does not refresh again for that launch.
    lifecycle(AppLifecycleState.inactive);
    lifecycle(AppLifecycleState.resumed);
    harness.windowMode.emitFocus(true);
    await ticks(10);
    expect(reads, 2, reason: 'exactly once per launch');

    // Second launch with a resume event on the real return.
    await launchAlpha();
    front = false;
    lifecycle(AppLifecycleState.inactive);
    await ticks(5);
    front = true;
    lifecycle(AppLifecycleState.resumed);
    await ticks(5);
    expect(reads, 3);
  });

  testWidgets('a return during a scan waits for the scan, then refreshes '
      'once', (tester) async {
    _setUp(tester);
    var reads = 0;
    Future<R> counting<R>(R Function() computation) async {
      reads++;
      return computation();
    }

    AchievementsLoader.defaultOffThread = counting;
    var front = true;
    HomeScreen.isForeground = () async => front;
    // No exe info: the tracker falls back to HomeDeck in front or not
    // (the runner is not attached in widget tests, even on Windows).
    HomeScreen.foregroundProcess = () async => null;
    HomeScreen.returnPoll = const Duration(milliseconds: 100);
    addTearDown(() {
      HomeScreen.isForeground = WindowsNativeBridge.isForeground;
      HomeScreen.foregroundProcess = WindowsNativeBridge.foregroundProcess;
      HomeScreen.returnPoll = const Duration(seconds: 1);
    });
    final harness = await _steamLibrary(tester);
    await pumpHomeDeck(tester, harness);
    await _openTab(tester);
    await tester.tap(find.byKey(const Key('tab-home')));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('tile-app-1')));
    await tester.pump();
    await _afterConfirm(tester);
    harness.gamepad.emit(GamepadButton.a);
    await _settle(tester);
    front = false;
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    front = true;
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(reads, 2);
  });

  testWidgets('Steam client window in front is not the game: no early '
      'game_front, no false return; the real return refreshes once', (
    tester,
  ) async {
    _setUp(tester);
    var reads = 0;
    Future<R> counting<R>(R Function() computation) async {
      reads++;
      return computation();
    }

    AchievementsLoader.defaultOffThread = counting;
    var fg = (self: true, shell: false, exe: 'homedeck.exe');
    HomeScreen.foregroundProcess = () async => fg;
    HomeScreen.returnPoll = const Duration(milliseconds: 100);
    addTearDown(() {
      HomeScreen.foregroundProcess = WindowsNativeBridge.foregroundProcess;
      HomeScreen.returnPoll = const Duration(seconds: 1);
    });
    final harness = await _steamLibrary(tester);
    await pumpHomeDeck(tester, harness);
    await _openTab(tester);
    expect(reads, 1);
    await tester.tap(find.byKey(const Key('tab-home')));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('tile-app-1')));
    await tester.pump();
    await _afterConfirm(tester);
    harness.gamepad.emit(GamepadButton.a);
    await _settle(tester);

    Future<void> ticks(int n) async {
      for (var i = 0; i < n; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pump();
      }
    }

    const home = (self: true, shell: false, exe: 'homedeck.exe');
    const steam = (self: false, shell: false, exe: 'steamwebhelper.exe');
    const game = (self: false, shell: false, exe: 'Armello.exe');
    fg = steam;
    await ticks(4);
    fg = home;
    await ticks(6);
    expect(reads, 1, reason: 'Steam then HomeDeck is not a return');
    fg = game;
    await ticks(6);
    expect(reads, 1);
    fg = home;
    await ticks(6);
    expect(reads, 2, reason: 'the real return refreshes');
    await ticks(10);
    expect(reads, 2, reason: 'exactly once');
  });
}
