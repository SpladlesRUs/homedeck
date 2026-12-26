import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/collections.dart';
import 'package:homedeck/core/gamepad.dart';
import 'package:homedeck/ui/home_grid.dart';
import 'package:homedeck/ui/library_view.dart';
import 'package:homedeck/core/library_groups.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../helpers/test_harness.dart';

/// Codex device survey: 30 games, 960x600 client at 150% (logical 640x400)
/// overflowed the Library pager by 57 px. 1280x800 at 150% and 100% must
/// keep the layout they had.
const _sizes = [
  (name: '960x600@144dpi', size: Size(960, 600), ratio: 1.5, fits: false),
  (name: '1280x800@144dpi', size: Size(1280, 800), ratio: 1.5, fits: true),
  (name: '1280x800@96dpi', size: Size(1280, 800), ratio: 1.0, fits: true),
];

void _setView(WidgetTester tester, Size size, double ratio) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = ratio;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<Harness> _library(
  WidgetTester tester, {
  int games = 30,
  List<String> collections = const [],
}) async {
  final harness = await createHarnessForWidgets(
    tester,
    collections: (paths) => CollectionsStore(path: paths.collectionsFile),
  );
  await tester.runAsync(() async {
    for (var i = 1; i <= games; i++) {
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

Future<void> _pressA(WidgetTester tester, Harness harness) async {
  harness.gamepad.emit(GamepadButton.a);
  await tester.pump();
  await tester.pump();
}

ScrollPosition _position(WidgetTester tester, Key scroll) => tester
    .state<ScrollableState>(
      find.descendant(
        of: find.byKey(scroll),
        matching: find.byType(Scrollable),
      ),
    )
    .position;

/// The focused tile is on screen, inside the page's scroll viewport, and
/// tall enough to read: not squeezed to a sliver.
void _expectVisible(
  WidgetTester tester,
  Finder tile,
  Key scroll, {
  required double minHeight,
  String? reason,
}) {
  expect(tile, findsOneWidget, reason: reason);
  final rect = tester.getRect(tile);
  final viewport = tester.getRect(find.byKey(scroll));
  final screen =
      Offset.zero & tester.view.physicalSize / tester.view.devicePixelRatio;
  const slack = 0.5;
  for (final (name, bounds) in [('viewport', viewport), ('screen', screen)]) {
    expect(
      rect.top >= bounds.top - slack &&
          rect.bottom <= bounds.bottom + slack &&
          rect.left >= bounds.left - slack &&
          rect.right <= bounds.right + slack,
      isTrue,
      reason: '${reason ?? ''} $rect outside $name $bounds',
    );
  }
  expect(rect.height, greaterThanOrEqualTo(minHeight), reason: reason);
}

void _expectNoStretch(WidgetTester tester, Key scroll) {
  final scrollable = find.descendant(
    of: find.byKey(scroll),
    matching: find.byType(Scrollable),
  );
  expect(
    find.descendant(
      of: find.byKey(scroll),
      matching: find.byType(StretchingOverscrollIndicator),
    ),
    findsNothing,
  );
  expect(
    find.descendant(
      of: find.byKey(scroll),
      matching: find.byType(GlowingOverscrollIndicator),
    ),
    findsNothing,
  );
  expect(
    tester.widget<Scrollable>(scrollable).physics,
    isA<ClampingScrollPhysics>(),
  );
}

void _expectOnScreen(WidgetTester tester, Finder finder) {
  final rect = tester.getRect(finder);
  final screen =
      Offset.zero & tester.view.physicalSize / tester.view.devicePixelRatio;
  expect(
    screen.inflate(0.5).contains(rect.topLeft) &&
        screen.inflate(0.5).contains(rect.bottomRight),
    isTrue,
    reason: '$rect off screen $screen',
  );
}

void main() {
  for (final view in _sizes) {
    testWidgets('folder pages fit and keep focus visible at ${view.name}', (
      tester,
    ) async {
      _setView(tester, view.size, view.ratio);
      final harness = await _library(tester);
      expect(tester.takeException(), isNull);
      // Controller route: A opens the focused Native folder.
      expect(_focusedId(tester), folderFocusId('Native'));
      await _pressA(tester, harness);
      // Before the fix: "A RenderFlex overflowed by 57 pixels on the right"
      // from the page indicator in the 265-px folder pane.
      expect(tester.takeException(), isNull);
      const scroll = Key('folder-interior-scroll');
      expect(find.byKey(const Key('folder-page-indicator')), findsOneWidget);
      _expectOnScreen(tester, find.byKey(const Key('folder-page-indicator')));
      final label = find.byKey(const Key('folder-page-label'));
      expect(
        tester.getRect(label).right,
        lessThanOrEqualTo(
          tester.getRect(find.byKey(const Key('folder-page-indicator'))).right,
        ),
      );
      if (view.fits) {
        // Content already fits: nothing to scroll, layout as before.
        expect(_position(tester, scroll).maxScrollExtent, 0);
      }
      _expectNoStretch(tester, scroll);

      // Walk every row of every page: keyboard for the first half, the
      // controller D-pad for the rest. 30 games = 4 pages of 3x3.
      for (var step = 0; step < 11; step++) {
        if (step < 6) {
          await sendArrow(tester, LogicalKeyboardKey.arrowDown);
        } else {
          harness.gamepad.emit(GamepadButton.dpadDown);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 50));
        }
        await tester.pump();
        expect(tester.takeException(), isNull, reason: 'step $step');
        final id = _focusedId(tester)!;
        _expectVisible(
          tester,
          find.byKey(ValueKey('tile-$id')),
          scroll,
          minHeight: 30,
          reason: 'step $step $id',
        );
      }
      expect(_focusedId(tester), 'app-28');
      expect(
        tester.widget<Text>(find.byKey(const Key('folder-page-label'))).data,
        startsWith('Page 4 of 4'),
      );

      // UIA route: Invoke the Previous page chevron, then back up a row.
      tester
          .widget<Semantics>(find.byKey(const Key('folder-page-prev')))
          .properties
          .onTap!();
      await tester.pump();
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(_focusedId(tester), 'app-19');
      _expectVisible(
        tester,
        find.byKey(const ValueKey('tile-app-19')),
        scroll,
        minHeight: 30,
      );
      await sendArrow(tester, LogicalKeyboardKey.arrowUp);
      await tester.pump();
      _expectVisible(
        tester,
        find.byKey(ValueKey('tile-${_focusedId(tester)}')),
        scroll,
        minHeight: 30,
      );
      // Scrolling stays clamped (no overscroll stretch past either end).
      final position = _position(tester, scroll);
      await tester.drag(find.byKey(scroll), const Offset(0, 400));
      await tester.pump();
      expect(position.pixels, 0);
      await tester.drag(find.byKey(scroll), const Offset(0, -800));
      await tester.pump();
      expect(position.pixels, moreOrLessEquals(position.maxScrollExtent));
      expect(harness.adapter.launchCount, 0);
    });

    testWidgets('paged root fits and keeps focus visible at ${view.name}', (
      tester,
    ) async {
      _setView(tester, view.size, view.ratio);
      final harness = await _library(
        tester,
        collections: [for (var i = 1; i <= 20; i++) 'Shelf $i'],
      );
      expect(tester.takeException(), isNull);
      const scroll = Key('library-root-scroll');
      expect(find.byKey(const Key('library-page-indicator')), findsOneWidget);
      _expectOnScreen(tester, find.byKey(const Key('library-page-indicator')));
      if (view.fits) {
        expect(_position(tester, scroll).maxScrollExtent, 0);
      }
      _expectNoStretch(tester, scroll);
      _expectVisible(
        tester,
        find.byKey(const Key('folder-native')),
        scroll,
        minHeight: 60,
      );
      // 22 cells (Native, 20 collections, Add) = 2 pages of 5x3.
      for (var step = 0; step < 4; step++) {
        harness.gamepad.emit(GamepadButton.dpadDown);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pump();
        expect(tester.takeException(), isNull);
        final id = _focusedId(tester)!;
        final tile = id == addTileId
            ? find.byKey(const ValueKey('tile-add'))
            : find.byKey(ValueKey(id));
        _expectVisible(tester, tile, scroll, minHeight: 60, reason: id);
      }
      expect(
        tester.widget<Text>(find.byKey(const Key('library-page-label'))).data,
        startsWith('Page 2 of 2'),
      );
      // Back to the group chips: they scroll into view too.
      for (var step = 0; step < 6; step++) {
        await sendArrow(tester, LogicalKeyboardKey.arrowUp);
        await tester.pump();
      }
      _expectVisible(
        tester,
        find.byKey(const Key('library-mode-console')),
        scroll,
        minHeight: 10,
      );
      expect(tester.takeException(), isNull);
      expect(harness.adapter.launchCount, 0);
    });
  }

  for (final view in _sizes) {
    testWidgets('a center click opens a root folder at ${view.name}', (
      tester,
    ) async {
      _setView(tester, view.size, view.ratio);
      final harness = await _library(tester);
      // The center must land on the folder art, not the inset under it.
      await tester.tap(find.byKey(const Key('folder-native')));
      await tester.pump();
      expect(find.byKey(const Key('folder-interior')), findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(harness.adapter.launchCount, 0);
    });
  }

  testWidgets('focused tile stays visible across window resizes', (
    tester,
  ) async {
    _setView(tester, const Size(1280, 800), 1);
    final harness = await _library(tester);
    await _pressA(tester, harness);
    // Bottom row of page 2: the row a short viewport pushes off-screen.
    for (var step = 0; step < 5; step++) {
      await sendArrow(tester, LogicalKeyboardKey.arrowDown);
    }
    await sendArrow(tester, LogicalKeyboardKey.arrowRight);
    expect(_focusedId(tester), 'app-17');
    const scroll = Key('folder-interior-scroll');
    for (final (size, ratio) in [
      (const Size(960, 600), 1.5),
      (const Size(1280, 800), 1.5),
      (const Size(960, 600), 1.5),
      (const Size(1280, 800), 1.0),
    ]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = ratio;
      await tester.pump();
      await tester.pump();
      expect(tester.takeException(), isNull, reason: '$size@$ratio');
      expect(_focusedId(tester), 'app-17');
      _expectVisible(
        tester,
        find.byKey(const ValueKey('tile-app-17')),
        scroll,
        minHeight: 30,
        reason: '$size@$ratio',
      );
      if (ratio == 1.0) {
        expect(_position(tester, scroll).maxScrollExtent, 0);
        expect(_position(tester, scroll).pixels, 0);
      }
    }
    expect(harness.adapter.launchCount, 0);
  });

  testWidgets('long collection title does not overflow the folder pane', (
    tester,
  ) async {
    _setView(tester, const Size(960, 600), 1.5);
    final name = 'W' * collectionNameMaxLength;
    final harness = await _library(tester, collections: [name]);
    for (var i = 0; i < 2 && _focusedId(tester) != folderFocusId(name); i++) {
      await sendArrow(tester, LogicalKeyboardKey.arrowRight);
    }
    expect(_focusedId(tester), folderFocusId(name));
    await _pressA(tester, harness);
    expect(find.byKey(const Key('folder-interior')), findsOneWidget);
    expect(tester.takeException(), isNull);
    final pane = tester.getRect(
      find.byKey(const Key('folder-interior-scroll')),
    );
    expect(
      tester.getRect(find.byKey(const Key('library-folder-back'))).right,
      lessThanOrEqualTo(pane.right + 0.5),
    );
    expect(harness.adapter.launchCount, 0);
  });
}
