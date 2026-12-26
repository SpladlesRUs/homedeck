import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/collections.dart';
import 'package:homedeck/core/gamepad.dart';
import 'package:homedeck/core/library_groups.dart';
import 'package:homedeck/platform/windows_native_bridge.dart';
import 'package:homedeck/ui/home_grid.dart';
import 'package:homedeck/ui/home_screen.dart';
import 'package:homedeck/ui/library_view.dart';
import 'package:homedeck/ui/menu_chrome.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../helpers/test_harness.dart';

/// Ally X device smoke (PR #108 at e7e1651): 960x600 client at 144 DPI,
/// 30 games, Native folder, Down twice to Game 07, dock idle-hidden, then a
/// `dock-reveal-hit` Invoke. The dock took its height from the folder grid's
/// scroll viewport but the page did not scroll, so only 25 of ~52 physical
/// px of Game 07's focus ring stayed visible. Same fixture as
/// library_pager_viewport_test.dart.
const _sizes = [
  (name: '960x600@144dpi', size: Size(960, 600), ratio: 1.5),
  (name: '1280x800@144dpi', size: Size(1280, 800), ratio: 1.5),
  (name: '1280x800@96dpi', size: Size(1280, 800), ratio: 1.0),
];

void _setView(WidgetTester tester, Size size, double ratio) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = ratio;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<Harness> _library(
  WidgetTester tester, {
  List<String> collections = const [],
}) async {
  final harness = await createHarnessForWidgets(
    tester,
    collections: (paths) => CollectionsStore(path: paths.collectionsFile),
  );
  await tester.runAsync(() async {
    for (var i = 1; i <= 30; i++) {
      final name = 'Game ${i.toString().padLeft(2, '0')}';
      await harness.controller.addRecord(
        displayName: name,
        target: windowsTarget(p.join(harness.directory.path, '$name.exe')),
      );
    }
  });
  await pumpHomeDeck(tester, harness);
  harness.controller.collections.active = true;
  for (final name in collections) {
    harness.controller.collections.create(name, gameId: 'app-1');
  }
  await tester.tap(find.byKey(const Key('tab-allApps')));
  await tester.pump();
  return harness;
}

String? _focusedId(WidgetTester tester) =>
    tester.widget<LibraryView>(find.byType(LibraryView)).focusedId;

ScrollPosition _position(WidgetTester tester, Key scroll) => tester
    .state<ScrollableState>(
      find.descendant(
        of: find.byKey(scroll),
        matching: find.byType(Scrollable),
      ),
    )
    .position;

Future<void> _waitDockHidden(WidgetTester tester) async {
  await tester.pump(
    HomeScreen.dockIdleHideDelay + const Duration(milliseconds: 100),
  );
  await tester.pump(const Duration(milliseconds: 300));
  // The scroll that follows a viewport change lands on the next frame.
  await tester.pump();
  expect(find.byType(TabDock), findsNothing);
  expect(HomeScreen.dockRevealPeerVisible, isTrue);
}

enum _Reveal { peer, strip, key }

Future<void> _reveal(WidgetTester tester, _Reveal how) async {
  switch (how) {
    case _Reveal.peer:
      WindowsNativeBridge.onDockRevealPeer!();
    case _Reveal.strip:
      await tester.tap(find.byKey(const Key('dock-reveal-hit')));
    case _Reveal.key:
      await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
  }
  await tester.pump();
  expect(find.byType(TabDock), findsOneWidget);
}

/// [rect] lies inside [bounds] (half a logical px of slack).
void _expectInside(Rect rect, Rect bounds, String reason) {
  const slack = 0.5;
  expect(
    rect.top >= bounds.top - slack &&
        rect.bottom <= bounds.bottom + slack &&
        rect.left >= bounds.left - slack &&
        rect.right <= bounds.right + slack,
    isTrue,
    reason: '$reason: $rect outside $bounds',
  );
}

/// The selected tile is fully inside the scroll viewport, on screen and
/// above the dock; the page indicator and its chevrons stay on screen
/// above the dock too.
void _expectClearOfDock(
  WidgetTester tester, {
  required Finder tile,
  required Key scroll,
  required String indicator,
  required String reason,
}) {
  expect(tester.takeException(), isNull, reason: reason);
  expect(tile, findsOneWidget, reason: reason);
  final screen =
      Offset.zero & tester.view.physicalSize / tester.view.devicePixelRatio;
  final dock = find.byType(TabDock);
  final above = dock.evaluate().isEmpty
      ? screen
      : Rect.fromLTRB(0, 0, screen.right, tester.getRect(dock).top);
  final rect = tester.getRect(tile);
  _expectInside(rect, tester.getRect(find.byKey(scroll)), '$reason viewport');
  _expectInside(rect, screen, '$reason screen');
  _expectInside(rect, above, '$reason above dock');
  for (final part in ['indicator', 'prev', 'next']) {
    final key = Key('$indicator-page-$part');
    if (find.byKey(key).evaluate().isEmpty) {
      expect(part, isNot('indicator'), reason: '$reason no indicator');
      continue;
    }
    _expectInside(tester.getRect(find.byKey(key)), above, '$reason $part');
  }
}

void main() {
  for (final view in _sizes) {
    for (final (row, downs, id, how) in [
      ('top', 0, 'app-1', _Reveal.peer),
      ('middle', 1, 'app-4', _Reveal.peer),
      // The device repro: Game 07 after Down twice.
      ('bottom', 2, 'app-7', _Reveal.peer),
      ('bottom', 2, 'app-7', _Reveal.strip),
      ('bottom', 2, 'app-7', _Reveal.key),
      ('page 2 bottom', 5, 'app-16', _Reveal.peer),
    ]) {
      testWidgets('folder $row-row tile stays visible when the dock shows '
          '(${how.name}) at ${view.name}', (tester) async {
        _setView(tester, view.size, view.ratio);
        final harness = await _library(tester);
        expect(_focusedId(tester), folderFocusId('Native'));
        harness.gamepad.emit(GamepadButton.a);
        await tester.pump();
        await tester.pump();
        expect(find.byKey(const Key('folder-interior')), findsOneWidget);
        for (var i = 0; i < downs; i++) {
          await sendArrow(tester, LogicalKeyboardKey.arrowDown);
        }
        expect(_focusedId(tester), id);
        const scroll = Key('folder-interior-scroll');
        final tile = find.byKey(ValueKey('tile-$id'));
        // Device repro idled 3.2 s; inside a folder the dock is down.
        await tester.pump(const Duration(milliseconds: 3200));
        expect(find.byType(TabDock), findsNothing);
        expect(HomeScreen.dockRevealPeerVisible, isTrue);
        _expectClearOfDock(
          tester,
          tile: tile,
          scroll: scroll,
          indicator: 'folder',
          reason: 'hidden',
        );
        final label = tester
            .widget<Text>(find.byKey(const Key('folder-page-label')))
            .data;

        await _reveal(tester, how);
        // Device samples: 431 ms and 1119 ms after the Invoke.
        for (final ms in [431, 688]) {
          await tester.pump(Duration(milliseconds: ms));
          // The scroll that follows a viewport change lands on the next
          // frame (16 ms on device).
          await tester.pump();
          final reason = '${how.name} +${ms}ms';
          expect(_focusedId(tester), id, reason: reason);
          _expectClearOfDock(
            tester,
            tile: tile,
            scroll: scroll,
            indicator: 'folder',
            reason: reason,
          );
          expect(
            tester
                .widget<Text>(find.byKey(const Key('folder-page-label')))
                .data,
            label,
            reason: reason,
          );
        }
        expect(harness.adapter.launchCount, 0);
      });
    }

    testWidgets(
      'root page selection stays visible when the dock shows and returns '
      'to the dock-hidden layout at ${view.name}',
      (tester) async {
        _setView(tester, view.size, view.ratio);
        final harness = await _library(
          tester,
          collections: [for (var i = 1; i <= 20; i++) 'Shelf $i'],
        );
        const scroll = Key('library-root-scroll');
        Finder tileFor(String id) => id == addTileId
            ? find.byKey(const ValueKey('tile-add'))
            : find.byKey(ValueKey(id));

        Future<void> check(String row) async {
          final id = _focusedId(tester)!;
          final tile = tileFor(id);
          await _waitDockHidden(tester);
          _expectClearOfDock(
            tester,
            tile: tile,
            scroll: scroll,
            indicator: 'library',
            reason: '$row hidden',
          );
          final hiddenRect = tester.getRect(tile);
          final hiddenPixels = _position(tester, scroll).pixels;
          final label = tester
              .widget<Text>(find.byKey(const Key('library-page-label')))
              .data;

          await _reveal(tester, _Reveal.peer);
          for (final ms in [431, 688]) {
            await tester.pump(Duration(milliseconds: ms));
            // The scroll that follows a viewport change lands on the next
            // frame (16 ms on device).
            await tester.pump();
            expect(_focusedId(tester), id, reason: '$row +${ms}ms');
            _expectClearOfDock(
              tester,
              tile: tile,
              scroll: scroll,
              indicator: 'library',
              reason: '$row +${ms}ms',
            );
          }

          // Idle hides the dock again: same focus, page and layout.
          await _waitDockHidden(tester);
          expect(_focusedId(tester), id, reason: '$row re-hidden');
          expect(
            tester
                .widget<Text>(find.byKey(const Key('library-page-label')))
                .data,
            label,
          );
          expect(
            _position(tester, scroll).pixels,
            moreOrLessEquals(hiddenPixels),
            reason: row,
          );
          final rehidden = tester.getRect(tile);
          for (final (a, b) in [
            (rehidden.left, hiddenRect.left),
            (rehidden.top, hiddenRect.top),
            (rehidden.right, hiddenRect.right),
            (rehidden.bottom, hiddenRect.bottom),
          ]) {
            expect(a, moreOrLessEquals(b), reason: row);
          }
        }

        expect(_focusedId(tester), folderFocusId('Native'));
        await check('top');
        await sendArrow(tester, LogicalKeyboardKey.arrowDown);
        await check('middle');
        await sendArrow(tester, LogicalKeyboardKey.arrowDown);
        await check('bottom');
        // The Add tile on the last page.
        for (var i = 0; i < 30 && _focusedId(tester) != addTileId; i++) {
          await sendArrow(tester, LogicalKeyboardKey.arrowRight);
        }
        expect(_focusedId(tester), addTileId);
        await check('add');
        expect(harness.adapter.launchCount, 0);
      },
    );

    testWidgets(
      'group chips stay visible when the dock shows at ${view.name}',
      (tester) async {
        _setView(tester, view.size, view.ratio);
        final harness = await _library(
          tester,
          collections: [for (var i = 1; i <= 20; i++) 'Shelf $i'],
        );
        await sendArrow(tester, LogicalKeyboardKey.arrowUp);
        const chip = Key('library-mode-console');
        const scroll = Key('library-root-scroll');
        await _waitDockHidden(tester);
        await _reveal(tester, _Reveal.peer);
        await tester.pump(const Duration(milliseconds: 431));
        await tester.pump();
        expect(tester.takeException(), isNull);
        final dockTop = tester.getRect(find.byType(TabDock)).top;
        final rect = tester.getRect(find.byKey(chip));
        _expectInside(rect, tester.getRect(find.byKey(scroll)), 'chips');
        expect(rect.bottom, lessThanOrEqualTo(dockTop + 0.5));
        expect(harness.adapter.launchCount, 0);
      },
    );
  }
}
