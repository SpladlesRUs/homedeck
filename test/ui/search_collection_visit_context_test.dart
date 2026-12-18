import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/collections.dart';
import 'package:homedeck/core/gamepad.dart';
import 'package:homedeck/core/library_groups.dart';
import 'package:homedeck/ui/home_screen.dart';
import 'package:homedeck/ui/library_view.dart';
import 'package:homedeck/ui/search_sheet.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_harness.dart';

LibraryView _library(WidgetTester t) =>
    t.widget<LibraryView>(find.byType(LibraryView));

void main() {
  for (final route in ['handler', 'same frame', 'controller']) {
    for (final event in ['none', 'create unrelated', 'rename unrelated']) {
      testWidgets('a fresh collection visit wins: $route / $event', (t) async {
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
        await addSampleAppsForWidgets(t, h, count: 3);
        await pumpHomeDeck(t, h);
        await t.pump();
        await t.pump();
        final store = h.controller.collections;
        final origin = store.create('Origin Room', gameId: 'app-2')!;
        final visited = store.create('Arcade Picks', gameId: 'app-1')!;
        final other = store.create('Other Room', gameId: 'app-3')!;
        Future<void> pad(GamepadButton button) async {
          now = now.add(const Duration(seconds: 1));
          h.gamepad.emit(button);
          await t.pump();
        }

        await pad(GamepadButton.y);
        await pad(GamepadButton.b);
        final held = t
            .widget<GlobalSearchSheet>(find.byType(GlobalSearchSheet))
            .session;
        held.type('arcade');
        await t.pump(const Duration(milliseconds: 200));
        await pad(GamepadButton.a);
        expect(_library(t).openFolderTitle, visited.name);

        if (route == 'controller') {
          // Ordinary navigation first returns to Search and closes it. The
          // root grid is not rendered inside the collection interior.
          await pad(GamepadButton.b);
          expect(find.byType(GlobalSearchSheet), findsOneWidget);
          await pad(GamepadButton.b);
          expect(find.byType(LibraryView), findsNothing);
          for (
            var i = 0;
            i < 5 && find.byType(LibraryView).evaluate().isEmpty;
            i++
          ) {
            await pad(GamepadButton.rb);
          }
          expect(_library(t).openFolderTitle, isNull);
          for (
            var i = 0;
            i < 5 && _library(t).focusedId != folderFocusId(other.name);
            i++
          ) {
            await pad(GamepadButton.dpadRight);
          }
          expect(_library(t).focusedId, folderFocusId(other.name));
          await pad(GamepadButton.a);
        } else {
          // This exposes the real handler seam; it is not a claim that a
          // physical controller can open another root tile from an interior.
          _library(t).onOpenFolder!(other.name);
          if (route != 'same frame') await t.pump();
        }
        if (route != 'same frame') {
          expect(_library(t).openFolderTitle, other.name);
          expect(_library(t).focusedId, 'app-3');
        }
        if (event == 'create unrelated') store.create('Unrelated New');
        if (event == 'rename unrelated') {
          store.rename(origin.id, 'Origin Renamed');
        }
        await t.pump();
        expect(_library(t).openFolderTitle, other.name);
        expect(_library(t).focusedId, 'app-3');
        expect(focusOn(t, const ValueKey('tile-app-3')), isTrue);
        expect(find.byType(GlobalSearchSheet), findsNothing);
        await pad(GamepadButton.b);
        expect(_library(t).openFolderTitle, isNull);
        expect(_library(t).focusedId, folderFocusId(other.name));
        expect(find.byType(GlobalSearchSheet), findsNothing);
        // A now deliberately opens Other Room; it cannot revive the old
        // Search or dispatch the unrelated app-1 selected in the prior visit.
        await pad(GamepadButton.a);
        expect(_library(t).openFolderTitle, other.name);
        expect(_library(t).focusedId, 'app-3');
        expect(find.byType(GlobalSearchSheet), findsNothing);
        expect(h.adapter.launchCount, 0);
      });
    }
  }
}
