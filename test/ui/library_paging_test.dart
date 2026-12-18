import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/gamepad.dart';
import 'package:homedeck/core/models/game_source.dart';
import 'package:homedeck/core/models/tile_kind.dart';
import 'package:homedeck/platform/windows_native_bridge.dart';
import 'package:homedeck/ui/platform_folder.dart';
import 'package:homedeck/ui/library_view.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../helpers/test_harness.dart';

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

void _setView(WidgetTester tester) {
  tester.view.physicalSize = const Size(1280, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

String _pageLabel(WidgetTester tester, String prefix) =>
    tester.widget<Text>(find.byKey(Key('$prefix-page-label'))).data!;

Future<void> _openNativeFolder(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('tab-allApps')));
  await tester.pump();
  await tester.tap(find.byKey(const Key('folder-native')));
  await tester.pump();
  expect(find.byKey(const Key('folder-interior')), findsOneWidget);
}

VoidCallback _accessFocus(WidgetTester tester, Key key, String label) => tester
    .widget<Semantics>(
      find.descendant(
        of: find.byKey(key),
        matching: find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.label == label,
        ),
      ),
    )
    .properties
    .onDidGainAccessibilityFocus!;

void main() {
  testWidgets(
    'native arrow acknowledgement restores moved and boundary targets',
    (tester) async {
      _setView(tester);
      String? nativeTarget;
      WindowsNativeBridge.focusedLaunchObserver = (path) => nativeTarget = path;
      addTearDown(() => WindowsNativeBridge.focusedLaunchObserver = null);
      final harness = await _libraryOnly(tester, 14);
      await pumpHomeDeck(tester, harness);
      await _openNativeFolder(tester);
      for (final (direction, expected) in [
        ('up', 1),
        ('down', 4),
        ('down', 7),
        ('up', 4),
      ]) {
        // The native hook clears its mirror before posting each nudge. A
        // boundary/no-op still needs a current target before its ACK returns.
        // On Windows this awaits a real platform-channel reply; keep it out
        // of the widget FakeAsync zone, whose clock cannot deliver that I/O.
        await tester.runAsync(() => WindowsNativeBridge.setFocusedLaunch(null));
        await WindowsNativeBridge.onNudge!(direction);
        expect(
          nativeTarget,
          endsWith('Game ${expected.toString().padLeft(2, '0')}.exe'),
        );
        await tester.pump();
        expect(harness.adapter.launchCount, 0);
      }
      harness.gamepad.emit(GamepadButton.a);
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      expect(harness.adapter.launched.single.value, nativeTarget);
    },
  );

  // Observe the exact target sent to the runner, rather than only exercising
  // Dart's A handler (the Windows Enter hook prefers this cached target).
  for (final reopen in ['rapid', '1200ms', 'UIA back', 'Escape then UIA']) {
    testWidgets('native Enter mirror follows Back/open: $reopen', (
      tester,
    ) async {
      _setView(tester);
      String? nativeTarget;
      WindowsNativeBridge.focusedLaunchObserver = (path) => nativeTarget = path;
      addTearDown(() => WindowsNativeBridge.focusedLaunchObserver = null);
      final harness = await _libraryOnly(tester, 14);
      await pumpHomeDeck(tester, harness);
      await _openNativeFolder(tester);
      await WindowsNativeBridge.onNudge!('down');
      await tester.pump();
      expect(nativeTarget, endsWith('Game 04.exe'));
      if (reopen == 'UIA back') {
        tester.widget<LibraryView>(find.byType(LibraryView)).onCloseFolder!();
      } else {
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      }
      // Must clear synchronously, even before the root is rendered.
      expect(nativeTarget, isNull);
      if (reopen == '1200ms') {
        await tester.pump(const Duration(milliseconds: 1200));
      }
      if (reopen.contains('UIA')) {
        tester.widget<LibraryView>(find.byType(LibraryView)).onOpenFolder!(
          'Native',
        );
      } else {
        await WindowsNativeBridge.onConfirmFocused!();
      }
      expect(nativeTarget, endsWith('Game 01.exe'));
      await tester.pump();
      expect(harness.adapter.launchCount, 0);
      expect(
        tester.widget<LibraryView>(find.byType(LibraryView)).focusedId,
        'app-1',
      );
      // Confirmation echo guards use a real Stopwatch, not the frame clock.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 1850)),
      );
      // A native launch would use this target, not Dart's separate focusedId.
      expect(nativeTarget, endsWith('Game 01.exe'));
      harness.gamepad.emit(GamepadButton.a);
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      expect(harness.adapter.launched.single.value, nativeTarget);
    });
  }

  testWidgets('native mirror follows fresh accessibility focus and paging', (
    tester,
  ) async {
    _setView(tester);
    String? nativeTarget;
    WindowsNativeBridge.focusedLaunchObserver = (path) => nativeTarget = path;
    addTearDown(() => WindowsNativeBridge.focusedLaunchObserver = null);
    final harness = await _libraryOnly(tester, 14);
    await pumpHomeDeck(tester, harness);
    await _openNativeFolder(tester);
    expect(nativeTarget, endsWith('Game 01.exe'));
    _accessFocus(tester, const ValueKey('tile-app-4'), 'Game 04')();
    expect(nativeTarget, endsWith('Game 04.exe'));
    await tester.pump();
    _accessFocus(tester, const ValueKey('tile-app-1'), 'Game 01')();
    await tester.pump();
    tester.widget<LibraryView>(find.byType(LibraryView)).onPage!(1);
    expect(nativeTarget, endsWith('Game 10.exe'));
    await tester.pump();
    tester.widget<LibraryView>(find.byType(LibraryView)).onPage!(-1);
    expect(nativeTarget, endsWith('Game 01.exe'));
    expect(harness.adapter.launchCount, 0);
  });

  for (final delivery in ['none', 'before redraw', 'after redraw', 'fresh']) {
    testWidgets('same-frame B then A: $delivery focus callback', (
      tester,
    ) async {
      _setView(tester);
      final harness = await _libraryOnly(tester, 4);
      await pumpHomeDeck(tester, harness);
      await _openNativeFolder(tester);
      final oldFocus = _accessFocus(
        tester,
        const ValueKey('tile-app-4'),
        'Game 04',
      );
      harness.gamepad.emit(GamepadButton.b);
      harness.gamepad.emit(GamepadButton.a);
      if (delivery == 'before redraw') oldFocus();
      await tester.pump();
      if (delivery == 'after redraw') oldFocus();
      if (delivery == 'fresh') {
        _accessFocus(tester, const ValueKey('tile-app-4'), 'Game 04')();
      }
      await tester.pump();
      final library = tester.widget<LibraryView>(find.byType(LibraryView));
      expect(library.openFolderTitle, 'Native');
      expect(library.focusedId, delivery == 'fresh' ? 'app-4' : 'app-1');
      expect(harness.adapter.launchCount, 0);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 600)),
      );
      harness.gamepad.emit(GamepadButton.a);
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
      expect(harness.adapter.launchCount, 1);
      expect(
        harness.adapter.launched.single.value,
        endsWith(delivery == 'fresh' ? 'Game 04.exe' : 'Game 01.exe'),
      );
    });
  }

  testWidgets('same-frame page round trip invalidates old focus', (
    tester,
  ) async {
    _setView(tester);
    final harness = await _libraryOnly(tester, 14);
    await pumpHomeDeck(tester, harness);
    await _openNativeFolder(tester);
    final oldFocus = _accessFocus(
      tester,
      const ValueKey('tile-app-4'),
      'Game 04',
    );
    final library = tester.widget<LibraryView>(find.byType(LibraryView));
    library.onPage!(1);
    library.onPage!(-1);
    oldFocus();
    await tester.pump();
    oldFocus();
    await tester.pump();
    expect(
      tester.widget<LibraryView>(find.byType(LibraryView)).focusedId,
      'app-1',
    );
    expect(harness.adapter.launchCount, 0);
    _accessFocus(tester, const ValueKey('tile-app-4'), 'Game 04')();
    await tester.pump();
    expect(
      tester.widget<LibraryView>(find.byType(LibraryView)).focusedId,
      'app-4',
    );
  });

  testWidgets('Back ignores delayed focus from a departed folder game', (
    tester,
  ) async {
    _setView(tester);
    final harness = await _libraryOnly(tester, 14);
    await pumpHomeDeck(tester, harness);
    await _openNativeFolder(tester);
    final oldFocus = _accessFocus(
      tester,
      const ValueKey('tile-app-4'),
      'Game 04',
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    // The old row is still attached until the next frame.
    oldFocus();
    await tester.pump();
    oldFocus();
    await tester.pump();
    expect(find.byKey(const Key('folder-interior')), findsNothing);
    expect(focusOn(tester, const Key('folder-native')), isTrue);
    harness.gamepad.emit(GamepadButton.a);
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    expect(harness.adapter.launchCount, 0);
    expect(find.byKey(const Key('folder-interior')), findsOneWidget);

    // Reopening the same folder must not revive its departed callback.
    oldFocus();
    await tester.pump();
    expect(focusOn(tester, const ValueKey('tile-app-1')), isTrue);
    _accessFocus(tester, const ValueKey('tile-app-4'), 'Game 04')();
    await tester.pump();
    expect(
      tester.widget<FolderInterior>(find.byType(FolderInterior)).focusedId,
      'app-4',
    );
  });

  testWidgets(
    'a delayed page-one focus cannot page back or launch a hidden game',
    (tester) async {
      _setView(tester);
      final harness = await _libraryOnly(tester, 14);
      await pumpHomeDeck(tester, harness);
      await _openNativeFolder(tester);
      final oldFocus = _accessFocus(
        tester,
        const ValueKey('tile-app-4'),
        'Game 04',
      );
      for (var i = 0; i < 2; i++) {
        await sendArrow(tester, LogicalKeyboardKey.arrowDown);
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      oldFocus();
      await tester.pump();
      oldFocus();
      await tester.pump();
      expect(_pageLabel(tester, 'folder'), startsWith('Page 2 of 2'));
      expect(focusOn(tester, const ValueKey('tile-app-10')), isTrue);
      harness.gamepad.emit(GamepadButton.a);
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
      expect(harness.adapter.launched.single.value, endsWith('Game 10.exe'));

      // Revisiting page one must not revive its old tile callbacks.
      await sendArrow(tester, LogicalKeyboardKey.arrowUp);
      oldFocus();
      await tester.pump();
      expect(
        tester.widget<FolderInterior>(find.byType(FolderInterior)).focusedId,
        'app-7',
      );
      _accessFocus(tester, const ValueKey('tile-app-4'), 'Game 04')();
      await tester.pump();
      expect(
        tester.widget<FolderInterior>(find.byType(FolderInterior)).focusedId,
        'app-4',
      );
    },
  );

  testWidgets('departed root focus stays stale after reopening Library', (
    tester,
  ) async {
    _setView(tester);
    final harness = await _libraryOnly(tester, 1);
    await pumpHomeDeck(tester, harness);
    await tester.tap(find.byKey(const Key('tab-allApps')));
    await tester.pump();
    final oldFocus = _accessFocus(tester, const Key('folder-native'), 'Native');
    await tester.tap(find.byKey(const Key('tab-home')));
    oldFocus();
    await tester.pump();
    await tester.tap(find.byKey(const Key('tab-allApps')));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(focusOn(tester, const ValueKey('tile-add')), isTrue);
    oldFocus();
    await tester.pump();
    harness.gamepad.emit(GamepadButton.a);
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    if (Platform.isWindows) {
      expect(harness.adapter.pickCount, 1);
    } else {
      expect(find.byKey(const Key('add-tile-sheet')), findsOneWidget);
    }
    expect(find.byKey(const Key('folder-interior')), findsNothing);
    expect(harness.adapter.launchCount, 0);
  });

  testWidgets('shared game focus stays stale across Alpha to Beta to Alpha', (
    tester,
  ) async {
    _setView(tester);
    final harness = await _libraryOnly(tester, 4);
    await pumpHomeDeck(tester, harness);
    await tester.pump();
    await tester.pump();
    final collections = harness.controller.collections;
    for (final name in ['Alpha', 'Beta']) {
      final collection = collections.create(name, gameId: 'app-1')!;
      collections.add(collection.id, 'app-4');
    }
    await tester.tap(find.byKey(const Key('tab-allApps')));
    await tester.pump();
    LibraryView library() =>
        tester.widget<LibraryView>(find.byType(LibraryView));
    library().onOpenFolder!('Alpha');
    await tester.pump();
    final oldFocus = _accessFocus(
      tester,
      const ValueKey('tile-app-4'),
      'Game 04',
    );
    library().onOpenFolder!('Beta');
    oldFocus();
    await tester.pump();
    oldFocus();
    await tester.pump();
    expect(library().focusedId, 'app-1');
    library().onOpenFolder!('Alpha');
    await tester.pump();
    oldFocus();
    await tester.pump();
    expect(library().focusedId, 'app-1');
    expect(harness.adapter.launchCount, 0);

    // A still launches the restored selection, then a fresh focus event
    // can deliberately select and launch the other shared game.
    harness.gamepad.emit(GamepadButton.a);
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 600)),
    );
    await tester.pump();
    expect(harness.adapter.launched.single.value, endsWith('Game 01.exe'));
    _accessFocus(tester, const ValueKey('tile-app-4'), 'Game 04')();
    await tester.pump();
    expect(library().focusedId, 'app-4');
    harness.gamepad.emit(GamepadButton.a);
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    expect(harness.adapter.launchCount, 2);
    expect(harness.adapter.launched.last.value, endsWith('Game 04.exe'));
  });

  testWidgets('a 14-game folder pages with the D-pad: every game reachable '
      'and focus never lands on a hidden tile', (tester) async {
    _setView(tester);
    final harness = await _libraryOnly(tester, 14);
    await pumpHomeDeck(tester, harness);
    await _openNativeFolder(tester);

    // Page 1: games 1-9 only.
    expect(find.byKey(const ValueKey('tile-app-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('tile-app-9')), findsOneWidget);
    expect(find.byKey(const ValueKey('tile-app-10')), findsNothing);
    expect(_pageLabel(tester, 'folder'), 'Page 1 of 2  ·  1–9 of 14 games');

    // Down three rows from game 1 walks off page 1 onto game 10.
    for (var i = 0; i < 3; i++) {
      await sendArrow(tester, LogicalKeyboardKey.arrowDown);
    }
    expect(find.byKey(const ValueKey('tile-app-10')), findsOneWidget);
    expect(find.byKey(const ValueKey('tile-app-14')), findsOneWidget);
    expect(find.byKey(const ValueKey('tile-app-1')), findsNothing);
    expect(focusOn(tester, const ValueKey('tile-app-10')), isTrue);
    expect(_pageLabel(tester, 'folder'), 'Page 2 of 2  ·  10–14 of 14 games');

    // A launches the visible, focused game — not a page-1 tile.
    harness.gamepad.emit(GamepadButton.a);
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    expect(harness.adapter.launched, hasLength(1));
    expect(harness.adapter.launched.single.value, endsWith('Game 10.exe'));

    // Up returns to page 1.
    await sendArrow(tester, LogicalKeyboardKey.arrowUp);
    expect(find.byKey(const ValueKey('tile-app-7')), findsOneWidget);
    expect(focusOn(tester, const ValueKey('tile-app-7')), isTrue);
    expect(find.byKey(const ValueKey('tile-app-10')), findsNothing);
  });

  testWidgets('page chevrons page the folder and keep the row/column', (
    tester,
  ) async {
    _setView(tester);
    final harness = await _libraryOnly(tester, 14);
    await pumpHomeDeck(tester, harness);
    await _openNativeFolder(tester);

    await tester.tap(find.byKey(const ValueKey('tile-app-5')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('folder-page-next')));
    await tester.pump();
    // Index 4 → index 13 (game 14) on page 2.
    expect(focusOn(tester, const ValueKey('tile-app-14')), isTrue);
    expect(_pageLabel(tester, 'folder'), startsWith('Page 2 of 2'));

    await tester.tap(find.byKey(const Key('folder-page-prev')));
    await tester.pump();
    expect(focusOn(tester, const ValueKey('tile-app-5')), isTrue);
    expect(_pageLabel(tester, 'folder'), startsWith('Page 1 of 2'));
  });

  testWidgets('a folder that fits one page shows no page indicator', (
    tester,
  ) async {
    _setView(tester);
    final harness = await _libraryOnly(tester, 9);
    await pumpHomeDeck(tester, harness);
    await _openNativeFolder(tester);

    expect(find.byKey(const ValueKey('tile-app-9')), findsOneWidget);
    expect(find.byKey(const Key('folder-page-indicator')), findsNothing);
  });

  testWidgets('Library root pages past 14 folders and reaches Add', (
    tester,
  ) async {
    _setView(tester);
    final harness = await createHarnessForWidgets(tester);
    final consoles = ConsoleSystem.values
        .where((c) => c != ConsoleSystem.other)
        .take(16)
        .toList();
    await tester.runAsync(() async {
      for (final console in consoles) {
        await harness.controller.addRecord(
          displayName: 'Rom ${console.name}',
          target: windowsTarget(
            p.join(harness.directory.path, 'rom-${console.name}.exe'),
          ),
          kind: TileKind.emulated,
          console: console,
        );
      }
    });
    await pumpHomeDeck(tester, harness);
    await tester.tap(find.byKey(const Key('tab-allApps')));
    await tester.pump();

    // 16 folders + Add = 17 cells; page 1 holds 15 folders.
    expect(find.byType(FolderTile), findsNWidgets(15));
    expect(find.byKey(const ValueKey('tile-add')), findsNothing);
    expect(_pageLabel(tester, 'library'), 'Page 1 of 2  ·  1–15 of 17 folders');

    for (var i = 0; i < 3; i++) {
      await sendArrow(tester, LogicalKeyboardKey.arrowDown);
    }
    expect(find.byType(FolderTile), findsOneWidget);
    expect(find.byKey(const ValueKey('tile-add')), findsOneWidget);
    expect(
      _pageLabel(tester, 'library'),
      'Page 2 of 2  ·  16–17 of 17 folders',
    );

    harness.gamepad.emit(GamepadButton.a);
    await tester.pump();
    expect(find.byKey(const Key('folder-interior')), findsOneWidget);
  });
}
