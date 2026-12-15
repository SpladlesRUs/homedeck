import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/gamepad.dart';
import 'package:homedeck/core/app_paths.dart';
import 'package:homedeck/core/models/app_platform.dart';
import 'package:homedeck/core/models/launch_outcome.dart';
import 'package:homedeck/core/models/launch_target.dart';
import 'package:homedeck/core/notifications.dart';
import 'package:homedeck/platform/platform_adapter.dart';
import 'package:homedeck/ui/home_screen.dart';
import 'package:homedeck/ui/settings_stub.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/fake_platform_adapter.dart';
import '../helpers/test_harness.dart';

DateTime _inputTime = DateTime(2026, 12, 14);

DiscoveredApp _steam(String name, int id) => DiscoveredApp(
  displayName: name,
  target: LaunchTarget(
    platform: AppPlatform.windows,
    kind: LaunchTargetKind.windowsUri,
    value: 'steam://rungameid/$id',
  ),
);

class _BrokenSteam extends FakePlatformAdapter {
  @override
  Future<List<DiscoveredApp>> discover() async =>
      throw const FileSystemException('Steam library locked');
}

void _view(WidgetTester tester) {
  tester.view.physicalSize = const Size(1280, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 200));
}

Future<void> _open(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.keyT);
  await _settle(tester);
  expect(find.byKey(const Key('notifications-panel')), findsOneWidget);
}

Future<void> _press(
  WidgetTester tester,
  Harness harness,
  GamepadButton b,
) async {
  // Each emitted button is a distinct press. Pumping advances fake time,
  // while the production echo guard uses the confirmation clock.
  _inputTime = _inputTime.add(const Duration(seconds: 1));
  harness.gamepad.emit(b);
  await _settle(tester);
}

Text _badge(WidgetTester tester) => tester.widget<Text>(
  find.descendant(
    of: find.byKey(const Key('notifications-badge')),
    matching: find.byType(Text),
  ),
);

void main() {
  setUp(() {
    _inputTime = DateTime(2026, 12, 14);
    HomeScreen.confirmationClock = () => _inputTime;
  });
  tearDown(() => HomeScreen.confirmationClock = DateTime.now);

  testWidgets('games added: badge, open marks read, A opens the folder with '
      'the first new game focused', (tester) async {
    _view(tester);
    final harness = await createHarnessForWidgets(
      tester,
      adapter: FakePlatformAdapter(
        discoverResult: [_steam('Hades', 1), _steam('Celeste', 2)],
      ),
    );
    await addSampleAppsForWidgets(tester, harness, count: 2);
    await pumpHomeDeck(tester, harness);
    expect(find.byKey(const Key('notifications-badge')), findsNothing);

    await tester.runAsync(() => harness.controller.importDiscovered());
    await _settle(tester);
    expect(_badge(tester).data, '1');
    expect(
      HomeScreen.notificationsPeerStatus,
      startsWith('open=0 unread=1 count=1'),
    );
    expect(HomeScreen.notificationsPeerStatus, contains('first=games-added'));
    expect(find.byKey(const Key('notifications-panel')), findsNothing);

    await _open(tester);
    expect(find.byKey(const Key('notifications-badge')), findsNothing);
    expect(harness.controller.notifications.unreadCount, 0);
    expect(find.text('2 new games added'), findsOneWidget);
    expect(find.text('Hades and Celeste'), findsOneWidget);
    expect(find.text('Just now'), findsOneWidget);
    expect(find.byKey(const Key('notification-new-0')), findsOneWidget);
    expect(
      tester.widget<Icon>(find.byKey(const Key('notification-icon-0'))).icon,
      Icons.library_add_rounded,
    );
    expect(HomeScreen.notificationsPeerStatus, contains('open=1 unread=0'));
    expect(HomeScreen.notificationsPeerStatus, contains('kind=games-added'));

    await _press(tester, harness, GamepadButton.a);
    expect(find.byKey(const Key('notifications-panel')), findsNothing);
    expect(find.byKey(const Key('folder-interior')), findsOneWidget);
    // app-3 is Hades (the first new game).
    expect(find.byKey(const ValueKey('tile-app-3')), findsOneWidget);
    await tester.pump();
    expect(focusOn(tester, const ValueKey('tile-app-3')), isTrue);
    // Nothing launched.
    expect(harness.adapter.launchCount, 0);
  });

  testWidgets('game removed: A shows the Library root', (tester) async {
    _view(tester);
    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness, count: 3);
    await pumpHomeDeck(tester, harness);
    await tester.runAsync(() => harness.controller.remove('app-2'));
    await _settle(tester);

    await _open(tester);
    expect(find.text('Game removed'), findsOneWidget);
    expect(find.text('Tile 2'), findsWidgets);
    expect(
      tester.widget<Icon>(find.byKey(const Key('notification-icon-0'))).icon,
      Icons.delete_outline_rounded,
    );
    await _press(tester, harness, GamepadButton.a);
    expect(find.byKey(const Key('notifications-panel')), findsNothing);
    expect(find.byKey(const Key('library-folders')), findsOneWidget);
    expect(find.byKey(const Key('folder-interior')), findsNothing);
  });

  testWidgets('launch failure: posted with the game, A opens its detail page', (
    tester,
  ) async {
    _view(tester);
    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(
      tester,
      harness,
      count: 1,
      validation: LaunchFailure.missingFile(),
    );
    await pumpHomeDeck(tester, harness);
    await tester.tap(find.byKey(const ValueKey('tile-app-1')));
    await _settle(tester);
    expect(find.byKey(const Key('launch-error-dialog')), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await _settle(tester);
    expect(_badge(tester).data, '1');

    await _open(tester);
    expect(find.text("Couldn't start Tile 1"), findsOneWidget);
    expect(find.text(LaunchFailureKind.missingFile.headline), findsOneWidget);
    expect(
      tester.widget<Icon>(find.byKey(const Key('notification-icon-0'))).icon,
      Icons.error_outline_rounded,
    );
    await _press(tester, harness, GamepadButton.a);
    expect(find.byKey(const Key('game-detail-page')), findsOneWidget);
    expect(harness.adapter.launchCount, 1);
  });

  testWidgets('scan error and setup error: A opens Settings', (tester) async {
    _view(tester);
    final harness = await createHarnessForWidgets(
      tester,
      adapter: _BrokenSteam(),
    );
    await addSampleAppsForWidgets(tester, harness, count: 1);
    await pumpHomeDeck(tester, harness);
    await tester.runAsync(() async {
      try {
        await harness.controller.importDiscovered();
      } catch (_) {}
    });
    await _settle(tester);
    await _open(tester);
    expect(find.text('Steam scan failed'), findsOneWidget);
    expect(
      tester.widget<Icon>(find.byKey(const Key('notification-icon-0'))).icon,
      Icons.sync_problem_rounded,
    );
    await _press(tester, harness, GamepadButton.a);
    expect(find.byType(SettingsStub), findsOneWidget);
    await _press(tester, harness, GamepadButton.b);
    expect(find.byType(SettingsStub), findsNothing);

    harness.controller.notifications.setupError('saving your look', 'denied');
    await _settle(tester);
    expect(_badge(tester).data, '1');
    await _open(tester);
    expect(find.text('Setup: saving your look failed'), findsOneWidget);
    expect(
      tester.widget<Icon>(find.byKey(const Key('notification-icon-0'))).icon,
      Icons.build_circle_outlined,
    );
    await _press(tester, harness, GamepadButton.a);
    expect(find.byType(SettingsStub), findsOneWidget);
  });

  testWidgets('achievement hook: typed kind renders and A opens the game', (
    tester,
  ) async {
    _view(tester);
    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness, count: 1);
    await pumpHomeDeck(tester, harness);
    harness.controller.notifications.achievementUnlocked(
      'app-1',
      'Tile 1',
      count: 1,
    );
    await _settle(tester);
    await _open(tester);
    expect(find.text('Achievement unlocked in Tile 1'), findsOneWidget);
    expect(
      tester.widget<Icon>(find.byKey(const Key('notification-icon-0'))).icon,
      Icons.emoji_events_rounded,
    );
    await _press(tester, harness, GamepadButton.a);
    expect(find.byKey(const Key('game-detail-page')), findsOneWidget);
  });

  testWidgets('D-pad walks rows to Clear all, X dismisses one, A on Clear all '
      'empties the list', (tester) async {
    _view(tester);
    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness, count: 1);
    await pumpHomeDeck(tester, harness);
    final store = harness.controller.notifications;
    store.scanError('Steam', 'a');
    store.scanError('GOG', 'b');
    store.scanError('Epic Games', 'c');
    await _settle(tester);
    expect(_badge(tester).data, '3');

    await _open(tester);
    expect(
      tester.widget<Text>(find.byKey(const Key('notification-title-0'))).data,
      'Epic Games scan failed',
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('notification-row-0')),
        matching: find.byKey(const Key('notification-focus')),
      ),
      findsOneWidget,
    );
    await _press(tester, harness, GamepadButton.dpadDown);
    expect(
      find.descendant(
        of: find.byKey(const Key('notification-row-1')),
        matching: find.byKey(const Key('notification-focus')),
      ),
      findsOneWidget,
    );
    expect(
      HomeScreen.notificationsPeerStatus,
      contains('focus=${store.entries[1].id}'),
    );
    await _press(tester, harness, GamepadButton.x);
    expect(store.entries.map((entry) => entry.title), [
      'Epic Games scan failed',
      'Steam scan failed',
    ]);
    expect(find.byKey(const Key('notifications-panel')), findsOneWidget);

    // Down past the last row reaches Clear all, and stops there.
    await _press(tester, harness, GamepadButton.dpadDown);
    await _press(tester, harness, GamepadButton.dpadDown);
    await _press(tester, harness, GamepadButton.dpadDown);
    expect(find.byKey(const Key('notifications-clear-focus')), findsOneWidget);
    expect(HomeScreen.notificationsPeerStatus, contains('focus=clear'));
    // X on Clear all does nothing.
    await _press(tester, harness, GamepadButton.x);
    expect(store.entries, hasLength(2));
    await _press(tester, harness, GamepadButton.a);
    expect(store.entries, isEmpty);
    expect(find.text('No notifications'), findsOneWidget);
    expect(find.byKey(const Key('notifications-panel')), findsOneWidget);
    await _press(tester, harness, GamepadButton.b);
    expect(find.byKey(const Key('notifications-panel')), findsNothing);
    expect(find.byKey(const Key('notifications-badge')), findsNothing);
  });

  testWidgets('pointer: tapping a row dismiss × and Clear all', (tester) async {
    _view(tester);
    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness, count: 1);
    await pumpHomeDeck(tester, harness);
    final store = harness.controller.notifications;
    store.scanError('Steam', 'a');
    store.scanError('GOG', 'b');
    await _settle(tester);
    await _open(tester);
    await tester.tap(find.byKey(const Key('notification-dismiss-0')));
    await _settle(tester);
    expect(store.entries.single.title, 'Steam scan failed');
    await tester.tap(find.byKey(const Key('notifications-clear')));
    await _settle(tester);
    expect(store.entries, isEmpty);
  });

  testWidgets('persisted list is shown after a relaunch, read state kept', (
    tester,
  ) async {
    _view(tester);
    final dir = Directory.systemTemp.createTempSync('homedeck_notif_');
    addTearDown(() async {
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });
    final firstStore = NotificationsStore(
      path: AppPaths(dir).notificationsFile,
    );
    final first = await createHarnessForWidgets(
      tester,
      notifications: (_) => firstStore,
      reuseDirectory: dir,
    );
    await addSampleAppsForWidgets(tester, first, count: 1);
    await pumpHomeDeck(tester, first);
    first.controller.notifications.gameRemoved('x', 'Portal');
    first.controller.notifications.scanError('Steam', 'locked');
    await _settle(tester);
    await _open(tester);
    await _press(tester, first, GamepadButton.b);
    await first.controller.notifications.idle;
    expect(File(first.paths.notificationsFile).existsSync(), isTrue);
    await tester.pumpWidget(const SizedBox());

    final secondStore = NotificationsStore(
      path: AppPaths(dir).notificationsFile,
    );
    final second = await createHarnessForWidgets(
      tester,
      notifications: (_) => secondStore,
      reuseDirectory: dir,
    );
    await pumpHomeDeck(tester, second);
    await second.controller.notifications.idle;
    await _settle(tester);
    expect(second.controller.notifications.entries, hasLength(2));
    expect(second.controller.notifications.unreadCount, 0);
    expect(find.byKey(const Key('notifications-badge')), findsNothing);
    await _open(tester);
    expect(find.text('Steam scan failed'), findsOneWidget);
    expect(find.text('Game removed'), findsOneWidget);
  });

  testWidgets('an event during a game never opens the panel or moves focus', (
    tester,
  ) async {
    _view(tester);
    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness, count: 2);
    await pumpHomeDeck(tester, harness);
    await tester.tap(find.byKey(const ValueKey('tile-app-2')));
    await _settle(tester);
    expect(harness.adapter.launchCount, 1);
    final before = FocusManager.instance.primaryFocus;
    expect(focusOn(tester, const ValueKey('tile-app-2')), isTrue);

    // A background scan fails and another game is removed while the game
    // runs.
    harness.controller.notifications.scanError('Steam', 'locked');
    await tester.runAsync(() => harness.controller.remove('app-1'));
    await _settle(tester);

    expect(find.byKey(const Key('notifications-panel')), findsNothing);
    expect(FocusManager.instance.primaryFocus, same(before));
    expect(focusOn(tester, const ValueKey('tile-app-2')), isTrue);
    expect(_badge(tester).data, '2');
    // Nothing else launched or opened.
    expect(harness.adapter.launchCount, 1);
    expect(find.byKey(const Key('game-detail-page')), findsNothing);
  });
}
