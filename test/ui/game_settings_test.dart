import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/game_detail_info.dart';
import 'package:homedeck/core/gamepad.dart';
import 'package:homedeck/core/models/app_platform.dart';
import 'package:homedeck/core/models/game_source.dart';
import 'package:homedeck/core/models/launch_target.dart';
import 'package:homedeck/core/off_thread.dart';
import 'package:homedeck/platform/windows_native_bridge.dart';
import 'package:homedeck/ui/home_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../helpers/test_harness.dart';

var _now = DateTime(2026, 12, 1);

void _setView(WidgetTester tester) {
  tester.view.physicalSize = const Size(1280, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  GameDetailInfoLoader.defaultOffThread = runInline;
  addTearDown(() => GameDetailInfoLoader.defaultOffThread = runInIsolate);
  // Confirm echo guards read this clock; each press below steps past them.
  HomeScreen.confirmationClock = () => _now;
  addTearDown(() => HomeScreen.confirmationClock = DateTime.now);
}

Future<Harness> _library(WidgetTester tester, int count) async {
  final harness = await createHarnessForWidgets(tester);
  await tester.runAsync(() async {
    for (var i = 1; i <= count; i++) {
      final name = 'Game ${i.toString().padLeft(2, '0')}';
      await harness.controller.addRecord(
        displayName: name,
        target: windowsTarget(p.join(harness.directory.path, '$name.exe')),
      );
    }
  });
  return harness;
}

Future<void> _openNativeFolder(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('tab-allApps')));
  await tester.pump();
  await tester.tap(find.byKey(const Key('folder-native')));
  await tester.pump();
  expect(find.byKey(const Key('folder-interior')), findsOneWidget);
}

Future<void> _press(
  WidgetTester tester,
  Harness harness,
  GamepadButton button,
) async {
  _now = _now.add(const Duration(seconds: 1));
  harness.gamepad.emit(button);
  await tester.pump();
  await tester.runAsync(() => Future<void>.delayed(Duration.zero));
  await tester.pump();
}

Future<void> _tapKey(WidgetTester tester, String key) async {
  await tester.tap(find.byKey(Key('game-settings-key-$key')));
  await tester.pump();
}

/// `-` on the focused tile, then D-pad to Game settings and A.
Future<void> _openFromDetail(WidgetTester tester, Harness harness) async {
  await _press(tester, harness, GamepadButton.back);
  expect(find.byKey(const Key('game-detail-page')), findsOneWidget);
  for (var i = 0; i < 4; i++) {
    await _press(tester, harness, GamepadButton.dpadRight);
  }
  await _press(tester, harness, GamepadButton.a);
  expect(find.byKey(const Key('game-settings-panel')), findsOneWidget);
}

String get _status => HomeScreen.gameSettingsPeerStatus;

List<String> _folderTiles(WidgetTester tester) => [
  for (final element
      in find
          .descendant(
            of: find.byKey(const Key('folder-interior')),
            matching: find.byWidgetPredicate(
              (w) =>
                  w.key is ValueKey<String> &&
                  (w.key! as ValueKey<String>).value.startsWith('tile-app-'),
            ),
          )
          .evaluate())
    (element.widget.key! as ValueKey<String>).value,
];

void main() {
  testWidgets('detail → Game settings: rename on the keyboard applies live, '
      'empty resets to the store name; B closes keyboard then panel', (
    tester,
  ) async {
    _setView(tester);
    final harness = await _library(tester, 3);
    await pumpHomeDeck(tester, harness);
    await _openNativeFolder(tester);
    await sendArrow(tester, LogicalKeyboardKey.arrowRight);
    await _openFromDetail(tester, harness);
    expect(_status, startsWith('game=app-2 ui=open row=name hidden=0 max=0 '));
    expect(_status, contains('kind=local'));
    expect(_status, endsWith('name="Game 02" args=""'));
    // The detail page's peers give way to the panel.
    expect(HomeScreen.gameDetailPeerStatus, '');

    await _press(tester, harness, GamepadButton.a);
    expect(_status, contains('ui=keyboard'));
    expect(_status, contains('field=name text="Game 02"'));
    await _press(tester, harness, GamepadButton.x);
    await _press(tester, harness, GamepadButton.x);
    await _press(tester, harness, GamepadButton.x);
    await _press(tester, harness, GamepadButton.x);
    await _press(tester, harness, GamepadButton.x);
    await _press(tester, harness, GamepadButton.x);
    await _press(tester, harness, GamepadButton.x);
    await _tapKey(tester, 'z');
    await _tapKey(tester, 'e');
    await _tapKey(tester, 'd');
    expect(_status, contains('text="Zed"'));
    await _tapKey(tester, 'done');
    expect(_status, contains('ui=open'));
    expect(_status, contains('name="Zed"'));
    expect(harness.controller.byId('app-2')!.displayName, 'Zed');
    expect(find.byKey(const Key('game-settings-title')), findsOneWidget);

    // B on the keyboard cancels without saving.
    await _press(tester, harness, GamepadButton.a);
    await _tapKey(tester, 'q');
    await _press(tester, harness, GamepadButton.b);
    expect(_status, contains('ui=open'));
    expect(harness.controller.byId('app-2')!.displayName, 'Zed');

    // B closes the panel back onto the detail page with the new name.
    await _press(tester, harness, GamepadButton.b);
    expect(find.byKey(const Key('game-settings-panel')), findsNothing);
    expect(
      tester.widget<Text>(find.byKey(const Key('game-detail-title'))).data,
      'Zed',
    );
    expect(HomeScreen.gameSettingsPeerStatus, '');
    await _press(tester, harness, GamepadButton.b);
    expect(find.text('Zed'), findsWidgets);

    // Clearing the name resets it to the store name.
    await _openFromDetail(tester, harness);
    await _press(tester, harness, GamepadButton.a);
    await _tapKey(tester, 'clear');
    await _tapKey(tester, 'done');
    expect(harness.controller.byId('app-2')!.displayName, 'Game 02');
    expect(harness.controller.overridesFor('app-2').name, isNull);
    expect(harness.adapter.launched, isEmpty);
  });

  testWidgets('hide leaves the folder (focus moves on), Settings "Show '
      'hidden games" finds it again and unhide restores it', (tester) async {
    _setView(tester);
    final harness = await _library(tester, 3);
    await harness.controller.pinToHome('app-2');
    await pumpHomeDeck(tester, harness);
    await _openNativeFolder(tester);
    await sendArrow(tester, LogicalKeyboardKey.arrowRight);
    expect(focusOn(tester, const ValueKey('tile-app-2')), isTrue);
    await _openFromDetail(tester, harness);
    await _press(tester, harness, GamepadButton.dpadDown);
    expect(_status, contains('row=hidden'));
    await _press(tester, harness, GamepadButton.a);
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    expect(_status, contains('hidden=1'));
    expect(harness.controller.isHidden('app-2'), isTrue);

    await _press(tester, harness, GamepadButton.b);
    await _press(tester, harness, GamepadButton.b);
    expect(find.byKey(const Key('game-detail-page')), findsNothing);
    expect(_folderTiles(tester), isNot(contains('tile-app-2')));
    expect(focusOn(tester, const ValueKey('tile-app-3')), isTrue);
    expect(
      harness.controller.homeSlots(minLength: 8),
      isNot(contains('app-2')),
    );

    await tester.runAsync(() => harness.controller.setShowHiddenGames(true));
    await tester.pump();
    expect(_folderTiles(tester), contains('tile-app-2'));

    // Unhide from its settings.
    await sendArrow(tester, LogicalKeyboardKey.arrowLeft);
    expect(focusOn(tester, const ValueKey('tile-app-2')), isTrue);
    await _openFromDetail(tester, harness);
    await _press(tester, harness, GamepadButton.dpadDown);
    await _press(tester, harness, GamepadButton.dpadRight);
    expect(harness.controller.isHidden('app-2'), isFalse);
    await tester.runAsync(() => harness.controller.setShowHiddenGames(false));
    await tester.pump();
    expect(harness.controller.homeSlots(minLength: 8), contains('app-2'));
  });

  testWidgets('folder, args, working folder and maximized reach the launch; '
      'reset clears them', (tester) async {
    _setView(tester);
    final harness = await _library(tester, 2);
    await pumpHomeDeck(tester, harness);
    await _openNativeFolder(tester);
    await _openFromDetail(tester, harness);

    // Folder: Right steps to the next store (Other → Steam).
    await _press(tester, harness, GamepadButton.dpadDown);
    await _press(tester, harness, GamepadButton.dpadDown);
    expect(_status, contains('row=folder'));
    await _press(tester, harness, GamepadButton.dpadRight);
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    expect(_status, contains('folder=store:steam'));
    expect(harness.controller.byId('app-1')!.store, Storefront.steam);

    // Args on the symbol keyboard.
    await _press(tester, harness, GamepadButton.dpadDown);
    expect(_status, contains('row=args'));
    await _press(tester, harness, GamepadButton.a);
    expect(_status, contains('field=args'));
    expect(find.byKey(const Key('game-settings-key--')), findsOneWidget);
    await _tapKey(tester, '-');
    await _tapKey(tester, 'w');
    await _tapKey(tester, 'done');
    expect(_status, endsWith('args="-w"'));

    // Working folder: Right picks the game's own folder.
    await _press(tester, harness, GamepadButton.dpadDown);
    expect(_status, contains('row=cwd'));
    await _press(tester, harness, GamepadButton.dpadRight);
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    expect(
      harness.controller.overridesFor('app-1').workingDirectory,
      harness.directory.path,
    );
    await _press(tester, harness, GamepadButton.dpadDown);
    await _press(tester, harness, GamepadButton.a);
    expect(_status, contains('max=1'));

    // Done (last row) back to the page, Play launches with them.
    for (var i = 0; i < 3; i++) {
      await _press(tester, harness, GamepadButton.dpadDown);
    }
    expect(_status, contains('row=back'));
    await _press(tester, harness, GamepadButton.a);
    expect(find.byKey(const Key('game-settings-panel')), findsNothing);
    for (var i = 0; i < 6; i++) {
      await _press(tester, harness, GamepadButton.dpadLeft);
    }
    await _press(tester, harness, GamepadButton.a);
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    final target = harness.adapter.launched.single;
    expect(target.arguments, ['-w']);
    expect(target.workingDirectory, harness.directory.path);
    expect(target.maximized, isTrue);

    // By console every native game stays in Native; By app (X at the
    // root) shows it in the Steam folder. Reset all from the tile menu.
    expect(_folderTiles(tester), ['tile-app-1', 'tile-app-2']);
    await _press(tester, harness, GamepadButton.b);
    await _press(tester, harness, GamepadButton.x);
    final steam = find.byKey(const Key('folder-steam'));
    expect(steam, findsOneWidget);
    await tester.tap(steam);
    await tester.pump();
    await _press(tester, harness, GamepadButton.start);
    await tester.tap(find.byKey(const Key('menu-game-settings')));
    await tester.pump();
    expect(find.byKey(const Key('game-settings-panel')), findsOneWidget);
    expect(_status, startsWith('game=app-1 '));
    await tester.tap(find.byKey(const Key('game-settings-row-reset')));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    expect(harness.controller.state.gameOverrides, isEmpty);
    expect(
      harness.controller.byId('app-1')!.targets[AppPlatform.windows]!.arguments,
      isEmpty,
    );
    // The game left the Steam folder, so closing the panel leaves it too.
    await _press(tester, harness, GamepadButton.b);
    expect(find.byKey(const Key('game-settings-panel')), findsNothing);
  });

  testWidgets('a store URI shows launch options read-only', (tester) async {
    _setView(tester);
    final harness = await createHarnessForWidgets(tester);
    await tester.runAsync(() async {
      await harness.controller.addRecord(
        displayName: 'Epic Game',
        target: windowsTarget(
          'com.epicgames.launcher://apps/x?action=launch',
          kind: LaunchTargetKind.windowsUri,
        ),
        pinToHome: true,
      );
    });
    await pumpHomeDeck(tester, harness);
    await tester.tap(find.byKey(const ValueKey('tile-app-1')));
    await tester.pump();
    await _openFromDetail(tester, harness);
    expect(_status, contains('kind=store'));
    expect(find.byKey(const Key('game-settings-row-cwd')), findsNothing);
    await tester.tap(find.byKey(const Key('game-settings-row-args')));
    await tester.pump();
    expect(_status, contains('ui=open'));
    expect(find.text('Set in Epic'), findsWidgets);
  });

  testWidgets('native game-settings peers: open, hide, rename + done, '
      'show hidden, reset (Windows hosts only)', (tester) async {
    _setView(tester);
    final harness = await _library(tester, 2);
    await pumpHomeDeck(tester, harness);
    await _openNativeFolder(tester);
    final peer = WindowsNativeBridge.onGameSettingsPeer;
    if (peer == null) {
      // Peers are only wired on Windows hosts.
      return;
    }
    peer('open');
    await tester.pump();
    expect(_status, startsWith('game=app-1 ui=open '));
    peer('hide');
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    expect(_status, contains('hidden=1'));
    peer('show-hidden');
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    expect(harness.controller.state.showHiddenGames, isTrue);
    peer('rename');
    await tester.pump();
    expect(_status, contains('field=name'));
    await _tapKey(tester, 'x');
    peer('done');
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    expect(_status, contains('name="Game 01x"'));
    peer('reset');
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    expect(harness.controller.state.gameOverrides, isEmpty);
    peer('done');
    await tester.pump();
    expect(_status, '');
  });

  testWidgets('M82 Ally: the name takes - = : from the keyboard; with the '
      'panel open (no field) = and Start never open the tile menu', (
    tester,
  ) async {
    _setView(tester);
    final harness = await _library(tester, 2);
    await pumpHomeDeck(tester, harness);
    await _openNativeFolder(tester);
    await _openFromDetail(tester, harness);

    await tester.sendKeyEvent(LogicalKeyboardKey.equal, character: '=');
    await tester.pump();
    await _press(tester, harness, GamepadButton.start);
    expect(find.byKey(const Key('tile-menu')), findsNothing);
    expect(_status, contains('ui=open'));

    await _press(tester, harness, GamepadButton.a);
    expect(_status, contains('field=name'));
    for (final (key, ch) in [
      (LogicalKeyboardKey.minus, '-'),
      (LogicalKeyboardKey.equal, '='),
      (LogicalKeyboardKey.semicolon, ':'),
    ]) {
      await tester.sendKeyEvent(key, character: ch);
      await tester.pump();
    }
    expect(_status, contains('text="Game 01-=:"'));
    await _tapKey(tester, 'done');
    expect(harness.controller.byId('app-1')!.displayName, 'Game 01-=:');
    expect(find.byKey(const Key('tile-menu')), findsNothing);
  });

  testWidgets('M82 Ally: a hidden pinned game leaves Home (tiles close up); '
      'Show hidden games puts it back dimmed with a badge', (tester) async {
    _setView(tester);
    final harness = await _library(tester, 3);
    await tester.runAsync(() async {
      for (final id in ['app-1', 'app-2', 'app-3']) {
        await harness.controller.pinToHome(id);
      }
      await harness.controller.setGameHidden('app-2', true);
    });
    await pumpHomeDeck(tester, harness);
    expect(find.byKey(const ValueKey('tile-app-2')), findsNothing);
    expect(find.byKey(const ValueKey('home-slot-2')), findsOneWidget);
    expect(harness.controller.homeSlots(minLength: 0), ['app-1', 'app-3']);
    expect(find.byKey(const ValueKey('tile-hidden-badge')), findsNothing);

    await tester.runAsync(() => harness.controller.setShowHiddenGames(true));
    await tester.pump();
    expect(find.byKey(const ValueKey('tile-app-2')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('tile-app-2')),
        matching: find.byKey(const ValueKey('tile-hidden-badge')),
      ),
      findsOneWidget,
    );
    expect(harness.controller.homeSlots(minLength: 0), [
      'app-1',
      'app-2',
      'app-3',
    ]);
  });
}
