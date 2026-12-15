import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/game_detail_info.dart';
import 'package:homedeck/core/gamepad.dart';
import 'package:homedeck/core/menu_music.dart';
import 'package:homedeck/core/off_thread.dart';
import 'package:homedeck/platform/windows_native_bridge.dart';
import 'package:homedeck/ui/home_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../helpers/test_harness.dart';

void _setView(WidgetTester tester) {
  tester.view.physicalSize = const Size(1280, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  GameDetailInfoLoader.defaultOffThread = runInline;
  addTearDown(() => GameDetailInfoLoader.defaultOffThread = runInIsolate);
}

Future<Harness> _libraryOnly(WidgetTester tester, int count) async {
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

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.runAsync(() => Future<void>.delayed(Duration.zero));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

/// Steps past the detail page's double-Enter guard between two A presses.
Future<void> _afterConfirm(WidgetTester tester) => tester.runAsync(
  () => Future<void>.delayed(const Duration(milliseconds: 500)),
);

Finder get _page => find.byKey(const Key('game-detail-page'));

bool _selected(WidgetTester tester, String action) {
  final semantics = tester.widget<Semantics>(
    find
        .descendant(
          of: find.byKey(Key('game-detail-action-$action')),
          matching: find.byType(Semantics),
        )
        .first,
  );
  return semantics.properties.selected ?? false;
}

String _folderPage(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const Key('folder-page-label'))).data!;

void main() {
  testWidgets('- on a Home tile opens the full-screen detail page; B returns '
      'focus to the same tile', (tester) async {
    _setView(tester);
    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness, count: 3);
    await pumpHomeDeck(tester, harness);

    await tester.tap(find.byKey(const ValueKey('tile-app-2')));
    await tester.pump();
    final launchesBefore = harness.adapter.launched.length;
    await tester.sendKeyEvent(LogicalKeyboardKey.minus);
    await tester.pump();

    expect(_page, findsOneWidget);
    expect(find.byKey(const Key('details-menu')), findsNothing);
    expect(
      tester.widget<Text>(find.byKey(const Key('game-detail-title'))).data,
      'Tile 2',
    );
    expect(find.byKey(const Key('game-detail-path')), findsOneWidget);
    // Unknown play time has no row (native games have none).
    expect(find.byKey(const Key('game-detail-play-time')), findsNothing);
    expect(find.text('Unpin from Home'), findsOneWidget);
    expect(
      HomeScreen.gameDetailPeerStatus,
      'game=Tile 2 source=other pinned=yes',
    );
    expect(_selected(tester, 'play'), isTrue);

    // D-pad walks the actions and stops at the ends.
    await sendArrow(tester, LogicalKeyboardKey.arrowRight);
    expect(_selected(tester, 'pin'), isTrue);
    for (var i = 0; i < 5; i++) {
      await sendArrow(tester, LogicalKeyboardKey.arrowRight);
    }
    expect(_selected(tester, 'back'), isTrue);
    await sendArrow(tester, LogicalKeyboardKey.arrowLeft);
    expect(_selected(tester, 'remove'), isTrue);

    harness.gamepad.emit(GamepadButton.b);
    await tester.pump();
    expect(_page, findsNothing);
    expect(HomeScreen.gameDetailPeerStatus, '');
    expect(focusOn(tester, const ValueKey('tile-app-2')), isTrue);
    expect(harness.adapter.launched, hasLength(launchesBefore));
  });

  testWidgets('Library folder: View opens details on page 2, pin toggles in '
      'place, B restores the same tile and page', (tester) async {
    _setView(tester);
    final harness = await _libraryOnly(tester, 14);
    await pumpHomeDeck(tester, harness);
    await _openNativeFolder(tester);
    for (var i = 0; i < 3; i++) {
      await sendArrow(tester, LogicalKeyboardKey.arrowDown);
    }
    await sendArrow(tester, LogicalKeyboardKey.arrowRight);
    expect(focusOn(tester, const ValueKey('tile-app-11')), isTrue);
    final pageBefore = _folderPage(tester);
    expect(pageBefore, startsWith('Page 2 of 2'));

    harness.gamepad.emit(GamepadButton.back);
    await tester.pump();
    expect(_page, findsOneWidget);
    expect(
      HomeScreen.gameDetailPeerStatus,
      'game=Game 11 source=other pinned=no',
    );

    harness.gamepad.emit(GamepadButton.dpadRight);
    await tester.pump();
    harness.gamepad.emit(GamepadButton.a);
    await _settle(tester);
    expect(harness.controller.isOnHome('app-11'), isTrue);
    expect(_page, findsOneWidget);
    expect(find.text('Unpin from Home'), findsOneWidget);
    expect(
      HomeScreen.gameDetailPeerStatus,
      'game=Game 11 source=other pinned=yes',
    );

    // A again unpins (after the double-Enter guard).
    await _afterConfirm(tester);
    harness.gamepad.emit(GamepadButton.a);
    await _settle(tester);
    expect(harness.controller.isOnHome('app-11'), isFalse);
    expect(HomeScreen.gameDetailPeerStatus, endsWith('pinned=no'));

    harness.gamepad.emit(GamepadButton.b);
    await tester.pump();
    expect(_page, findsNothing);
    expect(find.byKey(const Key('folder-interior')), findsOneWidget);
    expect(_folderPage(tester), pageBefore);
    expect(focusOn(tester, const ValueKey('tile-app-11')), isTrue);
  });

  testWidgets('Play launches the game through the normal launch path', (
    tester,
  ) async {
    _setView(tester);
    final harness = await _libraryOnly(tester, 3);
    await pumpHomeDeck(tester, harness);
    await _openNativeFolder(tester);
    await sendArrow(tester, LogicalKeyboardKey.arrowRight);
    expect(focusOn(tester, const ValueKey('tile-app-2')), isTrue);

    harness.gamepad.emit(GamepadButton.back);
    await tester.pump();
    expect(_page, findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await _settle(tester);

    expect(_page, findsNothing);
    expect(harness.adapter.launched, hasLength(1));
    expect(harness.adapter.launched.single.value, endsWith('Game 02.exe'));
    expect(focusOn(tester, const ValueKey('tile-app-2')), isTrue);
  });

  testWidgets('Play again after a launch whose music duck never returns', (
    tester,
  ) async {
    // CI flake on main: the duck after the first Play hung, Play stayed busy
    // and Enter on the reopened page did nothing.
    _setView(tester);
    final harness = await createHarnessForWidgets(
      tester,
      musicPlayer: _StuckPausePlayer(),
    );
    await tester.runAsync(() async {
      for (final name in ['Game 01', 'Game 02']) {
        await harness.controller.addRecord(
          displayName: name,
          target: windowsTarget(p.join(harness.directory.path, '$name.exe')),
        );
      }
    });
    await pumpHomeDeck(tester, harness);
    await _openNativeFolder(tester);

    for (var launch = 1; launch <= 2; launch++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.minus);
      await tester.pump();
      expect(_page, findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await _settle(tester);
      expect(_page, findsNothing);
      expect(harness.adapter.launched, hasLength(launch));
      expect(harness.adapter.launched.last.value, endsWith('Game 01.exe'));
      expect(focusOn(tester, const ValueKey('tile-app-1')), isTrue);
      await _afterConfirm(tester);
    }
  });

  testWidgets('Remove from Library asks for the usual confirm', (tester) async {
    _setView(tester);
    final harness = await _libraryOnly(tester, 2);
    await pumpHomeDeck(tester, harness);
    await _openNativeFolder(tester);

    harness.gamepad.emit(GamepadButton.back);
    await tester.pump();
    await tester.tap(find.byKey(const Key('game-detail-action-remove')));
    await tester.pump();
    expect(_page, findsNothing);
    expect(find.byKey(const Key('remove-confirm')), findsOneWidget);
    await tester.tap(find.byKey(const Key('remove-confirm-ok')));
    await _settle(tester);
    expect(harness.controller.byId('app-1'), isNull);
  });

  testWidgets('pointer-opened Remove accepts one settled Enter without '
      'Shortcuts focus and never launches the next game', (tester) async {
    _setView(tester);
    final harness = await _libraryOnly(tester, 2);
    await pumpHomeDeck(tester, harness);
    await _openNativeFolder(tester);
    harness.gamepad.emit(GamepadButton.back);
    await tester.pump();
    await tester.tap(find.byKey(const Key('game-detail-action-remove')));
    await tester.pump();
    expect(find.byKey(const Key('remove-confirm')), findsOneWidget);
    expect(find.text('Game 01'), findsWidgets);
    // Ally captured settled dialog frames before Enter, well outside the
    // detail echo guard. Reproduce the missing Shortcuts focus independently.
    await _afterConfirm(tester);
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await _settle(tester);
    expect(find.byKey(const Key('remove-confirm')), findsNothing);
    expect(harness.controller.byId('app-1'), isNull);
    expect(harness.controller.byId('app-2'), isNotNull);
    expect(focusOn(tester, const ValueKey('tile-app-2')), isTrue);
    expect(harness.adapter.launched, isEmpty);
    await tester.runAsync(() => harness.controller.load());
    expect(harness.controller.byId('app-1'), isNull);
  });

  for (final scenario in [(14, 11, 12), (14, 14, 13), (10, 10, 9)]) {
    final (count, removed, neighbor) = scenario;
    testWidgets('Remove Game $removed of $count restores adjacent folder '
        'focus to Game $neighbor after persistence', (tester) async {
      _setView(tester);
      final harness = await _libraryOnly(tester, count);
      await pumpHomeDeck(tester, harness);
      await _openNativeFolder(tester);
      for (var i = 1; i < removed; i++) {
        await sendArrow(tester, LogicalKeyboardKey.arrowRight);
      }
      expect(focusOn(tester, ValueKey('tile-app-$removed')), isTrue);
      expect(_folderPage(tester), startsWith('Page 2 of 2'));
      // Fresh Ally evidence: Delete confirmed persistence but left stale focus.
      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await tester.pump();
      expect(find.byKey(const Key('remove-confirm')), findsOneWidget);
      await tester.tap(find.byKey(const Key('remove-confirm-ok')));
      await _settle(tester);
      expect(harness.controller.byId('app-$removed'), isNull);
      expect(focusOn(tester, ValueKey('tile-app-$neighbor')), isTrue);
      if (count == 10) {
        // The page indicator disappears when only one page remains.
        expect(find.byKey(const Key('folder-page-label')), findsNothing);
      } else {
        expect(_folderPage(tester), startsWith('Page 2 of 2'));
      }
      expect(harness.adapter.launched, isEmpty);
      await tester.runAsync(() => harness.controller.load());
      expect(harness.controller.byId('app-$removed'), isNull);
      expect(focusOn(tester, ValueKey('tile-app-$neighbor')), isTrue);
    });
  }

  testWidgets('detail Remove opening echo cannot confirm removal', (
    tester,
  ) async {
    _setView(tester);
    final harness = await _libraryOnly(tester, 2);
    await pumpHomeDeck(tester, harness);
    await _openNativeFolder(tester);
    harness.gamepad.emit(GamepadButton.back);
    await tester.pump();
    // Play, Pin, Collection, Media, Game settings (M82), Remove.
    for (var i = 0; i < 5; i++) {
      harness.gamepad.emit(GamepadButton.dpadRight);
      await tester.pump();
    }
    harness.gamepad.emit(GamepadButton.a);
    await tester.pump();
    expect(find.byKey(const Key('remove-confirm')), findsOneWidget);
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(find.byKey(const Key('remove-confirm')), findsOneWidget);
    expect(harness.controller.byId('app-1'), isNotNull);
    await _afterConfirm(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await _settle(tester);
    expect(harness.controller.byId('app-1'), isNull);
    expect(harness.controller.byId('app-2'), isNotNull);
    expect(harness.adapter.launched, isEmpty);
  });

  testWidgets('detail Remove arms native confirmation before clearing the '
      'mirror; cancel disarms it', (tester) async {
    if (!Platform.isWindows) return;
    _setView(tester);
    final calls = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('homedeck/win32'),
      (call) async {
        calls.add(call);
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('homedeck/win32'),
        null,
      ),
    );
    final harness = await _libraryOnly(tester, 2);
    await pumpHomeDeck(tester, harness);
    await _openNativeFolder(tester);
    harness.gamepad.emit(GamepadButton.back);
    await tester.pump();
    calls.clear();
    await tester.tap(find.byKey(const Key('game-detail-action-remove')));
    await tester.pump();
    final arm = calls.indexWhere(
      (call) =>
          call.method == 'setRemoveArmed' &&
          (call.arguments as Map)['armed'] == true,
    );
    final mirror = calls.indexWhere(
      (call) => call.method == 'setFocusedLaunch',
    );
    expect(arm, greaterThanOrEqualTo(0));
    expect(mirror, greaterThan(arm));
    expect(
      calls
          .where((call) => call.method == 'setFocusedLaunch')
          .map((call) => (call.arguments as Map)['path']),
      everyElement(isEmpty),
    );
    harness.gamepad.emit(GamepadButton.b);
    await _settle(tester);
    expect(
      calls
          .where((call) => call.method == 'setRemoveArmed')
          .map((call) => (call.arguments as Map)['armed']),
      [true, false],
    );
    expect(harness.controller.byId('app-1'), isNotNull);
    expect(harness.adapter.launched, isEmpty);
  });

  testWidgets('native game-detail peers open, pin and go back', (tester) async {
    _setView(tester);
    final harness = await _libraryOnly(tester, 2);
    await pumpHomeDeck(tester, harness);
    await _openNativeFolder(tester);
    final peer = WindowsNativeBridge.onGameDetailPeer;
    if (peer == null) {
      // Peers are only wired on Windows hosts.
      return;
    }
    peer('open');
    await tester.pump();
    expect(_page, findsOneWidget);
    peer('pin');
    await _settle(tester);
    expect(harness.controller.isOnHome('app-1'), isTrue);
    expect(HomeScreen.gameDetailPeerStatus, endsWith('pinned=yes'));
    peer('back');
    await tester.pump();
    expect(_page, findsNothing);
    expect(focusOn(tester, const ValueKey('tile-app-1')), isTrue);
  });

  testWidgets('folders and Now Playing keep the small Details card', (
    tester,
  ) async {
    _setView(tester);
    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness, count: 1);
    await pumpHomeDeck(tester, harness);
    // Home starts on Now Playing.
    await tester.sendKeyEvent(LogicalKeyboardKey.minus);
    await tester.pump();
    expect(_page, findsNothing);
    expect(find.byKey(const Key('details-menu')), findsOneWidget);
  });
}

class _StuckPausePlayer extends SilentMenuMusicPlayer {
  @override
  Future<void> pause() => Completer<void>().future;
}
