import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/appearance.dart';
import 'package:homedeck/core/border_colors.dart';
import 'package:homedeck/core/game_art.dart';
import 'package:homedeck/core/game_art_cache.dart';
import 'package:homedeck/core/gamepad.dart';
import 'package:homedeck/core/icon_cache.dart';
import 'package:homedeck/core/library_controller.dart';
import 'package:homedeck/core/models/app_platform.dart';
import 'package:homedeck/core/models/launch_target.dart';
import 'package:homedeck/core/placeholder_png.dart';
import 'package:homedeck/core/preferences_repository.dart';
import 'package:homedeck/ui/app_tile.dart';
import 'package:homedeck/ui/home_screen.dart';
import 'package:homedeck/ui/menu_chrome.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../helpers/test_harness.dart';

void _desktop(WidgetTester tester) {
  tester.view.physicalSize = const Size(1280, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.runAsync(() async {
    await Future<void>.delayed(const Duration(milliseconds: 50));
  });
  await tester.pump();
}

Future<void> _openPanel(WidgetTester tester, Harness harness, String id) async {
  harness.gamepad.emit(GamepadButton.start);
  await tester.pump();
  final item = find.byKey(Key('menu-$id'));
  await tester.ensureVisible(item);
  await tester.tap(item);
  await tester.pump();
  expect(find.byKey(Key('$id-panel')), findsOneWidget);
}

int _dockBlurs(WidgetTester tester) => find
    .descendant(of: find.byType(TabDock), matching: find.byType(BackdropFilter))
    .evaluate()
    .length;

void main() {
  testWidgets('D-pad picks a preset, A applies it once and the theme follows', (
    tester,
  ) async {
    _desktop(tester);
    final harness = await createHarnessForWidgets(tester);
    await pumpHomeDeck(tester, harness);
    expect(HomeScreen.appearancePeerStatus, startsWith('accent=#7AE7FF '));

    await _openPanel(tester, harness, 'theme-editor');
    expect(find.textContaining('stub'), findsNothing);
    await sendArrow(tester, LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await _settle(tester);
    // A repeated Enter inside the dedupe window must not apply again.
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await _settle(tester);

    final prefs = harness.controller.state.appearance;
    expect(prefs.preset, kThemePresets[1].id);
    expect(prefs.accent, kThemePresets[1].accent);
    expect(find.byKey(const Key('theme-editor-panel')), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 400));
    final theme = Theme.of(tester.element(find.byType(HomeScreen)));
    expect(theme.colorScheme.primary, Color(kThemePresets[1].accent));
    expect(
      HomeScreen.appearancePeerStatus,
      contains('accent=${hexColor(kThemePresets[1].accent)} '),
    );

    // Right on the accent row edits it and marks the theme custom.
    final accentRow = kThemePresets.length;
    for (var i = 1; i < accentRow; i++) {
      await sendArrow(tester, LogicalKeyboardKey.arrowDown);
    }
    await sendArrow(tester, LogicalKeyboardKey.arrowRight);
    await _settle(tester);
    expect(harness.controller.state.appearance.preset, 'custom');

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.byKey(const Key('theme-editor-panel')), findsNothing);
  });

  testWidgets('glass blur, background opacity, font and platform badges', (
    tester,
  ) async {
    _desktop(tester);
    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness, count: 2);
    await pumpHomeDeck(tester, harness);

    expect(_dockBlurs(tester), 1);
    final dim = tester.widget<ColoredBox>(
      find.byKey(const Key('backdrop-dim')).first,
    );
    expect(dim.color.a, closeTo(0.25 * 0.9, 0.01));
    expect(find.byType(PlatformBadge), findsNWidgets(2));
    expect(find.text('PC'), findsNWidgets(2));

    await tester.runAsync(() async {
      await harness.controller.updateAppearance(
        (s) => s.copyWith(
          glassBlur: false,
          backgroundOpacity: 0,
          fontSelection: 'rounded',
          darkModePlatformIcons: false,
        ),
      );
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(_dockBlurs(tester), 0);
    expect(find.byKey(const Key('backdrop-dim')), findsNothing);
    expect(find.byType(PlatformBadge), findsNothing);
    final theme = Theme.of(tester.element(find.byType(HomeScreen)));
    expect(theme.textTheme.bodyMedium!.fontFamily, 'Nunito');
    expect(
      HomeScreen.appearancePeerStatus,
      allOf(
        contains('font=rounded '),
        contains('blur=0 '),
        contains('bgopacity=0 '),
        contains('icons=off'),
      ),
    );
  });

  testWidgets('one backdrop blur while an overlay is up', (tester) async {
    _desktop(tester);
    final harness = await createHarnessForWidgets(tester);
    await pumpHomeDeck(tester, harness);
    await _openPanel(tester, harness, 'glass-blur');
    // The dock drops its own filter; the overlay sheet is the only one.
    expect(find.byType(BackdropFilter), findsOneWidget);
    expect(find.byKey(const Key('overlay-glass')), findsOneWidget);
  });

  testWidgets('dynamic borders tint the focused ring from its art', (
    tester,
  ) async {
    _desktop(tester);
    final reads = <String>[];
    final saved = HomeScreen.borderColorReader;
    HomeScreen.borderColorReader = (path) async {
      reads.add(path);
      return const Color(0xFF22CC44);
    };
    addTearDown(() => HomeScreen.borderColorReader = saved);

    final tmp = Directory.systemTemp.createTempSync('homedeck_border_ui_');
    addTearDown(() {
      // The tap launches the game, so the M76 Jump back in strip shows its
      // cover from this folder; on Windows the image read can still hold
      // the file open here.
      try {
        tmp.deleteSync(recursive: true);
      } on FileSystemException {
        // Temp folder; the OS cleans it up.
      }
    });
    final cache = p.join(tmp.path, 'Steam', 'appcache', 'librarycache');
    File(p.join(cache, '620_library_600x900.jpg'))
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync(placeholderPng);
    final art = GameArtCache(
      discoverRoots: () => discoverArtRootsSync(
        steamRoots: [p.join(tmp.path, 'Steam')],
        gogWebcacheRoots: const [],
      ),
    );
    final harness = await createHarnessForWidgets(tester, art: art);
    await tester.runAsync(() async {
      await harness.controller.addRecord(
        displayName: 'Portal 2',
        target: LaunchTarget(
          platform: AppPlatform.windows,
          kind: LaunchTargetKind.windowsUri,
          value: 'steam://rungameid/620',
        ),
        pinToHome: true,
        homeSlot: 0,
      );
      await harness.controller.updateAppearance(
        (s) => s.copyWith(dynamicBorders: true),
      );
    });
    await pumpHomeDeck(tester, harness);
    await tester.tap(find.byKey(const ValueKey('tile-app-1')));
    for (var i = 0; i < 4; i++) {
      await _settle(tester);
    }

    expect(reads, [p.join(cache, '620_library_600x900.jpg')]);
    expect(HomeScreen.appearancePeerStatus, contains('borders=on'));
    expect(HomeScreen.appearancePeerStatus, endsWith('ring=#22CC44'));
  });

  test('appearance survives a relaunch', () async {
    final harness = await createHarness();
    var state = harness.controller.state;
    for (final action in ['accent', 'blur', 'bgopacity', 'borders']) {
      state = applyAppearancePeer(state, action)!;
    }
    final changed = state;
    await harness.controller.updateAppearance((_) => changed);
    final relaunched = LibraryController(
      adapter: harness.adapter,
      preferences: PreferencesRepository(harness.paths),
      icons: IconCache(harness.paths),
    );
    await relaunched.load();
    expect(relaunched.state.appearance, changed.appearance);
    expect(relaunched.state.glassBlur, changed.glassBlur);
    expect(relaunched.state.backgroundOpacity, 50);
    expect(relaunched.state.dynamicBorders, isTrue);
    expect(
      HomeDeckAppearance.fromState(relaunched.state).status(),
      HomeDeckAppearance.fromState(changed).status(),
    );
  });

  test('BorderColorCache keeps the newest colours only', () async {
    final cache = BorderColorCache(
      reader: (path) async => const Color(0xFF010203),
      capacity: 2,
    );
    for (final path in ['a', 'b', 'c']) {
      cache.colorFor(path);
      await cache.idle;
    }
    expect(cache.colorFor('a', schedule: false), isNull);
    expect(cache.colorFor('c', schedule: false), const Color(0xFF010203));
    cache.dispose();
  });
}
