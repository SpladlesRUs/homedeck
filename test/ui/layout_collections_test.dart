import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/collections.dart';
import 'package:homedeck/core/gamepad.dart';
import 'package:homedeck/ui/home_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../helpers/test_harness.dart';

/// M75 × M73: XMB lists collections as Library columns, and the tile menu
/// (Add to collection) works on Carousel and XMB tiles.

Future<Harness> _setUp(WidgetTester tester, String layout) async {
  tester.view.physicalSize = const Size(1280, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final harness = await createHarnessForWidgets(
    tester,
    collections: (paths) => CollectionsStore(path: paths.collectionsFile),
  );
  await tester.runAsync(() async {
    for (var i = 1; i <= 4; i++) {
      final name = 'Game 0$i';
      await harness.controller.addRecord(
        displayName: name,
        target: windowsTarget(p.join(harness.directory.path, '$name.exe')),
        pinToHome: i <= 2,
      );
    }
    await harness.controller.updateAppearance(
      (s) => s.copyWith(layoutSelection: layout),
    );
  });
  await pumpHomeDeck(tester, harness);
  await tester.pump();
  await tester.pump();
  expect(harness.controller.collections.loaded, isTrue);
  return harness;
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 260)),
  );
  await tester.pump();
  await tester.pump();
}

void main() {
  setUp(() => HomeScreen.homeLayoutPeerStatus = '');

  testWidgets('XMB shows each non-empty collection as a column after the '
      'store folders, and it follows edits', (tester) async {
    final harness = await _setUp(tester, 'xmb');
    harness.controller.collections.create('Couch', gameId: 'app-3');
    harness.controller.collections.create('Empty one');
    await _settle(tester);

    final seen = <String>[];
    for (var i = 0; i < 6; i++) {
      final m = RegExp(r'category=(\S+)')
          .firstMatch(HomeScreen.homeLayoutPeerStatus);
      seen.add(m!.group(1)!);
      await sendArrow(tester, LogicalKeyboardKey.arrowRight);
    }
    // Home, Library folder(s), Couch, Settings; the empty one is left out.
    expect(seen.first, 'home');
    expect(seen, contains('library:Couch'));
    expect(seen, isNot(contains('library:Empty_one')));
    expect(seen.last, 'settings');
    expect(
      seen.indexOf('library:Couch'),
      greaterThan(seen.indexWhere((c) => c.startsWith('library:'))),
    );

    // On the Couch column: its only game, and A launches it.
    while (!HomeScreen.homeLayoutPeerStatus.contains(
      'category=library:Couch',
    )) {
      await sendArrow(tester, LogicalKeyboardKey.arrowLeft);
    }
    expect(
      HomeScreen.homeLayoutPeerStatus,
      contains('focus=app-3 index=1/1 game=Game 03'),
    );
    harness.gamepad.emit(GamepadButton.a);
    await _settle(tester);
    expect(harness.adapter.launchCount, 1);
  });

  for (final layout in ['carousel', 'xmb']) {
    testWidgets('$layout: Start → Add to collection opens the picker for the '
        'focused game', (tester) async {
      final harness = await _setUp(tester, layout);
      expect(HomeScreen.homeLayoutPeerStatus, contains('focus=app-1 '));
      harness.gamepad.emit(GamepadButton.start);
      await tester.pump();
      final item = find.byKey(const Key('menu-add-to-collection'));
      expect(item, findsOneWidget);
      // Move / New page / Refresh are Standard-only.
      expect(find.byKey(const Key('menu-reorder')), findsNothing);
      await tester.ensureVisible(item);
      await tester.tap(item);
      await _settle(tester);
      expect(find.byKey(const Key('collection-picker')), findsOneWidget);
    });
  }
}
