import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/game_art.dart';
import 'package:homedeck/core/game_art_cache.dart';
import 'package:homedeck/core/gamepad.dart';
import 'package:homedeck/core/off_thread.dart';
import 'package:homedeck/core/steamgriddb.dart';
import 'package:homedeck/ui/branding.dart';
import 'package:homedeck/ui/home_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/steamgriddb.dart' as mock;
import '../helpers/test_harness.dart';

void main() {
  for (final ratio in [1.5, 1.0]) {
    testWidgets('Library media selection stays in its viewport at ${ratio}x', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = ratio;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var now = DateTime(2026);
      HomeScreen.confirmationClock = () => now;
      final client = mock.Client();
      final credentials = mock.MemoryCredentials();
      HomeScreen.coverService = () =>
          SteamGridDb(credentials: credentials, client: () => client);
      final folder = Directory.systemTemp.createTempSync('media-viewport-');
      HomeScreen.mediaFolders = [folder.path];
      HomeScreen.mediaRunner = runInline;
      addTearDown(() {
        HomeScreen.confirmationClock = DateTime.now;
        HomeScreen.coverService = null;
        HomeScreen.mediaFolders = null;
        HomeScreen.mediaRunner = runInIsolate;
        folder.deleteSync(recursive: true);
      });
      final root = '${folder.path}/art';
      final harness = await createHarnessForWidgets(
        tester,
        art: GameArtCache(
          customRoot: root,
          discoverRoots: () => ArtRoots(customRoot: root),
        ),
      );
      const title = 'The wandering pilot and the distant forgotten kingdoms';
      await tester.runAsync(
        () => harness.controller.addRecord(
          displayName: title,
          target: windowsTarget('${folder.path}/fake-game.exe'),
        ),
      );
      await pumpHomeDeck(tester, harness);
      await tester.tap(find.byKey(const Key('tab-allApps')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('folder-native')));
      await tester.pump();

      Future<void> press(GamepadButton button, {int count = 1}) async {
        now = now.add(const Duration(milliseconds: 500));
        for (var i = 0; i < count; i++) {
          harness.gamepad.emit(button);
        }
        await tester.pump();
        await tester.pump();
      }

      await press(GamepadButton.start);
      await tester.ensureVisible(find.byKey(const Key('menu-manage-media')));
      await tester.tap(find.byKey(const Key('menu-manage-media')));
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const Key('game-media-panel')), findsOneWidget);
      expect(
        tester.getSize(find.byKey(const Key('game-media-panel'))),
        const Size(1280, 800) / ratio,
      );
      if (ratio == 1.5) {
        final header = find.text('Manage Media · $title');
        final paragraph = tester.renderObject<RenderParagraph>(header);
        final layout = TextPainter(
          text: paragraph.text,
          textDirection: paragraph.textDirection,
          textScaler: paragraph.textScaler,
        )..layout(maxWidth: paragraph.size.width);
        expect(layout.computeLineMetrics().length, 3);
        layout.dispose();
      }

      void visibleSelection(String key, {bool wholeRow = false}) {
        final button = find.byKey(Key(key));
        expect(button, findsOneWidget, reason: 'Selected row must be laid out');
        final viewport = tester.getRect(
          find.descendant(
            of: find.byKey(const Key('game-media-panel')),
            matching: find.byType(Scrollable),
          ),
        );
        final target = wholeRow
            ? find.ancestor(of: button, matching: find.byType(Row)).first
            : button;
        final rect = tester.getRect(target);
        expect(
          rect.top,
          greaterThanOrEqualTo(viewport.top - 0.01),
          reason: key,
        );
        expect(
          rect.bottom,
          lessThanOrEqualTo(viewport.bottom + 0.01),
          reason: key,
        );
        expect(
          find
              .ancestor(of: button, matching: find.byType(Semantics))
              .evaluate()
              .any((e) => (e.widget as Semantics).properties.selected == true),
          isTrue,
          reason: key,
        );
        expect(
          tester
              .widget<OutlinedButton>(button)
              .style!
              .backgroundColor!
              .resolve({}),
          HomeDeckColors.deepIndigo,
        );
      }

      visibleSelection('media-choose-cover', wholeRow: true);
      // Original report: Library tile menu -> Manage Media -> Down x5.
      for (var i = 0; i < 5; i++) {
        await press(GamepadButton.dpadDown);
      }
      visibleSelection('media-online');
      await press(GamepadButton.dpadDown, count: 20);
      visibleSelection('media-online');
      await press(GamepadButton.a);
      expect(find.byKey(const Key('media-online-search')), findsOneWidget);
      expect(credentials.reads, 0);
      expect(client.requests, isEmpty);
      await press(GamepadButton.b);
      visibleSelection('media-online');

      const keys = [
        'media-choose-cover',
        'media-choose-hero',
        'media-choose-logo',
        'media-choose-icon',
        'media-close',
        'media-online',
      ];
      for (var row = 4; row >= 0; row--) {
        await press(GamepadButton.dpadUp);
        visibleSelection(keys[row], wholeRow: row < 4);
      }
      await press(GamepadButton.dpadUp, count: 20);
      visibleSelection(keys.first, wholeRow: true);
      // Repeated events in one frame must reveal the latest selection.
      for (var i = 0; i < 3; i++) {
        await press(GamepadButton.dpadDown, count: 20);
        visibleSelection(keys.last);
        await press(GamepadButton.dpadUp, count: 20);
        visibleSelection(keys.first, wholeRow: true);
      }
      await press(GamepadButton.dpadDown, count: 2);
      await press(GamepadButton.dpadRight);
      visibleSelection('media-reset-logo', wholeRow: true);
      await press(GamepadButton.dpadLeft);
      visibleSelection('media-choose-logo', wholeRow: true);
      await press(GamepadButton.a);
      expect(HomeScreen.mediaPeerStatus, contains('slot=logo'));
      expect(HomeScreen.mediaPeerStatus, contains('ui=browser'));
      await press(GamepadButton.b);
      visibleSelection('media-choose-logo', wholeRow: true);
      await press(GamepadButton.dpadDown, count: 2);
      visibleSelection('media-close');
      await press(GamepadButton.a);
      expect(find.byKey(const Key('game-media-panel')), findsNothing);
      expect(find.byKey(const ValueKey('tile-app-1')), findsOneWidget);
      expect(client.requests, isEmpty);
      expect(credentials.reads, 0);
      expect(harness.adapter.launched, isEmpty);
      expect(tester.takeException(), isNull);
    });
  }
}
