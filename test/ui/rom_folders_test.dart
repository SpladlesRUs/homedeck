import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/gamepad.dart';
import 'package:homedeck/core/models/app_platform.dart';
import 'package:homedeck/core/models/launch_target.dart';
import 'package:homedeck/core/models/tile_kind.dart';
import 'package:homedeck/platform/platform_adapter.dart';
import 'package:homedeck/platform/windows_native_bridge.dart';
import 'package:homedeck/ui/home_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/fake_platform_adapter.dart';
import '../helpers/test_harness.dart';

void _setView(
  WidgetTester tester, {
  Size size = const Size(1280, 800),
  double dpr = 1,
}) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = dpr;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _press(
  WidgetTester tester,
  Harness harness,
  GamepadButton button,
) async {
  if (button == GamepadButton.a) {
    // HomeScreen drops a confirm within 220 ms (real time) of the last one.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 240)),
    );
  }
  harness.gamepad.emit(button);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 120)),
  );
  await tester.pump();
  await tester.pump();
}

DiscoveredApp _rom(String name, String path) => DiscoveredApp(
  displayName: name,
  kind: TileKind.emulated,
  target: LaunchTarget(
    platform: AppPlatform.windows,
    kind: LaunchTargetKind.windowsEmulated,
    value: '',
    romPath: path,
    argsTemplate: '{rom}',
  ),
);

/// A fake disk with folders on C: and a microSD card E:.
final Map<String, List<String>> _disk = {
  r'C:\': [r'C:\Games', r'C:\Users'],
  r'C:\Games': [r'C:\Games\Roms'],
  r'C:\Games\Roms': [r'C:\Games\Roms\GBA'],
  r'C:\Games\Roms\GBA': const [],
  r'E:\': [r'E:\Roms'],
  r'E:\Roms': const [],
};

Future<Harness> _pump(WidgetTester tester, {Size? size, double dpr = 1}) async {
  _setView(tester, size: size ?? const Size(1280, 800), dpr: dpr);
  HomeScreen.romBrowseRoots = () => const [r'C:\', r'E:\'];
  HomeScreen.romBrowseLister = (path) async => _disk[path] ?? const [];
  addTearDown(() {
    HomeScreen.romBrowseRoots = null;
    HomeScreen.romBrowseLister = null;
  });
  final harness = await createHarnessForWidgets(
    tester,
    adapter: FakePlatformAdapter(),
  );
  await addSampleAppsForWidgets(tester, harness, count: 2);
  await pumpHomeDeck(tester, harness);
  return harness;
}

Future<void> _openSettings(WidgetTester tester, Harness harness) async {
  await _press(tester, harness, GamepadButton.start);
  await tester.ensureVisible(find.byKey(const Key('menu-settings')));
  await tester.pump();
  await tester.tap(find.byKey(const Key('menu-settings')));
  await tester.pump();
  expect(find.byKey(const Key('settings-panel')), findsOneWidget);
}

final _add = find.byKey(const Key('settings-pick-rom-root'));
final _browser = find.byKey(const Key('rom-folder-browser'));

bool _focused(WidgetTester tester, Finder button) {
  final context = FocusManager.instance.primaryFocus?.context;
  if (context == null || button.evaluate().isEmpty) {
    return false;
  }
  final target = tester.element(button);
  if (identical(context, target)) {
    return true;
  }
  var found = false;
  context.visitAncestorElements((element) {
    found = identical(element, target);
    return !found;
  });
  return found;
}

/// D-pad Down from the top of Settings until [target] has focus.
Future<void> _focusSettingsRow(
  WidgetTester tester,
  Harness harness,
  Finder target,
) async {
  for (var i = 0; i < 60 && !_focused(tester, target); i++) {
    await _press(tester, harness, GamepadButton.dpadDown);
  }
  expect(_focused(tester, target), isTrue);
}

/// The Settings viewport (its scroll view) rect.
Rect _settingsViewport(WidgetTester tester) => tester.getRect(
  find
      .descendant(
        of: find.byKey(const Key('settings-panel')),
        matching: find.byType(Scrollable),
      )
      .first,
);

void _expectFullyVisible(WidgetTester tester, Finder row) {
  final viewport = _settingsViewport(tester);
  final rect = tester.getRect(row);
  expect(rect.top, greaterThanOrEqualTo(viewport.top - 0.5));
  expect(rect.bottom, lessThanOrEqualTo(viewport.bottom + 0.5));
}

String _state() => HomeScreen.romFoldersPeerStatus;

/// Browse from the starting places into [steps] (folder rows by D-pad
/// count), then press A on "Add this folder".
Future<void> _browseAndAdd(
  WidgetTester tester,
  Harness harness,
  List<int> steps,
) async {
  for (final downs in steps) {
    for (var i = 0; i < downs; i++) {
      await _press(tester, harness, GamepadButton.dpadDown);
    }
    await _press(tester, harness, GamepadButton.a);
    await _settle(tester);
  }
  // Inside a folder: Add this folder is row 0.
  for (var i = 0; i < 4; i++) {
    await _press(tester, harness, GamepadButton.dpadUp);
  }
  expect(_state(), contains('focus=use '));
  await _press(tester, harness, GamepadButton.a);
  await _settle(tester);
}

void main() {
  testWidgets('controller only: Add ROM folder browses C:, links '
      r'C:\Games\Roms, scans it; focus stays on Add, fully in view', (
    tester,
  ) async {
    final harness = await _pump(tester, size: const Size(960, 600));
    harness.adapter.discoverRomsResult = [
      _rom('Alpha', r'C:\Games\Roms\Alpha.gba'),
    ];
    await _openSettings(tester, harness);
    expect(find.byKey(const Key('settings-rom-root-path')), findsNothing);
    expect(
      _state(),
      startsWith(
        'folders=0 armed=none scan=idle last=none '
        'browse=closed',
      ),
    );
    expect(HomeScreen.romRemovePeerName, isEmpty);

    await _focusSettingsRow(tester, harness, _add);
    await _press(tester, harness, GamepadButton.a);
    await _settle(tester);
    expect(_browser, findsOneWidget);
    expect(_state(), contains('browse=roots path= focus=C:\\ items=2'));
    // The Add button keeps focus under the browser.
    expect(_focused(tester, _add), isTrue);

    // C:\ → Games → Roms (D-pad lands on the first subfolder each time).
    await _press(tester, harness, GamepadButton.a);
    await _settle(tester);
    expect(_state(), contains(r'browse=folder path=C:\ focus=C:\Games '));
    await _press(tester, harness, GamepadButton.a);
    await _settle(tester);
    await _press(tester, harness, GamepadButton.a);
    await _settle(tester);
    expect(_state(), contains(r'path=C:\Games\Roms focus=C:\Games\Roms\GBA'));
    await _press(tester, harness, GamepadButton.dpadUp);
    await _press(tester, harness, GamepadButton.dpadUp);
    expect(_state(), contains('focus=use '));
    await _press(tester, harness, GamepadButton.a);
    await _settle(tester);
    await _settle(tester);

    expect(_browser, findsNothing);
    expect(find.byKey(const Key('settings-panel')), findsOneWidget);
    expect(harness.controller.romFolders, [r'C:\Games\Roms']);
    expect(harness.controller.state.romRoot, r'C:\Games\Roms');
    expect(harness.adapter.lastRomRoot, r'C:\Games\Roms');
    expect(
      harness.controller.apps.where((a) => a.displayName == 'Alpha'),
      hasLength(1),
    );
    expect(
      _state(),
      startsWith(
        'folders=1 armed=none scan=idle last=added '
        r'browse=closed paths=C:\Games\Roms',
      ),
    );
    expect(HomeScreen.romRemovePeerName, r'Remove ROM folder: C:\Games\Roms');
    expect(find.byKey(const Key('settings-rom-root-path')), findsOneWidget);
    expect(_focused(tester, _add), isTrue);
    _expectFullyVisible(tester, _add);
    expect(harness.adapter.launchCount, 0);
  });

  testWidgets('a second folder on the microSD card: both are scanned; a '
      'duplicate / nested pick keeps the browser open with a reason', (
    tester,
  ) async {
    final harness = await _pump(tester);
    await tester.runAsync(
      () => harness.controller.addRomFolder(r'C:\Games\Roms'),
    );
    await _openSettings(tester, harness);
    await _focusSettingsRow(tester, harness, _add);

    // Nested: C:\Games\Roms\GBA is inside the linked folder.
    await _press(tester, harness, GamepadButton.a);
    await _settle(tester);
    await _browseAndAdd(tester, harness, [0, 0, 0, 0]);
    expect(_browser, findsOneWidget);
    expect(_state(), contains('last=inside '));
    expect(
      find.text(r'Already scanned: it is inside C:\Games\Roms.'),
      findsOneWidget,
    );
    expect(harness.controller.romFolders, [r'C:\Games\Roms']);

    // B walks back up to the starting places (one level per press).
    for (var i = 0; i < 4; i++) {
      await _press(tester, harness, GamepadButton.b);
      await _settle(tester);
    }
    expect(_state(), contains('browse=roots path= focus=C:\\ '));
    expect(find.byKey(const Key('settings-panel')), findsOneWidget);

    // E:\ → Roms (empty folder: lands on Add this folder).
    await _press(tester, harness, GamepadButton.dpadDown);
    await _press(tester, harness, GamepadButton.a);
    await _settle(tester);
    await _press(tester, harness, GamepadButton.a);
    await _settle(tester);
    expect(_state(), contains(r'path=E:\Roms focus=use items=0'));
    await _press(tester, harness, GamepadButton.a);
    await _settle(tester);
    await _settle(tester);
    expect(_browser, findsNothing);
    expect(harness.controller.romFolders, [r'C:\Games\Roms', r'E:\Roms']);
    expect(harness.controller.state.toJson()['extraRomFolders'], [r'E:\Roms']);
    expect(harness.adapter.lastExtraRomFolders, [r'E:\Roms']);
    expect(find.text('Scan ROM folders'), findsOneWidget);
    expect(find.byKey(const Key('settings-rom-folder-path-1')), findsOneWidget);
    expect(harness.adapter.launchCount, 0);
  });

  testWidgets('Esc and B in the browser go up and close only the browser; '
      'Settings stays open on Add', (tester) async {
    final harness = await _pump(tester);
    await _openSettings(tester, harness);
    await _focusSettingsRow(tester, harness, _add);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await _settle(tester);
    expect(_browser, findsOneWidget);
    // Keyboard: arrows move, Enter opens.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(_state(), contains('focus=E:\\ '));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await _settle(tester);
    expect(_state(), contains(r'browse=folder path=E:\ '));

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await _settle(tester);
    expect(_state(), contains('browse=roots path= focus=E:\\ '));
    expect(find.byKey(const Key('settings-panel')), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await _settle(tester);
    expect(_browser, findsNothing);
    expect(find.byKey(const Key('settings-panel')), findsOneWidget);
    expect(_focused(tester, _add), isTrue);
    expect(_state(), contains('browse=closed'));

    // Reopen by controller; B at the starting places closes it.
    await _press(tester, harness, GamepadButton.a);
    await _settle(tester);
    expect(_browser, findsOneWidget);
    await _press(tester, harness, GamepadButton.b);
    await _settle(tester);
    expect(_browser, findsNothing);
    expect(find.byKey(const Key('settings-panel')), findsOneWidget);
    // B again closes Settings as before.
    await _press(tester, harness, GamepadButton.b);
    await _settle(tester);
    expect(find.byKey(const Key('settings-panel')), findsNothing);
    expect(HomeScreen.romFoldersPeerStatus, isEmpty);
    expect(harness.controller.romFolders, isEmpty);
    expect(harness.adapter.launchCount, 0);
  });

  testWidgets('Remove: the first press arms and names the games, moving '
      'away disarms, the second press unlinks the folder and removes only '
      'its games; focus lands on Add, fully in view', (tester) async {
    final harness = await _pump(tester, size: const Size(960, 600));
    harness.adapter.discoverRomsResult = [
      _rom('Alpha', r'C:\Games\Roms\Alpha.gba'),
      _rom('Beta', r'C:\Games\Roms\GBA\Beta.gba'),
      _rom('Card', r'E:\Roms\Card.nds'),
    ];
    await tester.runAsync(() async {
      await harness.controller.addRomFolder(r'C:\Games\Roms');
      await harness.controller.addRomFolder(r'E:\Roms');
      await harness.controller.importRoms();
    });
    expect(harness.controller.apps, hasLength(5));
    await _openSettings(tester, harness);
    final remove0 = find.byKey(const Key('settings-rom-folder-remove-0'));
    await _focusSettingsRow(tester, harness, remove0);
    await _press(tester, harness, GamepadButton.a);
    await tester.pump();
    expect(find.text('Press again: remove + 2 games'), findsOneWidget);
    expect(_state(), startsWith('folders=2 armed=0 '));
    expect(
      HomeScreen.romRemovePeerName,
      r'Confirm remove ROM folder: C:\Games\Roms (2 games)',
    );

    // Moving away disarms; nothing is removed.
    await _press(tester, harness, GamepadButton.dpadDown);
    await tester.pump();
    expect(_state(), startsWith('folders=2 armed=none '));
    expect(find.text('Remove'), findsNWidgets(2));
    expect(harness.controller.romFolders, hasLength(2));

    await _press(tester, harness, GamepadButton.dpadUp);
    expect(_focused(tester, remove0), isTrue);
    await _press(tester, harness, GamepadButton.a);
    await _settle(tester);
    expect(_state(), startsWith('folders=2 armed=0 '));
    await _press(tester, harness, GamepadButton.a);
    await _settle(tester);
    await _settle(tester);

    expect(harness.controller.romFolders, [r'E:\Roms']);
    expect(
      harness.controller.apps.map((a) => a.displayName),
      isNot(anyOf(contains('Alpha'), contains('Beta'))),
    );
    expect(
      harness.controller.apps.where((a) => a.displayName == 'Card'),
      hasLength(1),
    );
    expect(harness.controller.apps, hasLength(3));
    expect(_state(), contains('last=removed games=2 '));
    expect(
      find.textContaining('and its 2 games from the Library'),
      findsOneWidget,
    );
    expect(_focused(tester, _add), isTrue);
    _expectFullyVisible(tester, _add);
    expect(harness.adapter.launchCount, 0);
  });

  testWidgets('UIA peers: add opens the browser, down / open / up / use '
      'drive it, remove arms then removes', (tester) async {
    final harness = await _pump(tester);
    await _openSettings(tester, harness);
    final peer = HomeScreenPeerDriver(tester);
    await peer.invoke('add');
    expect(_browser, findsOneWidget);
    await peer.invoke('down');
    expect(_state(), contains('focus=E:\\ '));
    await peer.invoke('open');
    expect(_state(), contains(r'path=E:\ focus=E:\Roms'));
    await peer.invoke('open');
    expect(_state(), contains(r'path=E:\Roms '));
    await peer.invoke('up');
    expect(_state(), contains(r'path=E:\ focus=E:\Roms'));
    await peer.invoke('open');
    await peer.invoke('use');
    await _settle(tester);
    expect(_browser, findsNothing);
    expect(harness.controller.romFolders, [r'E:\Roms']);

    await peer.invoke('remove');
    expect(_state(), contains('armed=0 '));
    await peer.invoke('remove');
    await _settle(tester);
    expect(harness.controller.romFolders, isEmpty);
    expect(HomeScreen.romRemovePeerName, isEmpty);
    expect(harness.adapter.launchCount, 0);
  });

  testWidgets('960x600 at 150% text: the selected browser row stays fully '
      'inside the list as the D-pad walks 30 folders', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final harness = await _pump(tester, size: const Size(960, 600));
    final many = [
      for (var i = 1; i <= 30; i++)
        'E:\\Roms\\Set ${i.toString().padLeft(2, '0')}',
    ];
    HomeScreen.romBrowseLister = (path) async =>
        path == r'E:\Roms' ? many : (_disk[path] ?? const []);
    await _openSettings(tester, harness);
    await _focusSettingsRow(tester, harness, _add);
    await _press(tester, harness, GamepadButton.a);
    await _settle(tester);
    await _press(tester, harness, GamepadButton.dpadDown);
    await _press(tester, harness, GamepadButton.a);
    await _settle(tester);
    await _press(tester, harness, GamepadButton.a);
    await _settle(tester);
    expect(_state(), contains(r'path=E:\Roms focus=E:\Roms\Set 01 items=30'));
    final list = find.byKey(const Key('rom-folder-browser-list'));
    for (var i = 0; i < 31; i++) {
      await _press(tester, harness, GamepadButton.dpadDown);
      await tester.pump();
    }
    expect(_state(), contains(r'focus=E:\Roms\Set 30 '));
    final viewport = tester.getRect(list);
    final row = tester.getRect(
      find.descendant(of: list, matching: find.text('Set 30')),
    );
    expect(row.top, greaterThanOrEqualTo(viewport.top - 0.5));
    expect(row.bottom, lessThanOrEqualTo(viewport.bottom + 0.5));
    for (var i = 0; i < 40; i++) {
      await _press(tester, harness, GamepadButton.dpadUp);
      await tester.pump();
    }
    expect(_state(), contains('focus=use '));
    final use = tester.getRect(
      find.descendant(of: list, matching: find.text('Add this folder')),
    );
    expect(use.top, greaterThanOrEqualTo(tester.getRect(list).top - 0.5));
    expect(tester.takeException(), isNull);
    expect(harness.adapter.launchCount, 0);
  });

  // Ally #126 a78b83d RF4: arming widened the Remove button, the path
  // wrapped and the row grew below the viewport; at 960x600 / 150% the
  // focused folder's path was clipped before arming too.
  for (final (size, dpr) in const [
    (Size(1280, 800), 1.0),
    (Size(960, 600), 1.5),
  ]) {
    testWidgets('$size@$dpr: the focused / added / armed ROM folder row '
        '(path and Remove) stays fully inside the Settings viewport', (
      tester,
    ) async {
      const base = r'C:\Users\trema\HomeDeckTest\h126-a78b83d\roms-fixture';
      const internal = '$base\\cards\\Internal';
      const sd = '$base\\cards\\Sd';
      final harness = await _pump(tester, size: size, dpr: dpr);
      HomeScreen.romBrowseRoots = () => const ['$base\\cards'];
      HomeScreen.romBrowseLister = (path) async => switch (path) {
        '$base\\cards' => const [internal, sd],
        _ => const <String>[],
      };
      harness.adapter.discoverRomsResult = [
        _rom('Charlie', '$sd\\Charlie.gba'),
      ];
      await tester.runAsync(() => harness.controller.addRomFolder(internal));
      await _openSettings(tester, harness);
      final path1 = find.byKey(const Key('settings-rom-folder-path-1'));
      final remove1 = find.byKey(const Key('settings-rom-folder-remove-1'));

      void rowVisible(String when) {
        final viewport = _settingsViewport(tester);
        for (final part in [path1, remove1]) {
          final r = tester.getRect(part);
          expect(
            r.top >= viewport.top - 0.5 && r.bottom <= viewport.bottom + 0.5,
            isTrue,
            reason: '$when: $part $r outside $viewport',
          );
        }
      }

      // Add the second folder through the browser (peers): the new row is
      // revealed with Add.
      await _focusSettingsRow(tester, harness, _add);
      final peer = HomeScreenPeerDriver(tester);
      await peer.invoke('add');
      await peer.invoke('open');
      await peer.invoke('down');
      await peer.invoke('open');
      await peer.invoke('use');
      await _settle(tester);
      await _settle(tester);
      expect(harness.controller.romFolders, [internal, sd]);
      rowVisible('added');
      _expectFullyVisible(tester, _add);

      // Like the device: D-pad Down onto Remove 1 from a row above the
      // viewport, so traversal reveals it just at the bottom edge.
      final remove0 = find.byKey(const Key('settings-rom-folder-remove-0'));
      await _press(tester, harness, GamepadButton.dpadUp);
      await _press(tester, harness, GamepadButton.dpadUp);
      expect(_focused(tester, remove0), isTrue);
      final scroll = Scrollable.of(tester.element(path1)).position;
      scroll.jumpTo(0);
      await tester.pump();
      await _press(tester, harness, GamepadButton.dpadDown);
      await _settle(tester);
      expect(_focused(tester, remove1), isTrue);
      rowVisible('focused');

      await _press(tester, harness, GamepadButton.a);
      await _settle(tester);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Press again: remove + 1 game'), findsOneWidget);
      rowVisible('armed');

      await _press(tester, harness, GamepadButton.dpadUp);
      await _settle(tester);
      expect(_state(), contains('armed=none'));
      await _press(tester, harness, GamepadButton.dpadDown);
      await _settle(tester);
      rowVisible('disarmed and refocused');
      expect(tester.takeException(), isNull);
      expect(harness.adapter.launchCount, 0);
    });
  }

  testWidgets('a folder linked in setup shows as the first ROM folder; a '
      'restart keeps both', (tester) async {
    final harness = await _pump(tester);
    await tester.runAsync(() async {
      await harness.controller.setRomRoot(r'C:\Games\Roms');
      await harness.controller.addRomFolder(r'E:\Roms');
    });
    await _openSettings(tester, harness);
    expect(
      tester.widget<Text>(find.byKey(const Key('settings-rom-root-path'))).data,
      r'C:\Games\Roms',
    );
    expect(
      tester
          .widget<Text>(find.byKey(const Key('settings-rom-folder-path-1')))
          .data,
      r'E:\Roms',
    );
    await tester.runAsync(() => harness.controller.persist());
    final dir = harness.directory;
    await tester.pumpWidget(const SizedBox());
    final reopened = await createHarnessForWidgets(tester, reuseDirectory: dir);
    expect(reopened.controller.romFolders, [r'C:\Games\Roms', r'E:\Roms']);
  });
}

/// Calls HomeScreen's M94 native peer handler the way the runner does.
class HomeScreenPeerDriver {
  HomeScreenPeerDriver(this.tester);
  final WidgetTester tester;

  Future<void> invoke(String action) async {
    WindowsNativeBridge.onRomFolderPeer!(action);
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 60)),
    );
    await tester.pump();
    await tester.pump();
  }
}
