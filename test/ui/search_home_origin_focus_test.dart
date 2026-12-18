import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/foundation.dart' as foundation;
import 'package:homedeck/core/collections.dart';
import 'package:homedeck/core/game_art.dart';
import 'package:homedeck/core/game_art_cache.dart';
import 'package:homedeck/core/gamepad.dart';
import 'package:homedeck/core/steamgriddb.dart';
import 'package:homedeck/platform/windows_native_bridge.dart';
import 'package:homedeck/ui/home_grid.dart';
import 'package:homedeck/ui/home_screen.dart';
import 'package:homedeck/ui/library_view.dart';
import 'package:homedeck/ui/on_screen_keyboard.dart';
import 'package:homedeck/ui/now_playing_tile.dart';
import 'package:homedeck/ui/search_sheet.dart';
import 'package:homedeck/ui/tile_menu.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_harness.dart';
import '../helpers/steamgriddb.dart' as mock;

VoidCallback _accessFocus(WidgetTester t, String id, String label) => t
    .widget<Semantics>(
      find.descendant(
        of: find.byKey(ValueKey('tile-$id')),
        matching: find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.label == label,
        ),
      ),
    )
    .properties
    .onDidGainAccessibilityFocus!;

void main() {
  for (final action in [
    'save',
    'cancel',
    'media',
    'none',
    'fresh focus',
    'unpin origin',
    'remove origin',
  ]) {
    for (final delayed in [
      'settled',
      'old Home',
      'old Library',
      'under Search Home',
    ]) {
      testWidgets('Search returns nonfirst Home origin: $action delayed=$delayed', (
        t,
      ) async {
        var now = DateTime(2026);
        HomeScreen.confirmationClock = () => now;
        addTearDown(() => HomeScreen.confirmationClock = DateTime.now);
        t.view.physicalSize = const Size(1280, 800);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        String? nativeTarget;
        WindowsNativeBridge.focusedLaunchObserver = (path) =>
            nativeTarget = path;
        addTearDown(() => WindowsNativeBridge.focusedLaunchObserver = null);
        final artDir = Directory.systemTemp.createTempSync(
          'nonfirst-home-art-',
        );
        addTearDown(() => artDir.deleteSync(recursive: true));
        final credentials = mock.MemoryCredentials();
        final client = mock.Client();
        HomeScreen.coverService = () =>
            SteamGridDb(credentials: credentials, client: () => client);
        HomeScreen.mediaFolders = [artDir.path];
        addTearDown(() {
          HomeScreen.coverService = null;
          HomeScreen.mediaFolders = null;
        });
        final h = await createHarnessForWidgets(
          t,
          collections: (p) => CollectionsStore(path: p.collectionsFile),
          art: GameArtCache(
            customRoot: '${artDir.path}/art',
            discoverRoots: () => ArtRoots(customRoot: '${artDir.path}/art'),
          ),
        );
        await addSampleAppsForWidgets(t, h, count: 2);
        await pumpHomeDeck(t, h);
        await t.pump();
        await t.pump();
        final target = h.controller.byId('app-2')!.targets.values.single.value;
        final collection = h.controller.collections.create(
          'Arcade Picks',
          gameId: 'app-1',
        )!;
        Future<void> pad(GamepadButton b) async {
          now = now.add(const Duration(seconds: 1));
          h.gamepad.emit(b);
          await t.pump();
        }

        Future<void> key(String ch) async {
          OnScreenKeyboard k() =>
              t.widget<OnScreenKeyboard>(find.byType(OnScreenKeyboard));
          final r = k().rows.indexWhere((row) => row.contains(ch));
          final c = k().rows[r].indexOf(ch);
          while (k().row < r) {
            await pad(GamepadButton.dpadDown);
          }
          while (k().row > r) {
            await pad(GamepadButton.dpadUp);
          }
          while (k().col < c) {
            await pad(GamepadButton.dpadRight);
          }
          while (k().col > c) {
            await pad(GamepadButton.dpadLeft);
          }
          await pad(GamepadButton.a);
        }

        Future<void> menu(String id) async {
          await pad(GamepadButton.start);
          TileMenu m() => t.widget<TileMenu>(find.byType(TileMenu));
          final at = m().entries.indexWhere((e) => e.key == Key(id));
          expect(at, greaterThanOrEqualTo(0));
          for (var i = 0; i <= m().entries.length && m().selected != at; i++) {
            await pad(GamepadButton.dpadDown);
          }
          expect(m().selected, at);
          await pad(GamepadButton.a);
        }

        // Real controller selection, not a pointer callback or direct state edit.
        for (
          var i = 0;
          i < 4 &&
              t.widget<HomePagedView>(find.byType(HomePagedView)).focusedId !=
                  'app-2';
          i++
        ) {
          await pad(GamepadButton.dpadRight);
        }
        expect(
          t.widget<HomePagedView>(find.byType(HomePagedView)).focusedId,
          'app-2',
        );
        expect(focusOn(t, const ValueKey('tile-app-2')), isTrue);
        expect(nativeTarget, target);
        final oldHome = _accessFocus(t, 'app-1', 'Tile 1');
        await pad(GamepadButton.y);
        final session = t
            .widget<GlobalSearchSheet>(find.byType(GlobalSearchSheet))
            .session;
        for (final ch in 'arcade'.split('')) {
          await key(ch);
        }
        await pad(GamepadButton.b);
        await t.pump(const Duration(milliseconds: 200));
        expect(session.query, 'arcade');
        expect(session.keyboardVisible, isFalse);
        expect(session.focusedHit?.collectionId, collection.id);
        expect(session.recent, isEmpty);
        await pad(GamepadButton.a);
        expect(
          t.widget<LibraryView>(find.byType(LibraryView)).focusedId,
          'app-1',
        );
        final oldLibrary = _accessFocus(t, 'app-1', 'Tile 1');
        if (action == 'save' ||
            action == 'cancel' ||
            action == 'fresh focus' ||
            action.endsWith('origin')) {
          await menu('menu-rename-collection');
          await key('z');
          await pad(action == 'cancel' ? GamepadButton.b : GamepadButton.start);
        } else if (action == 'media') {
          await menu('menu-manage-media');
          await t.pump();
          expect(find.byKey(const Key('game-media-panel')), findsOneWidget);
          await pad(GamepadButton.b);
        }
        if (action == 'unpin origin') {
          await t.runAsync(() => h.controller.unpinFromHome('app-2'));
          await t.pump();
        }
        if (action == 'remove origin') {
          await t.runAsync(() => h.controller.remove('app-2'));
          await t.pump();
        }
        await pad(GamepadButton.b);
        expect(
          identical(
            t.widget<GlobalSearchSheet>(find.byType(GlobalSearchSheet)).session,
            session,
          ),
          isTrue,
        );
        expect(session.query, 'arcade');
        expect(session.keyboardVisible, isFalse);
        expect(
          session.focusedHit?.title,
          action == 'save' ||
                  action == 'fresh focus' ||
                  action.endsWith('origin')
              ? 'Arcade Picksz'
              : 'Arcade Picks',
        );
        expect(session.recent, ['arcade']);
        expect(nativeTarget, isNull);
        final searchHome = _accessFocus(t, 'app-1', 'Tile 1');
        foundation.debugPrintSynchronously(
          'FIRST_B action=$action query=${session.query} title=${session.focusedHit?.title} recent=${session.recent.length} keyboard=${session.keyboardVisible} homeModel=${t.widget<HomePagedView>(find.byType(HomePagedView)).focusedId} mirror=$nativeTarget',
        );
        if (delayed != 'settled') {
          if (delayed == 'under Search Home') {
            searchHome();
          } else if (delayed == 'old Home') {
            oldHome();
          } else {
            oldLibrary();
          }
          await t.pump();
        }
        await pad(GamepadButton.b);
        expect(find.byType(GlobalSearchSheet), findsNothing);
        await t.pump(const Duration(seconds: 2));
        await t.pump();
        if (delayed != 'settled') {
          if (delayed == 'under Search Home') {
            searchHome();
          } else if (delayed == 'old Home') {
            oldHome();
          } else {
            oldLibrary();
          }
          await t.pump();
          await t.pump();
        }
        final model = t
            .widget<HomePagedView>(find.byType(HomePagedView))
            .focusedId;
        foundation.debugPrintSynchronously(
          'HOME_RETURN action=$action delayed=$delayed model=$model app2Focus=${action.endsWith('origin') ? 'missing' : focusOn(t, const ValueKey('tile-app-2'))} mirror=$nativeTarget launches=${h.adapter.launchCount}',
        );
        expect(h.adapter.launchCount, 0);
        expect(credentials.reads, 0);
        expect(client.requests, isEmpty);
        final beforeMirror = nativeTarget;
        final originHasFocus =
            !action.endsWith('origin') &&
            focusOn(t, const ValueKey('tile-app-2'));
        final neutralHasFocus =
            action.endsWith('origin') &&
            t
                .widget<NowPlayingTile>(
                  find.byKey(const Key('now-playing-tile')),
                )
                .focusNode
                .hasFocus;
        var launchTarget = target;
        if (action == 'fresh focus') {
          _accessFocus(t, 'app-1', 'Tile 1')();
          await t.pump();
          launchTarget = h.controller
              .byId('app-1')!
              .targets
              .values
              .single
              .value;
          expect(
            t.widget<HomePagedView>(find.byType(HomePagedView)).focusedId,
            'app-1',
          );
          expect(focusOn(t, const ValueKey('tile-app-1')), isTrue);
          expect(nativeTarget, launchTarget);
          expect(h.adapter.launchCount, 0);
        }
        await pad(GamepadButton.a);
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await t.pump();
        foundation.debugPrintSynchronously(
          'DELIBERATE_A action=$action delayed=$delayed targets=${h.adapter.launched.map((e) => e.value).toList()}',
        );
        if (action.endsWith('origin')) {
          expect(model, nowPlayingId);
          expect(neutralHasFocus, isTrue);
          expect(beforeMirror, isNull);
        } else {
          expect(model, 'app-2');
          expect(originHasFocus, isTrue);
          expect(beforeMirror, target);
        }
        if (action.endsWith('origin')) {
          expect(h.adapter.launchCount, 0);
        } else {
          expect(h.adapter.launchCount, 1);
          expect(h.adapter.launched.single.value, launchTarget);
        }
      });
    }
  }
}
