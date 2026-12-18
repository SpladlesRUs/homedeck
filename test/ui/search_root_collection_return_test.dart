import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/collections.dart';
import 'package:homedeck/core/gamepad.dart';
import 'package:homedeck/core/library_groups.dart';
import 'package:homedeck/ui/home_screen.dart';
import 'package:homedeck/ui/library_view.dart';
import 'package:homedeck/ui/on_screen_keyboard.dart';
import 'package:homedeck/ui/search_sheet.dart';
import 'package:homedeck/ui/tile_menu.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_harness.dart';

// Force rename-induced ordering/page changes at the existing store seam.
// The normal store preserves insertion order; this fixture exercises a
// sorted view without changing the product's ordering policy.
class _SortedCollections extends CollectionsStore {
  _SortedCollections({required super.path});

  @override
  List<GameCollection> get collections =>
      [...super.collections]..sort((a, b) => a.name.compareTo(b.name));
}

LibraryView _library(WidgetTester t) =>
    t.widget<LibraryView>(find.byType(LibraryView));

void main() {
  for (final action in [
    'none',
    'cancel rename',
    'save rename',
    'sort forward',
    'sort backward',
    'delete origin',
    'delete visited',
    'rename origin',
    'replace origin',
    'unrelated origin',
  ]) {
    testWidgets('Search restores a root collection tile: $action', (t) async {
      var now = DateTime(2026);
      HomeScreen.confirmationClock = () => now;
      addTearDown(() => HomeScreen.confirmationClock = DateTime.now);
      t.view.physicalSize = const Size(1280, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final sorted = action.startsWith('sort');
      final h = await createHarnessForWidgets(
        t,
        collections: (p) => sorted
            ? _SortedCollections(path: p.collectionsFile)
            : CollectionsStore(path: p.collectionsFile),
      );
      await addSampleAppsForWidgets(t, h, count: 2);
      await pumpHomeDeck(t, h);
      await t.pump();
      await t.pump();
      final store = h.controller.collections;
      final initialName = action == 'sort backward'
          ? 'Zulu Picks'
          : 'Arcade Picks';
      final origin = store.create(initialName, gameId: 'app-2')!;
      final separate = action.endsWith('origin');
      final visited = separate
          ? store.create('Visit Room', gameId: 'app-1')!
          : origin;
      if (sorted) {
        for (var i = 0; i < 30; i++) {
          store.create('Middle ${i.toString().padLeft(2, '0')}');
        }
      }
      Future<void> pad(GamepadButton button) async {
        now = now.add(const Duration(seconds: 1));
        h.gamepad.emit(button);
        await t.pump();
      }

      Future<void> key(String wanted) async {
        OnScreenKeyboard keyboard() =>
            t.widget<OnScreenKeyboard>(find.byType(OnScreenKeyboard));
        final rows = keyboard().rows;
        final row = rows.indexWhere((r) => r.contains(wanted));
        final col = rows[row].indexOf(wanted);
        while (keyboard().row < row) {
          await pad(GamepadButton.dpadDown);
        }
        while (keyboard().row > row) {
          await pad(GamepadButton.dpadUp);
        }
        while (keyboard().col < col) {
          await pad(GamepadButton.dpadRight);
        }
        while (keyboard().col > col) {
          await pad(GamepadButton.dpadLeft);
        }
        await pad(GamepadButton.a);
      }

      await t.tap(find.byKey(const Key('tab-allApps')));
      await t.pump();
      // Controller movement crosses pages as needed to reach the origin.
      final sections = h.controller.libraryFolders(_library(t).mode);
      final targetIndex = sections.indexWhere(
        (s) => s.collectionId == origin.id,
      );
      for (var i = 0; i < targetIndex; i++) {
        await pad(GamepadButton.dpadRight);
      }
      expect(_library(t).focusedId, folderFocusId(initialName));
      final oldPage = sorted
          ? t.widget<GridPageIndicator>(find.byType(GridPageIndicator)).page
          : 0;
      await pad(GamepadButton.y);
      final session = t
          .widget<GlobalSearchSheet>(find.byType(GlobalSearchSheet))
          .session;
      final query = separate
          ? 'visit'
          : action == 'sort backward'
          ? 'zulu'
          : 'arcade';
      for (final ch in query.split('')) {
        await key(ch);
      }
      await pad(GamepadButton.b);
      await t.pump(const Duration(milliseconds: 200));
      expect(session.focusedHit?.collectionId, visited.id);
      final state = (
        session.query,
        session.filter,
        session.keyboardVisible,
        session.keyRow,
        session.keyCol,
        session.chipsFocused,
        session.chipIndex,
      );
      await pad(GamepadButton.a);
      expect(_library(t).openFolderTitle, visited.name);

      if (action == 'rename origin') {
        store.rename(origin.id, '$initialName z');
        await t.pump();
      } else if (action == 'delete origin' ||
          action == 'replace origin' ||
          action == 'delete visited') {
        store.delete(origin.id);
        if (action == 'replace origin') {
          final replacement = store.create(initialName, gameId: 'app-1')!;
          expect(replacement.id, isNot(origin.id));
        }
        await t.pump();
      } else if (action != 'none') {
        await pad(GamepadButton.start);
        TileMenu menu() => t.widget<TileMenu>(find.byType(TileMenu));
        final rename = menu().entries.indexWhere(
          (e) => e.key == const Key('menu-rename-collection'),
        );
        expect(rename, greaterThanOrEqualTo(0));
        for (
          var i = 0;
          i <= menu().entries.length && menu().selected != rename;
          i++
        ) {
          await pad(GamepadButton.dpadDown);
        }
        await pad(GamepadButton.a);
        if (sorted) {
          for (var i = 0; i < initialName.length; i++) {
            await pad(GamepadButton.x);
          }
          final next = action == 'sort forward'
              ? 'zulu picks'
              : 'aardvark picks';
          for (final ch in next.split('')) {
            if (ch == ' ') {
              await pad(GamepadButton.y);
            } else {
              await key(ch);
            }
          }
        } else {
          await pad(GamepadButton.y);
          await key('z');
        }
        await pad(
          action == 'cancel rename' ? GamepadButton.b : GamepadButton.start,
        );
      }
      if (action == 'none' || action == 'cancel rename') {
        expect(store.byId(origin.id)!.name, initialName);
      }
      await pad(GamepadButton.b);
      expect(find.byType(GlobalSearchSheet), findsOneWidget);
      expect(
        session.focusedHit?.collectionId,
        sorted || action == 'delete visited' ? null : visited.id,
      );
      expect(
        identical(
          t.widget<GlobalSearchSheet>(find.byType(GlobalSearchSheet)).session,
          session,
        ),
        isTrue,
      );
      expect((
        session.query,
        session.filter,
        session.keyboardVisible,
        session.keyRow,
        session.keyCol,
        session.chipsFocused,
        session.chipIndex,
      ), state);
      expect(
        _library(t).openFolderTitle,
        isNull,
        reason: 'a root tile is not an interior origin',
      );
      expect(h.adapter.launchCount, 0);
      await pad(GamepadButton.b);
      expect(find.byType(GlobalSearchSheet), findsNothing);
      expect(_library(t).openFolderTitle, isNull);
      final currentOrigin = store.byId(origin.id);
      if (currentOrigin != null) {
        final focus = folderFocusId(currentOrigin.name);
        expect(_library(t).focusedId, focus);
        expect(
          find.byKey(Key('folder-${folderSlugOf(currentOrigin.name)}')),
          findsOneWidget,
        );
        expect(
          focusOn(t, Key('folder-${folderSlugOf(currentOrigin.name)}')),
          isTrue,
        );
        if (sorted) {
          final indicator = t.widget<GridPageIndicator>(
            find.byType(GridPageIndicator),
          );
          final index = h.controller
              .libraryFolders(_library(t).mode)
              .indexWhere((s) => s.collectionId == origin.id);
          expect(indicator.page, indicator.pager.pageOf(index));
          expect(indicator.page, isNot(oldPage));
        }
        await pad(GamepadButton.a);
        expect(_library(t).openFolderTitle, currentOrigin.name);
        expect(_library(t).focusedId, 'app-2');
      } else {
        expect(_library(t).focusedId, isNot(folderFocusId(initialName)));
        final valid = h.controller
            .libraryFolders(_library(t).mode)
            .any((s) => folderFocusId(s.title) == _library(t).focusedId);
        expect(valid, isTrue);
        await pad(GamepadButton.a);
        expect(_library(t).openFolderTitle, isNot(initialName));
      }
      expect(h.adapter.launchCount, 0);
    });
  }
}
