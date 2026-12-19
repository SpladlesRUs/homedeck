import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/collections.dart';
import 'package:homedeck/core/game_art.dart';
import 'package:homedeck/core/game_art_cache.dart';
import 'package:homedeck/core/game_detail_info.dart';
import 'package:homedeck/core/gamepad.dart';
import 'package:homedeck/core/off_thread.dart';
import 'package:homedeck/ui/home_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_harness.dart';

void main() {
  for (final ratio in [1.0, 1.5]) {
    for (final longTitle in [false, true]) {
      testWidgets('Details viewport ${ratio * 100}% longTitle=$longTitle', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = ratio;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        GameDetailInfoLoader.defaultOffThread = runInline;
        addTearDown(() => GameDetailInfoLoader.defaultOffThread = runInIsolate);
        var now = DateTime(2026);
        HomeScreen.confirmationClock = () => now;
        addTearDown(() => HomeScreen.confirmationClock = DateTime.now);
        final artRoot = Directory.systemTemp.createTempSync('details-art-');
        addTearDown(() => artRoot.deleteSync(recursive: true));
        final h = await createHarnessForWidgets(
          tester,
          collections: (paths) => CollectionsStore(path: paths.collectionsFile),
          art: GameArtCache(
            customRoot: artRoot.path,
            discoverRoots: () => ArtRoots(customRoot: artRoot.path),
          ),
        );
        await tester.runAsync(
          () => h.controller.addRecord(
            displayName: longTitle
                ? List.filled(12, 'A very long synthetic game title').join(' ')
                : 'Game 01',
            target: windowsTarget('${h.directory.path}/never-launched.exe'),
          ),
        );
        await pumpHomeDeck(tester, h);
        await tester.tap(find.byKey(const Key('tab-allApps')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('folder-native')));
        await tester.pump();

        Future<void> press(GamepadButton button) async {
          now = now.add(const Duration(seconds: 1));
          h.gamepad.emit(button);
          await tester.pump();
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 150));
          await tester.pump();
        }

        final page = find.byKey(const Key('game-detail-page'));
        await press(GamepadButton.back);
        expect(page, findsOneWidget);
        expect(find.byKey(const Key('collection-picker')), findsNothing);
        expect(tester.takeException(), isNull);
        // Reproduce the original independently of any picker route.
        tester.view.physicalSize = const Size(960, 600);
        await tester.pump();
        await tester.pump();
        expect(tester.takeException(), isNull);

        void visible(String action) {
          final button = find.byKey(Key('game-detail-action-$action'));
          final semantics = tester.widget<Semantics>(
            find.descendant(of: button, matching: find.byType(Semantics)).first,
          );
          expect(semantics.properties.selected, isTrue);
          final rect = tester.getRect(button);
          final scroll = find.ancestor(
            of: button,
            matching: find.byType(Scrollable),
          );
          final viewport = tester.getRect(
            scroll.evaluate().isEmpty ? page : scroll.first,
          );
          expect(rect.left, greaterThanOrEqualTo(viewport.left - 0.01));
          expect(rect.right, lessThanOrEqualTo(viewport.right + 0.01));
          expect(rect.top, greaterThanOrEqualTo(viewport.top - 0.01));
          expect(rect.bottom, lessThanOrEqualTo(viewport.bottom + 0.01));
          expect(tester.takeException(), isNull);
        }

        for (final size in [const Size(960, 600), const Size(1280, 800)]) {
          tester.view.physicalSize = size;
          await tester.pump();
          await tester.pump();
          visible('play');
          for (final action in [
            'pin',
            'collection',
            'media',
            'settings',
            'remove',
            'back',
          ]) {
            await press(GamepadButton.dpadRight);
            visible(action);
          }
          await press(GamepadButton.dpadRight);
          visible('back');
          tester.view.physicalSize = size == const Size(960, 600)
              ? const Size(1280, 800)
              : const Size(960, 600);
          await tester.pump();
          await tester.pump();
          visible('back');
          tester.view.physicalSize = size;
          await tester.pump();
          await tester.pump();
          visible('back');
          for (final action in [
            'remove',
            'settings',
            'media',
            'collection',
            'pin',
            'play',
          ]) {
            await press(GamepadButton.dpadLeft);
            visible(action);
          }
          await press(GamepadButton.dpadLeft);
          visible('play');
        }
        tester.view.physicalSize = const Size(960, 600);
        await tester.pump();
        await tester.pump();
        // Batched reversal must reveal only the final controller selection.
        h.gamepad.emit(GamepadButton.dpadRight);
        h.gamepad.emit(GamepadButton.dpadRight);
        h.gamepad.emit(GamepadButton.dpadLeft);
        await tester.pump();
        await tester.pump();
        visible('pin');
        await press(GamepadButton.a);
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        await tester.pump();
        expect(h.controller.isOnHome('app-1'), isTrue);
        visible('pin');
        // A activates the selected collection action; B cancels to Details.
        await press(GamepadButton.dpadRight);
        await press(GamepadButton.a);
        expect(find.byKey(const Key('collection-picker')), findsOneWidget);
        await press(GamepadButton.b);
        expect(find.byKey(const Key('collection-picker')), findsNothing);
        expect(page, findsOneWidget);
        visible('collection');
        await press(GamepadButton.dpadRight);
        // Media has its own viewport qualification; exercise its existing
        // supported-size return route independently of the Details stress case.
        if (!longTitle) {
          tester.view.physicalSize = const Size(1280, 800);
          await tester.pump();
          await tester.pump();
          await press(GamepadButton.a);
          expect(find.byKey(const Key('game-media-panel')), findsOneWidget);
          await press(GamepadButton.b);
          expect(find.byKey(const Key('game-media-panel')), findsNothing);
          tester.view.physicalSize = const Size(960, 600);
          await tester.pump();
          await tester.pump();
        }
        visible('media');
        // Pointer scroll remains available without changing model selection.
        final scroll = find.byKey(const Key('game-detail-body-scroll'));
        await tester.drag(
          scroll.evaluate().isEmpty ? page : scroll,
          const Offset(0, 180),
        );
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump();
        await press(GamepadButton.dpadRight);
        visible('settings');
        for (var i = 0; i < 2; i++) {
          await press(GamepadButton.dpadRight);
        }
        visible('back');
        await press(GamepadButton.a);
        expect(page, findsNothing);
        expect(focusOn(tester, const ValueKey('tile-app-1')), isTrue);
        await press(GamepadButton.back);
        await press(GamepadButton.b);
        expect(page, findsNothing);
        expect(focusOn(tester, const ValueKey('tile-app-1')), isTrue);
        expect(h.adapter.launchCount, 0);
      });
    }
  }
}
