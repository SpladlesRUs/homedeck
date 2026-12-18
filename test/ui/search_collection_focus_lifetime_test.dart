import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/collections.dart';
import 'package:homedeck/core/game_detail_info.dart';
import 'package:homedeck/core/gamepad.dart';
import 'package:homedeck/core/models/app_record.dart';
import 'package:homedeck/core/off_thread.dart';
import 'package:homedeck/platform/windows_native_bridge.dart';
import 'package:homedeck/ui/library_view.dart';
import 'package:homedeck/ui/search_sheet.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../helpers/test_harness.dart';

class _FocusFixture {
  _FocusFixture(
    this.h,
    this.first,
    this.shared,
    this.firstTarget,
    this.sharedTarget,
  );
  final Harness h;
  final AppRecord first;
  final AppRecord shared;
  final String firstTarget;
  final String sharedTarget;
}

LibraryView _library(WidgetTester t) =>
    t.widget<LibraryView>(find.byType(LibraryView));
Finder _semanticTile(String id, String title) => find.descendant(
  of: find.byKey(ValueKey('tile-$id')),
  matching: find.byWidgetPredicate(
    (w) => w is Semantics && w.properties.label == title,
  ),
);
VoidCallback _accessibilityFocus(WidgetTester t, AppRecord app) => t
    .widget<Semantics>(_semanticTile(app.id, app.displayName))
    .properties
    .onDidGainAccessibilityFocus!;

Future<_FocusFixture> _setup(WidgetTester t) async {
  t.view.physicalSize = const Size(1280, 800);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  GameDetailInfoLoader.defaultOffThread = runInline;
  addTearDown(() => GameDetailInfoLoader.defaultOffThread = runInIsolate);
  final h = await createHarnessForWidgets(
    t,
    collections: (paths) => CollectionsStore(path: paths.collectionsFile),
  );
  final firstTarget = p.join(h.directory.path, 'never-created-first-pilot.exe');
  final sharedTarget = p.join(
    h.directory.path,
    'never-created-shared-pilot.exe',
  );
  late AppRecord first;
  late AppRecord shared;
  await t.runAsync(() async {
    expect(File(firstTarget).existsSync(), isFalse);
    expect(File(sharedTarget).existsSync(), isFalse);
    first = await h.controller.addRecord(
      displayName: 'First Pilot',
      target: windowsTarget(firstTarget),
    );
    shared = await h.controller.addRecord(
      displayName: 'Shared Pilot',
      target: windowsTarget(sharedTarget),
    );
  });
  await pumpHomeDeck(t, h);
  await t.pump();
  await t.pump();
  expect(h.controller.collections.loaded, isTrue);
  for (final name in ['Alpha', 'Beta']) {
    final c = h.controller.collections.create(name, gameId: first.id)!;
    h.controller.collections.add(c.id, shared.id);
  }
  await t.runAsync(() => h.controller.collections.idle);
  await t.pump();
  await t.tap(find.byKey(const Key('tab-allApps')));
  await t.pump();
  _library(t).onOpenFolder!('Alpha');
  await t.pump();
  expect(_library(t).focusedId, first.id);
  expect(h.adapter.launchCount, 0);
  return _FocusFixture(h, first, shared, firstTarget, sharedTarget);
}

Future<void> _deliberateA(WidgetTester t, _FocusFixture f) async {
  await t.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 650)),
  );
  f.h.gamepad.emit(GamepadButton.a);
  await t.pump();
  await t.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 60)),
  );
  await t.pump();
}

Future<void> _searchRoundTrip(WidgetTester t, _FocusFixture f) async {
  f.h.gamepad.emit(GamepadButton.y);
  await t.pump();
  f.h.gamepad.emit(GamepadButton.b);
  await t.pump();
  t
      .widget<GlobalSearchSheet>(find.byType(GlobalSearchSheet))
      .session
      .type('beta');
  await t.pump(const Duration(milliseconds: 200));
  expect(
    t
        .widget<GlobalSearchSheet>(find.byType(GlobalSearchSheet))
        .session
        .focusedHit
        ?.title,
    'Beta',
  );
  WindowsNativeBridge.onSearchPeer!('activate');
  await t.pump();
  await t.pump();
  expect(_library(t).openFolderTitle, 'Beta');
  expect(_library(t).focusedId, f.first.id);
  f.h.gamepad.emit(GamepadButton.b);
  await t.pump();
  expect(find.byType(GlobalSearchSheet), findsOneWidget);
  expect(_library(t).openFolderTitle, 'Alpha');
  expect(
    t.widget<GlobalSearchSheet>(find.byType(GlobalSearchSheet)).session.query,
    'beta',
  );
  f.h.gamepad.emit(GamepadButton.b);
  await t.pump();
  expect(find.byType(GlobalSearchSheet), findsNothing);
  expect(_library(t).openFolderTitle, 'Alpha');
  expect(_library(t).focusedId, f.first.id);
  expect(f.h.adapter.launchCount, 0);
}

void main() {
  testWidgets(
    'Search Alpha/Beta/Alpha without delayed focus preserves intended launch',
    (t) async {
      final f = await _setup(t);
      await _searchRoundTrip(t, f);
      await _deliberateA(t, f);
      expect(f.h.adapter.launchCount, 1);
      expect(f.h.adapter.launched.single.value, f.firstTarget);
    },
  );

  testWidgets(
    'Search Alpha/Beta/Alpha rejects the old shared-game accessibility callback',
    (t) async {
      final f = await _setup(t);
      final oldFocus = _accessibilityFocus(t, f.shared);
      await _searchRoundTrip(t, f);
      oldFocus();
      await t.pump();
      expect(_library(t).focusedId, f.first.id);
      await _deliberateA(t, f);
      expect(f.h.adapter.launchCount, 1);
      expect(f.h.adapter.launched.single.value, f.firstTarget);
    },
  );

  testWidgets('Search Alpha/Beta/Alpha accepts fresh accessibility selection', (
    t,
  ) async {
    final f = await _setup(t);
    await _searchRoundTrip(t, f);
    _accessibilityFocus(t, f.shared)();
    await t.pump();
    expect(_library(t).focusedId, f.shared.id);
    await _deliberateA(t, f);
    expect(f.h.adapter.launchCount, 1);
    expect(f.h.adapter.launched.single.value, f.sharedTarget);
  });
}
