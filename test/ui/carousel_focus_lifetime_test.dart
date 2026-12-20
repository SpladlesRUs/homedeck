import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/gamepad.dart';
import 'package:homedeck/core/start_page.dart';
import 'package:homedeck/platform/windows_native_bridge.dart';
import 'package:homedeck/ui/carousel_home.dart';
import 'package:homedeck/ui/home_screen.dart';
import 'package:homedeck/ui/library_view.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_harness.dart';

// Inject saved production accessibility callbacks. These tests establish Dart
// callback ownership, not native UIA delivery or physical controller timing.
VoidCallback _focus(WidgetTester tester, String key) => tester
    .widget<Semantics>(
      find
          .descendant(
            of: find.byKey(ValueKey(key)),
            matching: find.byWidgetPredicate(
              (w) =>
                  w is Semantics &&
                  w.properties.onDidGainAccessibilityFocus != null,
            ),
          )
          .first,
    )
    .properties
    .onDidGainAccessibilityFocus!;

Future<void> _pump(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
}

Future<void> _tab(WidgetTester tester, String name) async {
  await tester.tap(find.byKey(Key('tab-$name')));
  await _pump(tester);
}

String? _selected(WidgetTester tester) =>
    tester.widget<CarouselHome>(find.byType(CarouselHome)).focusedId;

void main() {
  late DateTime now;
  String? nativeTarget;
  setUp(() {
    now = DateTime(2026, 12, 19);
    HomeScreen.confirmationClock = () => now;
    WindowsNativeBridge.focusedLaunchObserver = (path) => nativeTarget = path;
    nativeTarget = null;
  });
  tearDown(() {
    HomeScreen.confirmationClock = DateTime.now;
    WindowsNativeBridge.focusedLaunchObserver = null;
  });

  Future<Harness> home(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final h = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, h, count: 3);
    await tester.runAsync(
      () => h.controller.updateAppearance(
        (s) => s.copyWith(layoutSelection: 'carousel'),
      ),
    );
    await pumpHomeDeck(tester, h);
    await _pump(tester);
    expect(_selected(tester), 'app-1');
    return h;
  }

  Future<void> pad(WidgetTester tester, Harness h, GamepadButton button) async {
    now = now.add(const Duration(seconds: 1));
    h.gamepad.emit(button);
    await _pump(tester);
  }

  String target(Harness h, String id) =>
      h.controller.byId(id)!.targets.values.single.value;

  Future<void> enterEdit(WidgetTester tester, Harness h) async {
    await pad(tester, h, GamepadButton.dpadUp);
    await pad(tester, h, GamepadButton.a);
    expect(HomeScreen.homeEditPeerStatus, startsWith('edit=on '));
  }

  Future<void> leaveEdit(WidgetTester tester, Harness h, String exit) async {
    if (exit == 'B') {
      await pad(tester, h, GamepadButton.b);
    } else {
      await pad(tester, h, GamepadButton.dpadUp);
      expect(HomeScreen.homeEditPeerStatus, contains('focus=bar:done'));
      // Pencil's toggle echo guard uses wall time, independently of the
      // confirmation clock used by the test's distinct controller presses.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 480)),
      );
      await pad(tester, h, GamepadButton.a);
    }
    expect(HomeScreen.homeEditPeerStatus, startsWith('edit=off '));
  }

  for (final exit in ['B', 'Done']) {
    for (final delivery in ['none', 'pre-edit', 'in-edit', 'fresh']) {
      testWidgets('Pencil visit exits with $exit: $delivery callback', (
        t,
      ) async {
        final h = await home(t);
        final state = h.controller.state;
        final preEdit = _focus(t, 'carousel-tile-app-3');
        await enterEdit(t, h);
        final inEdit = _focus(t, 'carousel-tile-app-3');
        await leaveEdit(t, h, exit);
        expect(_selected(t), 'app-1');
        // Equal values and the identical library state must not revive a
        // callback from before the intervening edit lifetime.
        expect(identical(h.controller.state, state), isTrue);
        final callback = switch (delivery) {
          'pre-edit' => preEdit,
          'in-edit' => inEdit,
          'fresh' => _focus(t, 'carousel-tile-app-3'),
          _ => null,
        };
        callback?.call();
        await _pump(t);
        final selected = _selected(t);
        final expected = delivery == 'fresh' ? 'app-3' : 'app-1';
        await pad(t, h, GamepadButton.a);
        expect(h.adapter.launched.single.value, target(h, expected));
        expect(selected, expected);
        expect(nativeTarget, target(h, expected));
        expect(t.takeException(), isNull);
      });
    }
  }

  testWidgets(
    'Pencil entry retires old focus but accepts fresh edit selection',
    (t) async {
      final h = await home(t);
      final preEdit = _focus(t, 'carousel-tile-app-3');
      await enterEdit(t, h);
      preEdit();
      await _pump(t);
      expect(_selected(t), 'app-1');
      _focus(t, 'carousel-tile-app-2')();
      await _pump(t);
      expect(_selected(t), 'app-2');
      expect(nativeTarget, isNull);
      expect(h.adapter.launched, isEmpty);
      await leaveEdit(t, h, 'B');
      preEdit();
      await _pump(t);
      await pad(t, h, GamepadButton.a);
      expect(h.adapter.launched.single.value, target(h, 'app-2'));
    },
  );

  testWidgets('Pencil exit after a pin replacement accepts only fresh pins', (
    t,
  ) async {
    final h = await home(t);
    final preEdit = _focus(t, 'carousel-tile-app-3');
    await enterEdit(t, h);
    final inEdit = _focus(t, 'carousel-tile-app-3');
    await t.runAsync(() async {
      await h.controller.unpinFromHome('app-3');
      await h.controller.addRecord(
        displayName: 'Edit replacement',
        target: windowsTarget('${h.directory.path}/edit-replacement.exe'),
        pinToHome: true,
        homeSlot: 2,
      );
    });
    await _pump(t);
    await leaveEdit(t, h, 'B');
    for (final callback in [preEdit, inEdit]) {
      callback();
      await _pump(t);
      expect(_selected(t), 'app-1');
    }
    _focus(t, 'carousel-tile-app-4')();
    await _pump(t);
    await pad(t, h, GamepadButton.a);
    expect(h.adapter.launched.single.value, target(h, 'app-4'));
    expect(h.controller.isOnHome('app-3'), isFalse);
  });

  for (final delayed in [false, true]) {
    testWidgets('departed Carousel at Library root: retained=$delayed', (
      t,
    ) async {
      final h = await home(t);
      final old = _focus(t, 'carousel-tile-app-3');
      await _tab(t, 'allApps');
      final before = t.widget<LibraryView>(find.byType(LibraryView)).focusedId;
      expect(find.byKey(const Key('library-folders')), findsOneWidget);
      if (delayed) {
        old();
        await _pump(t);
      }
      final after = t.widget<LibraryView>(find.byType(LibraryView)).focusedId;
      final mirror = nativeTarget;
      await pad(t, h, GamepadButton.a);
      // Before the fix the retained callback launches fake Tile 3 here.
      expect(h.adapter.launched, isEmpty);
      expect(after, before);
      expect(mirror, isNull);
      expect(find.byKey(const Key('folder-interior')), findsOneWidget);
      // Current Library accessibility focus still selects and launches once.
      _focus(t, 'tile-app-2')();
      await _pump(t);
      await pad(t, h, GamepadButton.a);
      expect(h.adapter.launched.single.value, target(h, 'app-2'));
    });
  }

  for (final delivery in ['none', 'old', 'fresh']) {
    testWidgets('Carousel return visit: $delivery callback', (t) async {
      final h = await home(t);
      final old = _focus(t, 'carousel-tile-app-3');
      await _tab(t, 'allApps');
      await _tab(t, 'home');
      expect(_selected(t), 'app-1');
      if (delivery != 'none') {
        (delivery == 'old' ? old : _focus(t, 'carousel-tile-app-3'))();
        await _pump(t);
      }
      final expected = delivery == 'fresh' ? 'app-3' : 'app-1';
      await pad(t, h, GamepadButton.a);
      expect(h.adapter.launched.single.value, target(h, expected));
      expect(_selected(t), expected);
      expect(nativeTarget, target(h, expected));
    });
  }

  // M89 Start on Library: the first Carousel build happens mid-session, after
  // the start page focused the first Library folder. A callback from that
  // first Home visit must not revive at the Library root or on a return visit.
  for (final delivery in ['root', 'old-return', 'fresh-return']) {
    testWidgets('Start on Library then Carousel: $delivery callback', (
      t,
    ) async {
      t.view.physicalSize = const Size(1280, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final h = await createHarnessForWidgets(t);
      await addSampleAppsForWidgets(t, h, count: 3);
      await t.runAsync(() async {
        await h.controller.updateAppearance(
          (s) => s.copyWith(layoutSelection: 'carousel'),
        );
        await h.controller.setStartPage(kStartPageLibrary);
      });
      await pumpHomeDeck(t, h);
      await _pump(t);
      expect(find.byType(CarouselHome), findsNothing);
      expect(focusOn(t, const Key('folder-native')), isTrue);
      expect(HomeScreen.startPagePeerStatus, 'start=library tab=library');

      await _tab(t, 'home');
      expect(_selected(t), 'app-1');
      final old = _focus(t, 'carousel-tile-app-3');
      await _tab(t, 'allApps');
      if (delivery == 'root') {
        old();
        await _pump(t);
        expect(focusOn(t, const Key('folder-native')), isTrue);
        // The root folder never hands the runner's Enter hook a launch target.
        expect(nativeTarget, isNull);
        await pad(t, h, GamepadButton.a);
        // A opens the focused folder; the departed Tile 3 never launches.
        expect(h.adapter.launched, isEmpty);
        expect(find.byKey(const Key('folder-interior')), findsOneWidget);
        return;
      }
      await _tab(t, 'home');
      expect(_selected(t), 'app-1');
      (delivery == 'old-return' ? old : _focus(t, 'carousel-tile-app-3'))();
      await _pump(t);
      final expected = delivery == 'fresh-return' ? 'app-3' : 'app-1';
      await pad(t, h, GamepadButton.a);
      expect(h.adapter.launched.single.value, target(h, expected));
      expect(_selected(t), expected);
      expect(nativeTarget, target(h, expected));
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('overlay blocks focus and ends old Carousel callback lifetime', (
    t,
  ) async {
    final h = await home(t);
    final old = _focus(t, 'carousel-tile-app-3');
    await t.sendKeyEvent(LogicalKeyboardKey.keyT);
    await _pump(t);
    expect(find.byKey(const Key('notifications-panel')), findsOneWidget);
    final underOverlay = _focus(t, 'carousel-tile-app-3');
    for (final callback in [old, underOverlay]) {
      callback();
      await _pump(t);
      expect(_selected(t), 'app-1');
      expect(nativeTarget, isNull);
    }
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await _pump(t);
    expect(find.byKey(const Key('notifications-panel')), findsNothing);
    for (final callback in [old, underOverlay]) {
      callback();
      await _pump(t);
      expect(_selected(t), 'app-1');
    }
    _focus(t, 'carousel-tile-app-2')();
    await _pump(t);
    await pad(t, h, GamepadButton.a);
    expect(h.adapter.launched.single.value, target(h, 'app-2'));
  });

  for (final layout in ['standard', 'xmb']) {
    testWidgets(
      'layout change to $layout and back rejects old Carousel focus',
      (t) async {
        final h = await home(t);
        final old = _focus(t, 'carousel-tile-app-3');
        await t.runAsync(
          () => h.controller.updateAppearance(
            (s) => s.copyWith(layoutSelection: layout),
          ),
        );
        await _pump(t);
        final before = nativeTarget;
        old();
        await _pump(t);
        expect(nativeTarget, before);
        expect(h.adapter.launched, isEmpty);
        await t.runAsync(
          () => h.controller.updateAppearance(
            (s) => s.copyWith(layoutSelection: 'carousel'),
          ),
        );
        await _pump(t);
        final selected = _selected(t);
        old();
        await _pump(t);
        expect(_selected(t), selected);
        _focus(t, 'carousel-tile-app-2')();
        await _pump(t);
        await pad(t, h, GamepadButton.a);
        expect(h.adapter.launched.single.value, target(h, 'app-2'));
      },
    );
  }

  testWidgets('pin replacement and repinning never revive the old callback', (
    t,
  ) async {
    final h = await home(t);
    final old = _focus(t, 'carousel-tile-app-3');
    await t.runAsync(() async {
      await h.controller.unpinFromHome('app-3');
      await h.controller.addRecord(
        displayName: 'Replacement',
        target: windowsTarget('${h.directory.path}/replacement.exe'),
        pinToHome: true,
        homeSlot: 2,
      );
    });
    await _pump(t);
    expect(h.controller.isOnHome('app-3'), isFalse);
    old();
    await _pump(t);
    expect(_selected(t), 'app-1');
    expect(nativeTarget, target(h, 'app-1'));
    await t.runAsync(() => h.controller.pinToHome('app-3', at: 2));
    await _pump(t);
    old();
    await _pump(t);
    expect(_selected(t), 'app-1');
    _focus(t, 'carousel-tile-app-3')();
    await _pump(t);
    await pad(t, h, GamepadButton.a);
    expect(h.adapter.launched.single.value, target(h, 'app-3'));
  });

  testWidgets('fresh tap and controller moves keep one-tap launches', (
    t,
  ) async {
    final h = await home(t);
    await t.tap(find.byKey(const ValueKey('carousel-tile-app-2')));
    await _pump(t);
    expect(_selected(t), 'app-2');
    expect(h.adapter.launched.single.value, target(h, 'app-2'));
    await pad(t, h, GamepadButton.dpadRight);
    expect(_selected(t), 'app-3');
    await pad(t, h, GamepadButton.a);
    expect(h.adapter.launched.map((launch) => launch.value), [
      target(h, 'app-2'),
      target(h, 'app-3'),
    ]);
  });

  testWidgets('fresh accessibility returns from Pencil to the remembered pin', (
    t,
  ) async {
    final h = await home(t);
    final old = _focus(t, 'carousel-tile-app-3');
    await pad(t, h, GamepadButton.dpadUp);
    expect(HomeScreen.homeEditPeerStatus, contains('focus=pencil'));
    old();
    await _pump(t);
    expect(HomeScreen.homeEditPeerStatus, contains('focus=pencil'));
    // Fresh focus on the remembered id still leaves chrome; A must not
    // activate Pencil when accessibility deliberately returned to the pin.
    _focus(t, 'carousel-tile-app-1')();
    await _pump(t);
    expect(HomeScreen.homeEditPeerStatus, contains('focus=app-1'));
    await pad(t, h, GamepadButton.a);
    expect(h.adapter.launched.single.value, target(h, 'app-1'));
    expect(HomeScreen.homeEditPeerStatus, startsWith('edit=off '));
  });
}
