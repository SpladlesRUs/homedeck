import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/gamepad.dart';
import 'package:homedeck/core/models/home_deck_state.dart';
import 'package:homedeck/core/motion.dart';
import 'package:homedeck/platform/windows_native_bridge.dart';
import 'package:homedeck/ui/home_screen.dart';
import 'package:homedeck/ui/library_view.dart';
import 'package:homedeck/ui/page_motion.dart';
import 'package:homedeck/ui/settings_stub.dart';
import 'package:homedeck/ui/settled_art.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../helpers/test_harness.dart';

void _setView(
  WidgetTester tester, {
  Size size = const Size(1280, 800),
  double dpr = 1,
}) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = dpr;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _press(
  WidgetTester tester,
  Harness harness,
  GamepadButton button,
) async {
  harness.gamepad.emit(button);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

Future<void> _pumpMore(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump();
  }
}

/// Lets the async preference write behind a setting finish, and the
/// confirm debounce (220 ms of wall time) pass before the next A.
Future<void> _flush(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 260)),
  );
  await _pumpMore(tester);
}

/// [count] Library-only games ("Game 01" …) in the native folder.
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

Future<void> _openSettings(WidgetTester tester, Harness harness) async {
  await _press(tester, harness, GamepadButton.start);
  await tester.ensureVisible(find.byKey(const Key('menu-settings')));
  await tester.pump();
  await tester.tap(find.byKey(const Key('menu-settings')));
  await tester.pump();
  expect(find.byKey(const Key('settings-panel')), findsOneWidget);
}

Future<void> _closeSettings(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.escape);
  await _pumpMore(tester);
  expect(find.byKey(const Key('settings-panel')), findsNothing);
}

/// True when primary focus sits inside the widget keyed [id].
bool _focusOn(String id) {
  final context = FocusManager.instance.primaryFocus?.context;
  if (context == null) {
    return false;
  }
  var found = context.widget.key == Key(id);
  context.visitAncestorElements((element) {
    if (element.widget.key == Key(id)) {
      found = true;
      return false;
    }
    return true;
  });
  return found;
}

Future<void> _focusRow(WidgetTester tester, String id) async {
  for (var i = 0; i < 60 && !_focusOn(id); i++) {
    await sendArrow(tester, LogicalKeyboardKey.arrowDown);
  }
  expect(_focusOn(id), isTrue, reason: 'D-pad reaches $id');
}

String _value(WidgetTester tester, String id) =>
    tester.widget<Text>(find.byKey(Key('$id-value'))).data!;

bool _switchOn(WidgetTester tester, String id) => tester
    .widget<SwitchListTile>(
      find.descendant(
        of: find.byKey(Key(id)),
        matching: find.byType(SwitchListTile),
      ),
    )
    .value;

Rect _settingsViewport(WidgetTester tester) => tester.getRect(
  find
      .descendant(
        of: find.byKey(const Key('settings-panel')),
        matching: find.byType(Scrollable),
      )
      .first,
);

void _expectInside(WidgetTester tester, String id, String when) {
  final viewport = _settingsViewport(tester);
  final row = tester.getRect(find.byKey(Key(id)));
  expect(
    row.top,
    greaterThanOrEqualTo(viewport.top - 0.5),
    reason: '$id top inside the Settings viewport $when',
  );
  expect(
    row.bottom,
    lessThanOrEqualTo(viewport.bottom + 0.5),
    reason: '$id bottom inside the Settings viewport $when',
  );
}

Iterable<RenderPageMotion> _motions(WidgetTester tester) =>
    tester.renderObjectList<RenderPageMotion>(
      find.byWidgetPredicate((w) => w.runtimeType.toString() == '_PaintMotion'),
    );

/// The folder hero portrait layer showing [appId] (keyed `<id>|<cover>`).
Finder _portrait(String appId) => find.byWidgetPredicate(
  (w) =>
      w is Align &&
      w.key is ValueKey<Object?> &&
      '${(w.key! as ValueKey<Object?>).value}'.startsWith('$appId|'),
);

bool _anyMoving(WidgetTester tester) =>
    _motions(tester).any((motion) => motion.moving);

void main() {
  testWidgets('the Motion rows show the pre-M95 defaults; their peers only '
      'while Settings is open', (tester) async {
    _setView(tester);
    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness);
    await pumpHomeDeck(tester, harness);

    expect(
      HomeScreen.motionPeerStatus,
      'transition=off heroes=on settle=standard played=0 last=none',
    );
    expect(HomeScreen.motionRowPeerNames, ['', '', '']);
    await _openSettings(tester, harness);
    expect(find.byKey(const Key('settings-motion-heading')), findsOneWidget);
    expect(_value(tester, kSettingsPageTransitionId), 'Off');
    expect(_switchOn(tester, kSettingsAnimateHeroesId), isTrue);
    expect(_value(tester, kSettingsArtSettleId), 'Standard');
    expect(HomeScreen.motionRowPeerNames, [
      'Page transition: Off',
      'Animate heroes: On',
      'Art settle: Standard',
    ]);
    await _closeSettings(tester);
    expect(HomeScreen.motionRowPeerNames, ['', '', '']);
    final json = harness.controller.state.toJson();
    expect(json.containsKey('pageTransition'), isFalse);
    expect(json.containsKey('animateHeroes'), isFalse);
    expect(json.containsKey('artSettle'), isFalse);
    expect(harness.adapter.launchCount, 0);
  });

  testWidgets('D-pad + A cycle Page transition and Art settle and toggle '
      'Animate heroes; focus stays on the row, nothing launches, values are '
      'saved', (tester) async {
    _setView(tester);
    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness);
    await pumpHomeDeck(tester, harness);
    await _openSettings(tester, harness);

    await _focusRow(tester, kSettingsPageTransitionId);
    for (final expected in ['Slide', 'Pop', 'Off', 'Slide', 'Pop']) {
      await _press(tester, harness, GamepadButton.a);
      await _flush(tester);
      expect(_value(tester, kSettingsPageTransitionId), expected);
      expect(_focusOn(kSettingsPageTransitionId), isTrue);
    }
    expect(harness.controller.state.pageTransition, kPageTransitionPop);

    await _focusRow(tester, kSettingsAnimateHeroesId);
    await _press(tester, harness, GamepadButton.a);
    await _flush(tester);
    expect(_switchOn(tester, kSettingsAnimateHeroesId), isFalse);
    expect(_focusOn(kSettingsAnimateHeroesId), isTrue);

    await _focusRow(tester, kSettingsArtSettleId);
    await _press(tester, harness, GamepadButton.a);
    await _flush(tester);
    await _press(tester, harness, GamepadButton.a);
    await _flush(tester);
    expect(_value(tester, kSettingsArtSettleId), 'Slow');
    expect(
      tester
          .widget<Text>(find.byKey(const Key('$kSettingsArtSettleId-hint')))
          .data,
      kArtSettleHint,
    );
    expect(_focusOn(kSettingsArtSettleId), isTrue);
    expect(find.byKey(const Key('settings-panel')), findsOneWidget);

    expect(HomeScreen.motionRowPeerNames, [
      'Page transition: Pop',
      'Animate heroes: Off',
      'Art settle: Slow',
    ]);
    expect(
      HomeScreen.motionPeerStatus,
      'transition=pop heroes=off settle=slow played=0 last=none',
    );
    // Saved: a restart reads the same values back.
    final saved = HomeDeckState.fromJson(harness.controller.state.toJson());
    expect(saved.pageTransition, kPageTransitionPop);
    expect(saved.animateHeroes, isFalse);
    expect(saved.artSettle, kArtSettleSlow);
    expect(harness.adapter.launchCount, 0);
  });

  testWidgets('the row peers cycle / toggle only while Settings is open, and '
      'detach on dispose', (tester) async {
    _setView(tester);
    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness);
    await pumpHomeDeck(tester, harness);

    final peer = WindowsNativeBridge.onMotionPeer!;
    peer('transition');
    await _flush(tester);
    expect(harness.controller.state.pageTransition, kPageTransitionOff);

    await _openSettings(tester, harness);
    peer('transition');
    await _flush(tester);
    peer('heroes');
    await _flush(tester);
    peer('settle');
    await _flush(tester);
    peer('bogus');
    await _flush(tester);
    expect(_value(tester, kSettingsPageTransitionId), 'Slide');
    expect(_switchOn(tester, kSettingsAnimateHeroesId), isFalse);
    expect(_value(tester, kSettingsArtSettleId), 'Calm');
    expect(HomeScreen.motionRowPeerNames, [
      'Page transition: Slide',
      'Animate heroes: Off',
      'Art settle: Calm',
    ]);
    expect(find.byKey(const Key('settings-panel')), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(WindowsNativeBridge.onMotionPeer, isNull);
    expect(PageMotion.onPlayed, isNull);
    expect(HomeScreen.motionPeerStatus, isEmpty);
    expect(HomeScreen.motionRowPeerNames, ['', '', '']);
    expect(harness.adapter.launchCount, 0);
  });

  testWidgets('Pop on Standard Home: a page turn pops in, paint-only (tiles '
      'already at their settled rectangles), and motion-state records it', (
    tester,
  ) async {
    _setView(tester);
    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness);
    await tester.runAsync(
      () => harness.controller.setPageTransition(kPageTransitionPop),
    );
    await pumpHomeDeck(tester, harness);
    await _press(tester, harness, GamepadButton.dpadRight);
    expect(focusOn(tester, const ValueKey('tile-app-1')), isTrue);
    expect(_anyMoving(tester), isFalse);

    await _press(tester, harness, GamepadButton.rsRight);
    // 50 ms into the 220 ms transition.
    expect(_anyMoving(tester), isTrue);
    final empty = find.byKey(const ValueKey('home-slot-15'));
    final mid = tester.getRect(empty);
    await tester.pump(kPageTransitionDuration);
    expect(_anyMoving(tester), isFalse);
    expect(tester.getRect(empty), mid);
    await _pumpMore(tester);
    expect(
      HomeScreen.motionPeerStatus,
      'transition=pop heroes=on settle=standard played=1 '
      'last=home page=2/2 style=pop',
    );

    await _press(tester, harness, GamepadButton.rsLeft);
    expect(_anyMoving(tester), isTrue);
    await tester.pump(kPageTransitionDuration);
    await _pumpMore(tester);
    expect(HomeScreen.motionPeerStatus, contains('played=2 '));
    expect(
      HomeScreen.motionPeerStatus,
      endsWith(
        'last=home page=1/2 '
        'style=pop',
      ),
    );
    expect(focusOn(tester, const ValueKey('tile-app-1')), isTrue);
    expect(harness.adapter.launchCount, 0);
  });

  testWidgets('Off (the default): Home and Library page turns never animate', (
    tester,
  ) async {
    _setView(tester);
    final harness = await _libraryOnly(tester, 30);
    await pumpHomeDeck(tester, harness);
    await _openNativeFolder(tester);
    await _press(tester, harness, GamepadButton.rsDown);
    expect(_anyMoving(tester), isFalse);
    await tester.pump(kPageTransitionDuration);
    await _pumpMore(tester);
    expect(HomeScreen.motionPeerStatus, contains('played=0 last=none'));
    expect(harness.adapter.launchCount, 0);
  });

  testWidgets('Slide in a Library folder: D-pad paging slides, opening '
      'another folder does not, A still launches the focused game once', (
    tester,
  ) async {
    _setView(tester);
    final harness = await _libraryOnly(tester, 30);
    await tester.runAsync(
      () => harness.controller.setPageTransition(kPageTransitionSlide),
    );
    await pumpHomeDeck(tester, harness);
    await tester.tap(find.byKey(const Key('tab-allApps')));
    await tester.pump();
    expect(_anyMoving(tester), isFalse);
    await tester.tap(find.byKey(const Key('folder-native')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    // Entering a folder is not a page turn.
    expect(_anyMoving(tester), isFalse);

    await _press(tester, harness, GamepadButton.rsDown);
    expect(_anyMoving(tester), isTrue);
    await tester.pump(kPageTransitionDuration);
    await _pumpMore(tester);
    expect(
      HomeScreen.motionPeerStatus,
      endsWith('played=1 last=library-folder page=2/4 style=slide'),
    );
    final focused = find.byKey(const ValueKey('tile-app-10'));
    expect(focusOn(tester, const ValueKey('tile-app-10')), isTrue);
    expect(tester.getRect(focused).isEmpty, isFalse);

    await _press(tester, harness, GamepadButton.a);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await _pumpMore(tester);
    expect(harness.adapter.launched, hasLength(1));
    expect(harness.adapter.launched.single.value, endsWith('Game 10.exe'));
  });

  testWidgets('Pop in a Library folder at 960x600 @ 150 %: the focused tile '
      'is inside the folder viewport after every frame of the turn', (
    tester,
  ) async {
    _setView(tester, size: const Size(1440, 900), dpr: 1.5);
    final harness = await _libraryOnly(tester, 30);
    await tester.runAsync(
      () => harness.controller.setPageTransition(kPageTransitionPop),
    );
    await pumpHomeDeck(tester, harness);
    await _openNativeFolder(tester);
    await _press(tester, harness, GamepadButton.dpadDown);
    await _press(tester, harness, GamepadButton.dpadDown);
    final viewportFinder = find
        .descendant(
          of: find.byKey(const Key('folder-interior-scroll')),
          matching: find.byType(Scrollable),
        )
        .first;
    for (var turn = 0; turn < 2; turn++) {
      harness.gamepad.emit(GamepadButton.rsDown);
      for (var frame = 0; frame < 8; frame++) {
        await tester.pump(const Duration(milliseconds: 40));
        final node = FocusManager.instance.primaryFocus!;
        final tile = node.rect;
        final viewport = tester.getRect(viewportFinder);
        expect(tile.top, greaterThanOrEqualTo(viewport.top - 0.5));
        expect(tile.bottom, lessThanOrEqualTo(viewport.bottom + 0.5));
      }
    }
    expect(tester.takeException(), isNull);
    expect(harness.adapter.launchCount, 0);
  });

  testWidgets('Animate heroes off cuts the backdrop and folder portrait; '
      'Art settle feeds both settle delays', (tester) async {
    _setView(tester);
    final harness = await _libraryOnly(tester, 6);
    await pumpHomeDeck(tester, harness);
    await _openNativeFolder(tester);

    Iterable<AnimatedSwitcher> switchers() =>
        tester.widgetList<AnimatedSwitcher>(find.byType(AnimatedSwitcher));
    Iterable<SettledArt<Object?>> settled() => tester
        .widgetList(find.byWidgetPredicate((w) => w is SettledArt))
        .cast<SettledArt<Object?>>();
    expect(
      switchers().map((s) => s.duration),
      containsAll([
        const Duration(milliseconds: 280),
        const Duration(milliseconds: 420),
      ]),
    );
    expect(
      settled().map((s) => s.delay),
      contains(const Duration(milliseconds: 120)),
    );

    await tester.runAsync(() async {
      await harness.controller.setAnimateHeroes(false);
      await harness.controller.setArtSettle(kArtSettleSlow);
    });
    await _pumpMore(tester);
    expect(
      switchers().map((s) => s.duration),
      isNot(contains(const Duration(milliseconds: 280))),
    );
    expect(
      switchers().map((s) => s.duration),
      isNot(contains(const Duration(milliseconds: 420))),
    );
    // The Home / Library backdrop waits the Slow delay.
    expect(
      settled().map((s) => s.delay),
      contains(backdropSettleFor(kArtSettleSlow)),
    );
    expect(harness.adapter.launchCount, 0);
  });

  testWidgets('Art settle Slow: the folder portrait follows focus only after '
      '1 s (Standard: 0.35 s)', (tester) async {
    _setView(tester);
    final harness = await _libraryOnly(tester, 6);
    await pumpHomeDeck(tester, harness);
    // The harness zeroes the folder settle; use the real delays here.
    FolderHero.settle = const Duration(milliseconds: 350);
    await tester.runAsync(
      () => harness.controller.setArtSettle(kArtSettleSlow),
    );
    await _openNativeFolder(tester);
    await tester.pump(const Duration(seconds: 2));
    expect(_portrait('app-1'), findsOneWidget);

    await _press(tester, harness, GamepadButton.dpadRight);
    expect(focusOn(tester, const ValueKey('tile-app-2')), isTrue);
    await tester.pump(const Duration(milliseconds: 600));
    expect(_portrait('app-2'), findsNothing);
    // 1 s folder settle, then the portrait's own 120 ms swap delay and fade.
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump(const Duration(milliseconds: 500));
    expect(_portrait('app-2'), findsOneWidget);

    await tester.runAsync(
      () => harness.controller.setArtSettle(kArtSettleStandard),
    );
    await _pumpMore(tester);
    await _press(tester, harness, GamepadButton.dpadRight);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 600));
    expect(_portrait('app-3'), findsOneWidget);
    expect(harness.adapter.launchCount, 0);
  });

  // Every Motion row changes its value, and Page transition / Art settle
  // also change their description (and so possibly their height). The
  // focused row must stay fully inside the Settings viewport after every
  // layout, by D-pad + A and by the native peers.
  for (final (size, dpr) in [
    (const Size(1280, 800), 1.0),
    (const Size(1440, 900), 1.5),
  ]) {
    final label =
        '${size.width ~/ dpr}x${size.height ~/ dpr} @ ${(dpr * 96).round()} DPI';
    for (final route in ['keys', 'peers']) {
      testWidgets('each Motion row stays fully inside the Settings viewport '
          'through every value ($route, $label)', (tester) async {
        _setView(tester, size: size, dpr: dpr);
        final harness = await createHarnessForWidgets(tester);
        await addSampleAppsForWidgets(tester, harness);
        await pumpHomeDeck(tester, harness);
        await _openSettings(tester, harness);
        const rows = {
          kSettingsPageTransitionId: 'transition',
          kSettingsAnimateHeroesId: 'heroes',
          kSettingsArtSettleId: 'settle',
        };
        for (final MapEntry(key: id, value: peer) in rows.entries) {
          await _focusRow(tester, id);
          _expectInside(tester, id, 'when focused');
          final height = tester.getSize(find.byKey(Key(id))).height;
          for (var i = 0; i < 4; i++) {
            if (route == 'keys') {
              await tester.sendKeyEvent(LogicalKeyboardKey.enter);
            } else {
              WindowsNativeBridge.onMotionPeer!(peer);
            }
            for (var frame = 0; frame < 4; frame++) {
              await tester.pump();
              _expectInside(tester, id, 'after change ${i + 1}, frame $frame');
            }
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 260)),
            );
            for (var frame = 0; frame < 4; frame++) {
              await tester.pump();
              _expectInside(
                tester,
                id,
                'after change ${i + 1}, saved, '
                'frame $frame',
              );
            }
            expect(_focusOn(id), isTrue);
            // A new value never changes the row's height.
            expect(tester.getSize(find.byKey(Key(id))).height, height);
          }
        }
        expect(tester.takeException(), isNull);
        expect(harness.adapter.launchCount, 0);
      });
    }
  }

  testWidgets('a Motion row stays inside the viewport when the window '
      'shrinks to 960x600 @ 150 % with the row focused', (tester) async {
    _setView(tester);
    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness);
    await pumpHomeDeck(tester, harness);
    await _openSettings(tester, harness);
    await _focusRow(tester, kSettingsArtSettleId);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await _flush(tester);
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.5;
    await _pumpMore(tester);
    await tester.pump(const Duration(milliseconds: 50));
    _expectInside(tester, kSettingsArtSettleId, 'after the shrink');
    expect(tester.takeException(), isNull);
  });
}
