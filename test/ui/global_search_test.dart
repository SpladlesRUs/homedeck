import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/game_detail_info.dart';
import 'package:homedeck/core/gamepad.dart';
import 'package:homedeck/core/global_search.dart';
import 'package:homedeck/core/library_controller.dart';
import 'package:homedeck/core/off_thread.dart';
import 'package:homedeck/platform/windows_native_bridge.dart';
import 'package:homedeck/ui/home_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../helpers/test_harness.dart';

/// Tile 1–3 pinned on Home (app-1..3), plus Library-only Moon Kart (app-4),
/// Moon Kart Turbo (app-5) and Sun Kart (app-6).
Future<Harness> _harness(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1280, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  GameDetailInfoLoader.defaultOffThread = runInline;
  addTearDown(() => GameDetailInfoLoader.defaultOffThread = runInIsolate);
  final harness = await createHarnessForWidgets(tester);
  await addSampleAppsForWidgets(tester, harness, count: 3);
  await tester.runAsync(() async {
    for (final name in ['Moon Kart', 'Moon Kart Turbo', 'Sun Kart']) {
      await harness.controller.addRecord(
        displayName: name,
        target: windowsTarget(p.join(harness.directory.path, '$name.exe')),
      );
    }
  });
  await pumpHomeDeck(tester, harness);
  return harness;
}

Finder get _sheet => find.byKey(const Key('global-search'));

String get _state => HomeScreen.searchPeerStatus;

/// Past the debounce.
Future<void> _filter(WidgetTester tester) =>
    tester.pump(const Duration(milliseconds: 200));

/// Real time between two confirms (the A echo guard uses the wall clock).
Future<void> _gap(WidgetTester tester, [int ms = 120]) =>
    tester.runAsync(() => Future<void>.delayed(Duration(milliseconds: ms)));

Future<void> _pad(
  WidgetTester tester,
  Harness harness,
  GamepadButton button,
) async {
  harness.gamepad.emit(button);
  await tester.pump();
}

Future<void> _a(WidgetTester tester, Harness harness) async {
  await _gap(tester);
  await _pad(tester, harness, GamepadButton.a);
}

String _cursorKey() =>
    RegExp(r' key=(\S+)$').firstMatch(_state)?.group(1) ?? '';

({int row, int col}) _find(String key) {
  for (var row = 0; row < SearchKeys.rows.length; row++) {
    final col = SearchKeys.rows[row].indexOf(key);
    if (col >= 0) {
      return (row: row, col: col);
    }
  }
  throw ArgumentError(key);
}

/// Types [text] on the on-screen keyboard with the D-pad and A, the way a
/// controller does: rows first, then along the row.
Future<void> _typeOnKeyboard(
  WidgetTester tester,
  Harness harness,
  String text,
) async {
  for (final char in text.split('')) {
    final target = _find(char == ' ' ? SearchKeys.space : char);
    var at = _find(_cursorKey());
    while (at.row != target.row) {
      await _pad(
        tester,
        harness,
        at.row < target.row ? GamepadButton.dpadDown : GamepadButton.dpadUp,
      );
      at = _find(_cursorKey());
    }
    while (at.col != target.col) {
      await _pad(
        tester,
        harness,
        at.col < target.col ? GamepadButton.dpadRight : GamepadButton.dpadLeft,
      );
      at = _find(_cursorKey());
    }
    await _a(tester, harness);
  }
}

Future<void> _typeKeys(WidgetTester tester, String text) async {
  for (final char in text.split('')) {
    final key = char == ' '
        ? LogicalKeyboardKey.space
        : LogicalKeyboardKey(
            LogicalKeyboardKey.keyA.keyId + char.codeUnitAt(0) - 97,
          );
    await tester.sendKeyEvent(key);
    await tester.pump();
  }
}

void main() {
  testWidgets('controller: Y shows the keyboard, D-pad + A type, LB/RB and '
      'the D-pad pick the second result, A launches it once and focus '
      'returns', (tester) async {
    final harness = await _harness(tester);
    await tester.tap(find.byKey(const ValueKey('tile-app-2')));
    await tester.pump();

    await _pad(tester, harness, GamepadButton.y);
    expect(_sheet, findsOneWidget);
    expect(find.byKey(const Key('search-keyboard')), findsOneWidget);
    expect(_state, startsWith('query= results='));
    expect(_state, endsWith('keyboard=on key=q'));

    await _typeOnKeyboard(tester, harness, 'moon');
    await _filter(tester);
    expect(
      _state,
      startsWith('query=moon results=2 focused=Moon Kart keyboard=on'),
    );
    expect(find.text('moon▏'), findsOneWidget);
    expect(find.byKey(const Key('search-hit-app-4')), findsOneWidget);
    expect(find.byKey(const Key('search-hit-app-5')), findsOneWidget);
    expect(find.byKey(const Key('search-hit-app-6')), findsNothing);

    // LB / RB move through the results while the keyboard is up.
    await _pad(tester, harness, GamepadButton.rb);
    expect(_state, contains('focused=Moon Kart Turbo keyboard=on'));
    await _pad(tester, harness, GamepadButton.lb);
    expect(_state, contains('focused=Moon Kart keyboard=on'));

    // B hides the keyboard first; Search stays open.
    await _pad(tester, harness, GamepadButton.b);
    expect(_sheet, findsOneWidget);
    expect(find.byKey(const Key('search-keyboard')), findsNothing);
    expect(_state, endsWith('keyboard=off'));

    await _pad(tester, harness, GamepadButton.dpadDown);
    expect(_state, 'query=moon results=2 focused=Moon Kart Turbo keyboard=off');
    final before = harness.adapter.launched.length;
    await _gap(tester, 300);
    await _pad(tester, harness, GamepadButton.a);
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    // A second, late A must not launch the tile focus went back to.
    await _gap(tester, 250);
    await _pad(tester, harness, GamepadButton.a);
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();

    expect(_sheet, findsNothing);
    expect(_state, '');
    expect(harness.adapter.launched, hasLength(before + 1));
    expect(
      harness.adapter.launched.last.value,
      endsWith('Moon Kart Turbo.exe'),
    );
    expect(focusOn(tester, const ValueKey('tile-app-2')), isTrue);
  });

  testWidgets('B closes the keyboard, then Search, back on the same tile', (
    tester,
  ) async {
    final harness = await _harness(tester);
    await tester.tap(find.byKey(const ValueKey('tile-app-3')));
    await tester.pump();
    final launches = harness.adapter.launched.length;
    await _pad(tester, harness, GamepadButton.y);
    await _pad(tester, harness, GamepadButton.dpadRight);
    expect(_state, endsWith('key=w'));
    // X deletes, Y types a space on the keyboard.
    await _pad(tester, harness, GamepadButton.y);
    expect(_state, startsWith('query=  results='));
    await _pad(tester, harness, GamepadButton.x);
    expect(_state, startsWith('query= results='));

    await _pad(tester, harness, GamepadButton.b);
    expect(_sheet, findsOneWidget);
    expect(_state, endsWith('keyboard=off'));
    // Y brings the keyboard back.
    await _pad(tester, harness, GamepadButton.y);
    expect(_state, endsWith('keyboard=on key=w'));
    await _pad(tester, harness, GamepadButton.b);
    await _pad(tester, harness, GamepadButton.b);
    expect(_sheet, findsNothing);
    expect(_state, '');
    expect(focusOn(tester, const ValueKey('tile-app-3')), isTrue);
    expect(harness.adapter.launched, hasLength(launches));
  });

  testWidgets('physical keyboard types (bare-letter shortcuts stay quiet), '
      'Backspace deletes and Enter launches the focused result', (
    tester,
  ) async {
    final harness = await _harness(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyY);
    await tester.pump();
    expect(_sheet, findsOneWidget);
    // No controller: no on-screen keyboard.
    expect(find.byKey(const Key('search-keyboard')), findsNothing);

    // x would toggle grouping, m move mode, a Add, t Notifications.
    await _typeKeys(tester, 'xmat');
    expect(_state, startsWith('query=xmat '));
    for (var i = 0; i < 4; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await tester.pump();
    }
    await _typeKeys(tester, 'sun karx');
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.pump();
    await _typeKeys(tester, 't');
    await _filter(tester);
    expect(_state, 'query=sun kart results=1 focused=Sun Kart keyboard=off');
    expect(find.byKey(const Key('notifications-panel')), findsNothing);
    expect(find.byKey(const Key('add-sheet')), findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    expect(_sheet, findsNothing);
    expect(harness.adapter.launched, hasLength(1));
    expect(harness.adapter.launched.single.value, endsWith('Sun Kart.exe'));
  });

  testWidgets('arrows and PageDown move through results; Enter right after '
      'typing acts on the new results', (tester) async {
    final harness = await _harness(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyY);
    await tester.pump();
    await _typeKeys(tester, 'kart');
    // No debounce wait: moving flushes the filter.
    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await tester.pump();
    expect(_state, 'query=kart results=3 focused=Moon Kart Turbo keyboard=off');
    await sendArrow(tester, LogicalKeyboardKey.arrowDown);
    expect(_state, contains('focused=Sun Kart'));
    await sendArrow(tester, LogicalKeyboardKey.arrowDown);
    expect(_state, contains('focused=Sun Kart'));
    await sendArrow(tester, LogicalKeyboardKey.arrowUp);
    await tester.sendKeyEvent(LogicalKeyboardKey.pageUp);
    await tester.pump();
    expect(_state, contains('focused=Moon Kart keyboard'));

    await _typeKeys(tester, ' turbo');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    expect(harness.adapter.launched, hasLength(1));
    expect(
      harness.adapter.launched.single.value,
      endsWith('Moon Kart Turbo.exe'),
    );
  });

  testWidgets('a folder result opens that folder in the Library', (
    tester,
  ) async {
    final harness = await _harness(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyY);
    await tester.pump();
    await _typeKeys(tester, 'native');
    await _filter(tester);
    expect(_state, 'query=native results=1 focused=Native keyboard=off');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(_sheet, findsNothing);
    expect(find.byKey(const Key('folder-interior')), findsOneWidget);
    expect(focusOn(tester, const ValueKey('tile-app-4')), isTrue);
    expect(harness.adapter.launched, isEmpty);
  });

  testWidgets('connected controller keeps the Search keyboard on for physical '
      'Y and Enter; Back then opens the folder result', (tester) async {
    final harness = await _harness(tester);
    harness.gamepad.connected = true;
    await tester.sendKeyEvent(LogicalKeyboardKey.keyY);
    await tester.pump();
    expect(_state, endsWith('keyboard=on key=q'));
    await _typeKeys(tester, 'native');
    await _filter(tester);
    expect(_state, 'query=native results=1 focused=Native keyboard=on key=q');

    // The Ally transcript sent Enter here without first hiding the keyboard.
    // Enter selects its current q key, rather than opening the Native result.
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await _filter(tester);
    expect(_state, 'query=nativeq results=0 focused= keyboard=on key=q');
    expect(find.byKey(const Key('folder-interior')), findsNothing);
    expect(harness.adapter.launched, isEmpty);

    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.pump();
    await _filter(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(_state, 'query=native results=1 focused=Native keyboard=off');
    await _gap(tester, 500);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(_sheet, findsNothing);
    expect(find.byKey(const Key('folder-interior')), findsOneWidget);
    expect(focusOn(tester, const ValueKey('tile-app-4')), isTrue);
    expect(harness.adapter.launched, isEmpty);
  });

  testWidgets('folder Search round trip restores the Standard Home pin', (
    tester,
  ) async {
    final harness = await _harness(tester);
    await sendArrow(tester, LogicalKeyboardKey.arrowRight);
    await sendArrow(tester, LogicalKeyboardKey.arrowRight);
    expect(focusOn(tester, const ValueKey('tile-app-2')), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyY);
    await tester.pump();
    await _typeKeys(tester, 'native');
    await _filter(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const Key('folder-interior')), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.byKey(const Key('folder-interior')), findsNothing);
    await tester.tap(find.byKey(const Key('tab-home')));
    await tester.pump();
    await tester.pump();
    expect(focusOn(tester, const ValueKey('tile-app-2')), isTrue);
    expect(harness.adapter.launched, isEmpty);
    await _gap(tester, 500);
    await _pad(tester, harness, GamepadButton.a);
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    expect(harness.adapter.launched, hasLength(1));
    expect(harness.adapter.launched.single.value, endsWith('Tile 2.exe'));
  });

  testWidgets('- opens the detail page for the focused result; B returns to '
      'Search; Play there launches once and closes both', (tester) async {
    final harness = await _harness(tester);
    await tester.tap(find.byKey(const ValueKey('tile-app-1')));
    await tester.pump();
    final launches = harness.adapter.launched.length;
    await tester.sendKeyEvent(LogicalKeyboardKey.keyY);
    await tester.pump();
    await _typeKeys(tester, 'moon');
    await sendArrow(tester, LogicalKeyboardKey.arrowDown);

    await tester.sendKeyEvent(LogicalKeyboardKey.minus);
    await tester.pump();
    expect(find.byKey(const Key('game-detail-page')), findsOneWidget);
    expect(
      HomeScreen.gameDetailPeerStatus,
      'game=Moon Kart Turbo source=other pinned=no',
    );
    // Search peers hide while the page is on top.
    expect(_state, '');

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.byKey(const Key('game-detail-page')), findsNothing);
    expect(_sheet, findsOneWidget);
    expect(_state, 'query=moon results=2 focused=Moon Kart Turbo keyboard=off');

    await tester.sendKeyEvent(LogicalKeyboardKey.minus);
    await tester.pump();
    await _gap(tester, 300);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    expect(find.byKey(const Key('game-detail-page')), findsNothing);
    expect(_sheet, findsNothing);
    expect(harness.adapter.launched, hasLength(launches + 1));
    expect(
      harness.adapter.launched.last.value,
      endsWith('Moon Kart Turbo.exe'),
    );
    expect(focusOn(tester, const ValueKey('tile-app-1')), isTrue);
  });

  testWidgets('runner peers and hook keys: open, type, next, activate', (
    tester,
  ) async {
    final harness = await _harness(tester);
    final peer = WindowsNativeBridge.onSearchPeer!;
    final char = WindowsNativeBridge.onSearchChar!;

    peer('activate');
    await tester.pump();
    expect(_sheet, findsNothing);

    peer('open');
    await tester.pump();
    expect(_sheet, findsOneWidget);
    expect(_state, endsWith('keyboard=on key=q'));
    for (final key in ['m', 'o', 'o', 'x', 'back', 'n']) {
      char(key);
    }
    await _filter(tester);
    expect(_state, startsWith('query=moon results=2 focused=Moon Kart '));
    peer('next');
    await tester.pump();
    expect(_state, contains('focused=Moon Kart Turbo'));
    peer('previous');
    peer('next');
    peer('activate');
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    expect(_sheet, findsNothing);
    expect(harness.adapter.launched, hasLength(1));
    expect(
      harness.adapter.launched.single.value,
      endsWith('Moon Kart Turbo.exe'),
    );

    peer('open');
    await tester.pump();
    peer('back');
    await tester.pump();
    expect(_state, endsWith('keyboard=off'));
    peer('back');
    await tester.pump();
    expect(_sheet, findsNothing);
  });

  testWidgets('two runner Enters on one keyboard key type it twice, however '
      'close together', (tester) async {
    final harness = await _harness(tester);
    WindowsNativeBridge.onSearchPeer!('open');
    await tester.pump();
    expect(_state, endsWith('keyboard=on key=q'));
    while (_cursorKey() != 'o') {
      await _pad(tester, harness, GamepadButton.dpadRight);
    }
    final confirm = WindowsNativeBridge.onConfirmFocused!;
    await confirm();
    await confirm();
    await _filter(tester);
    expect(_state, startsWith('query=oo '));
  });

  testWidgets('results show M65 cover art when the game has it', (
    tester,
  ) async {
    final harness = await _harness(tester);
    final LibraryController library = harness.controller;
    await tester.sendKeyEvent(LogicalKeyboardKey.keyY);
    await tester.pump();
    await _typeKeys(tester, 'moon');
    await _filter(tester);
    final row = find.byKey(const Key('search-hit-app-4'));
    expect(row, findsOneWidget);
    final hasIcon = library.iconFile(library.byId('app-4')!) != null;
    expect(
      find.descendant(
        of: row,
        matching: find.byKey(const Key('search-thumb-app-4')),
      ),
      hasIcon ? findsOneWidget : findsNothing,
    );
  });
}
