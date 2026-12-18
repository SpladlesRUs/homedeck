import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/collections.dart';
import 'package:homedeck/core/gamepad.dart';
import 'package:homedeck/ui/home_screen.dart';
import 'package:homedeck/ui/library_view.dart';
import 'package:homedeck/ui/search_sheet.dart';
import 'package:homedeck/ui/tile_menu.dart';
import 'package:homedeck/ui/on_screen_keyboard.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_harness.dart';

void main() {
  for (final origin in ['Home', 'Library folder', 'same collection']) {
    for (final action in [
      'none',
      'cancel rename',
      'save rename',
      'rename away',
      'deleted',
      'delete via menu',
    ]) {
      testWidgets(
        'offline collection edit keeps held Search from $origin: $action',
        (t) async {
          var now = DateTime(2026);
          HomeScreen.confirmationClock = () => now;
          addTearDown(() => HomeScreen.confirmationClock = DateTime.now);
          t.view.physicalSize = const Size(1280, 800);
          t.view.devicePixelRatio = 1;
          addTearDown(t.view.resetPhysicalSize);
          addTearDown(t.view.resetDevicePixelRatio);
          final h = await createHarnessForWidgets(
            t,
            collections: (p) => CollectionsStore(path: p.collectionsFile),
          );
          await addSampleAppsForWidgets(t, h, count: 2);
          await pumpHomeDeck(t, h);
          await t.pump();
          await t.pump();
          final collection = h.controller.collections.create(
            'Arcade Picks',
            gameId: 'app-1',
          )!;
          Future<void> pad(GamepadButton b) async {
            now = now.add(const Duration(seconds: 1));
            h.gamepad.emit(b);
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

          String? originFocus;
          if (origin == 'Home') {
            await pad(GamepadButton.dpadRight);
            originFocus = [
              for (final id in ['app-1', 'app-2'])
                if (focusOn(t, ValueKey('tile-$id'))) id,
            ].single;
          }
          if (origin != 'Home') {
            h.controller.collections.create('Origin', gameId: 'app-2');
            await t.tap(find.byKey(const Key('tab-allApps')));
            await t.pump();
            t.widget<LibraryView>(find.byType(LibraryView)).onOpenFolder!(
              origin == 'same collection' ? 'Arcade Picks' : 'Origin',
            );
            await t.pump();
            originFocus = t
                .widget<LibraryView>(find.byType(LibraryView))
                .focusedId;
          }
          await pad(GamepadButton.y);
          final original = t
              .widget<GlobalSearchSheet>(find.byType(GlobalSearchSheet))
              .session;
          for (final ch in 'arcade'.split('')) {
            await key(ch);
          }
          await pad(GamepadButton.b);
          await t.pump(const Duration(milliseconds: 200));
          expect(original.query, 'arcade');
          expect(original.focusedHit?.collectionId, collection.id);
          final heldFocus = (
            original.filter,
            original.keyboardVisible,
            original.keyRow,
            original.keyCol,
            original.chipsFocused,
            original.chipIndex,
          );
          await pad(GamepadButton.a);
          expect(find.byType(GlobalSearchSheet), findsNothing);
          expect(
            t.widget<LibraryView>(find.byType(LibraryView)).openFolderTitle,
            'Arcade Picks',
          );
          if (action == 'deleted') {
            h.controller.collections.delete(collection.id);
            await t.pump();
          } else if (action == 'delete via menu') {
            await pad(GamepadButton.start);
            TileMenu menu() => t.widget<TileMenu>(find.byType(TileMenu));
            final target = menu().entries.indexWhere(
              (e) => e.key == const Key('menu-delete-collection'),
            );
            expect(target, greaterThanOrEqualTo(0));
            for (
              var i = 0;
              i <= menu().entries.length && menu().selected != target;
              i++
            ) {
              await pad(GamepadButton.dpadDown);
            }
            await pad(GamepadButton.a);
            expect(
              find.byKey(const Key('collection-delete-confirm')),
              findsOneWidget,
            );
            await pad(GamepadButton.a);
            expect(h.controller.collections.byId(collection.id), isNull);
          } else if (action != 'none') {
            await pad(GamepadButton.start);
            TileMenu menu() => t.widget<TileMenu>(find.byType(TileMenu));
            final renameIndex = menu().entries.indexWhere(
              (e) => e.key == const Key('menu-rename-collection'),
            );
            expect(renameIndex, greaterThanOrEqualTo(0));
            for (
              var i = 0;
              i <= menu().entries.length && menu().selected != renameIndex;
              i++
            ) {
              await pad(GamepadButton.dpadDown);
            }
            expect(menu().selected, renameIndex);
            await pad(GamepadButton.a);
            expect(
              find.byKey(const Key('collection-name-sheet')),
              findsOneWidget,
            );
            if (action == 'rename away') {
              for (var i = 0; i < 'Arcade Picks'.length; i++) {
                await pad(GamepadButton.x);
              }
            } else {
              await pad(GamepadButton.y);
            }
            await key('z');
            if (action == 'cancel rename') {
              await pad(GamepadButton.b);
              expect(
                h.controller.collections.byId(collection.id)!.name,
                'Arcade Picks',
              );
            } else {
              await pad(GamepadButton.start);
              expect(
                h.controller.collections.byId(collection.id)!.name,
                isNot('Arcade Picks'),
              );
              expect(
                t.widget<LibraryView>(find.byType(LibraryView)).openFolderTitle,
                h.controller.collections.byId(collection.id)!.name,
              );
            }
          }
          if (action != 'delete via menu') {
            await pad(GamepadButton.b);
          }
          expect(h.adapter.launchCount, 0);
          expect(
            find.byType(GlobalSearchSheet),
            findsOneWidget,
            reason: 'B from the same collection should restore Search even if its display name changed',
          );
          final restored = t
              .widget<GlobalSearchSheet>(find.byType(GlobalSearchSheet))
              .session;
          expect(identical(restored, original), isTrue);
          expect(restored.query, 'arcade');
          expect((
            restored.filter,
            restored.keyboardVisible,
            restored.keyRow,
            restored.keyCol,
            restored.chipsFocused,
            restored.chipIndex,
          ), heldFocus);
          if (action == 'rename away' ||
              action == 'deleted' ||
              action == 'delete via menu') {
            expect(
              restored.results.where(
                (hit) => hit.collectionId == collection.id,
              ),
              isEmpty,
            );
            expect(restored.focusedHit, isNull);
            await pad(GamepadButton.a);
            expect(find.byType(GlobalSearchSheet), findsOneWidget);
            expect(h.adapter.launchCount, 0);
          } else {
            expect(restored.focusedHit?.collectionId, collection.id);
            expect(
              restored.focusedHit?.title,
              h.controller.collections.byId(collection.id)!.name,
            );
          }
          await pad(GamepadButton.b);
          expect(find.byType(GlobalSearchSheet), findsNothing);
          if (origin == 'Home') {
            expect(find.byType(LibraryView), findsNothing);
            expect(focusOn(t, ValueKey('tile-$originFocus')), isTrue);
          } else {
            final library = t.widget<LibraryView>(find.byType(LibraryView));
            final sameOrigin = origin == 'same collection';
            final current = h.controller.collections.byId(collection.id);
            expect(
              library.openFolderTitle,
              sameOrigin ? current?.name : 'Origin',
            );
            expect(
              library.focusedId,
              sameOrigin && current == null ? null : originFocus,
            );
          }
          expect(h.adapter.launchCount, 0);
        },
      );
    }
  }
}
