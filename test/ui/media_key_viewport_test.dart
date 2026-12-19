import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/game_art.dart';
import 'package:homedeck/core/game_art_cache.dart';
import 'package:homedeck/core/gamepad.dart';
import 'package:homedeck/core/manage_media.dart';
import 'package:homedeck/core/off_thread.dart';
import 'package:homedeck/core/steamgriddb.dart';
import 'package:homedeck/ui/game_media_panel.dart';
import 'package:homedeck/ui/home_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/steamgriddb.dart' as mock;
import '../helpers/test_harness.dart';

// Count attempts as well as throwing: Media handles provider errors internally.
class _UnusedCredentials extends mock.MemoryCredentials {
  int calls = 0;
  @override
  Future<String?> read() async {
    calls++;
    throw StateError('Unexpected credential read');
  }

  @override
  Future<void> write(String value) async {
    calls++;
    throw StateError('Unexpected credential write');
  }

  @override
  Future<void> remove() async {
    calls++;
    throw StateError('Unexpected credential remove');
  }
}

class _UnusedClient extends mock.Client {
  int calls = 0;
  @override
  Future<HttpClientRequest> getUrl(Uri uri) async {
    calls++;
    throw StateError('Unexpected request');
  }
}

void main() {
  testWidgets(
    'Media key controller route cancels to the focused Library tile',
    (tester) async {
      tester.view.physicalSize = const Size(960, 600);
      tester.view.devicePixelRatio = 1.5;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final folder = Directory.systemTemp.createTempSync('media-key-route-');
      final root = '${folder.path}/art';
      final client = _UnusedClient();
      final credentials = _UnusedCredentials();
      var now = DateTime(2026);
      HomeScreen.confirmationClock = () => now;
      HomeScreen.mediaRunner = runInline;
      HomeScreen.mediaFolders = [folder.path];
      HomeScreen.coverService = () =>
          SteamGridDb(credentials: credentials, client: () => client);
      addTearDown(() {
        HomeScreen.confirmationClock = DateTime.now;
        HomeScreen.mediaRunner = runInIsolate;
        HomeScreen.mediaFolders = null;
        HomeScreen.coverService = null;
        folder.deleteSync(recursive: true);
      });
      final harness = await createHarnessForWidgets(
        tester,
        art: GameArtCache(
          customRoot: root,
          discoverRoots: () => ArtRoots(customRoot: root),
        ),
      );
      await tester.runAsync(
        () => harness.controller.addRecord(
          displayName: 'Game 01',
          target: windowsTarget('${folder.path}/never-launched.exe'),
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

      for (var round = 0; round < 2; round++) {
        await press(GamepadButton.start);
        await tester.ensureVisible(find.byKey(const Key('menu-manage-media')));
        await tester.tap(find.byKey(const Key('menu-manage-media')));
        await tester.pump();
        await press(GamepadButton.dpadDown, count: 5);
        await press(GamepadButton.a);
        await press(GamepadButton.dpadDown, count: 2);
        await press(GamepadButton.a);
        final focus = FocusManager.instance.primaryFocus;
        await press(GamepadButton.dpadDown, count: 2);
        await press(GamepadButton.dpadRight, count: 2);
        final key = find.byKey(const Key('media-key-key-Save'));
        final rect = tester.getRect(key);
        final viewport = tester.getRect(
          find.ancestor(of: key, matching: find.byType(Scrollable)).first,
        );
        expect(rect.left, greaterThanOrEqualTo(viewport.left - .01));
        expect(rect.right, lessThanOrEqualTo(viewport.right + .01));
        expect(rect.top, greaterThanOrEqualTo(viewport.top - .01));
        expect(rect.bottom, lessThanOrEqualTo(viewport.bottom + .01));
        expect(FocusManager.instance.primaryFocus, same(focus));
        await press(GamepadButton.b); // Key draft -> online.
        await press(GamepadButton.b); // Online -> slots.
        await press(GamepadButton.b); // Media -> Library.
        expect(find.byKey(const Key('game-media-panel')), findsNothing);
        expect(focusOn(tester, const ValueKey('tile-app-1')), isTrue);
      }
      expect(client.requests, isEmpty);
      expect(client.calls, 0);
      expect(credentials.calls, 0);
      expect(harness.adapter.launchCount, 0);
      expect(tester.takeException(), isNull);
    },
  );

  for (final size in [const Size(960, 600), const Size(1280, 800)]) {
    for (final ratio in [1.0, 1.5]) {
      for (final longTitle in [false, true]) {
        testWidgets('Media key bounds $size DPR $ratio long=$longTitle', (
          tester,
        ) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = ratio;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          final folder = Directory.systemTemp.createTempSync('media-key-');
          addTearDown(() => folder.deleteSync(recursive: true));
          final client = _UnusedClient();
          final credentials = _UnusedCredentials();
          final session = MediaSession(
            gameId: 'synthetic',
            title: longTitle
                ? List.filled(12, 'A very long synthetic game title').join(' ')
                : 'Game 01',
            root: folder.path,
            folders: [folder.path],
            offThread: runInline,
            onChanged: () async {},
            onlineService: SteamGridDb(
              credentials: credentials,
              client: () => client,
            ),
          );
          addTearDown(session.dispose);
          final owner = FocusNode();
          addTearDown(owner.dispose);
          await tester.pumpWidget(
            MaterialApp(
              home: Focus(
                focusNode: owner,
                autofocus: true,
                child: ListenableBuilder(
                  listenable: session,
                  builder: (_, _) => GameMediaPanel(
                    session: session,
                    art: null,
                    onClose: session.back,
                  ),
                ),
              ),
            ),
          );
          session.openOnline();
          session.move(0, 2);
          await session.confirm(); // Select Add / replace API key, no IO.
          await tester.pump();
          await tester.pump();
          expect(session.enteringKey, isTrue);
          expect(owner.hasFocus, isTrue);
          final focus = FocusManager.instance.primaryFocus;

          Future<void> frame() async {
            await tester.pump();
            await tester.pump();
          }

          void visible(String label) {
            final key = find.byKey(Key('media-key-key-$label'));
            final viewport = tester.getRect(
              find.ancestor(of: key, matching: find.byType(Scrollable)).first,
            );
            final rect = tester.getRect(key);
            final reason = '$label $rect within $viewport';
            expect(
              rect.left,
              greaterThanOrEqualTo(viewport.left - .01),
              reason: reason,
            );
            expect(
              rect.right,
              lessThanOrEqualTo(viewport.right + .01),
              reason: reason,
            );
            expect(
              rect.top,
              greaterThanOrEqualTo(viewport.top - .01),
              reason: reason,
            );
            expect(
              rect.bottom,
              lessThanOrEqualTo(viewport.bottom + .01),
              reason: reason,
            );
            expect(
              find
                  .ancestor(of: key, matching: find.byType(Semantics))
                  .evaluate()
                  .any(
                    (e) => (e.widget as Semantics).properties.selected == true,
                  ),
              isTrue,
            );
            expect(FocusManager.instance.primaryFocus, same(focus));
            expect(tester.takeException(), isNull);
            expect(client.requests, isEmpty);
            expect(client.calls, 0);
            expect(credentials.calls, 0);
          }

          visible('0');
          // Exact report: Down Down Right Right, in one frame.
          session.move(0, 1);
          session.move(0, 1);
          session.move(1, 0);
          session.move(1, 0);
          await frame();
          expect(session.keyFocus, 18);
          visible('Save');
          // Keep Save selected across both resolution and scaling changes.
          for (final resized in [const Size(1280, 800), const Size(960, 600)]) {
            tester.view.physicalSize = resized;
            for (final resizedRatio in [1.0, 1.5]) {
              tester.view.devicePixelRatio = resizedRatio;
              await frame();
              visible('Save');
            }
          }
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = ratio;
          await frame();
          // Pending reveals must follow the final key, including reversals.
          for (var i = 0; i < 3; i++) {
            session.move(0, -20);
            session.move(-20, 0);
            session.move(0, 20);
            session.move(20, 0);
            await frame();
            visible('Save');
            session.move(0, -20);
            session.move(-20, 0);
            await frame();
            visible('0');
          }
          session.move(0, 1);
          session.move(20, 0);
          await frame();
          visible('f');
          session.move(0, 1);
          session.move(-20, 0);
          await frame();
          visible('Delete');
          // Back cancels the draft, reopening resets selection without IO.
          expect(session.back(), isFalse);
          await frame();
          expect(session.enteringKey, isFalse);
          session.editKey();
          await frame();
          expect(session.keyFocus, 0);
          visible('0');
          session.move(0, 2);
          session.move(2, 0);
          await frame();
          visible('Save');
          // Cancel between scheduling and executing a reveal.
          session.move(0, -2);
          session.back();
          await frame();
          session.editKey();
          await frame();
          visible('0');
          session.back();
          session.back();
          await frame();
          expect(session.online, isFalse);
          expect(session.enteringKey, isFalse);
          expect(client.requests, isEmpty);
          expect(client.calls, 0);
          expect(credentials.calls, 0);
          expect(FocusManager.instance.primaryFocus, same(focus));
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
        });
      }
    }
  }
}
