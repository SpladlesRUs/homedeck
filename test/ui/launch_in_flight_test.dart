import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/models/launch_outcome.dart';
import 'package:homedeck/ui/home_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_harness.dart';

/// `_handleConfirm` debounces on the wall clock (220ms).
Future<void> _settleConfirm(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 260)),
  );
  await tester.pump();
}

Future<void> _confirmTile(WidgetTester tester, String id) async {
  await tester.tap(find.byKey(ValueKey('tile-$id')));
  await tester.pump();
  await tester.pump();
  await _settleConfirm(tester);
}

void main() {
  setUp(() => HomeScreen.recentsPeerStatus = '');

  testWidgets('a confirm while a launch is in flight does not launch again', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness, count: 2);
    await pumpHomeDeck(tester, harness);
    await tester.runAsync(() => harness.controller.recents.idle);
    await tester.pump();

    // The runner is still in ShellExecute (a slow protocol handler).
    final gate = Completer<void>();
    harness.adapter.launchGate = gate;
    await _confirmTile(tester, 'app-1');
    expect(harness.adapter.launchCount, 1);
    expect(harness.windowMode.isFullscreen, isFalse);

    // The UI thread is free now, so these confirms arrive mid-launch.
    await _confirmTile(tester, 'app-1');
    await _confirmTile(tester, 'app-2');
    expect(harness.adapter.launchCount, 1);
    expect(find.text('HomeDeck could not start this app.'), findsNothing);

    gate.complete();
    harness.adapter.launchGate = null;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
    await tester.runAsync(() => harness.controller.recents.idle);
    await tester.pump();

    expect(harness.adapter.launchCount, 1);
    expect(harness.adapter.launched.single.value, endsWith('Tile 1.exe'));
    expect(HomeScreen.recentsPeerStatus, 'count=1 first=Tile 1');
    expect(harness.windowMode.isFullscreen, isTrue);

    // Once the launch has returned, the next confirm launches normally.
    await _confirmTile(tester, 'app-2');
    expect(harness.adapter.launchCount, 2);
  });

  test('LibraryController drops a launch while one is in flight', () async {
    final harness = await createHarness();
    await addSampleApps(harness);
    final controller = harness.controller;
    controller.recents.active = true;
    await Future<void>.delayed(Duration.zero);
    await controller.recents.idle;
    final gate = Completer<void>();
    harness.adapter.launchGate = gate;

    final first = controller.launch('app-1');
    await Future<void>.delayed(Duration.zero);
    final second = await controller.launch('app-2');
    expect(second, isA<LaunchInFlight>());
    expect(harness.adapter.launchCount, 1);

    gate.complete();
    expect(await first, isA<LaunchSuccess>());
    expect(controller.recentApps.map((a) => a.id), ['app-1']);

    harness.adapter.launchGate = null;
    expect(await controller.launch('app-2'), isA<LaunchSuccess>());
    expect(harness.adapter.launchCount, 2);
  });
}
