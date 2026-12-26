import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/gamepad.dart';
import 'package:homedeck/core/models/game_source.dart';
import 'package:homedeck/core/models/tile_kind.dart';
import 'package:homedeck/ui/home_grid.dart';
import 'package:homedeck/ui/home_screen.dart';
import 'package:homedeck/ui/platform_folder.dart';
import 'package:homedeck/ui/settings_stub.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../helpers/test_harness.dart';

void _setView(WidgetTester tester, {Size size = const Size(1280, 800)}) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _press(
  WidgetTester tester,
  Harness harness,
  GamepadButton button,
) async {
  harness.gamepad.emit(button);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 260)),
  );
  await tester.pump();
  await tester.pump();
}

/// [count] Library-only games ("Game 01" …) in the native folder.
Future<Harness> _libraryOnly(WidgetTester tester, int count) async {
  final harness = await createHarnessForWidgets(tester);
  await tester.runAsync(() async {
    for (var i = 1; i <= count; i++) {
      final name = 'Game ${i.toString().padLeft(2, '0')}';
      await harness.controller.addRecord(
        displayName: name,
        target: windowsTarget(p.join(harness.directory.path, '$name.exe')),
      );
    }
  });
  return harness;
}

Future<void> _openNativeFolder(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('tab-allApps')));
  await tester.pump();
  await tester.tap(find.byKey(const Key('folder-native')));
  await tester.pump();
  expect(find.byKey(const Key('folder-interior')), findsOneWidget);
}

String _pageLabel(WidgetTester tester, String prefix) =>
    tester.widget<Text>(find.byKey(Key('$prefix-page-label'))).data!;

Future<void> _openSettings(WidgetTester tester, Harness harness) async {
  await _press(tester, harness, GamepadButton.start);
  await tester.ensureVisible(find.byKey(const Key('menu-settings')));
  await tester.pump();
  await tester.tap(find.byKey(const Key('menu-settings')));
  await tester.pump();
  expect(find.byKey(const Key('settings-panel')), findsOneWidget);
}

bool _switchOn(WidgetTester tester) => tester
    .widget<SwitchListTile>(
      find.descendant(
        of: find.byKey(const Key(kSettingsRightStickId)),
        matching: find.byType(SwitchListTile),
      ),
    )
    .value;

void main() {
  testWidgets('right stick pages a 30-game folder: same row / column, '
      'nothing launches, ends do nothing, the tab stays', (tester) async {
    _setView(tester);
    final harness = await _libraryOnly(tester, 30);
    await pumpHomeDeck(tester, harness);
    await _openNativeFolder(tester);
    expect(HomeScreen.rightStickPeerStatus, 'paging=on last=none');

    // Game 05 (row 2, column 2 of page 1), by D-pad (a tap launches).
    expect(focusOn(tester, const ValueKey('tile-app-1')), isTrue);
    await _press(tester, harness, GamepadButton.dpadRight);
    await _press(tester, harness, GamepadButton.dpadDown);
    expect(focusOn(tester, const ValueKey('tile-app-5')), isTrue);
    expect(_pageLabel(tester, 'folder'), startsWith('Page 1 of 4'));

    await _press(tester, harness, GamepadButton.rsDown);
    expect(focusOn(tester, const ValueKey('tile-app-14')), isTrue);
    expect(find.byKey(const ValueKey('tile-app-5')), findsNothing);
    expect(_pageLabel(tester, 'folder'), startsWith('Page 2 of 4'));
    expect(
      HomeScreen.rightStickPeerStatus,
      'paging=on last=library-folder page=2/4',
    );

    await _press(tester, harness, GamepadButton.rsRight);
    expect(focusOn(tester, const ValueKey('tile-app-23')), isTrue);
    expect(_pageLabel(tester, 'folder'), startsWith('Page 3 of 4'));

    // Page 4 holds games 28-30: the same cell clamps to the last game.
    await _press(tester, harness, GamepadButton.rsDown);
    expect(focusOn(tester, const ValueKey('tile-app-30')), isTrue);
    expect(_pageLabel(tester, 'folder'), startsWith('Page 4 of 4'));

    // The last page: no tab switch, no dock jump, focus stays.
    await _press(tester, harness, GamepadButton.rsDown);
    await _press(tester, harness, GamepadButton.rsRight);
    expect(focusOn(tester, const ValueKey('tile-app-30')), isTrue);
    expect(find.byKey(const Key('folder-interior')), findsOneWidget);

    await _press(tester, harness, GamepadButton.rsUp);
    expect(focusOn(tester, const ValueKey('tile-app-21')), isTrue);
    await _press(tester, harness, GamepadButton.rsLeft);
    await _press(tester, harness, GamepadButton.rsLeft);
    expect(focusOn(tester, const ValueKey('tile-app-3')), isTrue);
    expect(_pageLabel(tester, 'folder'), startsWith('Page 1 of 4'));
    await _press(tester, harness, GamepadButton.rsUp);
    expect(focusOn(tester, const ValueKey('tile-app-3')), isTrue);
    expect(
      HomeScreen.rightStickPeerStatus,
      'paging=on last=library-folder page=1/4',
    );

    await _settle(tester);
    expect(harness.adapter.launchCount, 0);

    // A launches the game the stick left focused, once.
    await _press(tester, harness, GamepadButton.rsDown);
    expect(focusOn(tester, const ValueKey('tile-app-12')), isTrue);
    await _press(tester, harness, GamepadButton.a);
    await _settle(tester);
    expect(harness.adapter.launched, hasLength(1));
    expect(harness.adapter.launched.single.value, endsWith('Game 12.exe'));
  });

  testWidgets('right stick pages the Library root to the Add tile', (
    tester,
  ) async {
    _setView(tester);
    final harness = await createHarnessForWidgets(tester);
    final consoles = ConsoleSystem.values
        .where((c) => c != ConsoleSystem.other)
        .take(16)
        .toList();
    await tester.runAsync(() async {
      for (final console in consoles) {
        await harness.controller.addRecord(
          displayName: 'Rom ${console.name}',
          target: windowsTarget(
            p.join(harness.directory.path, 'rom-${console.name}.exe'),
          ),
          kind: TileKind.emulated,
          console: console,
        );
      }
    });
    await pumpHomeDeck(tester, harness);
    await tester.tap(find.byKey(const Key('tab-allApps')));
    await tester.pump();
    expect(_pageLabel(tester, 'library'), startsWith('Page 1 of 2'));

    await _press(tester, harness, GamepadButton.rsDown);
    expect(_pageLabel(tester, 'library'), startsWith('Page 2 of 2'));
    expect(find.byType(FolderTile), findsOneWidget);
    expect(
      HomeScreen.rightStickPeerStatus,
      'paging=on last=library-root page=2/2',
    );

    await _press(tester, harness, GamepadButton.rsUp);
    expect(_pageLabel(tester, 'library'), startsWith('Page 1 of 2'));
    expect(find.byType(FolderTile), findsNWidgets(15));
    expect(find.byKey(const Key('folder-interior')), findsNothing);
    expect(harness.adapter.launchCount, 0);
  });

  testWidgets('right stick turns Standard Home pages keeping the row and '
      'column; Up / Left come back', (tester) async {
    _setView(tester);
    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness);
    await pumpHomeDeck(tester, harness);
    await tester.runAsync(() => harness.controller.recents.idle);
    await _press(tester, harness, GamepadButton.dpadRight);
    await _settle(tester);
    expect(HomeScreen.homeLayoutPeerStatus, contains('focus=app-1 '));

    await _press(tester, harness, GamepadButton.rsRight);
    await _settle(tester);
    expect(HomeScreen.homeLayoutPeerStatus, contains('focus=${emptySlotId(15)} '));
    expect(HomeScreen.rightStickPeerStatus, 'paging=on last=home page=2/2');

    // Last page: nothing moves, the tab stays Home.
    await _press(tester, harness, GamepadButton.rsDown);
    await _settle(tester);
    expect(HomeScreen.homeLayoutPeerStatus, contains('focus=${emptySlotId(15)} '));

    await _press(tester, harness, GamepadButton.rsLeft);
    await _settle(tester);
    expect(HomeScreen.homeLayoutPeerStatus, contains('focus=app-1 '));
    expect(HomeScreen.rightStickPeerStatus, 'paging=on last=home page=1/2');
    expect(harness.adapter.launchCount, 0);
  });

  testWidgets('Carousel: the right stick jumps a page of tiles and never '
      'switches tabs at the ends (LB / RB do)', (tester) async {
    _setView(tester);
    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness, count: 8);
    await tester.runAsync(
      () => harness.controller.updateAppearance(
        (s) => s.copyWith(layoutSelection: 'carousel'),
      ),
    );
    await pumpHomeDeck(tester, harness);
    await _settle(tester);
    String state() => HomeScreen.homeLayoutPeerStatus;
    expect(state(), startsWith('layout=carousel focus=app-1 index=1/8'));

    await _press(tester, harness, GamepadButton.rsRight);
    expect(state(), startsWith('layout=carousel focus=app-6 index=6/8'));
    expect(HomeScreen.rightStickPeerStatus, 'paging=on last=carousel tile=6/8');
    await _press(tester, harness, GamepadButton.rsDown);
    expect(state(), startsWith('layout=carousel focus=app-8 index=8/8'));
    // At the end: no tab switch (RB would hand over to the dock).
    await _press(tester, harness, GamepadButton.rsRight);
    await tester.pump(const Duration(milliseconds: 300));
    await _settle(tester);
    expect(state(), startsWith('layout=carousel focus=app-8 index=8/8'));
    await _press(tester, harness, GamepadButton.rsUp);
    await _press(tester, harness, GamepadButton.rsLeft);
    expect(state(), startsWith('layout=carousel focus=app-1 index=1/8'));
    await _press(tester, harness, GamepadButton.rsLeft);
    await tester.pump(const Duration(milliseconds: 300));
    await _settle(tester);
    expect(state(), startsWith('layout=carousel focus=app-1 index=1/8'));
    expect(harness.adapter.launchCount, 0);
  });

  testWidgets('Search open: the right stick neither pages behind it nor '
      'moves its results', (tester) async {
    _setView(tester);
    final harness = await _libraryOnly(tester, 30);
    await pumpHomeDeck(tester, harness);
    await _openNativeFolder(tester);
    await _press(tester, harness, GamepadButton.y);
    await _settle(tester);
    expect(find.byKey(const Key('search-hints')), findsOneWidget);
    await _press(tester, harness, GamepadButton.rsDown);
    await _press(tester, harness, GamepadButton.rsRight);
    expect(HomeScreen.rightStickPeerStatus, 'paging=on last=none');
    expect(find.byKey(const Key('search-hints')), findsOneWidget);
    await _press(tester, harness, GamepadButton.b);
    await _press(tester, harness, GamepadButton.b);
    await _settle(tester);
    expect(_pageLabel(tester, 'folder'), startsWith('Page 1 of 4'));
    expect(harness.adapter.launchCount, 0);
  });

  testWidgets('Settings "Right stick pages" off: the stick does nothing; '
      'saved; back on pages again; overlays ignore it', (tester) async {
    _setView(tester);
    final harness = await _libraryOnly(tester, 30);
    await pumpHomeDeck(tester, harness);
    await _openNativeFolder(tester);
    expect(focusOn(tester, const ValueKey('tile-app-1')), isTrue);

    await _openSettings(tester, harness);
    expect(_switchOn(tester), isTrue);
    expect(HomeScreen.rightStickRowPeerName, 'Right stick pages: On');
    // Settings is an overlay: the stick neither pages behind it nor
    // moves its rows.
    await _press(tester, harness, GamepadButton.rsDown);
    expect(find.byKey(const Key('settings-panel')), findsOneWidget);
    expect(HomeScreen.rightStickPeerStatus, 'paging=on last=none');

    final row = find.byKey(const Key(kSettingsRightStickId));
    await tester.ensureVisible(row);
    await tester.pump();
    await tester.tap(row);
    await _settle(tester);
    expect(harness.controller.state.rightStickPaging, isFalse);
    expect(harness.controller.state.toJson()['rightStickPaging'], isFalse);
    expect(_switchOn(tester), isFalse);
    expect(HomeScreen.rightStickRowPeerName, 'Right stick pages: Off');
    expect(HomeScreen.rightStickPeerStatus, 'paging=off last=none');

    await _press(tester, harness, GamepadButton.b);
    expect(find.byKey(const Key('settings-panel')), findsNothing);
    expect(HomeScreen.rightStickRowPeerName, isEmpty);
    expect(find.byKey(const Key('folder-interior')), findsOneWidget);

    await _press(tester, harness, GamepadButton.rsDown);
    expect(_pageLabel(tester, 'folder'), startsWith('Page 1 of 4'));
    expect(HomeScreen.rightStickPeerStatus, 'paging=off last=none');

    await _openSettings(tester, harness);
    await tester.ensureVisible(row);
    await tester.pump();
    await tester.tap(row);
    await _settle(tester);
    expect(harness.controller.state.rightStickPaging, isTrue);
    expect(
      harness.controller.state.toJson().containsKey('rightStickPaging'),
      isFalse,
    );
    await _press(tester, harness, GamepadButton.b);
    await _press(tester, harness, GamepadButton.rsDown);
    expect(_pageLabel(tester, 'folder'), startsWith('Page 2 of 4'));
    expect(harness.adapter.launchCount, 0);
  });

  testWidgets('the Settings row fits at 960x600', (tester) async {
    _setView(tester, size: const Size(960, 600));
    final harness = await _libraryOnly(tester, 3);
    await pumpHomeDeck(tester, harness);
    await _openSettings(tester, harness);
    final row = find.byKey(const Key(kSettingsRightStickId));
    await tester.ensureVisible(row);
    await tester.pump();
    expect(tester.takeException(), isNull);
    final rect = tester.getRect(row);
    expect(rect.left, greaterThanOrEqualTo(0));
    expect(rect.right, lessThanOrEqualTo(960));
  });
}
