import 'dart:async';
import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/gamepad.dart';
import 'package:homedeck/core/models/app_platform.dart';
import 'package:homedeck/core/models/game_source.dart';
import 'package:homedeck/core/models/launch_target.dart';
import 'package:homedeck/core/preferences_repository.dart';
import 'package:homedeck/platform/platform_adapter.dart';
import 'package:homedeck/platform/windows_native_bridge.dart';
import 'package:homedeck/ui/app_tile.dart';
import 'package:homedeck/ui/home_screen.dart';
import 'package:homedeck/ui/library_rescanning_chrome.dart';
import 'package:homedeck/ui/menu_chrome.dart';
import 'package:homedeck/ui/now_playing_tile.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../helpers/fake_platform_adapter.dart';
import '../helpers/test_harness.dart';

void main() {
  testWidgets('1280x800 shows paged Home, featured tile, dock, and chrome', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = await createHarnessForWidgets(tester);
    await pumpHomeDeck(tester, harness);

    // Zero pins: empty chrome + CTA (not a silent empty-slot grid).
    expect(find.byKey(const Key('home-empty')), findsOneWidget);
    expect(find.byKey(const Key('home-empty-copy')), findsOneWidget);
    expect(find.byKey(const Key('home-empty-cta')), findsOneWidget);
    expect(find.text('No games pinned yet'), findsOneWidget);
    expect(find.text('Open Library'), findsOneWidget);
    expect(find.byType(EmptySlot), findsNothing);
    expect(find.byKey(const Key('now-playing-tile')), findsNothing);
    expect(find.byKey(const Key('home-peek-next')), findsNothing);
    expect(find.byKey(const ValueKey('page-dot-0')), findsNothing);
    expect(find.text('Arcade Cabinet'), findsNothing);
    expect(find.byType(TabDock), findsOneWidget);
    expect(find.byType(ProfileCluster), findsOneWidget);
    expect(find.byType(TitlePill), findsOneWidget);
    expect(find.byType(StatusCluster), findsOneWidget);
    expect(find.byType(CornerHints), findsOneWidget);
    expect(find.byKey(const Key('tab-home')), findsOneWidget);
    expect(find.byKey(const Key('tab-allApps')), findsOneWidget);
    expect(find.byKey(const Key('dock-home')), findsOneWidget);
    expect(find.byKey(const Key('library-folders')), findsNothing);
    expect(find.byKey(const Key('library-mode-console')), findsNothing);
    expect(find.text('100%'), findsOneWidget);
    expect(find.text('(A) Select'), findsOneWidget);
    expect(find.text('(+) Menu'), findsOneWidget);
  });

  testWidgets('zero-pin Home CTA opens Library dock tab', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = await createHarnessForWidgets(tester);
    await pumpHomeDeck(tester, harness);

    expect(find.byKey(const Key('home-empty')), findsOneWidget);
    expect(find.byKey(const Key('dock-home')), findsOneWidget);
    expect(find.byKey(const Key('library-folders')), findsNothing);

    await tester.tap(find.byKey(const Key('home-empty-cta')));
    await tester.pump();

    expect(find.byKey(const Key('dock-allApps')), findsOneWidget);
    expect(find.byKey(const Key('home-empty')), findsNothing);
    expect(find.byKey(const Key('library-folders')), findsNothing);
    expect(find.byKey(const Key('library-empty')), findsOneWidget);
    expect(find.byKey(const Key('library-empty-copy')), findsOneWidget);
    expect(find.byKey(const Key('library-empty-cta')), findsOneWidget);
    expect(find.byKey(const Key('library-empty-rescan')), findsOneWidget);
    expect(find.text('No games in Library yet'), findsOneWidget);
    expect(find.text('Add game'), findsOneWidget);
  });

  testWidgets('zero-record Library CTA opens Add game sheet', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = await createHarnessForWidgets(tester);
    await pumpHomeDeck(tester, harness);

    await tester.tap(find.byKey(const Key('home-empty-cta')));
    await tester.pump();
    expect(find.byKey(const Key('library-empty')), findsOneWidget);

    await tester.tap(find.byKey(const Key('library-empty-cta')));
    await tester.pump();
    expect(find.byKey(const Key('add-tile-sheet')), findsOneWidget);
  });

  testWidgets('library record hides empty Library chrome', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness, count: 1);
    await pumpHomeDeck(tester, harness);

    await tester.tap(find.byKey(const Key('tab-allApps')));
    await tester.pump();

    expect(find.byKey(const Key('library-empty')), findsNothing);
    expect(find.byKey(const Key('library-folders')), findsOneWidget);
    // Sample apps pin to Home — first-pin guidance must stay hidden.
    expect(find.byKey(const Key('library-pin-home')), findsNothing);
  });

  testWidgets(
    'Library records + zero Home pins show first-pin guidance',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final harness = await createHarnessForWidgets(tester);
      await tester.runAsync(() async {
        await harness.controller.addRecord(
          displayName: 'Shelf only',
          target: windowsTarget(
            p.join(harness.directory.path, 'Shelf only.exe'),
          ),
        );
      });
      await pumpHomeDeck(tester, harness);

      expect(find.byKey(const Key('home-empty')), findsOneWidget);
      await tester.tap(find.byKey(const Key('tab-allApps')));
      await tester.pump();

      expect(find.byKey(const Key('library-empty')), findsNothing);
      expect(find.byKey(const Key('library-folders')), findsOneWidget);
      expect(find.byKey(const Key('library-pin-home')), findsOneWidget);
      expect(find.byKey(const Key('library-pin-home-copy')), findsOneWidget);
      expect(find.byKey(const Key('library-pin-home-cta')), findsOneWidget);
      expect(find.text('No games on Home yet'), findsOneWidget);
      expect(find.text('Add to Home'), findsWidgets);
    },
  );

  testWidgets(
    'first-pin CTA pins focused Library record and hides guidance',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final harness = await createHarnessForWidgets(tester);
      await tester.runAsync(() async {
        await harness.controller.addRecord(
          displayName: 'Shelf only',
          target: windowsTarget(
            p.join(harness.directory.path, 'Shelf only.exe'),
          ),
        );
      });
      await pumpHomeDeck(tester, harness);

      await tester.tap(find.byKey(const Key('tab-allApps')));
      await tester.pump();
      expect(find.byKey(const Key('library-pin-home')), findsOneWidget);

      await tester.tap(find.byKey(const Key('folder-native')));
      await tester.pump();
      expect(find.byKey(const Key('folder-interior')), findsOneWidget);
      expect(find.byKey(const Key('library-pin-home')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('tile-app-1')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('library-pin-home-cta')));
      await tester.pump();
      // First pin mounts HomePagedView — settle focus frames (M56-core).
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(harness.controller.isOnHome('app-1'), isTrue);
      expect(find.byKey(const Key('library-pin-home')), findsNothing);
      expect(find.byKey(const Key('library-folders')), findsNothing);
      expect(find.byKey(const Key('home-empty')), findsNothing);
      expect(find.byKey(const Key('now-playing-tile')), findsOneWidget);
      expect(find.byKey(const ValueKey('tile-app-1')), findsOneWidget);
      expect(focusOn(tester, const ValueKey('tile-app-1')), isTrue);
    },
  );

  testWidgets(
    'first-pin CTA from Library root pins without opening a folder',
    (tester) async {
      // Ally: Library records + zero Home pins → invoke library-pin-home-cta
      // while folder (not game) is focused. Must pin without force-pin.
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final harness = await createHarnessForWidgets(tester);
      await tester.runAsync(() async {
        await harness.controller.addRecord(
          displayName: 'Shelf only',
          target: windowsTarget(
            p.join(harness.directory.path, 'Shelf only.exe'),
          ),
        );
      });
      await pumpHomeDeck(tester, harness);

      await tester.tap(find.byKey(const Key('tab-allApps')));
      await tester.pump();
      expect(find.byKey(const Key('library-pin-home')), findsOneWidget);
      expect(find.byKey(const Key('folder-interior')), findsNothing);
      expect(harness.controller.isOnHome('app-1'), isFalse);

      await tester.tap(find.byKey(const Key('library-pin-home-cta')));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(harness.controller.isOnHome('app-1'), isTrue);
      expect(find.byKey(const Key('library-pin-home')), findsNothing);
      // M56-core: land on Home with the new tile visible (0→1 success).
      expect(find.byKey(const Key('library-folders')), findsNothing);
      expect(find.byKey(const Key('home-empty')), findsNothing);
      expect(find.byKey(const Key('now-playing-tile')), findsOneWidget);
      expect(find.byKey(const ValueKey('tile-app-1')), findsOneWidget);
    },
  );

  testWidgets(
    'bare H from Library root folder focus pins without force-pin',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final harness = await createHarnessForWidgets(tester);
      await tester.runAsync(() async {
        await harness.controller.addRecord(
          displayName: 'Shelf only',
          target: windowsTarget(
            p.join(harness.directory.path, 'Shelf only.exe'),
          ),
        );
      });
      await pumpHomeDeck(tester, harness);

      await tester.tap(find.byKey(const Key('tab-allApps')));
      await tester.pump();
      expect(find.byKey(const Key('library-pin-home')), findsOneWidget);
      expect(harness.controller.isOnHome('app-1'), isFalse);

      await tester.sendKeyEvent(LogicalKeyboardKey.keyH);
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(harness.controller.isOnHome('app-1'), isTrue);
      expect(find.byKey(const Key('library-pin-home')), findsNothing);
      expect(find.byKey(const Key('library-folders')), findsNothing);
      expect(find.byKey(const Key('home-empty')), findsNothing);
      expect(find.byKey(const ValueKey('tile-app-1')), findsOneWidget);
    },
  );

  testWidgets('pinned Home hides empty chrome', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness, count: 1);
    await pumpHomeDeck(tester, harness);

    expect(find.byKey(const Key('home-empty')), findsNothing);
    expect(find.byKey(const Key('now-playing-tile')), findsOneWidget);
    expect(find.byKey(const ValueKey('tile-app-1')), findsOneWidget);
    expect(find.byType(EmptySlot), findsWidgets);
  });

  testWidgets('demo seed fills Home pins and Library folders', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = await createHarnessForWidgets(tester, seedDemo: true);
    await pumpHomeDeck(tester, harness);

    expect(find.byKey(const ValueKey('tile-app-1')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('tile-app-1')));
    await tester.pump();
    // Home title pill shows page dots (not focused-item name).
    expect(
      find.descendant(
        of: find.byKey(const Key('title-pill')),
        matching: find.byKey(const ValueKey('page-dot-0')),
      ),
      findsOneWidget,
    );
    expect(find.byType(EmptySlot), findsWidgets);
    expect(harness.controller.apps, hasLength(24));
    expect(harness.controller.home.contains('app-24'), isTrue);
    expect(harness.controller.home.contains('app-4'), isFalse);
    expect(find.byKey(const Key('library-folders')), findsNothing);
    expect(find.byKey(const Key('library-mode-console')), findsNothing);
    await tester.tap(find.byKey(const Key('tab-allApps')));
    await tester.pump();
    expect(find.byKey(const Key('dock-allApps')), findsOneWidget);
    expect(find.byKey(const Key('now-playing-tile')), findsNothing);
    expect(find.byKey(const Key('library-folders')), findsOneWidget);
    expect(find.text('SNES'), findsOneWidget);
    expect(find.text('Nintendo 64'), findsOneWidget);
    await tester.tap(find.byKey(const Key('library-mode-store')));
    await tester.pump();
    expect(find.text('Steam'), findsOneWidget);
    harness.gamepad.emit(GamepadButton.x);
    await tester.pump();
    expect(find.text('SNES'), findsOneWidget);
  });

  testWidgets('arrow keys page past the edge onto a visible tile', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness, count: 25);
    await pumpHomeDeck(tester, harness);

    expect(find.byKey(const ValueKey('page-dot-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('page-dot-1')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('tile-app-1')));
    await tester.pump();
    for (var i = 0; i < 4; i++) {
      await sendArrow(tester, LogicalKeyboardKey.arrowRight);
    }
    expect(focusOn(tester, const ValueKey('tile-app-5')), isTrue);

    await sendArrow(tester, LogicalKeyboardKey.arrowRight);
    expect(focusOn(tester, const ValueKey('tile-app-16')), isTrue);
    expect(find.byKey(const ValueKey('tile-app-16')), findsOneWidget);
    expect(find.byKey(const Key('home-peek-prev')), findsOneWidget);
  });

  testWidgets('gamepad D-pad, A, B, LB/RB drive the same intents', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness, count: 3);
    await pumpHomeDeck(tester, harness);

    await tester.tap(find.byKey(const ValueKey('tile-app-1')));
    await tester.pump();
    harness.gamepad.emit(GamepadButton.dpadRight);
    await tester.pump();
    expect(focusOn(tester, const ValueKey('tile-app-2')), isTrue);

    harness.gamepad.emit(GamepadButton.rb);
    await tester.pump();
    expect(find.byKey(const Key('games-tab')), findsOneWidget);
    expect(find.byKey(const Key('games-empty')), findsOneWidget);
    expect(find.text('No games yet'), findsOneWidget);
    expect(find.text('Placeholder in milestone 1'), findsNothing);

    harness.gamepad.emit(GamepadButton.lb);
    await tester.pump();
    expect(find.byKey(const ValueKey('tile-app-2')), findsOneWidget);

    harness.gamepad.emit(GamepadButton.start);
    await tester.pump();
    expect(find.text('Settings'), findsOneWidget);

    harness.gamepad.emit(GamepadButton.b);
    await tester.pump();
    expect(find.text('Settings'), findsNothing);
  });

  testWidgets('title pill is centered on the 1280x800 midpoint', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = await createHarnessForWidgets(tester, seedDemo: true);
    await pumpHomeDeck(tester, harness);

    final screen = tester.getSize(find.byType(MaterialApp));
    final pill = tester.getRect(find.byKey(const Key('title-pill')));
    expect(screen.width, 1280);
    expect((pill.center.dx - screen.width / 2).abs(), lessThan(1.0));
  });

  testWidgets('add sheet supports native URI and emulated ROM', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = await createHarnessForWidgets(tester);
    harness.adapter.fileQueue.addAll([
      r'C:\Emulators\RetroArch.exe',
      r'C:\Roms\Star Pilot.z64',
    ]);
    await pumpHomeDeck(tester, harness);

    // Menu → Add game opens the full sheet (Windows A / empty-slot one-shot
    // goes straight to the native Open dialog for Ally Phase2).
    harness.gamepad.emit(GamepadButton.start);
    await tester.pump();
    await tester.tap(find.byKey(const Key('menu-add-game')));
    await tester.pump();
    expect(find.byKey(const Key('add-tile-sheet')), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('add-uri-field')),
      'steam://rungameid/440',
    );
    await tester.enterText(find.byKey(const Key('add-name-field')), 'Portal');
    await tester.pump();
    expect(
      tester.widget<FilledButton>(find.byKey(const Key('add-save'))).onPressed,
      isNotNull,
    );
    await tester.tap(find.byKey(const Key('add-save')));
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 80)),
    );
    await tester.pump();
    expect(harness.controller.apps, hasLength(1));
    expect(harness.controller.apps.single.kind.name, 'native');
    expect(
      harness.controller.apps.single.targets.values.single.value,
      'steam://rungameid/440',
    );
    expect(find.byKey(const Key('add-tile-sheet')), findsNothing);

    harness.gamepad.emit(GamepadButton.start);
    await tester.pump();
    await tester.tap(find.byKey(const Key('menu-add-game')));
    await tester.pump();
    expect(find.byKey(const Key('add-tile-sheet')), findsOneWidget);
    await tester.tap(find.byKey(const Key('add-kind-emulated')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('add-pick-emulator')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('add-pick-rom')));
    await tester.pump();
    await tester.enterText(find.byKey(const Key('add-name-field')), 'Star ROM');
    await tester.pump();
    await tester.tap(find.byKey(const Key('add-save')));
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 80)),
    );
    await tester.pump();
    expect(harness.controller.apps, hasLength(2));
    expect(harness.controller.apps.last.kind.name, 'emulated');
    expect(
      harness.controller.apps.last.targets.values.single.romPath,
      contains('Star Pilot.z64'),
    );
  });

  testWidgets('unpinning from Home keeps the game in Library', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness, count: 1);
    await pumpHomeDeck(tester, harness);

    expect(find.byKey(const ValueKey('tile-app-1')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('tile-app-1')));
    await tester.pump();
    harness.gamepad.emit(GamepadButton.start);
    await tester.pump();
    expect(find.byKey(const Key('tile-menu')), findsOneWidget);
    await tester.tap(find.byKey(const Key('menu-remove-from-home')));
    await tester.pump();
    expect(find.byKey(const ValueKey('tile-app-1')), findsNothing);
    expect(harness.controller.apps, hasLength(1));
    expect(
      harness.controller.isOnHome(harness.controller.apps.first.id),
      isFalse,
    );

    await tester.tap(find.byKey(const Key('tab-allApps')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('folder-native')));
    await tester.pump();
    expect(find.byKey(const ValueKey('tile-app-1')), findsOneWidget);
    expect(find.byKey(const Key('folder-interior')), findsOneWidget);
  });

  testWidgets('Library menu pins a game onto an empty Home slot', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = await createHarnessForWidgets(tester);
    await tester.runAsync(() async {
      await harness.controller.addRecord(
        displayName: 'Shelf only',
        target: windowsTarget(p.join(harness.directory.path, 'Shelf only.exe')),
      );
    });
    await pumpHomeDeck(tester, harness);

    expect(find.byKey(const ValueKey('tile-app-1')), findsNothing);
    expect(find.byKey(const Key('home-empty')), findsOneWidget);
    expect(find.byType(EmptySlot), findsNothing);
    await tester.tap(find.byKey(const Key('tab-allApps')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('folder-native')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('tile-app-1')));
    await tester.pump();
    harness.gamepad.emit(GamepadButton.start);
    await tester.pump();
    expect(find.byKey(const Key('menu-add-to-home')), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('menu-add-to-home')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('menu-add-to-home')));
    await tester.pump();
    // M56-core: menu Add to Home lands on Home with the new tile focused.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(harness.controller.isOnHome('app-1'), isTrue);
    expect(find.byKey(const Key('tile-menu')), findsNothing);
    expect(find.byKey(const Key('library-folders')), findsNothing);
    expect(find.byKey(const Key('home-empty')), findsNothing);
    expect(find.byKey(const ValueKey('tile-app-1')), findsOneWidget);
    expect(find.byType(EmptySlot), findsNWidgets(14));
    expect(focusOn(tester, const ValueKey('tile-app-1')), isTrue);
  });

  testWidgets(
    'Library + menu shows Steam/Start/ROM + storefront scan rows; Home does not',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final harness = await createHarnessForWidgets(tester);
      await pumpHomeDeck(tester, harness);

      harness.gamepad.emit(GamepadButton.start);
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsOneWidget);
      expect(find.text('Customize Home'), findsOneWidget);
      expect(find.byKey(const Key('menu-reorder')), findsOneWidget);
      expect(find.byKey(const Key('menu-refresh-home')), findsOneWidget);
      expect(find.text('Refresh Home'), findsOneWidget);
      expect(find.byKey(const Key('menu-widgets')), findsOneWidget);
      expect(find.text('Widgets'), findsOneWidget);
      expect(find.byKey(const Key('menu-new-page')), findsOneWidget);
      expect(find.byKey(const Key('menu-add-console')), findsNothing);
      expect(find.byKey(const Key('menu-rescan-all')), findsNothing);
      expect(find.byKey(const Key('menu-scan-steam')), findsNothing);
      expect(find.byKey(const Key('menu-scan-start-menu')), findsNothing);
      expect(find.byKey(const Key('menu-scan-roms')), findsNothing);
      expect(find.byKey(const Key('menu-scan-epic')), findsNothing);
      expect(find.byKey(const Key('menu-scan-gog')), findsNothing);
      expect(find.byKey(const Key('menu-scan-ubisoft')), findsNothing);
      expect(find.byKey(const Key('menu-scan-ea')), findsNothing);
      expect(find.byKey(const Key('menu-scan-battlenet')), findsNothing);
      expect(find.byKey(const Key('menu-scan-xbox')), findsNothing);
      harness.gamepad.emit(GamepadButton.b);
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsNothing);

      await tester.tap(find.byKey(const Key('tab-allApps')));
      await tester.pump();
      harness.gamepad.emit(GamepadButton.start);
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsOneWidget);
      expect(find.text('Customize Home'), findsNothing);
      expect(find.text('Customize Platforms'), findsOneWidget);
      expect(find.byKey(const Key('menu-reorder')), findsNothing);
      expect(find.byKey(const Key('menu-refresh-home')), findsNothing);
      expect(find.byKey(const Key('menu-widgets')), findsNothing);
      expect(find.byKey(const Key('menu-new-page')), findsNothing);
      expect(find.byKey(const Key('menu-add-console')), findsOneWidget);
      expect(find.text('Add Console'), findsOneWidget);
      expect(find.byKey(const Key('menu-rescan-all')), findsOneWidget);
      // Empty Library chrome also labels its secondary CTA "Rescan all".
      expect(find.text('Rescan all'), findsNWidgets(2));
      expect(find.byKey(const Key('library-empty-rescan')), findsOneWidget);
      expect(find.byKey(const Key('menu-scan-steam')), findsOneWidget);
      expect(find.byKey(const Key('menu-scan-start-menu')), findsOneWidget);
      expect(find.byKey(const Key('menu-scan-roms')), findsOneWidget);
      expect(find.byKey(const Key('menu-scan-epic')), findsOneWidget);
      expect(find.byKey(const Key('menu-scan-gog')), findsOneWidget);
      expect(find.byKey(const Key('menu-scan-ubisoft')), findsOneWidget);
      expect(find.byKey(const Key('menu-scan-ea')), findsOneWidget);
      expect(find.byKey(const Key('menu-scan-battlenet')), findsOneWidget);
      expect(find.byKey(const Key('menu-scan-xbox')), findsOneWidget);
      expect(find.text('Rescan Steam'), findsOneWidget);
      expect(find.text('Rescan Start Menu'), findsOneWidget);
      expect(find.text('Rescan ROM folder'), findsOneWidget);
      expect(find.text('Rescan Epic Games'), findsOneWidget);
      expect(find.text('Rescan GOG'), findsOneWidget);
      expect(find.text('Rescan Ubisoft Connect'), findsOneWidget);
      expect(find.text('Rescan EA App'), findsOneWidget);
      expect(find.text('Rescan Battle.net'), findsOneWidget);
      expect(find.text('Rescan Xbox / Microsoft Store'), findsOneWidget);
    },
  );

  testWidgets('menu-open-hit Semantics opens TileMenu (Ally UIA path)', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = await createHarnessForWidgets(tester);
    await pumpHomeDeck(tester, harness);

    expect(find.byKey(const Key('menu-open-hit')), findsOneWidget);
    expect(find.byKey(const Key('tile-menu')), findsNothing);
    expect(find.text('(+) Menu'), findsOneWidget);

    await tester.tap(find.byKey(const Key('menu-open-hit')));
    await tester.pump();
    expect(find.byKey(const Key('tile-menu')), findsOneWidget);
    expect(find.text('Customize Home'), findsOneWidget);
    expect(find.byKey(const Key('menu-reorder')), findsOneWidget);
    expect(find.byKey(const Key('menu-scan-steam')), findsNothing);
  });

  testWidgets('OpenMenuIntent (=) opens TileMenu', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = await createHarnessForWidgets(tester);
    await pumpHomeDeck(tester, harness);

    await tester.sendKeyEvent(LogicalKeyboardKey.equal);
    await tester.pump();
    expect(find.byKey(const Key('tile-menu')), findsOneWidget);
    expect(find.text('Customize Home'), findsOneWidget);
  });

  testWidgets('Home + menu Refresh Home jumps to page 0 and clears move mode', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = await createHarnessForWidgets(tester, seedDemo: true);
    await pumpHomeDeck(tester, harness);

    expect(find.byKey(const Key('now-playing-tile')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('page-dot-1')));
    await tester.pump();
    expect(find.byKey(const Key('now-playing-tile')), findsNothing);

    harness.gamepad.emit(GamepadButton.start);
    await tester.pump();
    expect(find.byKey(const Key('menu-refresh-home')), findsOneWidget);
    await tester.tap(find.byKey(const Key('menu-reorder')));
    await tester.pump();
    // M79: Reorder home opens Home edit mode; Start does nothing there and
    // B (Done) leaves it.
    expect(find.byKey(const Key('home-edit-banner')), findsOneWidget);
    expect(find.byKey(const Key('now-playing-tile')), findsNothing);
    harness.gamepad.emit(GamepadButton.start);
    await tester.pump();
    expect(find.byKey(const Key('tile-menu')), findsNothing);
    harness.gamepad.emit(GamepadButton.b);
    await tester.pump();
    expect(find.byKey(const Key('home-edit-banner')), findsNothing);

    harness.gamepad.emit(GamepadButton.start);
    await tester.pump();
    expect(find.byKey(const Key('menu-refresh-home')), findsOneWidget);
    await tester.tap(find.byKey(const Key('menu-refresh-home')));
    await tester.pump();

    expect(find.byKey(const Key('tile-menu')), findsNothing);
    expect(find.byKey(const Key('move-mode-hint')), findsNothing);
    expect(find.byKey(const Key('now-playing-tile')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('title-pill')),
        matching: find.byKey(const ValueKey('page-dot-0')),
      ),
      findsOneWidget,
    );
  });

  testWidgets('Library + menu has no Refresh Home row', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = await createHarnessForWidgets(tester);
    await pumpHomeDeck(tester, harness);

    await tester.tap(find.byKey(const Key('tab-allApps')));
    await tester.pump();
    harness.gamepad.emit(GamepadButton.start);
    await tester.pump();
    expect(find.byKey(const Key('tile-menu')), findsOneWidget);
    expect(find.byKey(const Key('menu-refresh-home')), findsNothing);
    expect(find.text('Refresh Home'), findsNothing);
  });

  testWidgets('Home + menu Widgets row opens widgets panel', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = await createHarnessForWidgets(tester);
    await pumpHomeDeck(tester, harness);

    harness.gamepad.emit(GamepadButton.start);
    await tester.pump();
    expect(find.byKey(const Key('tile-menu')), findsOneWidget);
    expect(find.byKey(const Key('menu-widgets')), findsOneWidget);
    expect(find.text('Widgets'), findsOneWidget);

    await tester.tap(find.byKey(const Key('menu-widgets')));
    await tester.pump();
    expect(find.byKey(const Key('tile-menu')), findsNothing);
    expect(find.byKey(const Key('widgets-panel')), findsOneWidget);
    expect(find.byKey(const Key('widgets-now-playing')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('widgets-panel')),
        matching: find.text('Now playing'),
      ),
      findsOneWidget,
    );
    expect(find.byKey(const Key('widgets-empty')), findsNothing);
    expect(find.text('No widgets yet'), findsNothing);
    expect(find.byKey(const Key('widgets-close')), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.byKey(const Key('widgets-panel')), findsNothing);
  });

  testWidgets('Widgets Now playing focuses featured tile on page 0', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = await createHarnessForWidgets(tester, seedDemo: true);
    await pumpHomeDeck(tester, harness);

    expect(find.byKey(const Key('now-playing-tile')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('page-dot-1')));
    await tester.pump();
    expect(find.byKey(const Key('now-playing-tile')), findsNothing);

    harness.gamepad.emit(GamepadButton.start);
    await tester.pump();
    await tester.tap(find.byKey(const Key('menu-widgets')));
    await tester.pump();
    expect(find.byKey(const Key('widgets-panel')), findsOneWidget);
    expect(find.byKey(const Key('widgets-now-playing')), findsOneWidget);
    expect(find.byKey(const Key('widgets-empty')), findsNothing);

    await tester.tap(find.byKey(const Key('widgets-now-playing')));
    await tester.pump();
    expect(find.byKey(const Key('widgets-panel')), findsNothing);
    expect(find.byKey(const Key('now-playing-tile')), findsOneWidget);
    expect(
      tester
          .widget<NowPlayingTile>(find.byKey(const Key('now-playing-tile')))
          .focused,
      isTrue,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('title-pill')),
        matching: find.byKey(const ValueKey('page-dot-0')),
      ),
      findsOneWidget,
    );
  });

  testWidgets('Library + menu has no Widgets row', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = await createHarnessForWidgets(tester);
    await pumpHomeDeck(tester, harness);

    await tester.tap(find.byKey(const Key('tab-allApps')));
    await tester.pump();
    harness.gamepad.emit(GamepadButton.start);
    await tester.pump();
    expect(find.byKey(const Key('tile-menu')), findsOneWidget);
    expect(find.byKey(const Key('menu-widgets')), findsNothing);
    expect(find.text('Widgets'), findsNothing);
  });

  testWidgets('Home + menu Recents row opens recents drawer', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = await createHarnessForWidgets(tester);
    await pumpHomeDeck(tester, harness);

    harness.gamepad.emit(GamepadButton.start);
    await tester.pump();
    expect(find.byKey(const Key('tile-menu')), findsOneWidget);
    expect(find.byKey(const Key('menu-recents')), findsOneWidget);
    expect(find.text('Recents'), findsOneWidget);

    await tester.tap(find.byKey(const Key('menu-recents')));
    await tester.pump();
    expect(find.byKey(const Key('tile-menu')), findsNothing);
    expect(find.byKey(const Key('recents-drawer')), findsOneWidget);
    expect(find.byKey(const Key('recents-empty')), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.byKey(const Key('recents-drawer')), findsNothing);
  });

  testWidgets('Library + menu Recents row opens recents drawer', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = await createHarnessForWidgets(tester);
    await pumpHomeDeck(tester, harness);

    await tester.tap(find.byKey(const Key('tab-allApps')));
    await tester.pump();
    harness.gamepad.emit(GamepadButton.start);
    await tester.pump();
    expect(find.byKey(const Key('tile-menu')), findsOneWidget);
    expect(find.byKey(const Key('menu-recents')), findsOneWidget);

    await tester.tap(find.byKey(const Key('menu-recents')));
    await tester.pump();
    expect(find.byKey(const Key('tile-menu')), findsNothing);
    expect(find.byKey(const Key('recents-drawer')), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.byKey(const Key('recents-drawer')), findsNothing);
  });

  testWidgets(
    'Library + menu titled Customize Platforms; Home stays Customize Home',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final harness = await createHarnessForWidgets(tester);
      await pumpHomeDeck(tester, harness);

      harness.gamepad.emit(GamepadButton.start);
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsOneWidget);
      expect(find.text('Customize Home'), findsOneWidget);
      expect(find.text('Customize Platforms'), findsNothing);
      harness.gamepad.emit(GamepadButton.b);
      await tester.pump();

      await tester.tap(find.byKey(const Key('tab-allApps')));
      await tester.pump();
      harness.gamepad.emit(GamepadButton.start);
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsOneWidget);
      expect(find.text('Customize Platforms'), findsOneWidget);
      expect(find.text('Customize Home'), findsNothing);
      expect(find.byKey(const Key('menu-manage-library')), findsOneWidget);
    },
  );

  testWidgets('Library + menu Manage Library opens Settings; Home has no row', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = await createHarnessForWidgets(tester);
    await pumpHomeDeck(tester, harness);

    harness.gamepad.emit(GamepadButton.start);
    await tester.pump();
    expect(find.byKey(const Key('tile-menu')), findsOneWidget);
    expect(find.byKey(const Key('menu-manage-library')), findsNothing);
    expect(find.text('Manage Library'), findsNothing);
    harness.gamepad.emit(GamepadButton.b);
    await tester.pump();

    await tester.tap(find.byKey(const Key('tab-allApps')));
    await tester.pump();
    harness.gamepad.emit(GamepadButton.start);
    await tester.pump();
    expect(find.byKey(const Key('tile-menu')), findsOneWidget);
    expect(find.byKey(const Key('menu-manage-library')), findsOneWidget);
    expect(find.text('Manage Library'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('menu-manage-library')));
    await tester.tap(find.byKey(const Key('menu-manage-library')));
    await tester.pump();
    expect(find.byKey(const Key('tile-menu')), findsNothing);
    expect(find.byKey(const Key('settings-music-enabled')), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.byKey(const Key('settings-music-enabled')), findsNothing);
  });

  testWidgets(
    'Library + menu Rescan all closes menu and runs; Home omits',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final harness = await createHarnessForWidgets(tester);
      await pumpHomeDeck(tester, harness);

      harness.gamepad.emit(GamepadButton.start);
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsOneWidget);
      expect(find.byKey(const Key('menu-rescan-all')), findsNothing);
      expect(find.text('Rescan all'), findsNothing);
      harness.gamepad.emit(GamepadButton.b);
      await tester.pump();

      await tester.tap(find.byKey(const Key('tab-allApps')));
      await tester.pump();
      harness.gamepad.emit(GamepadButton.start);
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsOneWidget);
      expect(find.byKey(const Key('menu-rescan-all')), findsOneWidget);
      // Empty Library chrome also labels its secondary CTA "Rescan all".
      expect(find.text('Rescan all'), findsNWidgets(2));
      expect(find.byKey(const Key('library-empty-rescan')), findsOneWidget);
      expect(find.byKey(const Key('menu-scan-steam')), findsOneWidget);

      await tester.ensureVisible(find.byKey(const Key('menu-rescan-all')));
      await tester.tap(find.byKey(const Key('menu-rescan-all')));
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsNothing);
      // Callback fired (menu closed); flush M58/M59 min-busy timer (fake_async).
      // Do not pumpAndSettle — CircularProgressIndicator never settles.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 2600));
    },
  );

  testWidgets(
    'Empty Library Rescan all focuses first pinnable game (M57-core)',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final harness = await createHarnessForWidgets(
        tester,
        adapter: FakePlatformAdapter(
          discoverResult: [
            DiscoveredApp(
              displayName: 'Portal',
              target: const LaunchTarget(
                platform: AppPlatform.windows,
                kind: LaunchTargetKind.windowsUri,
                value: 'steam://rungameid/400',
              ),
            ),
          ],
        ),
      );
      await pumpHomeDeck(tester, harness);

      await tester.tap(find.byKey(const Key('home-empty-cta')));
      await tester.pump();
      expect(find.byKey(const Key('library-empty')), findsOneWidget);
      expect(find.byKey(const Key('library-empty-rescan')), findsOneWidget);

      await tester.tap(find.byKey(const Key('library-empty-rescan')));
      await tester.pump();
      await tester.pump(); // second endOfFrame before discovery
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 40));
      });
      await tester.pump();
      // Advance fake_async past M59 FIX6 ~2500ms minimum busy hold.
      await tester.pump(const Duration(milliseconds: 2600));
      await tester.pump();

      expect(harness.controller.apps, hasLength(1));
      expect(find.byKey(const Key('library-empty')), findsNothing);
      // Opened Native folder with the imported game focused — not folder-only.
      expect(find.byKey(const Key('folder-interior')), findsOneWidget);
      expect(find.byKey(const ValueKey('tile-app-1')), findsOneWidget);
      expect(focusOn(tester, const ValueKey('tile-app-1')), isTrue);
      expect(find.byKey(const Key('library-pin-home')), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.keyH);
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(harness.controller.isOnHome('app-1'), isTrue);
      expect(find.byKey(const Key('library-pin-home')), findsNothing);
      expect(find.byKey(const Key('home-empty')), findsNothing);
      expect(find.byKey(const ValueKey('tile-app-1')), findsOneWidget);
    },
  );

  testWidgets(
    'menu Rescan all focuses first pinnable game when results land (M57-core)',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final harness = await createHarnessForWidgets(
        tester,
        adapter: FakePlatformAdapter(
          discoverResult: [
            DiscoveredApp(
              displayName: 'Portal',
              target: const LaunchTarget(
                platform: AppPlatform.windows,
                kind: LaunchTargetKind.windowsUri,
                value: 'steam://rungameid/400',
              ),
            ),
          ],
        ),
      );
      await pumpHomeDeck(tester, harness);

      await tester.tap(find.byKey(const Key('tab-allApps')));
      await tester.pump();
      expect(find.byKey(const Key('library-empty')), findsOneWidget);

      harness.gamepad.emit(GamepadButton.start);
      await tester.pump();
      expect(find.byKey(const Key('menu-rescan-all')), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('menu-rescan-all')));
      await tester.tap(find.byKey(const Key('menu-rescan-all')));
      await tester.pump();
      await tester.pump(); // second endOfFrame before discovery
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 40));
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 2600));
      await tester.pump();

      expect(harness.controller.apps, hasLength(1));
      expect(find.byKey(const Key('folder-interior')), findsOneWidget);
      expect(find.byKey(const ValueKey('tile-app-1')), findsOneWidget);
      expect(focusOn(tester, const ValueKey('tile-app-1')), isTrue);
    },
  );

  testWidgets(
    'Empty Library Rescan CTA is visual-only; native peer owns AID (M59 FIX4)',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final harness = await createHarnessForWidgets(tester);
      await pumpHomeDeck(tester, harness);

      await tester.tap(find.byKey(const Key('home-empty-cta')));
      await tester.pump();
      expect(find.byKey(const Key('library-empty')), findsOneWidget);
      expect(find.byKey(const Key('library-empty-rescan')), findsOneWidget);

      // No Material buttons; Flutter Semantics Button must not dual the
      // native library-empty-rescan HWND peer (Ally FIX4 @ 46ac830).
      expect(
        find.descendant(
          of: find.byKey(const Key('library-empty')),
          matching: find.byType(TextButton),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('library-empty')),
          matching: find.byType(FilledButton),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('library-empty')),
          matching: find.byType(ExcludeSemantics),
        ),
        findsWidgets,
      );

      // Key remains tappable for widget tests / pointer; no Semantics
      // InvokePattern labeled Rescan all (native peer owns Ally AID).
      expect(find.bySemanticsLabel('Rescan all'), findsNothing);

      // Add game CTA keeps Semantics Invokable (no native peer dual).
      expect(
        tester.getSemantics(find.byKey(const Key('library-empty-cta'))),
        matchesSemantics(
          label: 'Add game',
          identifier: 'library-empty-cta',
          isButton: true,
          hasTapAction: true,
        ),
      );
    },
  );

  testWidgets(
    'Empty Library Rescan all shows busy chrome then clears (M58-core)',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final gate = Completer<void>();
      final adapter = FakePlatformAdapter(
        discoverGate: gate,
        discoverResult: [
          DiscoveredApp(
            displayName: 'Portal',
            target: const LaunchTarget(
              platform: AppPlatform.windows,
              kind: LaunchTargetKind.windowsUri,
              value: 'steam://rungameid/400',
            ),
          ),
        ],
      );
      final harness = await createHarnessForWidgets(tester, adapter: adapter);
      await pumpHomeDeck(tester, harness);

      await tester.tap(find.byKey(const Key('home-empty-cta')));
      await tester.pump();
      expect(find.byKey(const Key('library-empty')), findsOneWidget);
      expect(find.byKey(const Key('library-empty-rescan')), findsOneWidget);
      expect(find.byKey(const Key('library-rescanning')), findsNothing);

      // Tap Future must complete while discovery is still gated (Ally Invoke
      // must not wait for the full multi-store scan).
      await tester.tap(find.byKey(const Key('library-empty-rescan')));
      expect(gate.isCompleted, isFalse);
      // Busy is set synchronously in the tap handler — one pump shows chrome
      // before post-frame discovery starts.
      await tester.pump();
      expect(find.byKey(const Key('library-rescanning')), findsOneWidget);
      expect(find.byKey(const Key('library-rescanning-copy')), findsOneWidget);
      expect(find.text(kLibraryRescanningCopy), findsOneWidget);
      expect(kLibraryRescanningCopy, 'Rescanning libraries...');
      expect(
        tester.getSemantics(find.byKey(const Key('library-rescanning'))),
        matchesSemantics(
          label: kLibraryRescanningCopy,
          identifier: 'library-rescanning',
          isLiveRegion: true,
        ),
      );
      expect(
        tester.getSemantics(find.byKey(const Key('library-rescanning-copy'))),
        matchesSemantics(
          label: kLibraryRescanningCopy,
          identifier: 'library-rescanning-copy',
        ),
      );
      // Double-fire guard: Rescan CTA / menu row omitted while busy.
      expect(find.byKey(const Key('library-empty-rescan')), findsNothing);
      // Busy chrome is not an Esc-blocking overlay.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.byKey(const Key('library-rescanning')), findsOneWidget);
      // Second frame starts discovery; gate still closed → still busy.
      await tester.pump();
      expect(find.byKey(const Key('library-rescanning')), findsOneWidget);
      expect(gate.isCompleted, isFalse);

      gate.complete();
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 40));
      });
      await tester.pump();
      // Mid-busy: first apps appear / folder opens — shell banner must stay.
      expect(harness.controller.apps, isNotEmpty);
      expect(find.byKey(const Key('library-rescanning')), findsOneWidget);
      expect(find.byKey(const Key('folder-interior')), findsOneWidget);
      // Min busy hold is a fake_async timer — advance it with pump(Duration).
      await tester.pump(const Duration(milliseconds: 2600));
      await tester.pump();

      expect(find.byKey(const Key('library-rescanning')), findsNothing);
      expect(harness.controller.apps, hasLength(1));
      expect(find.byKey(const Key('folder-interior')), findsOneWidget);
      expect(focusOn(tester, const ValueKey('tile-app-1')), isTrue);
    },
  );

  testWidgets(
    'menu Rescan all shows busy chrome while scan runs (M58-core)',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final gate = Completer<void>();
      final adapter = FakePlatformAdapter(
        discoverGate: gate,
        discoverResult: [
          DiscoveredApp(
            displayName: 'Portal',
            target: const LaunchTarget(
              platform: AppPlatform.windows,
              kind: LaunchTargetKind.windowsUri,
              value: 'steam://rungameid/400',
            ),
          ),
        ],
      );
      final harness = await createHarnessForWidgets(tester, adapter: adapter);
      await pumpHomeDeck(tester, harness);

      await tester.tap(find.byKey(const Key('tab-allApps')));
      await tester.pump();
      expect(find.byKey(const Key('library-empty')), findsOneWidget);

      harness.gamepad.emit(GamepadButton.start);
      await tester.pump();
      expect(find.byKey(const Key('menu-rescan-all')), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('menu-rescan-all')));
      await tester.tap(find.byKey(const Key('menu-rescan-all')));
      expect(gate.isCompleted, isFalse);
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsNothing);
      expect(find.byKey(const Key('library-rescanning')), findsOneWidget);
      // Second frame: discovery starts; still gated.
      await tester.pump();
      expect(gate.isCompleted, isFalse);

      // Dock / Esc remain usable (busy is not an overlay).
      await tester.tap(find.byKey(const Key('tab-home')));
      await tester.pump();
      expect(find.byKey(const Key('home-empty')), findsOneWidget);

      await tester.tap(find.byKey(const Key('tab-allApps')));
      await tester.pump();
      expect(find.byKey(const Key('library-rescanning')), findsOneWidget);

      gate.complete();
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 40));
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 2600));
      await tester.pump();

      expect(find.byKey(const Key('library-rescanning')), findsNothing);
      expect(harness.controller.apps, hasLength(1));
    },
  );

  testWidgets(
    'Rescan all busy chrome visible even when discovery is instant (M58-core)',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // No discoverGate: import returns immediately — min busy hold must
      // still keep library-rescanning observable across frames.
      final adapter = FakePlatformAdapter(
        discoverResult: [
          DiscoveredApp(
            displayName: 'Portal',
            target: const LaunchTarget(
              platform: AppPlatform.windows,
              kind: LaunchTargetKind.windowsUri,
              value: 'steam://rungameid/400',
            ),
          ),
        ],
      );
      final harness = await createHarnessForWidgets(tester, adapter: adapter);
      await pumpHomeDeck(tester, harness);

      await tester.tap(find.byKey(const Key('home-empty-cta')));
      await tester.pump();
      expect(find.byKey(const Key('library-empty-rescan')), findsOneWidget);

      await tester.tap(find.byKey(const Key('library-empty-rescan')));
      await tester.pump();
      expect(find.byKey(const Key('library-rescanning')), findsOneWidget);
      // Post-frame hops start discovery; min hold keeps chrome up.
      await tester.pump();
      expect(find.byKey(const Key('library-rescanning')), findsOneWidget);

      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 40));
      });
      await tester.pump();
      // Still busy before min hold elapses.
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const Key('library-rescanning')), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 2500));
      await tester.pump();

      expect(find.byKey(const Key('library-rescanning')), findsNothing);
      expect(harness.controller.apps, hasLength(1));
    },
  );

  testWidgets(
    'Empty Rescan imports Epic fixture before Steam gate (M60)',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // Ally soft debt: Steam-before-Epic burned the populate wait. Epic
      // fixture must land while Steam is still blocked.
      final steamGate = Completer<void>();
      final adapter = FakePlatformAdapter(
        discoverGate: steamGate,
        discoverResult: [
          DiscoveredApp(
            displayName: 'Portal',
            target: const LaunchTarget(
              platform: AppPlatform.windows,
              kind: LaunchTargetKind.windowsUri,
              value: 'steam://rungameid/400',
            ),
          ),
        ],
        discoverEpicResult: [
          DiscoveredApp(
            displayName: 'Epic One',
            target: const LaunchTarget(
              platform: AppPlatform.windows,
              kind: LaunchTargetKind.windowsUri,
              value: 'com.epicgames.launcher://apps/One?action=launch',
            ),
          ),
          DiscoveredApp(
            displayName: 'Epic Two',
            target: const LaunchTarget(
              platform: AppPlatform.windows,
              kind: LaunchTargetKind.windowsUri,
              value: 'com.epicgames.launcher://apps/Two?action=launch',
            ),
          ),
        ],
      );
      final harness = await createHarnessForWidgets(tester, adapter: adapter);
      await pumpHomeDeck(tester, harness);

      await tester.tap(find.byKey(const Key('home-empty-cta')));
      await tester.pump();
      expect(find.byKey(const Key('library-empty-rescan')), findsOneWidget);

      await tester.tap(find.byKey(const Key('library-empty-rescan')));
      await tester.pump();
      expect(find.byKey(const Key('library-rescanning')), findsOneWidget);
      // Post-frame hops start discovery (pointer path).
      await tester.pump();

      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 40));
      });
      await tester.pump();

      // Epic-first: Library non-empty while Steam discover is still gated.
      expect(steamGate.isCompleted, isFalse);
      expect(harness.controller.apps, hasLength(2));
      expect(
        harness.controller.apps.map((a) => a.displayName),
        containsAll(<String>['Epic One', 'Epic Two']),
      );
      expect(find.byKey(const Key('library-rescanning')), findsOneWidget);

      steamGate.complete();
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 40));
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 2600));
      await tester.pump();

      expect(find.byKey(const Key('library-rescanning')), findsNothing);
      expect(harness.controller.apps, hasLength(3));
    },
  );

  testWidgets(
    'Empty Rescan clears busy chrome when discovery stays empty (M60)',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final harness = await createHarnessForWidgets(tester);
      await pumpHomeDeck(tester, harness);

      await tester.tap(find.byKey(const Key('home-empty-cta')));
      await tester.pump();
      expect(find.byKey(const Key('library-empty')), findsOneWidget);
      expect(find.byKey(const Key('library-empty-rescan')), findsOneWidget);
      expect(find.byKey(const Key('library-rescanning')), findsNothing);

      await tester.tap(find.byKey(const Key('library-empty-rescan')));
      await tester.pump();
      expect(find.byKey(const Key('library-rescanning')), findsOneWidget);
      await tester.pump();

      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 40));
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 2600));
      await tester.pump();

      // Empty rest: busy chrome gone; Empty CTAs back (no stuck banner).
      expect(find.byKey(const Key('library-rescanning')), findsNothing);
      expect(find.byKey(const Key('library-empty')), findsOneWidget);
      expect(find.byKey(const Key('library-empty-rescan')), findsOneWidget);
      expect(harness.controller.apps, isEmpty);
    },
  );

  testWidgets(
    'Home + Library Theme editor opens panel',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final harness = await createHarnessForWidgets(tester);
      await pumpHomeDeck(tester, harness);
      expect(harness.controller.state.appearance.preset, 'homedeck');

      harness.gamepad.emit(GamepadButton.start);
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsOneWidget);
      expect(find.text('Customize Home'), findsOneWidget);
      expect(find.byKey(const Key('menu-theme-editor')), findsOneWidget);
      expect(find.text('Theme editor'), findsOneWidget);

      await tester.ensureVisible(find.byKey(const Key('menu-theme-editor')));
      await tester.tap(find.byKey(const Key('menu-theme-editor')));
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsNothing);
      expect(find.byKey(const Key('theme-editor-panel')), findsOneWidget);
      expect(find.byKey(const Key('theme-editor-help')), findsOneWidget);
      expect(
        find.byKey(const Key('theme-editor-preset-sunset')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('theme-editor-accent')), findsOneWidget);
      expect(find.byKey(const Key('theme-editor-close')), findsOneWidget);

      await tester.tap(find.byKey(const Key('theme-editor-preset-sunset')));
      await tester.pump();
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();
      expect(harness.controller.state.appearance.preset, 'sunset');
      expect(harness.controller.state.appearance.accent, 0xFFFF9E5E);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.byKey(const Key('theme-editor-panel')), findsNothing);

      await tester.tap(find.byKey(const Key('tab-allApps')));
      await tester.pump();
      harness.gamepad.emit(GamepadButton.start);
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsOneWidget);
      expect(find.text('Customize Platforms'), findsOneWidget);
      expect(find.byKey(const Key('menu-theme-editor')), findsOneWidget);
      expect(find.text('Theme editor'), findsOneWidget);

      await tester.ensureVisible(find.byKey(const Key('menu-theme-editor')));
      await tester.tap(find.byKey(const Key('menu-theme-editor')));
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsNothing);
      expect(find.byKey(const Key('theme-editor-panel')), findsOneWidget);

      await tester.tap(find.byKey(const Key('theme-editor-close')));
      await tester.pump();
      expect(find.byKey(const Key('theme-editor-panel')), findsNothing);

      await tester.runAsync(() async {
        await harness.controller.load();
      });
      expect(harness.controller.state.appearance.preset, 'sunset');
    },
  );

  testWidgets(
    'Home + Library Font selection opens panel',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final harness = await createHarnessForWidgets(tester);
      await pumpHomeDeck(tester, harness);
      expect(harness.controller.state.fontSelection, 'system');

      harness.gamepad.emit(GamepadButton.start);
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsOneWidget);
      expect(find.text('Customize Home'), findsOneWidget);
      expect(find.byKey(const Key('menu-font-selection')), findsOneWidget);
      expect(find.text('Font selection'), findsOneWidget);

      await tester.ensureVisible(
        find.byKey(const Key('menu-font-selection')),
      );
      await tester.tap(find.byKey(const Key('menu-font-selection')));
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsNothing);
      expect(find.byKey(const Key('font-selection-panel')), findsOneWidget);
      expect(find.byKey(const Key('font-selection-help')), findsOneWidget);
      expect(find.byKey(const Key('font-selection-system')), findsOneWidget);
      expect(find.byKey(const Key('font-selection-cal-sans')), findsOneWidget);
      expect(find.byKey(const Key('font-selection-rounded')), findsOneWidget);
      expect(find.byKey(const Key('font-selection-close')), findsOneWidget);
      expect(find.text('System'), findsOneWidget);
      expect(find.text('Cal Sans'), findsOneWidget);
      expect(find.text('Rounded'), findsOneWidget);

      await tester.tap(find.byKey(const Key('font-selection-cal-sans')));
      await tester.pump();
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();
      expect(harness.controller.state.fontSelection, 'cal-sans');

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.byKey(const Key('font-selection-panel')), findsNothing);

      await tester.tap(find.byKey(const Key('tab-allApps')));
      await tester.pump();
      harness.gamepad.emit(GamepadButton.start);
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsOneWidget);
      expect(find.text('Customize Platforms'), findsOneWidget);
      expect(find.byKey(const Key('menu-font-selection')), findsOneWidget);
      expect(find.text('Font selection'), findsOneWidget);

      await tester.ensureVisible(
        find.byKey(const Key('menu-font-selection')),
      );
      await tester.tap(find.byKey(const Key('menu-font-selection')));
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsNothing);
      expect(find.byKey(const Key('font-selection-panel')), findsOneWidget);

      await tester.tap(find.byKey(const Key('font-selection-close')));
      await tester.pump();
      expect(find.byKey(const Key('font-selection-panel')), findsNothing);

      await tester.runAsync(() async {
        await harness.controller.load();
      });
      expect(harness.controller.state.fontSelection, 'cal-sans');
    },
  );

  testWidgets(
    'Home + Library Selection gradient opens panel',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final harness = await createHarnessForWidgets(tester);
      await pumpHomeDeck(tester, harness);
      expect(harness.controller.state.appearance.selectionStyle, 'sweep');

      harness.gamepad.emit(GamepadButton.start);
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsOneWidget);
      expect(find.text('Customize Home'), findsOneWidget);
      expect(find.byKey(const Key('menu-selection-gradient')), findsOneWidget);
      expect(find.text('Selection gradient'), findsOneWidget);

      await tester.ensureVisible(
        find.byKey(const Key('menu-selection-gradient')),
      );
      await tester.tap(find.byKey(const Key('menu-selection-gradient')));
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsNothing);
      expect(find.byKey(const Key('selection-gradient-panel')), findsOneWidget);
      expect(find.byKey(const Key('selection-gradient-help')), findsOneWidget);
      expect(
        find.byKey(const Key('selection-gradient-gradient')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('selection-gradient-close')), findsOneWidget);
      expect(find.text('Gradient'), findsOneWidget);

      await tester.tap(find.byKey(const Key('selection-gradient-gradient')));
      await tester.pump();
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();
      expect(harness.controller.state.appearance.selectionStyle, 'gradient');

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.byKey(const Key('selection-gradient-panel')), findsNothing);

      await tester.tap(find.byKey(const Key('tab-allApps')));
      await tester.pump();
      harness.gamepad.emit(GamepadButton.start);
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsOneWidget);
      expect(find.text('Customize Platforms'), findsOneWidget);
      expect(find.byKey(const Key('menu-selection-gradient')), findsOneWidget);
      expect(find.text('Selection gradient'), findsOneWidget);

      await tester.ensureVisible(
        find.byKey(const Key('menu-selection-gradient')),
      );
      await tester.tap(find.byKey(const Key('menu-selection-gradient')));
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsNothing);
      expect(find.byKey(const Key('selection-gradient-panel')), findsOneWidget);

      await tester.tap(find.byKey(const Key('selection-gradient-close')));
      await tester.pump();
      expect(find.byKey(const Key('selection-gradient-panel')), findsNothing);

      await tester.runAsync(() async {
        await harness.controller.load();
      });
      expect(harness.controller.state.appearance.selectionStyle, 'gradient');
    },
  );

  testWidgets(
    'Home + Library Platform icons opens panel',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final harness = await createHarnessForWidgets(tester);
      await pumpHomeDeck(tester, harness);
      expect(harness.controller.state.darkModePlatformIcons, isTrue);

      harness.gamepad.emit(GamepadButton.start);
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsOneWidget);
      expect(find.text('Customize Home'), findsOneWidget);
      expect(find.byKey(const Key('menu-platform-icons')), findsOneWidget);
      expect(find.text('Platform icons'), findsOneWidget);

      await tester.ensureVisible(
        find.byKey(const Key('menu-platform-icons')),
      );
      await tester.tap(find.byKey(const Key('menu-platform-icons')));
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsNothing);
      expect(find.byKey(const Key('platform-icons-panel')), findsOneWidget);
      expect(find.byKey(const Key('platform-icons-help')), findsOneWidget);
      expect(find.byKey(const Key('platform-icons-toggle')), findsOneWidget);
      expect(find.byKey(const Key('platform-icons-close')), findsOneWidget);
      expect(find.text('Platform badges'), findsOneWidget);

      await tester.tap(find.byKey(const Key('platform-icons-toggle')));
      await tester.pump();
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();
      expect(harness.controller.state.darkModePlatformIcons, isFalse);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.byKey(const Key('platform-icons-panel')), findsNothing);

      await tester.tap(find.byKey(const Key('tab-allApps')));
      await tester.pump();
      harness.gamepad.emit(GamepadButton.start);
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsOneWidget);
      expect(find.text('Customize Platforms'), findsOneWidget);
      expect(find.byKey(const Key('menu-platform-icons')), findsOneWidget);
      expect(find.text('Platform icons'), findsOneWidget);

      await tester.ensureVisible(
        find.byKey(const Key('menu-platform-icons')),
      );
      await tester.tap(find.byKey(const Key('menu-platform-icons')));
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsNothing);
      expect(find.byKey(const Key('platform-icons-panel')), findsOneWidget);

      await tester.tap(find.byKey(const Key('platform-icons-close')));
      await tester.pump();
      expect(find.byKey(const Key('platform-icons-panel')), findsNothing);

      await tester.runAsync(() async {
        await harness.controller.load();
      });
      expect(harness.controller.state.darkModePlatformIcons, isFalse);
    },
  );

  testWidgets(
    'Library + menu Dynamic Borders opens panel; Home omits',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final harness = await createHarnessForWidgets(tester);
      await pumpHomeDeck(tester, harness);
      expect(harness.controller.state.dynamicBorders, isFalse);

      harness.gamepad.emit(GamepadButton.start);
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsOneWidget);
      expect(find.byKey(const Key('menu-dynamic-borders')), findsNothing);
      expect(find.text('Dynamic Borders'), findsNothing);
      harness.gamepad.emit(GamepadButton.b);
      await tester.pump();

      await tester.tap(find.byKey(const Key('tab-allApps')));
      await tester.pump();
      harness.gamepad.emit(GamepadButton.start);
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsOneWidget);
      expect(find.text('Customize Platforms'), findsOneWidget);
      expect(find.byKey(const Key('menu-dynamic-borders')), findsOneWidget);
      expect(find.text('Dynamic Borders'), findsOneWidget);

      await tester.ensureVisible(
        find.byKey(const Key('menu-dynamic-borders')),
      );
      await tester.tap(find.byKey(const Key('menu-dynamic-borders')));
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsNothing);
      expect(find.byKey(const Key('dynamic-borders-panel')), findsOneWidget);
      expect(find.byKey(const Key('dynamic-borders-help')), findsOneWidget);
      expect(find.byKey(const Key('dynamic-borders-toggle')), findsOneWidget);
      expect(find.byKey(const Key('dynamic-borders-close')), findsOneWidget);

      await tester.tap(find.byKey(const Key('dynamic-borders-toggle')));
      await tester.pump();
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();
      expect(harness.controller.state.dynamicBorders, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.byKey(const Key('dynamic-borders-panel')), findsNothing);

      await tester.runAsync(() async {
        await harness.controller.load();
      });
      expect(harness.controller.state.dynamicBorders, isTrue);
    },
  );

  testWidgets(
    'Home + Library Glass blur opens panel',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final harness = await createHarnessForWidgets(tester);
      await pumpHomeDeck(tester, harness);
      expect(harness.controller.state.glassBlur, isTrue);

      harness.gamepad.emit(GamepadButton.start);
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsOneWidget);
      expect(find.text('Customize Home'), findsOneWidget);
      expect(find.byKey(const Key('menu-glass-blur')), findsOneWidget);
      expect(find.text('Glass blur'), findsOneWidget);

      await tester.ensureVisible(find.byKey(const Key('menu-glass-blur')));
      await tester.tap(find.byKey(const Key('menu-glass-blur')));
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsNothing);
      expect(find.byKey(const Key('glass-blur-panel')), findsOneWidget);
      expect(find.byKey(const Key('glass-blur-help')), findsOneWidget);
      expect(find.byKey(const Key('glass-blur-toggle')), findsOneWidget);
      expect(find.byKey(const Key('glass-blur-close')), findsOneWidget);

      await tester.tap(find.byKey(const Key('glass-blur-toggle')));
      await tester.pump();
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();
      expect(harness.controller.state.glassBlur, isFalse);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.byKey(const Key('glass-blur-panel')), findsNothing);

      await tester.tap(find.byKey(const Key('tab-allApps')));
      await tester.pump();
      harness.gamepad.emit(GamepadButton.start);
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsOneWidget);
      expect(find.text('Customize Platforms'), findsOneWidget);
      expect(find.byKey(const Key('menu-glass-blur')), findsOneWidget);
      expect(find.text('Glass blur'), findsOneWidget);

      await tester.ensureVisible(find.byKey(const Key('menu-glass-blur')));
      await tester.tap(find.byKey(const Key('menu-glass-blur')));
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsNothing);
      expect(find.byKey(const Key('glass-blur-panel')), findsOneWidget);

      await tester.tap(find.byKey(const Key('glass-blur-close')));
      await tester.pump();
      expect(find.byKey(const Key('glass-blur-panel')), findsNothing);

      await tester.runAsync(() async {
        await harness.controller.load();
      });
      expect(harness.controller.state.glassBlur, isFalse);
    },
  );

  testWidgets(
    'Home + Library Heroes opens panel',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final harness = await createHarnessForWidgets(tester);
      await pumpHomeDeck(tester, harness);
      expect(harness.controller.state.heroesEnabled, isFalse);

      harness.gamepad.emit(GamepadButton.start);
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsOneWidget);
      expect(find.text('Customize Home'), findsOneWidget);
      expect(find.byKey(const Key('menu-heroes')), findsOneWidget);
      expect(find.text('Heroes'), findsOneWidget);

      await tester.ensureVisible(find.byKey(const Key('menu-heroes')));
      await tester.tap(find.byKey(const Key('menu-heroes')));
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsNothing);
      expect(find.byKey(const Key('heroes-panel')), findsOneWidget);
      expect(find.byKey(const Key('heroes-help')), findsOneWidget);
      expect(find.byKey(const Key('heroes-toggle')), findsOneWidget);
      expect(find.byKey(const Key('heroes-close')), findsOneWidget);

      await tester.tap(find.byKey(const Key('heroes-toggle')));
      await tester.pump();
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();
      expect(harness.controller.state.heroesEnabled, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.byKey(const Key('heroes-panel')), findsNothing);

      await tester.tap(find.byKey(const Key('tab-allApps')));
      await tester.pump();
      harness.gamepad.emit(GamepadButton.start);
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsOneWidget);
      expect(find.text('Customize Platforms'), findsOneWidget);
      expect(find.byKey(const Key('menu-heroes')), findsOneWidget);
      expect(find.text('Heroes'), findsOneWidget);

      await tester.ensureVisible(find.byKey(const Key('menu-heroes')));
      await tester.tap(find.byKey(const Key('menu-heroes')));
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsNothing);
      expect(find.byKey(const Key('heroes-panel')), findsOneWidget);

      await tester.tap(find.byKey(const Key('heroes-close')));
      await tester.pump();
      expect(find.byKey(const Key('heroes-panel')), findsNothing);

      await tester.runAsync(() async {
        await harness.controller.load();
      });
      expect(harness.controller.state.heroesEnabled, isTrue);
    },
  );

  testWidgets(
    'Home + Library Background opacity opens panel',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final harness = await createHarnessForWidgets(tester);
      await pumpHomeDeck(tester, harness);
      expect(harness.controller.state.backgroundOpacity, 25);

      harness.gamepad.emit(GamepadButton.start);
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsOneWidget);
      expect(find.text('Customize Home'), findsOneWidget);
      expect(find.byKey(const Key('menu-background-opacity')), findsOneWidget);
      expect(find.text('Background opacity'), findsOneWidget);

      await tester.ensureVisible(
        find.byKey(const Key('menu-background-opacity')),
      );
      await tester.tap(find.byKey(const Key('menu-background-opacity')));
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsNothing);
      expect(find.byKey(const Key('background-opacity-panel')), findsOneWidget);
      expect(find.byKey(const Key('background-opacity-help')), findsOneWidget);
      expect(find.byKey(const Key('background-opacity-25')), findsOneWidget);
      expect(find.byKey(const Key('background-opacity-close')), findsOneWidget);

      await tester.tap(find.byKey(const Key('background-opacity-50')));
      await tester.pump();
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();
      expect(harness.controller.state.backgroundOpacity, 50);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.byKey(const Key('background-opacity-panel')), findsNothing);

      await tester.tap(find.byKey(const Key('tab-allApps')));
      await tester.pump();
      harness.gamepad.emit(GamepadButton.start);
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsOneWidget);
      expect(find.text('Customize Platforms'), findsOneWidget);
      expect(find.byKey(const Key('menu-background-opacity')), findsOneWidget);
      expect(find.text('Background opacity'), findsOneWidget);

      await tester.ensureVisible(
        find.byKey(const Key('menu-background-opacity')),
      );
      await tester.tap(find.byKey(const Key('menu-background-opacity')));
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsNothing);
      expect(find.byKey(const Key('background-opacity-panel')), findsOneWidget);

      await tester.tap(find.byKey(const Key('background-opacity-close')));
      await tester.pump();
      expect(find.byKey(const Key('background-opacity-panel')), findsNothing);

      await tester.runAsync(() async {
        await harness.controller.load();
      });
      expect(harness.controller.state.backgroundOpacity, 50);
    },
  );

  testWidgets(
    'Home + Library Layout selection opens panel',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final harness = await createHarnessForWidgets(tester);
      await pumpHomeDeck(tester, harness);
      expect(harness.controller.state.layoutSelection, 'standard');

      harness.gamepad.emit(GamepadButton.start);
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsOneWidget);
      expect(find.text('Customize Home'), findsOneWidget);
      expect(find.byKey(const Key('menu-layout-selection')), findsOneWidget);
      expect(find.text('Layout selection'), findsOneWidget);

      await tester.ensureVisible(
        find.byKey(const Key('menu-layout-selection')),
      );
      await tester.tap(find.byKey(const Key('menu-layout-selection')));
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsNothing);
      expect(find.byKey(const Key('layout-selection-panel')), findsOneWidget);
      expect(find.byKey(const Key('layout-selection-help')), findsOneWidget);
      expect(find.byKey(const Key('layout-selection-standard')), findsOneWidget);
      expect(find.byKey(const Key('layout-selection-carousel')), findsOneWidget);
      expect(find.byKey(const Key('layout-selection-xmb')), findsOneWidget);
      expect(find.byKey(const Key('layout-selection-close')), findsOneWidget);
      expect(find.text('Standard'), findsOneWidget);
      expect(find.text('Carousel'), findsOneWidget);
      expect(find.text('XMB'), findsOneWidget);

      expect(find.text('Coming soon'), findsNothing);

      // Every layout can be picked (M75).
      await tester.tap(find.byKey(const Key('layout-selection-carousel')));
      await tester.pump();
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();
      expect(harness.controller.state.layoutSelection, 'carousel');
      await tester.tap(find.byKey(const Key('layout-selection-standard')));
      await tester.pump();
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();
      expect(harness.controller.state.layoutSelection, 'standard');

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.byKey(const Key('layout-selection-panel')), findsNothing);

      await tester.tap(find.byKey(const Key('tab-allApps')));
      await tester.pump();
      harness.gamepad.emit(GamepadButton.start);
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsOneWidget);
      expect(find.text('Customize Platforms'), findsOneWidget);
      expect(find.byKey(const Key('menu-layout-selection')), findsOneWidget);
      expect(find.text('Layout selection'), findsOneWidget);

      await tester.ensureVisible(
        find.byKey(const Key('menu-layout-selection')),
      );
      await tester.tap(find.byKey(const Key('menu-layout-selection')));
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsNothing);
      expect(find.byKey(const Key('layout-selection-panel')), findsOneWidget);

      await tester.tap(find.byKey(const Key('layout-selection-close')));
      await tester.pump();
      expect(find.byKey(const Key('layout-selection-panel')), findsNothing);

      await tester.runAsync(() async {
        await harness.controller.load();
      });
      expect(harness.controller.state.layoutSelection, 'standard');
    },
  );

  testWidgets(
    'Library + menu Manage Media opens panel; Home omits',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final harness = await createHarnessForWidgets(tester);
      await pumpHomeDeck(tester, harness);
      expect(harness.controller.state.manageMediaHints, isFalse);

      harness.gamepad.emit(GamepadButton.start);
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsOneWidget);
      expect(find.byKey(const Key('menu-manage-media')), findsNothing);
      expect(find.text('Manage Media'), findsNothing);
      harness.gamepad.emit(GamepadButton.b);
      await tester.pump();

      await tester.tap(find.byKey(const Key('tab-allApps')));
      await tester.pump();
      harness.gamepad.emit(GamepadButton.start);
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsOneWidget);
      expect(find.text('Customize Platforms'), findsOneWidget);
      expect(find.byKey(const Key('menu-manage-media')), findsOneWidget);
      expect(find.text('Manage Media'), findsOneWidget);

      await tester.ensureVisible(find.byKey(const Key('menu-manage-media')));
      await tester.tap(find.byKey(const Key('menu-manage-media')));
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsNothing);
      expect(find.byKey(const Key('manage-media-panel')), findsOneWidget);
      expect(find.byKey(const Key('manage-media-help')), findsOneWidget);
      expect(find.byKey(const Key('manage-media-toggle')), findsOneWidget);
      expect(find.byKey(const Key('manage-media-close')), findsOneWidget);
      expect(find.textContaining('Missing art'), findsOneWidget);
      expect(find.textContaining('choose or reset'), findsOneWidget);

      await tester.tap(find.byKey(const Key('manage-media-toggle')));
      await tester.pump();
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();
      expect(harness.controller.state.manageMediaHints, isTrue);

      await tester.tap(find.byKey(const Key('manage-media-close')));
      await tester.pump();
      expect(find.byKey(const Key('manage-media-panel')), findsNothing);

      harness.gamepad.emit(GamepadButton.start);
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('menu-manage-media')));
      await tester.tap(find.byKey(const Key('menu-manage-media')));
      await tester.pump();
      expect(find.byKey(const Key('manage-media-panel')), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.byKey(const Key('manage-media-panel')), findsNothing);

      await tester.runAsync(() async {
        await harness.controller.load();
      });
      expect(harness.controller.state.manageMediaHints, isTrue);
    },
  );

  testWidgets(
    'Library + menu Hide empty platforms; Home omits; toggle filters + persists',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final harness = await createHarnessForWidgets(tester, seedDemo: true);
      // Track an empty Saturn folder (demo has no Saturn games).
      await tester.runAsync(() async {
        final titles = [
          for (final section in harness.controller.librarySections(
            LibraryGroupMode.console,
          ))
            section.title,
          'Saturn',
        ];
        await PreferencesRepository(harness.paths).save(
          harness.controller.state.copyWith(
            consoleFolderOrder: List<String>.unmodifiable(titles),
            hideEmptyPlatforms: true,
          ),
        );
        await harness.controller.load();
      });
      await pumpHomeDeck(tester, harness);
      expect(harness.controller.state.hideEmptyPlatforms, isTrue);

      harness.gamepad.emit(GamepadButton.start);
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsOneWidget);
      expect(find.byKey(const Key('menu-hide-empty-platforms')), findsNothing);
      expect(find.text('Hide empty platforms'), findsNothing);
      harness.gamepad.emit(GamepadButton.b);
      await tester.pump();

      await tester.tap(find.byKey(const Key('tab-allApps')));
      await tester.pump();
      expect(find.byKey(const Key('folder-saturn')), findsNothing);
      expect(
        harness.controller
            .librarySections(LibraryGroupMode.console)
            .any((s) => s.title == 'Saturn'),
        isFalse,
      );

      harness.gamepad.emit(GamepadButton.start);
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsOneWidget);
      expect(find.text('Customize Platforms'), findsOneWidget);
      expect(find.byKey(const Key('menu-hide-empty-platforms')), findsOneWidget);
      expect(find.text('Hide empty platforms'), findsOneWidget);

      await tester.ensureVisible(
        find.byKey(const Key('menu-hide-empty-platforms')),
      );
      await tester.tap(find.byKey(const Key('menu-hide-empty-platforms')));
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsNothing);
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();
      expect(harness.controller.state.hideEmptyPlatforms, isFalse);
      expect(find.byKey(const Key('folder-saturn')), findsOneWidget);
      expect(
        harness.controller
            .librarySections(LibraryGroupMode.console)
            .any((s) => s.title == 'Saturn' && s.apps.isEmpty),
        isTrue,
      );

      harness.gamepad.emit(GamepadButton.start);
      await tester.pump();
      await tester.ensureVisible(
        find.byKey(const Key('menu-hide-empty-platforms')),
      );
      await tester.tap(find.byKey(const Key('menu-hide-empty-platforms')));
      await tester.pump();
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();
      expect(harness.controller.state.hideEmptyPlatforms, isTrue);
      expect(find.byKey(const Key('folder-saturn')), findsNothing);

      await tester.runAsync(() async {
        await harness.controller.load();
      });
      expect(harness.controller.state.hideEmptyPlatforms, isTrue);
      expect(harness.controller.state.consoleFolderOrder, contains('Saturn'));
    },
  );

  testWidgets(
    'Library + menu Add Console opens add sheet; Home omits',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final harness = await createHarnessForWidgets(tester);
      await pumpHomeDeck(tester, harness);

      harness.gamepad.emit(GamepadButton.start);
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsOneWidget);
      expect(find.byKey(const Key('menu-add-game')), findsOneWidget);
      expect(find.byKey(const Key('menu-add-console')), findsNothing);
      expect(find.text('Add Console'), findsNothing);
      harness.gamepad.emit(GamepadButton.b);
      await tester.pump();

      await tester.tap(find.byKey(const Key('tab-allApps')));
      await tester.pump();
      harness.gamepad.emit(GamepadButton.start);
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsOneWidget);
      expect(find.text('Customize Platforms'), findsOneWidget);
      expect(find.byKey(const Key('menu-add-console')), findsOneWidget);
      expect(find.text('Add Console'), findsOneWidget);
      expect(find.byKey(const Key('menu-add-game')), findsOneWidget);

      await tester.ensureVisible(find.byKey(const Key('menu-add-console')));
      await tester.tap(find.byKey(const Key('menu-add-console')));
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsNothing);
      expect(find.byKey(const Key('add-tile-sheet')), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.byKey(const Key('add-tile-sheet')), findsNothing);
    },
  );

  testWidgets(
    'Library menu Reorder consoles; Home omits; inside-folder still shows',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final harness = await createHarnessForWidgets(tester, seedDemo: true);
      await pumpHomeDeck(tester, harness);

      harness.gamepad.emit(GamepadButton.start);
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsOneWidget);
      expect(find.byKey(const Key('menu-reorder')), findsOneWidget);
      expect(find.text('Reorder home'), findsOneWidget);
      expect(find.byKey(const Key('menu-reorder-consoles')), findsNothing);
      expect(find.text('Reorder consoles'), findsNothing);
      harness.gamepad.emit(GamepadButton.b);
      await tester.pump();

      await tester.tap(find.byKey(const Key('tab-allApps')));
      await tester.pump();
      harness.gamepad.emit(GamepadButton.start);
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsOneWidget);
      expect(find.text('Customize Platforms'), findsOneWidget);
      expect(find.byKey(const Key('menu-reorder-consoles')), findsOneWidget);
      expect(find.text('Reorder consoles'), findsOneWidget);
      expect(find.byKey(const Key('menu-reorder')), findsNothing);
      harness.gamepad.emit(GamepadButton.b);
      await tester.pump();

      // Ally @f6714bf: + while a folder is open still titles Customize
      // Platforms but root-only wiring hid Reorder consoles — keep the row.
      await tester.tap(find.byKey(const Key('folder-native')));
      await tester.pump();
      expect(find.byKey(const Key('folder-interior')), findsOneWidget);
      harness.gamepad.emit(GamepadButton.start);
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsOneWidget);
      expect(find.byKey(const Key('menu-reorder-consoles')), findsOneWidget);
      expect(find.text('Reorder consoles'), findsOneWidget);
    },
  );

  testWidgets(
    'Library Reorder consoles enters move mode and keyboard arrow swaps folders',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final harness = await createHarnessForWidgets(tester, seedDemo: true);
      await pumpHomeDeck(tester, harness);

      await tester.tap(find.byKey(const Key('tab-allApps')));
      await tester.pump();
      final before = [
        for (final section in harness.controller.librarySections(
          LibraryGroupMode.console,
        ))
          section.title,
      ];
      expect(before.length, greaterThanOrEqualTo(2));

      harness.gamepad.emit(GamepadButton.start);
      await tester.pump();
      expect(find.byKey(const Key('menu-reorder-consoles')), findsOneWidget);
      await tester.ensureVisible(
        find.byKey(const Key('menu-reorder-consoles')),
      );
      await tester.tap(find.byKey(const Key('menu-reorder-consoles')));
      await tester.pump();
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsNothing);
      expect(find.byKey(const Key('move-mode-hint')), findsOneWidget);

      // Ally SendKeys VK_RIGHT path: HardwareKeyboard, not gamepad dpad.
      await sendArrow(tester, LogicalKeyboardKey.arrowRight);
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();

      final after = [
        for (final section in harness.controller.librarySections(
          LibraryGroupMode.console,
        ))
          section.title,
      ];
      expect(after.length, before.length);
      expect(after[0], before[1]);
      expect(after[1], before[0]);
      expect(harness.controller.state.consoleFolderOrder, after);
      expect(harness.controller.state.consoleFolderOrder, isNotEmpty);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.byKey(const Key('move-mode-hint')), findsNothing);
    },
  );

  testWidgets(
    'Reorder consoles auto-switches to By-app when console has <2 folders',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final harness = await createHarnessForWidgets(tester);
      await tester.runAsync(() async {
        await harness.controller.addRecord(
          displayName: 'Steam Game',
          target: windowsTarget(
            p.join(harness.directory.path, 'Steam Game.exe'),
          ),
          store: Storefront.steam,
          pinToHome: false,
        );
        await harness.controller.addRecord(
          displayName: 'Epic Game',
          target: windowsTarget(
            p.join(harness.directory.path, 'Epic Game.exe'),
          ),
          store: Storefront.epic,
          pinToHome: false,
        );
      });
      await pumpHomeDeck(tester, harness);

      await tester.tap(find.byKey(const Key('tab-allApps')));
      await tester.pump();
      expect(
        harness.controller.librarySections(LibraryGroupMode.console).length,
        1,
      );
      final storeBefore = [
        for (final section in harness.controller.librarySections(
          LibraryGroupMode.store,
        ))
          section.title,
      ];
      expect(storeBefore.length, greaterThanOrEqualTo(2));

      harness.gamepad.emit(GamepadButton.start);
      await tester.pump();
      await tester.ensureVisible(
        find.byKey(const Key('menu-reorder-consoles')),
      );
      await tester.tap(find.byKey(const Key('menu-reorder-consoles')));
      await tester.pump();
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();
      expect(find.byKey(const Key('move-mode-hint')), findsOneWidget);
      // By-app chip selected after auto-switch.
      expect(find.text('By app'), findsWidgets);

      await sendArrow(tester, LogicalKeyboardKey.arrowRight);
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();

      final storeAfter = [
        for (final section in harness.controller.librarySections(
          LibraryGroupMode.store,
        ))
          section.title,
      ];
      expect(storeAfter[0], storeBefore[1]);
      expect(storeAfter[1], storeBefore[0]);
      expect(harness.controller.state.storeFolderOrder, storeAfter);
      expect(harness.controller.state.storeFolderOrder, isNotEmpty);
      expect(harness.controller.state.consoleFolderOrder, isEmpty);
    },
  );

  testWidgets(
    'Ally WH_KEYBOARD_LL nudge path swaps folders and persists storeFolderOrder',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final harness = await createHarnessForWidgets(tester);
      await tester.runAsync(() async {
        await harness.controller.addRecord(
          displayName: 'Steam Game',
          target: windowsTarget(
            p.join(harness.directory.path, 'Steam Game.exe'),
          ),
          store: Storefront.steam,
          pinToHome: false,
        );
        await harness.controller.addRecord(
          displayName: 'Epic Game',
          target: windowsTarget(
            p.join(harness.directory.path, 'Epic Game.exe'),
          ),
          store: Storefront.epic,
          pinToHome: false,
        );
        await harness.controller.addRecord(
          displayName: 'Xbox Game',
          target: windowsTarget(
            p.join(harness.directory.path, 'Xbox Game.exe'),
          ),
          store: Storefront.xbox,
          pinToHome: false,
        );
      });
      await pumpHomeDeck(tester, harness);

      await tester.tap(find.byKey(const Key('tab-allApps')));
      await tester.pump();
      final storeBefore = [
        for (final section in harness.controller.librarySections(
          LibraryGroupMode.store,
        ))
          section.title,
      ];
      expect(storeBefore.length, greaterThanOrEqualTo(2));

      harness.gamepad.emit(GamepadButton.start);
      await tester.pump();
      await tester.ensureVisible(
        find.byKey(const Key('menu-reorder-consoles')),
      );
      await tester.tap(find.byKey(const Key('menu-reorder-consoles')));
      await tester.pump();
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();
      expect(find.byKey(const Key('move-mode-hint')), findsOneWidget);

      // Ally SendKeys VK_RIGHT path: MethodChannel `nudge` from
      // WH_KEYBOARD_LL / WM_HOMEDECK_NUDGE — not gamepad, not only
      // HardwareKeyboard (which Ally never reached @1c87412).
      final nudge = WindowsNativeBridge.onNudge;
      expect(nudge, isNotNull);
      await nudge!('right');
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();

      final storeAfter = [
        for (final section in harness.controller.librarySections(
          LibraryGroupMode.store,
        ))
          section.title,
      ];
      expect(storeAfter[0], storeBefore[1]);
      expect(storeAfter[1], storeBefore[0]);
      expect(harness.controller.state.storeFolderOrder, storeAfter);
      expect(harness.controller.state.storeFolderOrder, isNotEmpty);
      expect(
        harness.controller.state.storeFolderOrder.length,
        greaterThanOrEqualTo(2),
      );
    },
  );

  testWidgets(
    'Reorder consoles seeds ≥2 By-app folders when thin library would no-op',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final harness = await createHarnessForWidgets(tester);
      await tester.runAsync(() async {
        await harness.controller.addRecord(
          displayName: 'Only Steam',
          target: windowsTarget(
            p.join(harness.directory.path, 'Only Steam.exe'),
          ),
          store: Storefront.steam,
          pinToHome: false,
        );
      });
      await pumpHomeDeck(tester, harness);

      await tester.tap(find.byKey(const Key('tab-allApps')));
      await tester.pump();
      expect(
        harness.controller.librarySections(LibraryGroupMode.console).length,
        1,
      );
      expect(
        harness.controller.librarySections(LibraryGroupMode.store).length,
        1,
      );

      // Drive ensure on the real async zone (same work `_beginReorderConsoles`
      // does before preferStore). Fake-async cannot finish IconCache awaits
      // kicked from an unawaited menu tap.
      await tester.runAsync(() async {
        expect(
          await harness.controller.ensureSwappableStoreFolders(),
          greaterThanOrEqualTo(1),
        );
      });
      await tester.pump();
      expect(
        harness.controller.librarySections(LibraryGroupMode.store).length,
        greaterThanOrEqualTo(2),
      );

      harness.gamepad.emit(GamepadButton.start);
      await tester.pump();
      await tester.ensureVisible(
        find.byKey(const Key('menu-reorder-consoles')),
      );
      await tester.tap(find.byKey(const Key('menu-reorder-consoles')));
      await tester.pump();
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();
      expect(find.byKey(const Key('move-mode-hint')), findsOneWidget);
      expect(find.text('By app'), findsWidgets);

      final storeBefore = [
        for (final section in harness.controller.librarySections(
          LibraryGroupMode.store,
        ))
          section.title,
      ];
      final nudge = WindowsNativeBridge.onNudge;
      expect(nudge, isNotNull);
      await nudge!('right');
      await tester.pump();

      final storeAfter = [
        for (final section in harness.controller.librarySections(
          LibraryGroupMode.store,
        ))
          section.title,
      ];
      expect(storeAfter[0], storeBefore[1]);
      expect(storeAfter[1], storeBefore[0]);
      expect(harness.controller.state.storeFolderOrder, storeAfter);
      expect(harness.controller.state.storeFolderOrder, isNotEmpty);
      // Durable on disk for Ally libFinger.
      final raw = File(harness.paths.libraryFile).readAsStringSync();
      expect(raw, contains('storeFolderOrder'));
    },
  );

  testWidgets(
    'Home + Library menus expose Wi-Fi / Bluetooth and invoke openSystemSettingsUri',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final launched = <String>[];
      final previous = HomeScreen.openSystemSettingsUri;
      HomeScreen.openSystemSettingsUri = (uri) async {
        launched.add(uri);
      };
      addTearDown(() {
        HomeScreen.openSystemSettingsUri = previous;
      });

      final harness = await createHarnessForWidgets(tester);
      await pumpHomeDeck(tester, harness);

      harness.gamepad.emit(GamepadButton.start);
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsOneWidget);
      expect(find.byKey(const Key('menu-wifi')), findsOneWidget);
      expect(find.text('Wi-Fi'), findsOneWidget);
      expect(find.byKey(const Key('menu-bluetooth')), findsOneWidget);
      expect(find.text('Bluetooth'), findsOneWidget);

      await tester.ensureVisible(find.byKey(const Key('menu-wifi')));
      await tester.tap(find.byKey(const Key('menu-wifi')));
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsNothing);
      expect(launched, ['ms-settings:network-wifi']);

      harness.gamepad.emit(GamepadButton.start);
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('menu-bluetooth')));
      await tester.tap(find.byKey(const Key('menu-bluetooth')));
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsNothing);
      expect(launched, ['ms-settings:network-wifi', 'ms-settings:bluetooth']);

      launched.clear();
      await tester.tap(find.byKey(const Key('tab-allApps')));
      await tester.pump();
      harness.gamepad.emit(GamepadButton.start);
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsOneWidget);
      expect(find.byKey(const Key('menu-wifi')), findsOneWidget);
      expect(find.byKey(const Key('menu-bluetooth')), findsOneWidget);

      await tester.ensureVisible(find.byKey(const Key('menu-wifi')));
      await tester.tap(find.byKey(const Key('menu-wifi')));
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsNothing);
      expect(launched, ['ms-settings:network-wifi']);

      harness.gamepad.emit(GamepadButton.start);
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('menu-bluetooth')));
      await tester.tap(find.byKey(const Key('menu-bluetooth')));
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsNothing);
      expect(launched, ['ms-settings:network-wifi', 'ms-settings:bluetooth']);
    },
  );

  testWidgets('native openMenu callback opens TileMenu', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = await createHarnessForWidgets(tester);
    await pumpHomeDeck(tester, harness);

    // Simulate runner MethodChannel `openMenu` (WH_KEYBOARD_LL path). On
    // non-Windows the bridge never registers, so invoke the same handler
    // HomeScreen wires when Platform.isWindows.
    final open = WindowsNativeBridge.onOpenMenu;
    if (open == null) {
      // Mac/Linux widget tests: exercise Semantics Invokable instead.
      await tester.tap(find.byKey(const Key('menu-open-hit')));
    } else {
      await open();
    }
    await tester.pump();
    expect(find.byKey(const Key('tile-menu')), findsOneWidget);
    expect(find.text('Customize Home'), findsOneWidget);
  });

  testWidgets(
    'menu-open-hit survives focus disruption and double-open (Ally M53)',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final harness = await createHarnessForWidgets(tester);
      await pumpHomeDeck(tester, harness);

      // Simulate brief FG / focus churn before Ally OEM_PLUS / UIA open.
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsNothing);

      await tester.tap(find.byKey(const Key('menu-open-hit')));
      await tester.pump();
      // Open path re-asserts across a short delay under contested FG.
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.byKey(const Key('tile-menu')), findsOneWidget);
      expect(find.text('Customize Home'), findsOneWidget);

      // Double-open (OEM_PLUS retry / second menu-open-hit) must not toggle
      // closed — same as OpenMenuIntent idempotent open.
      await tester.sendKeyEvent(LogicalKeyboardKey.equal);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.byKey(const Key('tile-menu')), findsOneWidget);
      expect(find.text('Customize Home'), findsOneWidget);
    },
  );

  testWidgets(
    'Library menu-open after focus disruption shows Manage Library',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final harness = await createHarnessForWidgets(tester);
      await pumpHomeDeck(tester, harness);

      await tester.tap(find.byKey(const Key('tab-allApps')));
      await tester.pumpAndSettle();
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();

      await tester.tap(find.byKey(const Key('menu-open-hit')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.byKey(const Key('tile-menu')), findsOneWidget);
      expect(find.text('Customize Platforms'), findsOneWidget);
      expect(find.text('Manage Library'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.equal);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.byKey(const Key('tile-menu')), findsOneWidget);
      expect(find.text('Manage Library'), findsOneWidget);
    },
  );

  testWidgets('details-open-hit Semantics opens Details menu (Ally UIA path)', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness, count: 1);
    await pumpHomeDeck(tester, harness);

    await tester.tap(find.byKey(const ValueKey('tile-app-1')));
    await tester.pump();
    expect(find.byKey(const Key('details-open-hit')), findsOneWidget);
    expect(find.byKey(const Key('details-menu')), findsNothing);
    expect(find.text('(-) Details'), findsOneWidget);

    await tester.tap(find.byKey(const Key('details-open-hit')));
    await tester.pump();
    // M68: a game tile opens the full-screen detail page.
    expect(find.byKey(const Key('game-detail-page')), findsOneWidget);
    expect(find.byKey(const Key('game-detail-title')), findsOneWidget);
    expect(find.text('Unpin from Home'), findsOneWidget);
    expect(find.byKey(const Key('game-detail-action-remove')), findsOneWidget);
    expect(find.byKey(const Key('game-detail-action-back')), findsOneWidget);
  });

  testWidgets('OpenDetailsIntent (-) opens Details menu', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness, count: 1);
    await pumpHomeDeck(tester, harness);

    await tester.tap(find.byKey(const ValueKey('tile-app-1')));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.minus);
    await tester.pump();
    expect(find.byKey(const Key('game-detail-page')), findsOneWidget);
    expect(find.text('Unpin from Home'), findsOneWidget);
  });

  testWidgets('native openDetails callback opens Details menu', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness, count: 1);
    await pumpHomeDeck(tester, harness);

    await tester.tap(find.byKey(const ValueKey('tile-app-1')));
    await tester.pump();

    // Simulate runner MethodChannel `openDetails` (WH_KEYBOARD_LL path).
    final open = WindowsNativeBridge.onOpenDetails;
    if (open == null) {
      await tester.tap(find.byKey(const Key('details-open-hit')));
    } else {
      await open();
    }
    await tester.pump();
    expect(find.byKey(const Key('game-detail-page')), findsOneWidget);
    expect(find.text('Unpin from Home'), findsOneWidget);
  });

  testWidgets('Delete unpins focused Home tile without menu', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness, count: 1);
    await pumpHomeDeck(tester, harness);

    expect(harness.controller.isOnHome('app-1'), isTrue);
    await tester.tap(find.byKey(const ValueKey('tile-app-1')));
    await tester.pump();
    expect(focusOn(tester, const ValueKey('tile-app-1')), isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });
    await tester.pump();

    expect(harness.controller.isOnHome('app-1'), isFalse);
    expect(harness.controller.home.slots, isNot(contains('app-1')));
    expect(harness.controller.apps, hasLength(1));
    expect(find.byKey(const Key('remove-confirm')), findsNothing);
  });

  testWidgets(
    'Delete on Library asks to remove; Enter confirms without launch',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final harness = await createHarnessForWidgets(tester);
      await tester.runAsync(() async {
        await harness.controller.addRecord(
          displayName: 'Shelf only',
          target: windowsTarget(
            p.join(harness.directory.path, 'Shelf only.exe'),
          ),
        );
      });
      await pumpHomeDeck(tester, harness);

      await tester.tap(find.byKey(const Key('tab-allApps')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('folder-native')));
      await tester.pump();
      // Tap focuses + launches (AppTile onActivate); baseline then Delete/Enter.
      await tester.tap(find.byKey(const ValueKey('tile-app-1')));
      await tester.pump();
      expect(focusOn(tester, const ValueKey('tile-app-1')), isTrue);
      final launchesAfterFocus = harness.adapter.launchCount;

      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await tester.pump();
      expect(find.byKey(const Key('remove-confirm')), findsOneWidget);
      expect(harness.controller.apps, hasLength(1));

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      });
      await tester.pump();

      expect(find.byKey(const Key('remove-confirm')), findsNothing);
      expect(harness.controller.apps, isEmpty);
      expect(harness.adapter.launchCount, launchesAfterFocus);
    },
  );

  testWidgets(
    'after a Library remove the D-pad refocuses the last game in the folder',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final harness = await createHarnessForWidgets(tester);
      await tester.runAsync(() async {
        for (final name in ['Shelf A', 'Shelf B']) {
          await harness.controller.addRecord(
            displayName: name,
            target: windowsTarget(p.join(harness.directory.path, '$name.exe')),
          );
        }
      });
      await pumpHomeDeck(tester, harness);

      await tester.tap(find.byKey(const Key('tab-allApps')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('folder-native')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('tile-app-1')));
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      });
      await tester.pump();
      expect(harness.controller.apps.map((a) => a.id), ['app-2']);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      expect(focusOn(tester, const ValueKey('tile-app-2')), isTrue);
    },
  );

  testWidgets('Escape cancels Library remove confirm', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = await createHarnessForWidgets(tester);
    await tester.runAsync(() async {
      await harness.controller.addRecord(
        displayName: 'Shelf only',
        target: windowsTarget(p.join(harness.directory.path, 'Shelf only.exe')),
      );
    });
    await pumpHomeDeck(tester, harness);

    await tester.tap(find.byKey(const Key('tab-allApps')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('folder-native')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('tile-app-1')));
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.pump();
    expect(find.byKey(const Key('remove-confirm')), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.byKey(const Key('remove-confirm')), findsNothing);
    expect(harness.controller.apps, hasLength(1));
  });

  testWidgets('bare H pins focused Library tile onto Home without menu', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = await createHarnessForWidgets(tester);
    await tester.runAsync(() async {
      await harness.controller.addRecord(
        displayName: 'Shelf only',
        target: windowsTarget(p.join(harness.directory.path, 'Shelf only.exe')),
      );
    });
    await pumpHomeDeck(tester, harness);

    expect(harness.controller.isOnHome('app-1'), isFalse);
    await tester.tap(find.byKey(const Key('tab-allApps')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('folder-native')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('tile-app-1')));
    await tester.pump();
    expect(focusOn(tester, const ValueKey('tile-app-1')), isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.keyH);
    await tester.pump();
    // First pin mounts HomePagedView over empty chrome — settle focus frames.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byKey(const Key('menu-add-to-home')), findsNothing);
    expect(harness.controller.isOnHome('app-1'), isTrue);
    expect(harness.controller.home.slots, contains('app-1'));
    // H lands on Home with the pinned tile focused (Enter/launch mirror).
    expect(find.byKey(const Key('home-empty')), findsNothing);
    expect(find.byKey(const ValueKey('tile-app-1')), findsOneWidget);
    expect(focusOn(tester, const ValueKey('tile-app-1')), isTrue);

    // Ally UIA dock → Home must keep the pin, not steal to Now Playing.
    await tester.tap(find.byKey(const Key('tab-home')));
    await tester.pump();
    expect(focusOn(tester, const ValueKey('tile-app-1')), isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });
    await tester.pump();
    expect(harness.adapter.launchCount, greaterThan(0));
    expect(harness.adapter.launched.last.value, contains('Shelf only.exe'));
  });

  testWidgets('Home Move mode rearranges tiles and keeps empty slots', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness, count: 1);
    await pumpHomeDeck(tester, harness);

    await tester.tap(find.byKey(const ValueKey('tile-app-1')));
    await tester.pump();
    harness.gamepad.emit(GamepadButton.start);
    await tester.pump();
    await tester.tap(find.byKey(const Key('menu-move')));
    await tester.pump();
    expect(find.byKey(const Key('move-mode-hint')), findsOneWidget);

    harness.gamepad.emit(GamepadButton.dpadRight);
    await tester.pump();
    expect(harness.controller.home[0], isNull);
    expect(harness.controller.home[1], 'app-1');
    expect(find.byType(EmptySlot), findsNWidgets(14));

    harness.gamepad.emit(GamepadButton.a);
    await tester.pump();
    expect(find.byKey(const Key('move-mode-hint')), findsNothing);
    expect(harness.controller.apps, hasLength(1));
  });

  testWidgets('battery meter hides when percent is unknown', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = await createHarnessForWidgets(tester);
    harness.deviceStatus.batteryPercent = null;
    await pumpHomeDeck(tester, harness);
    expect(find.byKey(const Key('battery-percent')), findsNothing);
  });

  testWidgets('Library folders open to a 3-column interior with a hero', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = await createHarnessForWidgets(tester, seedDemo: true);
    await pumpHomeDeck(tester, harness);

    await tester.tap(find.byKey(const Key('tab-allApps')));
    await tester.pump();
    expect(find.byType(TabDock), findsOneWidget);
    expect(find.byKey(const Key('dock-allApps')), findsOneWidget);
    expect(find.byType(GlassPanel), findsNothing);
    await tester.tap(find.byKey(const Key('folder-snes')));
    await tester.pump();
    expect(find.byKey(const Key('folder-interior')), findsOneWidget);
    expect(find.byKey(const ValueKey('tile-app-5')), findsOneWidget);
    expect(find.byKey(const Key('library-folder-back')), findsOneWidget);
    expect(find.byKey(const Key('library-mode-console')), findsNothing);
    expect(find.byType(TabDock), findsNothing);

    // First RB force-reveals the dock while staying in the folder.
    harness.gamepad.emit(GamepadButton.rb);
    await tester.pump();
    expect(find.byType(TabDock), findsOneWidget);
    expect(find.byKey(const Key('folder-interior')), findsOneWidget);
    expect(find.byKey(const Key('dock-allApps')), findsOneWidget);

    // Second RB exits the folder and advances to Home.
    harness.gamepad.emit(GamepadButton.rb);
    await tester.pump();
    expect(find.byType(TabDock), findsOneWidget);
    expect(find.byKey(const Key('now-playing-tile')), findsOneWidget);

    harness.gamepad.emit(GamepadButton.lb);
    await tester.pump();
    expect(find.byKey(const Key('library-folders')), findsOneWidget);
  });

  testWidgets('Y opens global search across the library', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = await createHarnessForWidgets(tester, seedDemo: true);
    await pumpHomeDeck(tester, harness);

    harness.gamepad.emit(GamepadButton.y);
    await tester.pump();
    expect(find.byKey(const Key('global-search')), findsOneWidget);
    // Opened with a controller: the on-screen keyboard is up.
    expect(find.byKey(const Key('search-keyboard')), findsOneWidget);
    for (final key in [
      LogicalKeyboardKey.keyS,
      LogicalKeyboardKey.keyT,
      LogicalKeyboardKey.keyA,
      LogicalKeyboardKey.keyR,
    ]) {
      await tester.sendKeyEvent(key);
      await tester.pump();
    }
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('star▏'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('global-search')),
        matching: find.text('Star Pilot'),
      ),
      findsOneWidget,
    );
    // B hides the keyboard, then closes Search.
    harness.gamepad.emit(GamepadButton.b);
    await tester.pump();
    expect(find.byKey(const Key('search-keyboard')), findsNothing);
    harness.gamepad.emit(GamepadButton.b);
    await tester.pump();
    expect(find.byKey(const Key('global-search')), findsNothing);
  });

  testWidgets('search-open-hit Semantics opens Global Search (Ally UIA path)', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = await createHarnessForWidgets(tester);
    await pumpHomeDeck(tester, harness);

    expect(find.byKey(const Key('search-open-hit')), findsOneWidget);
    expect(find.byKey(const Key('global-search')), findsNothing);

    // Dock Search sits under CornerHints for pointer hits; Ally UIA
    // Invoke uses Semantics.onTap (same path as menu/details-open-hit).
    final semantics = tester.ensureSemantics();
    try {
      tester.semantics.tap(find.semantics.byLabel('Open search'));
      await tester.pump();
      expect(find.byKey(const Key('global-search')), findsOneWidget);
      expect(find.byKey(const Key('search-query')), findsOneWidget);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('native openSearch callback opens Global Search', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = await createHarnessForWidgets(tester);
    await pumpHomeDeck(tester, harness);

    // Simulate runner MethodChannel `openSearch` (WH_KEYBOARD_LL path).
    final open = WindowsNativeBridge.onOpenSearch;
    if (open == null) {
      final semantics = tester.ensureSemantics();
      try {
        tester.semantics.tap(find.semantics.byLabel('Open search'));
        await tester.pump();
        expect(find.byKey(const Key('global-search')), findsOneWidget);
        expect(find.byKey(const Key('search-query')), findsOneWidget);
      } finally {
        semantics.dispose();
      }
      return;
    }
    await open();
    await tester.pump();
    expect(find.byKey(const Key('global-search')), findsOneWidget);
    expect(find.byKey(const Key('search-query')), findsOneWidget);
  });

  testWidgets(
    'notifications-open-hit Semantics opens Notifications (Ally UIA path)',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final harness = await createHarnessForWidgets(tester);
      await pumpHomeDeck(tester, harness);

      expect(find.byKey(const Key('notifications-open-hit')), findsOneWidget);
      expect(find.byKey(const Key('notifications-panel')), findsNothing);

      final semantics = tester.ensureSemantics();
      try {
        tester.semantics.tap(find.semantics.byLabel('Open notifications'));
        await tester.pump();
        expect(find.byKey(const Key('notifications-panel')), findsOneWidget);
        expect(find.text('Notifications'), findsWidgets);
        expect(find.text('No notifications'), findsOneWidget);
        expect(find.byKey(const Key('notifications-clear')), findsOneWidget);
        expect(find.byKey(const Key('notifications-close')), findsOneWidget);
      } finally {
        semantics.dispose();
      }

      harness.gamepad.emit(GamepadButton.b);
      await tester.pump();
      expect(find.byKey(const Key('notifications-panel')), findsNothing);
    },
  );

  testWidgets('native openNotifications callback opens Notifications', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = await createHarnessForWidgets(tester);
    await pumpHomeDeck(tester, harness);

    // Simulate runner MethodChannel `openNotifications` (WH_KEYBOARD_LL path).
    final open = WindowsNativeBridge.onOpenNotifications;
    if (open == null) {
      final semantics = tester.ensureSemantics();
      try {
        tester.semantics.tap(find.semantics.byLabel('Open notifications'));
        await tester.pump();
        expect(find.byKey(const Key('notifications-panel')), findsOneWidget);
        expect(find.text('No notifications'), findsOneWidget);
      } finally {
        semantics.dispose();
      }
      return;
    }
    await open();
    await tester.pump();
    expect(find.byKey(const Key('notifications-panel')), findsOneWidget);
    expect(find.text('No notifications'), findsOneWidget);
  });

  testWidgets('OpenNotificationsIntent (T) opens Notifications', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = await createHarnessForWidgets(tester);
    await pumpHomeDeck(tester, harness);

    await tester.sendKeyEvent(LogicalKeyboardKey.keyT);
    await tester.pump();
    expect(find.byKey(const Key('notifications-panel')), findsOneWidget);
    expect(find.text('No notifications'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.byKey(const Key('notifications-panel')), findsNothing);
  });

  testWidgets('friends-open-hit Semantics opens Friends (Ally UIA path)', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = await createHarnessForWidgets(tester);
    await pumpHomeDeck(tester, harness);

    expect(find.byKey(const Key('friends-open-hit')), findsOneWidget);
    expect(find.byKey(const Key('friends-panel')), findsNothing);

    final semantics = tester.ensureSemantics();
    try {
      tester.semantics.tap(find.semantics.byLabel('Open friends'));
      await tester.pump();
      expect(find.byKey(const Key('friends-panel')), findsOneWidget);
      expect(find.text('Friends'), findsWidgets);
      expect(find.text('No friends online'), findsOneWidget);
      expect(find.text('0 pinned'), findsOneWidget);
      expect(find.byKey(const Key('friends-close')), findsOneWidget);
    } finally {
      semantics.dispose();
    }

    harness.gamepad.emit(GamepadButton.b);
    await tester.pump();
    expect(find.byKey(const Key('friends-panel')), findsNothing);
  });

  testWidgets('native openFriends callback opens Friends', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = await createHarnessForWidgets(tester);
    await pumpHomeDeck(tester, harness);

    // Simulate runner MethodChannel `openFriends` (WH_KEYBOARD_LL path).
    final open = WindowsNativeBridge.onOpenFriends;
    if (open == null) {
      final semantics = tester.ensureSemantics();
      try {
        tester.semantics.tap(find.semantics.byLabel('Open friends'));
        await tester.pump();
        expect(find.byKey(const Key('friends-panel')), findsOneWidget);
        expect(find.text('No friends online'), findsOneWidget);
      } finally {
        semantics.dispose();
      }
      return;
    }
    await open();
    await tester.pump();
    expect(find.byKey(const Key('friends-panel')), findsOneWidget);
    expect(find.text('No friends online'), findsOneWidget);
  });

  testWidgets('OpenFriendsIntent (F) opens Friends', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = await createHarnessForWidgets(tester);
    await pumpHomeDeck(tester, harness);

    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.pump();
    expect(find.byKey(const Key('friends-panel')), findsOneWidget);
    expect(find.text('No friends online'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.byKey(const Key('friends-panel')), findsNothing);
  });

  testWidgets('OpenRecentsIntent (D) opens Recents drawer', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = await createHarnessForWidgets(tester);
    await pumpHomeDeck(tester, harness);

    await tester.sendKeyEvent(LogicalKeyboardKey.keyD);
    await tester.pump();
    expect(find.byKey(const Key('recents-drawer')), findsOneWidget);
    expect(find.byKey(const Key('recents-empty')), findsOneWidget);
    expect(find.text('Recents'), findsWidgets);
    expect(find.text('No recent apps'), findsOneWidget);
    expect(find.byKey(const Key('recents-close')), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.byKey(const Key('recents-drawer')), findsNothing);
  });

  testWidgets('native openRecents callback opens Recents', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = await createHarnessForWidgets(tester);
    await pumpHomeDeck(tester, harness);

    // Simulate runner MethodChannel `openRecents` (WH_KEYBOARD_LL path).
    final open = WindowsNativeBridge.onOpenRecents;
    if (open == null) {
      await tester.sendKeyEvent(LogicalKeyboardKey.keyD);
      await tester.pump();
      expect(find.byKey(const Key('recents-drawer')), findsOneWidget);
      expect(find.byKey(const Key('recents-empty')), findsOneWidget);
      return;
    }
    await open();
    await tester.pump();
    expect(find.byKey(const Key('recents-drawer')), findsOneWidget);
    expect(find.byKey(const Key('recents-empty')), findsOneWidget);
  });

  testWidgets('recents-close and B dismiss Recents', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = await createHarnessForWidgets(tester);
    await pumpHomeDeck(tester, harness);

    await tester.sendKeyEvent(LogicalKeyboardKey.keyD);
    await tester.pump();
    expect(find.byKey(const Key('recents-drawer')), findsOneWidget);
    expect(find.byKey(const Key('recents-close')), findsOneWidget);

    await tester.tap(find.byKey(const Key('recents-close')));
    await tester.pump();
    expect(find.byKey(const Key('recents-drawer')), findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.keyD);
    await tester.pump();
    expect(find.byKey(const Key('recents-drawer')), findsOneWidget);
    harness.gamepad.emit(GamepadButton.b);
    await tester.pump();
    expect(find.byKey(const Key('recents-drawer')), findsNothing);
  });

  testWidgets('native dismissOverlay callback closes Friends', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = await createHarnessForWidgets(tester);
    await pumpHomeDeck(tester, harness);

    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.pump();
    expect(find.byKey(const Key('friends-panel')), findsOneWidget);

    // Simulate runner MethodChannel `dismissOverlay` (WH_KEYBOARD_LL Esc).
    final dismiss = WindowsNativeBridge.onDismissOverlay;
    if (dismiss == null) {
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.byKey(const Key('friends-panel')), findsNothing);
      return;
    }
    await dismiss();
    await tester.pump();
    expect(find.byKey(const Key('friends-panel')), findsNothing);
  });

  testWidgets('native dismissOverlay closes Notifications and Search', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = await createHarnessForWidgets(tester);
    await pumpHomeDeck(tester, harness);

    await tester.sendKeyEvent(LogicalKeyboardKey.keyT);
    await tester.pump();
    expect(find.byKey(const Key('notifications-panel')), findsOneWidget);

    final dismiss = WindowsNativeBridge.onDismissOverlay;
    if (dismiss != null) {
      await dismiss();
    } else {
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    }
    await tester.pump();
    expect(find.byKey(const Key('notifications-panel')), findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.keyY);
    await tester.pump();
    expect(find.byKey(const Key('global-search')), findsOneWidget);

    if (dismiss != null) {
      await dismiss();
    } else {
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    }
    await tester.pump();
    expect(find.byKey(const Key('global-search')), findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.keyD);
    await tester.pump();
    expect(find.byKey(const Key('recents-drawer')), findsOneWidget);

    if (dismiss != null) {
      await dismiss();
    } else {
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    }
    await tester.pump();
    expect(find.byKey(const Key('recents-drawer')), findsNothing);
  });

  testWidgets('Games dock tab shows empty chrome (not Placeholder)', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = await createHarnessForWidgets(tester);
    await pumpHomeDeck(tester, harness);

    await tester.tap(find.byKey(const Key('tab-games')));
    await tester.pump();
    expect(find.byKey(const Key('games-tab')), findsOneWidget);
    expect(find.byKey(const Key('games-empty')), findsOneWidget);
    expect(find.text('Games'), findsWidgets);
    expect(find.text('No games yet'), findsOneWidget);
    expect(find.text('Pin games from Library'), findsOneWidget);
    expect(find.text('Placeholder in milestone 1'), findsNothing);
    expect(find.byKey(const Key('dock-games')), findsOneWidget);
  });

  testWidgets(
    'Games / Achievements / Friends empty copy is Semantics-visible (Ally UIA)',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final harness = await createHarnessForWidgets(tester);
      await pumpHomeDeck(tester, harness);

      final semantics = tester.ensureSemantics();
      try {
        await tester.tap(find.byKey(const Key('tab-games')));
        await tester.pump();
        expect(find.byKey(const Key('games-empty')), findsOneWidget);
        expect(find.text('No games yet'), findsOneWidget);
        expect(
          tester.getSemantics(find.byKey(const Key('games-empty'))),
          matchesSemantics(label: 'No games yet'),
        );

        await tester.tap(find.byKey(const Key('tab-achievements')));
        await tester.pump();
        expect(find.byKey(const Key('achievements-empty')), findsOneWidget);
        expect(find.text('No achievements yet'), findsOneWidget);
        expect(
          tester.getSemantics(find.byKey(const Key('achievements-empty'))),
          matchesSemantics(label: 'No achievements yet'),
        );

        await tester.tap(find.byKey(const Key('tab-friends')));
        await tester.pump();
        expect(find.byKey(const Key('friends-empty')), findsOneWidget);
        expect(find.text('No friends online'), findsOneWidget);
        expect(
          tester.getSemantics(find.byKey(const Key('friends-empty'))),
          matchesSemantics(label: 'No friends online'),
        );

        // Open Recents via native bridge (or D from Home) — Shortcuts focus
        // can be gone after dock tab taps, same as Ally idle-hide.
        final openRecents = WindowsNativeBridge.onOpenRecents;
        if (openRecents != null) {
          await openRecents();
        } else {
          await tester.tap(find.byKey(const Key('tab-home')));
          await tester.pump();
          await tester.sendKeyEvent(LogicalKeyboardKey.keyD);
        }
        await tester.pump();
        expect(find.byKey(const Key('recents-empty')), findsOneWidget);
        expect(find.text('No recent apps'), findsOneWidget);
        // Focus/Material may merge overlay chrome; Ally accepts Name containing
        // the empty copy (exact node when container:true boundary wins).
        expect(
          tester.getSemantics(find.byKey(const Key('recents-empty'))).label,
          contains('No recent apps'),
        );
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets('Friends dock tab shows empty chrome (not Placeholder)', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = await createHarnessForWidgets(tester);
    await pumpHomeDeck(tester, harness);

    await tester.tap(find.byKey(const Key('tab-friends')));
    await tester.pump();
    expect(find.byKey(const Key('friends-tab')), findsOneWidget);
    expect(find.byKey(const Key('friends-empty')), findsOneWidget);
    expect(find.text('Friends'), findsWidgets);
    expect(find.text('No friends online'), findsOneWidget);
    expect(find.text('Placeholder in milestone 1'), findsNothing);
    expect(find.byKey(const Key('dock-friends')), findsOneWidget);
  });

  testWidgets('Achievements dock tab shows empty chrome (not Placeholder)', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = await createHarnessForWidgets(tester);
    await pumpHomeDeck(tester, harness);

    await tester.tap(find.byKey(const Key('tab-achievements')));
    await tester.pump();
    expect(find.byKey(const Key('achievements-tab')), findsOneWidget);
    expect(find.byKey(const Key('achievements-empty')), findsOneWidget);
    expect(find.text('Achievements'), findsWidgets);
    expect(find.text('No achievements yet'), findsOneWidget);
    expect(find.text('Placeholder in milestone 1'), findsNothing);
    expect(find.byKey(const Key('dock-achievements')), findsOneWidget);
  });

  testWidgets('GotoAchievementsIntent (C) selects Achievements tab', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = await createHarnessForWidgets(tester);
    await pumpHomeDeck(tester, harness);

    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await tester.pump();
    expect(find.byKey(const Key('achievements-tab')), findsOneWidget);
    expect(find.byKey(const Key('achievements-empty')), findsOneWidget);
    expect(find.text('No achievements yet'), findsOneWidget);
    expect(find.byKey(const Key('dock-achievements')), findsOneWidget);
  });

  testWidgets('native gotoAchievements callback selects Achievements', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = await createHarnessForWidgets(tester);
    await pumpHomeDeck(tester, harness);

    final goto = WindowsNativeBridge.onGotoAchievements;
    if (goto == null) {
      await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
      await tester.pump();
      expect(find.byKey(const Key('achievements-tab')), findsOneWidget);
      expect(find.text('No achievements yet'), findsOneWidget);
      return;
    }
    await goto();
    await tester.pump();
    expect(find.byKey(const Key('achievements-tab')), findsOneWidget);
    expect(find.byKey(const Key('achievements-empty')), findsOneWidget);
    expect(find.text('No achievements yet'), findsOneWidget);
  });

  testWidgets('title pill follows the focused folder and game', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = await createHarnessForWidgets(tester, seedDemo: true);
    await pumpHomeDeck(tester, harness);

    await tester.tap(find.byKey(const Key('tab-allApps')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('folder-snes')));
    await tester.pump();
    expect(
      find.descendant(
        of: find.byKey(const Key('title-pill')),
        matching: find.text('Music Box'),
      ),
      findsOneWidget,
    );
    harness.gamepad.emit(GamepadButton.b);
    await tester.pump();
    expect(
      find.descendant(
        of: find.byKey(const Key('title-pill')),
        matching: find.text('SNES'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('Home title pill shows page dots; Library keeps text title', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = await createHarnessForWidgets(tester, seedDemo: true);
    await pumpHomeDeck(tester, harness);

    // Home: dots live inside the centered pill (not a second under-grid row).
    expect(
      find.descendant(
        of: find.byKey(const Key('title-pill')),
        matching: find.byKey(const ValueKey('page-dot-0')),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('title-pill')),
        matching: find.byKey(const ValueKey('page-dot-1')),
      ),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('page-dot-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('page-dot-1')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('page-dot-1')));
    await tester.pump();
    expect(find.byKey(const Key('home-peek-prev')), findsOneWidget);

    await tester.tap(find.byKey(const Key('tab-allApps')));
    await tester.pump();
    expect(find.byKey(const ValueKey('page-dot-0')), findsNothing);
    expect(find.byKey(const ValueKey('page-dot-1')), findsNothing);
    // Library root: text title (focused folder name), never page dots.
    expect(
      find.descendant(
        of: find.byKey(const Key('title-pill')),
        matching: find.byType(Text),
      ),
      findsWidgets,
    );

    await tester.tap(find.byKey(const Key('folder-snes')));
    await tester.pump();
    expect(find.byKey(const ValueKey('page-dot-0')), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const Key('title-pill')),
        matching: find.text('Music Box'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('Details can add and remove a Library game from Home', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = await createHarnessForWidgets(tester);
    await tester.runAsync(() async {
      await harness.controller.addRecord(
        displayName: 'Shelf only',
        target: windowsTarget(p.join(harness.directory.path, 'Shelf only.exe')),
      );
    });
    await pumpHomeDeck(tester, harness);
    await tester.tap(find.byKey(const Key('tab-allApps')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('folder-native')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('tile-app-1')));
    await tester.pump();
    harness.gamepad.emit(GamepadButton.back);
    await tester.pump();
    // M68: the detail page pins / unpins in place; B returns to the folder.
    expect(find.byKey(const Key('game-detail-page')), findsOneWidget);
    expect(find.text('Pin to Home'), findsOneWidget);
    expect(find.byKey(const Key('game-detail-action-remove')), findsOneWidget);
    await tester.tap(find.byKey(const Key('game-detail-action-pin')));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    expect(harness.controller.isOnHome('app-1'), isTrue);
    expect(find.text('Unpin from Home'), findsOneWidget);
    harness.gamepad.emit(GamepadButton.b);
    await tester.pump();
    expect(find.byKey(const Key('game-detail-page')), findsNothing);
    expect(find.byKey(const Key('folder-interior')), findsOneWidget);
    expect(focusOn(tester, const ValueKey('tile-app-1')), isTrue);

    await tester.tap(find.byKey(const Key('details-open-hit')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('game-detail-action-pin')));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    expect(harness.controller.isOnHome('app-1'), isFalse);
  });

  testWidgets('LB/RB never skip a dock tab', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness, count: 1);
    await pumpHomeDeck(tester, harness);

    harness.gamepad.emit(GamepadButton.rb);
    await tester.pump();
    expect(find.text('Games'), findsOneWidget);
    harness.gamepad.emit(GamepadButton.rb);
    await tester.pump();
    expect(find.text('Achievements'), findsOneWidget);
    harness.gamepad.emit(GamepadButton.rb);
    await tester.pump();
    expect(find.text('Friends'), findsOneWidget);
    harness.gamepad.emit(GamepadButton.rb);
    await tester.pump();
    expect(find.byKey(const Key('library-folders')), findsOneWidget);
    harness.gamepad.emit(GamepadButton.rb);
    await tester.pump();
    expect(find.byKey(const Key('now-playing-tile')), findsOneWidget);
  });

  testWidgets(
    'X on Home does not open Library; B at Library root stays there',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final harness = await createHarnessForWidgets(tester, seedDemo: true);
      await pumpHomeDeck(tester, harness);

      expect(find.byKey(const Key('dock-home')), findsOneWidget);
      harness.gamepad.emit(GamepadButton.x);
      await tester.pump();
      expect(find.byKey(const Key('now-playing-tile')), findsOneWidget);
      expect(find.byKey(const Key('library-folders')), findsNothing);
      expect(find.byKey(const Key('dock-home')), findsOneWidget);

      await tester.tap(find.byKey(const Key('tab-allApps')));
      await tester.pump();
      expect(find.byKey(const Key('dock-allApps')), findsOneWidget);
      expect(find.byKey(const Key('library-folders')), findsOneWidget);
      harness.gamepad.emit(GamepadButton.b);
      await tester.pump();
      expect(find.byKey(const Key('dock-allApps')), findsOneWidget);
      expect(find.byKey(const Key('library-folders')), findsOneWidget);
      expect(find.byKey(const Key('now-playing-tile')), findsNothing);
    },
  );

  testWidgets('Home dock idle-hides then LB reveals and switches tab', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final priorDelay = HomeScreen.dockIdleHideDelay;
    HomeScreen.dockIdleHideDelay = const Duration(milliseconds: 800);
    addTearDown(() => HomeScreen.dockIdleHideDelay = priorDelay);

    final harness = await createHarnessForWidgets(tester);
    await pumpHomeDeck(tester, harness);

    expect(find.byType(TabDock), findsOneWidget);
    expect(find.byKey(const Key('dock-home')), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 850));
    expect(find.byType(TabDock), findsNothing);
    expect(find.byKey(const Key('dock-reveal-hit')), findsOneWidget);

    harness.gamepad.emit(GamepadButton.lb);
    await tester.pump();
    // LB wraps Home → Library (allApps); dock must be visible again.
    expect(find.byType(TabDock), findsOneWidget);
    expect(find.byKey(const Key('dock-allApps')), findsOneWidget);
  });

  testWidgets('Home dock idle-hides then PageDown reveals and advances tab', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final priorDelay = HomeScreen.dockIdleHideDelay;
    HomeScreen.dockIdleHideDelay = const Duration(milliseconds: 800);
    addTearDown(() => HomeScreen.dockIdleHideDelay = priorDelay);

    final harness = await createHarnessForWidgets(tester);
    await pumpHomeDeck(tester, harness);

    await tester.pump(const Duration(milliseconds: 850));
    expect(find.byType(TabDock), findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await tester.pump();
    expect(find.byType(TabDock), findsOneWidget);
    expect(find.byKey(const Key('dock-games')), findsOneWidget);

    // Second PageDown must keep the dock mounted (no opacity remount / UIA 0).
    await tester.pump(const Duration(milliseconds: 1));
    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await tester.pump();
    expect(find.byType(TabDock), findsOneWidget);
    expect(find.byKey(const Key('dock-achievements')), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byType(TabDock), findsOneWidget);
  });

  testWidgets(
    'Library root dock idle-hides; bottom hit reveals without tab change',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final priorDelay = HomeScreen.dockIdleHideDelay;
      HomeScreen.dockIdleHideDelay = const Duration(milliseconds: 800);
      addTearDown(() => HomeScreen.dockIdleHideDelay = priorDelay);

      final harness = await createHarnessForWidgets(tester, seedDemo: true);
      await pumpHomeDeck(tester, harness);

      await tester.tap(find.byKey(const Key('tab-allApps')));
      await tester.pump();
      expect(find.byKey(const Key('dock-allApps')), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 850));
      expect(find.byType(TabDock), findsNothing);

      await tester.tap(find.byKey(const Key('dock-reveal-hit')));
      await tester.pump();
      expect(find.byType(TabDock), findsOneWidget);
      expect(find.byKey(const Key('dock-allApps')), findsOneWidget);
      expect(find.byKey(const Key('library-folders')), findsOneWidget);
    },
  );

  testWidgets(
    'dock-reveal-hit native peer shows while the dock is hidden and reveals '
    'it without moving focus',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final semantics = tester.ensureSemantics();

      final harness = await createHarnessForWidgets(tester, seedDemo: true);
      await pumpHomeDeck(tester, harness);
      await tester.pump();
      expect(find.byType(TabDock), findsOneWidget);
      expect(HomeScreen.dockRevealPeerVisible, isFalse);

      // Let the real idle delay elapse.
      await tester.pump(
        HomeScreen.dockIdleHideDelay + const Duration(milliseconds: 100),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(TabDock), findsNothing);
      expect(HomeScreen.dockRevealPeerVisible, isTrue);

      // The Flutter strip is one leaf button (no nameless tap child).
      final node = tester.getSemantics(
        find.byKey(const Key('dock-reveal-hit')),
      );
      expect(node.label, 'Show tabs');
      expect(node.childrenCount, 0);
      expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
      semantics.dispose();

      final focus = FocusManager.instance.primaryFocus;
      final layout = HomeScreen.homeLayoutPeerStatus;
      expect(layout, contains('focus='));
      final launches = harness.adapter.launchCount;

      // Native peer Invoke: dock back, same tab, same focus, no launch.
      WindowsNativeBridge.onDockRevealPeer!();
      await tester.pump();
      expect(find.byType(TabDock), findsOneWidget);
      expect(find.byKey(const Key('dock-home')), findsOneWidget);
      expect(HomeScreen.dockRevealPeerVisible, isFalse);
      await tester.pump(const Duration(milliseconds: 300));
      expect(FocusManager.instance.primaryFocus, same(focus));
      expect(HomeScreen.homeLayoutPeerStatus, layout);
      expect(harness.adapter.launchCount, launches);

      // A stale Invoke while the dock is up is a no-op.
      WindowsNativeBridge.onDockRevealPeer!();
      await tester.pump();
      expect(find.byType(TabDock), findsOneWidget);

      // Idle re-hides and the peer returns.
      await tester.pump(
        HomeScreen.dockIdleHideDelay + const Duration(milliseconds: 100),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(TabDock), findsNothing);
      expect(HomeScreen.dockRevealPeerVisible, isTrue);

      // An overlay hides the peer, and an Invoke then does nothing.
      await tester.sendKeyEvent(LogicalKeyboardKey.equal);
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsOneWidget);
      await tester.pump();
      expect(HomeScreen.dockRevealPeerVisible, isFalse);
      WindowsNativeBridge.onDockRevealPeer!();
      await tester.pump();
      expect(find.byKey(const Key('tile-menu')), findsOneWidget);
    },
  );

  testWidgets('Inside Library folder bottom hit force-shows dock', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = await createHarnessForWidgets(tester, seedDemo: true);
    await pumpHomeDeck(tester, harness);

    await tester.tap(find.byKey(const Key('tab-allApps')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('folder-snes')));
    await tester.pump();
    expect(find.byKey(const Key('folder-interior')), findsOneWidget);
    expect(find.byType(TabDock), findsNothing);
    expect(find.byKey(const Key('dock-reveal-hit')), findsOneWidget);

    await tester.tap(find.byKey(const Key('dock-reveal-hit')));
    await tester.pump();
    expect(find.byType(TabDock), findsOneWidget);
    expect(find.byKey(const Key('folder-interior')), findsOneWidget);
    expect(find.byKey(const Key('dock-allApps')), findsOneWidget);
  });

  testWidgets(
    'Inside Library folder PageDown force-shows dock without leaving',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final harness = await createHarnessForWidgets(tester, seedDemo: true);
      await pumpHomeDeck(tester, harness);

      await tester.tap(find.byKey(const Key('tab-allApps')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('folder-snes')));
      await tester.pump();
      expect(find.byKey(const Key('folder-interior')), findsOneWidget);
      expect(find.byType(TabDock), findsNothing);

      await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
      await tester.pump();
      // First PageDown remounts TabDock while staying in the folder.
      expect(find.byType(TabDock), findsOneWidget);
      expect(find.byKey(const Key('folder-interior')), findsOneWidget);
      expect(find.byKey(const Key('dock-allApps')), findsOneWidget);

      // Second PageDown exits folder and advances the tab.
      await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
      await tester.pump();
      expect(find.byType(TabDock), findsOneWidget);
      expect(find.byKey(const Key('folder-interior')), findsNothing);
    },
  );

  testWidgets('Delete still unpins Home tile after dock idle-hides', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final priorDelay = HomeScreen.dockIdleHideDelay;
    HomeScreen.dockIdleHideDelay = const Duration(milliseconds: 800);
    addTearDown(() => HomeScreen.dockIdleHideDelay = priorDelay);

    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness, count: 1);
    await pumpHomeDeck(tester, harness);

    expect(harness.controller.isOnHome('app-1'), isTrue);
    await tester.tap(find.byKey(const ValueKey('tile-app-1')));
    await tester.pump();
    expect(focusOn(tester, const ValueKey('tile-app-1')), isTrue);

    await tester.pump(const Duration(milliseconds: 850));
    expect(find.byType(TabDock), findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });
    await tester.pump();

    expect(harness.controller.isOnHome('app-1'), isFalse);
    expect(harness.controller.home.slots, isNot(contains('app-1')));
  });
}
