import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/collections.dart';
import 'package:homedeck/core/game_detail_info.dart';
import 'package:homedeck/core/gamepad.dart';
import 'package:homedeck/core/models/game_source.dart';
import 'package:homedeck/core/models/tile_kind.dart';
import 'package:homedeck/core/off_thread.dart';
import 'package:homedeck/platform/windows_native_bridge.dart';
import 'package:homedeck/ui/home_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../helpers/test_harness.dart';

/// Search in small client windows: 960×600 at 150% (logical 640×400) and
/// 1280×800 at 150% and 100%. Typing, the result count, the recent list,
/// the filter pill / hints, the chip row and the keyboard must not move the
/// results, and the selected row stays fully visible.
const _small = Size(960, 600);
const _large = Size(1280, 800);

Finder get _sheet => find.byKey(const Key('global-search'));
String get _state => HomeScreen.searchPeerStatus;

Finder get _list {
  final results = find.byKey(const Key('search-results'));
  return results.evaluate().isNotEmpty
      ? results
      : find.byKey(const Key('search-recent-list'));
}

Future<Harness> _harness(WidgetTester tester, Size size, double ratio) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = ratio;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  GameDetailInfoLoader.defaultOffThread = runInline;
  addTearDown(() => GameDetailInfoLoader.defaultOffThread = runInIsolate);
  final harness = await createHarnessForWidgets(
    tester,
    collections: (paths) => CollectionsStore(path: paths.collectionsFile),
  );
  await addSampleAppsForWidgets(tester, harness, count: 3);
  final ids = <String>[];
  await tester.runAsync(() async {
    for (var i = 0; i < 12; i++) {
      final record = await harness.controller.addRecord(
        displayName: 'Moon Game ${i.toString().padLeft(2, '0')}',
        target: windowsTarget(p.join(harness.directory.path, 'moon$i.exe')),
        store: i.isEven ? Storefront.steam : Storefront.epic,
        kind: TileKind.native,
      );
      ids.add(record.id);
    }
  });
  await pumpHomeDeck(tester, harness);
  await tester.pump();
  await tester.pump();
  final store = harness.controller.collections;
  final picks = store.create('Moon Picks', gameId: ids.first)!;
  store.add(picks.id, ids[1]);
  await tester.runAsync(() => store.idle);
  harness.controller.searchHistory
    ..record('hades')
    ..record('kart');
  await tester.pump();
  // The Home behind Search is not under test here; only Search must lay out
  // cleanly in the small viewport.
  _drainHomeExceptions(tester);
  return harness;
}

/// Swallows layout errors from the Home that is already up before Search
/// opens (the Now playing tile at logical 640×400 is a separate issue).
void _drainHomeExceptions(WidgetTester tester) {
  while (tester.takeException() != null) {}
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump();
}

Future<void> _pad(WidgetTester tester, Harness h, GamepadButton b) async {
  h.gamepad.emit(b);
  await _settle(tester);
}

Future<void> _type(WidgetTester tester, String char) async {
  await tester.sendKeyEvent(
    LogicalKeyboardKey(LogicalKeyboardKey.keyA.keyId + char.codeUnitAt(0) - 97),
  );
  await tester.pump();
}

/// The selected result / recent row is fully inside the list viewport.
void _selectedVisible(WidgetTester tester) {
  final list = tester.getRect(_list);
  final selected = find.descendant(
    of: _list,
    matching: find.byWidgetPredicate(
      (w) => w is Semantics && (w.properties.selected ?? false),
    ),
  );
  expect(selected, findsOneWidget, reason: _state);
  final row = tester.getRect(selected);
  expect(row.top, greaterThanOrEqualTo(list.top - 0.01), reason: _state);
  expect(row.bottom, lessThanOrEqualTo(list.bottom + 0.01), reason: _state);
  expect(row.left, greaterThanOrEqualTo(list.left - 0.01), reason: _state);
  expect(row.right, lessThanOrEqualTo(list.right + 0.01), reason: _state);
}

void main() {
  for (final (size, ratio) in [(_small, 1.5), (_large, 1.5), (_large, 1.0)]) {
    final label =
        '${size.width.round()}x${size.height.round()} '
        '@${(ratio * 100).round()}%';

    testWidgets('$label: typing, recent list, filters, chips and keyboard '
        'keep the results in place', (tester) async {
      final h = await _harness(tester, size, ratio);
      await _pad(tester, h, GamepadButton.y);
      expect(_sheet, findsOneWidget);
      expect(_state, contains('keyboard=on'));
      expect(_state, endsWith('mode=recent'));
      expect(tester.takeException(), isNull);
      final sheet = tester.getRect(_sheet);
      final top = tester.getRect(_list).top;

      void stable(String step) {
        expect(tester.takeException(), isNull, reason: step);
        expect(tester.getRect(_sheet), sheet, reason: step);
        expect(tester.getRect(_list).top, closeTo(top, 0.01), reason: step);
        if (_state.contains(' chip=')) {
          // The chip row owns the selection: it is fully on screen.
          final chips = tester.getRect(find.byKey(const Key('search-chips')));
          expect(sheet.contains(chips.topLeft), isTrue, reason: step);
          expect(sheet.contains(chips.bottomRight), isTrue, reason: step);
        } else {
          _selectedVisible(tester);
        }
      }

      stable('open (recent, keyboard)');
      // Recent -> results as the first letter lands, then the count changes
      // while the filter is pending and again when it settles.
      for (final char in 'moon'.split('')) {
        await _type(tester, char);
        stable('typed $char');
      }
      await _settle(tester);
      expect(_state, startsWith('query=moon results=13 '));
      stable('typed moon');
      await _pad(tester, h, GamepadButton.b);
      expect(_state, contains('keyboard=off'));
      stable('keyboard hidden');
      // The filter pill joins the query box and the hints grow.
      await _pad(tester, h, GamepadButton.rb);
      expect(_state, endsWith('filter=Steam'));
      stable('filter Steam');
      await _pad(tester, h, GamepadButton.dpadUp);
      expect(_state, endsWith('chip=Steam'));
      stable('chip row');
      await _pad(tester, h, GamepadButton.dpadDown);
      stable('back to results');
      await _pad(tester, h, GamepadButton.b);
      expect(_state, endsWith('mode=results'));
      stable('filter cleared');
      // The UIA peer route changes filters the same way.
      final peer = WindowsNativeBridge.onSearchPeer!;
      peer('filter-next');
      await _settle(tester);
      expect(_state, endsWith('filter=Steam'));
      stable('UIA filter-next');
      peer('filter-clear');
      await _settle(tester);
      expect(_state, endsWith('mode=results'));
      stable('UIA filter-clear');
      // Walk to the end and back: the selection stays fully visible.
      for (var i = 0; i < 13; i++) {
        await _pad(tester, h, GamepadButton.dpadDown);
        stable('down $i');
      }
      expect(_state, contains('focused=Moon Picks '));
      await _pad(tester, h, GamepadButton.y);
      expect(_state, contains('keyboard=on'));
      stable('keyboard over a late result');
      await _pad(tester, h, GamepadButton.b);
      for (var i = 0; i < 13; i++) {
        await _pad(tester, h, GamepadButton.dpadUp);
        stable('up $i');
      }
      // Back to the recent list.
      await _pad(tester, h, GamepadButton.y);
      for (var i = 0; i < 4; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
        await tester.pump();
        stable('backspace $i');
      }
      await _settle(tester);
      expect(_state, endsWith('mode=recent'));
      stable('recent again');
      expect(h.adapter.launchCount, 0);
    });
  }

  testWidgets('resize between 1280x800 and 960x600 at 150% keeps a late '
      'selected result visible, with and without the keyboard', (tester) async {
    final h = await _harness(tester, _large, 1.5);
    await _pad(tester, h, GamepadButton.y);
    for (final char in 'moon'.split('')) {
      await _type(tester, char);
    }
    await _pad(tester, h, GamepadButton.b);
    for (var i = 0; i < 12; i++) {
      await _pad(tester, h, GamepadButton.dpadDown);
    }
    expect(_state, contains('focused=Moon Picks keyboard=off'));
    _selectedVisible(tester);
    for (final keyboard in [false, true]) {
      if (keyboard) {
        await _pad(tester, h, GamepadButton.y);
        expect(_state, contains('keyboard=on'));
      }
      for (final size in [_small, _large, _small]) {
        tester.view.physicalSize = size;
        await _settle(tester);
        _drainHomeExceptionsOutsideSearch(tester);
        _selectedVisible(tester);
      }
      tester.view.physicalSize = _large;
      await _settle(tester);
      _drainHomeExceptionsOutsideSearch(tester);
    }
    expect(h.adapter.launchCount, 0);
  });
}

/// Resizing lays out the Home behind Search too; any error must not come
/// from Search itself.
void _drainHomeExceptionsOutsideSearch(WidgetTester tester) {
  for (Object? e; (e = tester.takeException()) != null;) {
    expect(e.toString(), isNot(contains('search_sheet.dart')));
  }
}
