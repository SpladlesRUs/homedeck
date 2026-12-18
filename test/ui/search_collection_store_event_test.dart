import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/collections.dart';
import 'package:homedeck/core/gamepad.dart';
import 'package:homedeck/core/library_groups.dart';
import 'package:homedeck/ui/home_screen.dart';
import 'package:homedeck/ui/library_view.dart';
import 'package:homedeck/ui/search_sheet.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_harness.dart';

void main() {
  for (final origin in ['Home', 'root', 'interior']) {
    for (final action in [
      'none',
      'rename',
      'rename away',
      'rename and reuse',
      'delete',
      'delete and reuse',
    ]) {
      testWidgets('visited store event $action from $origin', (t) async {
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
        final original = h.controller.collections.create(
          'Origin Room',
          gameId: 'app-2',
        )!;
        final visited = h.controller.collections.create(
          'Arcade Picks',
          gameId: 'app-1',
        )!;
        Future<void> pad(GamepadButton b) async {
          now = now.add(const Duration(seconds: 1));
          h.gamepad.emit(b);
          await t.pump();
        }

        if (origin != 'Home') {
          await t.tap(find.byKey(const Key('tab-allApps')));
          await t.pump();
          await pad(GamepadButton.dpadRight);
          expect(
            t.widget<LibraryView>(find.byType(LibraryView)).focusedId,
            folderFocusId(original.name),
          );
          if (origin == 'interior') await pad(GamepadButton.a);
        }
        await pad(GamepadButton.y);
        await pad(GamepadButton.b);
        final held = t
            .widget<GlobalSearchSheet>(find.byType(GlobalSearchSheet))
            .session;
        held.type('arcade');
        await t.pump(const Duration(milliseconds: 200));
        await pad(GamepadButton.a);
        expect(
          t.widget<LibraryView>(find.byType(LibraryView)).openFolderTitle,
          visited.name,
        );
        final snapshot = (
          held.query,
          held.filter,
          held.keyboardVisible,
          held.keyRow,
          held.keyCol,
          held.chipsFocused,
          held.chipIndex,
        );
        if (action.startsWith('rename')) {
          h.controller.collections.rename(
            visited.id,
            action == 'rename away' ? 'Zulu Room' : 'Arcade Revisited',
          );
          await t.pump();
          expect(
            t.widget<LibraryView>(find.byType(LibraryView)).openFolderTitle,
            h.controller.collections.byId(visited.id)!.name,
          );
          expect(
            t.widget<LibraryView>(find.byType(LibraryView)).focusedId,
            'app-1',
          );
        } else if (action.startsWith('delete')) {
          h.controller.collections.delete(visited.id);
          await t.pump();
        }
        if (action.endsWith('reuse')) {
          final replacement = h.controller.collections.create(
            'Arcade Picks',
            gameId: 'app-3',
          )!;
          expect(replacement.id, isNot(visited.id));
          await t.pump();
        }

        await pad(GamepadButton.b);
        expect(h.adapter.launchCount, 0);
        final returned = find.byType(GlobalSearchSheet).evaluate().isNotEmpty;
        if (!returned) {
          expect(
            t.widget<LibraryView>(find.byType(LibraryView)).openFolderTitle,
            isNull,
          );
          await pad(GamepadButton.a);
          expect(h.adapter.launchCount, 0);
        }
        expect(
          returned,
          isTrue,
          reason: 'Held Search should survive a current collection store rename; this injected path bypasses the naming UI',
        );
        expect(
          identical(
            t.widget<GlobalSearchSheet>(find.byType(GlobalSearchSheet)).session,
            held,
          ),
          isTrue,
        );
        expect((
          held.query,
          held.filter,
          held.keyboardVisible,
          held.keyRow,
          held.keyCol,
          held.chipsFocused,
          held.chipIndex,
        ), snapshot);
        if (action == 'rename away' || action.startsWith('delete')) {
          expect(
            held.results.any((hit) => hit.collectionId == visited.id),
            isFalse,
          );
          if (held.results.isEmpty) {
            await pad(GamepadButton.a);
            expect(find.byType(GlobalSearchSheet), findsOneWidget);
          }
        } else {
          expect(held.focusedHit?.collectionId, visited.id);
          expect(
            held.focusedHit?.title,
            h.controller.collections.byId(visited.id)!.name,
          );
        }
        await pad(GamepadButton.b);
        expect(find.byType(GlobalSearchSheet), findsNothing);
        if (origin == 'Home') {
          expect(find.byType(LibraryView), findsNothing);
        } else {
          final library = t.widget<LibraryView>(find.byType(LibraryView));
          expect(
            library.openFolderTitle,
            origin == 'interior' ? original.name : null,
          );
          expect(
            library.focusedId,
            origin == 'interior' ? 'app-2' : folderFocusId(original.name),
          );
        }
        expect(h.adapter.launchCount, 0);
      });
    }
  }
}
