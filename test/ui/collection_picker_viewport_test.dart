import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/collections.dart';
import 'package:homedeck/core/game_detail_info.dart';
import 'package:homedeck/core/gamepad.dart';
import 'package:homedeck/core/off_thread.dart';
import 'package:homedeck/ui/home_screen.dart';
import 'package:homedeck/ui/collection_sheets.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_harness.dart';

DateTime _now = DateTime(2026);
final _picker = find.byKey(const Key('collection-picker'));

Future<void> _pump(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
}

Future<void> _press(
  WidgetTester tester,
  Harness harness,
  GamepadButton button, {
  int count = 1,
}) async {
  _now = _now.add(const Duration(milliseconds: 500));
  for (var i = 0; i < count; i++) {
    harness.gamepad.emit(button);
  }
  await _pump(tester);
}

Future<Harness> _setUp(WidgetTester tester, double ratio) async {
  tester.view.physicalSize = const Size(1280, 800);
  tester.view.devicePixelRatio = ratio;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  _now = DateTime(2026);
  HomeScreen.confirmationClock = () => _now;
  addTearDown(() => HomeScreen.confirmationClock = DateTime.now);
  GameDetailInfoLoader.defaultOffThread = runInline;
  addTearDown(() => GameDetailInfoLoader.defaultOffThread = runInIsolate);
  final harness = await createHarnessForWidgets(
    tester,
    collections: (paths) => CollectionsStore(path: paths.collectionsFile),
  );
  await tester.runAsync(
    () => harness.controller.addRecord(
      displayName: 'Game 01',
      target: windowsTarget('${harness.directory.path}/never-launched.exe'),
    ),
  );
  await pumpHomeDeck(tester, harness);
  await _pump(tester);
  for (var i = 1; i <= 12; i++) {
    harness.controller.collections.create(
      'Collection ${i.toString().padLeft(2, '0')} long library shelf',
    );
  }
  await tester.tap(find.byKey(const Key('tab-allApps')));
  await _pump(tester);
  await tester.tap(find.byKey(const Key('folder-native')));
  await _pump(tester);
  expect(focusOn(tester, const ValueKey('tile-app-1')), isTrue);
  return harness;
}

Future<void> _openPicker(WidgetTester tester, Harness harness) async {
  await _press(tester, harness, GamepadButton.back);
  expect(find.byKey(const Key('game-detail-page')), findsOneWidget);
  await _press(tester, harness, GamepadButton.dpadRight, count: 2);
  await _press(tester, harness, GamepadButton.a);
  expect(_picker, findsOneWidget);
}

void _visibleSelection(WidgetTester tester, int index) {
  final row = find.byKey(Key('collection-pick-$index'));
  expect(tester.widget<Semantics>(row).properties.selected, isTrue);
  final rect = tester.getRect(row);
  final viewport = tester.getRect(
    find.descendant(of: _picker, matching: find.byType(Scrollable)),
  );
  final reason = 'selected row $index: $rect inside $viewport';
  expect(rect.left, greaterThanOrEqualTo(viewport.left - 0.01), reason: reason);
  expect(rect.right, lessThanOrEqualTo(viewport.right + 0.01), reason: reason);
  expect(rect.top, greaterThanOrEqualTo(viewport.top - 0.01), reason: reason);
  expect(
    rect.bottom,
    lessThanOrEqualTo(viewport.bottom + 0.01),
    reason: reason,
  );
}

void main() {
  testWidgets('picker keeps selection visible after text scaling changes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    Future<void> show(double textScale) async {
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(
              size: const Size(1280, 800),
              textScaler: TextScaler.linear(textScale),
            ),
            child: CollectionPickerSheet(
              gameName: 'Game',
              rows: List.generate(
                13,
                (i) => CollectionPickRow(label: 'Shelf $i'),
              ),
              selected: 12,
              scale: 1,
              onPick: (_) {},
              onClose: () {},
            ),
          ),
        ),
      );
      await _pump(tester);
    }

    await show(1);
    _visibleSelection(tester, 12);
    await show(1.5);
    _visibleSelection(tester, 12);
    expect(tester.takeException(), isNull);
  });
  for (final ratio in [1.5, 1.0]) {
    testWidgets('Details collection picker reveals every row at ${ratio}x', (
      tester,
    ) async {
      final harness = await _setUp(tester, ratio);
      final collections = harness.controller.collections;
      final target = collections.collections.last.id;
      await _openPicker(tester, harness);
      _visibleSelection(tester, 0);
      // Original failure: row 9 clipped at 150%; row 10 disappeared entirely.
      for (var i = 1; i <= 12; i++) {
        await _press(tester, harness, GamepadButton.dpadDown);
        _visibleSelection(tester, i);
      }
      await _press(tester, harness, GamepadButton.dpadDown);
      _visibleSelection(tester, 12);
      await _press(tester, harness, GamepadButton.a);
      expect(_picker, findsNothing);
      expect(collections.byId(target)!.gameIds, ['app-1']);
      expect(
        collections.collections.where((c) => c.gameIds.contains('app-1')),
        hasLength(1),
      );
      await _press(tester, harness, GamepadButton.b);
      expect(focusOn(tester, const ValueKey('tile-app-1')), isTrue);
      expect(harness.adapter.launchCount, 0);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'picker reversals resize cancel and New collection at ${ratio}x',
      (tester) async {
        final harness = await _setUp(tester, ratio);
        final collections = harness.controller.collections;
        await _openPicker(tester, harness);
        await _press(tester, harness, GamepadButton.dpadDown, count: 20);
        _visibleSelection(tester, 12);
        await _press(tester, harness, GamepadButton.dpadUp, count: 20);
        _visibleSelection(tester, 0);
        // Reverse before any frame is drawn: only the final selection may reveal.
        for (var i = 0; i < 12; i++) {
          harness.gamepad.emit(GamepadButton.dpadDown);
        }
        for (var i = 0; i < 3; i++) {
          harness.gamepad.emit(GamepadButton.dpadUp);
        }
        harness.gamepad.emit(GamepadButton.dpadDown);
        await _pump(tester);
        _visibleSelection(tester, 10);
        tester.view.physicalSize = const Size(1600, 900);
        await _pump(tester);
        _visibleSelection(tester, 10);
        expect(tester.takeException(), isNull, reason: 'after resizing');
        tester.view.physicalSize = const Size(1280, 800);
        await _pump(tester);
        _visibleSelection(tester, 10);
        await _press(tester, harness, GamepadButton.b);
        expect(_picker, findsNothing);
        expect(collections.collections.every((c) => c.gameIds.isEmpty), isTrue);
        await _press(tester, harness, GamepadButton.b);
        expect(focusOn(tester, const ValueKey('tile-app-1')), isTrue);
        await _openPicker(tester, harness);
        _visibleSelection(tester, 0);
        await _press(tester, harness, GamepadButton.dpadUp);
        _visibleSelection(tester, 0);
        await _press(tester, harness, GamepadButton.a);
        expect(find.byKey(const Key('collection-name-sheet')), findsOneWidget);
        expect(tester.takeException(), isNull, reason: 'after New collection');
        await _press(tester, harness, GamepadButton.a);
        expect(collections.collections, hasLength(13));
        expect(collections.collections.last.gameIds, ['app-1']);
        expect(
          collections.collections.take(12).every((c) => c.gameIds.isEmpty),
          isTrue,
        );
        expect(harness.adapter.launchCount, 0);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
