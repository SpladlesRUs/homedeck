import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/auto_art.dart';
import 'package:homedeck/core/game_art.dart';
import 'package:homedeck/core/gamepad.dart';
import 'package:homedeck/core/models/app_platform.dart';
import 'package:homedeck/core/models/home_deck_state.dart';
import 'package:homedeck/core/models/launch_target.dart';
import 'package:homedeck/platform/windows_native_bridge.dart';
import 'package:homedeck/ui/home_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/auto_art_fake.dart';
import '../helpers/test_harness.dart';

// M98 Settings "Artwork": the opt-in switch, "Download missing artwork
// now", their peers, and the recurring containment bug class (the whole
// focused row stays inside the Settings viewport after every value, label
// or height change) at 1280x800 @1 and 960x600 @1.5. Fake client only.

const _sizes = <(Size, double)>[
  (Size(1280, 800), 1),
  (Size(1440, 900), 1.5), // 960x600 logical
];

void _setView(WidgetTester tester, Size size, double dpr) {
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
  harness.gamepad.emit(button);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

Future<void> _pumpMore(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump();
  }
}

Future<void> _flush(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 260)),
  );
  await _pumpMore(tester);
}

Future<void> _openSettings(WidgetTester tester, Harness harness) async {
  await _press(tester, harness, GamepadButton.start);
  await tester.ensureVisible(find.byKey(const Key('menu-settings')));
  await tester.pump();
  await tester.tap(find.byKey(const Key('menu-settings')));
  await tester.pump();
  expect(find.byKey(const Key('settings-panel')), findsOneWidget);
}

Future<void> _closeSettings(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.escape);
  await _pumpMore(tester);
  expect(find.byKey(const Key('settings-panel')), findsNothing);
}

bool _focusOn(String id) {
  final context = FocusManager.instance.primaryFocus?.context;
  if (context == null) {
    return false;
  }
  var found = context.widget.key == Key(id);
  context.visitAncestorElements((element) {
    if (element.widget.key == Key(id)) {
      found = true;
      return false;
    }
    return true;
  });
  return found;
}

Future<void> _focusRow(WidgetTester tester, String id) async {
  for (var i = 0; i < 80 && !_focusOn(id); i++) {
    await sendArrow(tester, LogicalKeyboardKey.arrowDown);
  }
  expect(_focusOn(id), isTrue, reason: 'D-pad reaches $id');
}

bool _switchOn(WidgetTester tester) => tester
    .widget<SwitchListTile>(
      find.descendant(
        of: find.byKey(const Key(kSettingsAutoArtToggleId)),
        matching: find.byType(SwitchListTile),
      ),
    )
    .value;

String _summary(WidgetTester tester) => tester
    .widget<Text>(find.byKey(const Key('$kSettingsAutoArtRunId-summary')))
    .data!;

Rect _viewport(WidgetTester tester) => tester.getRect(
  find
      .descendant(
        of: find.byKey(const Key('settings-panel')),
        matching: find.byType(Scrollable),
      )
      .first,
);

void _expectInside(WidgetTester tester, String id, String when) {
  final viewport = _viewport(tester);
  final row = tester.getRect(find.byKey(Key(id)));
  expect(
    row.top,
    greaterThanOrEqualTo(viewport.top - 0.5),
    reason: '$id top inside the Settings viewport $when',
  );
  expect(
    row.bottom,
    lessThanOrEqualTo(viewport.bottom + 0.5),
    reason: '$id bottom inside the Settings viewport $when',
  );
}

/// Pump frame by frame, checking the focused row after every one.
Future<void> _framesInside(WidgetTester tester, String id, String when) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 16));
    _expectInside(tester, id, '$when (frame $i)');
  }
}

Future<void> _addSteamGame(WidgetTester tester, Harness harness) async {
  await tester.runAsync(
    () => harness.controller.addRecord(
      displayName: 'Steam Game',
      target: const LaunchTarget(
        platform: AppPlatform.windows,
        kind: LaunchTargetKind.windowsUri,
        value: 'steam://rungameid/440',
      ),
      pinToHome: true,
      homeSlot: 3,
    ),
  );
}

void main() {
  testWidgets('off by default: rows, hint, summary; peers only while '
      'Settings is open; nothing saved', (tester) async {
    _setView(tester, const Size(1280, 800), 1);
    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness);
    await pumpHomeDeck(tester, harness);
    expect(HomeScreen.autoArtPeerStatus, startsWith('enabled=no queued=0 '));
    expect(HomeScreen.autoArtRowPeerNames, ['', '']);
    await _openSettings(tester, harness);
    expect(find.byKey(const Key('settings-artwork-heading')), findsOneWidget);
    expect(_switchOn(tester), isFalse);
    expect(find.text(kAutoArtHint), findsOneWidget);
    expect(_summary(tester), 'Turn on Automatic artwork first.');
    expect(HomeScreen.autoArtRowPeerNames, [
      'Automatic artwork: Off',
      'Download missing artwork now: Off',
    ]);
    // "Download now" while off does nothing.
    await _focusRow(tester, kSettingsAutoArtRunId);
    await _press(tester, harness, GamepadButton.a);
    await _flush(tester);
    expect(harness.controller.autoArt.running, isFalse);
    await _closeSettings(tester);
    expect(HomeScreen.autoArtRowPeerNames, ['', '']);
    expect(
      harness.controller.state.toJson().containsKey('autoArtwork'),
      isFalse,
    );
    expect(harness.adapter.launchCount, 0);
  });

  testWidgets('zero network while off: no client is created in the full '
      'app, through scans and art resolution', (tester) async {
    _setView(tester, const Size(1280, 800), 1);
    var created = 0;
    final creds = MemoryCredentials();
    final harness = await createHarnessForWidgets(
      tester,
      autoArt: (paths) => AutoArtService(
        root: paths.autoArtDirectory,
        client: () {
          created++;
          return FakeAutoArtClient()..forbidden = true;
        },
        credentials: creds,
      ),
    );
    await addSampleAppsForWidgets(tester, harness);
    await _addSteamGame(tester, harness);
    await pumpHomeDeck(tester, harness);
    await _flush(tester);
    await _openSettings(tester, harness);
    await _focusRow(tester, kSettingsAutoArtRunId);
    await _press(tester, harness, GamepadButton.a);
    await _flush(tester);
    await _closeSettings(tester);
    expect(created, 0);
    expect(creds.reads, 0, reason: 'the key is not even read while off');
    expect(harness.controller.autoArt.counts.requests, 0);
    expect(harness.controller.art.autoRoot, isNull);
  });

  testWidgets('on without a SteamGridDB key: no request, and the summary '
      'says where to add one', (tester) async {
    _setView(tester, const Size(1280, 800), 1);
    var created = 0;
    final harness = await createHarnessForWidgets(
      tester,
      autoArt: (paths) => AutoArtService(
        root: paths.autoArtDirectory,
        client: () {
          created++;
          return FakeAutoArtClient()..forbidden = true;
        },
        credentials: MemoryCredentials()..value = null,
      ),
    );
    await addSampleAppsForWidgets(tester, harness);
    await _addSteamGame(tester, harness);
    await pumpHomeDeck(tester, harness);
    await _openSettings(tester, harness);
    await _focusRow(tester, kSettingsAutoArtToggleId);
    await _press(tester, harness, GamepadButton.a);
    await tester.runAsync(() => harness.controller.autoArt.idle);
    await _flush(tester);
    expect(_switchOn(tester), isTrue);
    expect(created, 0);
    expect(HomeScreen.autoArtPeerStatus, contains('requests=0'));
    expect(HomeScreen.autoArtPeerStatus, endsWith('last=no_key'));
    expect(
      _summary(tester),
      'Add your SteamGridDB API key in Manage Media first.',
    );
    expect(harness.adapter.launchCount, 0);
  });

  for (final (size, dpr) in _sizes) {
    final label = '${size.width ~/ dpr}x${size.height ~/ dpr}@$dpr';
    testWidgets('$label: D-pad + A turns it on and runs; each focused row '
        'stays fully inside the viewport through every change', (tester) async {
      _setView(tester, size, dpr);
      final client = FakeAutoArtClient(sgdbRoutesFor('440'));
      final harness = await createHarnessForWidgets(
        tester,
        autoArt: (paths) => AutoArtService(
          root: paths.autoArtDirectory,
          client: () => client,
          credentials: MemoryCredentials(),
        ),
      );
      await addSampleAppsForWidgets(tester, harness);
      await _addSteamGame(tester, harness);
      await pumpHomeDeck(tester, harness);
      await _openSettings(tester, harness);
      await _focusRow(tester, kSettingsAutoArtToggleId);
      _expectInside(tester, kSettingsAutoArtToggleId, 'when focused');
      final toggleHeight = tester
          .getSize(find.byKey(const Key(kSettingsAutoArtToggleId)))
          .height;
      await _press(tester, harness, GamepadButton.a);
      await _framesInside(tester, kSettingsAutoArtToggleId, 'after On');
      await tester.runAsync(() => harness.controller.autoArt.idle);
      await _flush(tester);
      expect(_switchOn(tester), isTrue);
      expect(_focusOn(kSettingsAutoArtToggleId), isTrue);
      expect(
        tester.getSize(find.byKey(const Key(kSettingsAutoArtToggleId))).height,
        toggleHeight,
      );
      _expectInside(tester, kSettingsAutoArtToggleId, 'after the first pass');
      // The background pass ran once the gate was open.
      expect(client.requests, hasLength(6));
      expect(harness.controller.art.autoRoot, isNotNull);
      expect(HomeScreen.autoArtPeerStatus, contains('enabled=yes'));
      expect(HomeScreen.autoArtPeerStatus, contains('fetched=3'));
      // Now the run row: its summary changes, its height does not.
      await _focusRow(tester, kSettingsAutoArtRunId);
      _expectInside(tester, kSettingsAutoArtRunId, 'when focused');
      final runHeight = tester
          .getSize(find.byKey(const Key(kSettingsAutoArtRunId)))
          .height;
      final before = _summary(tester);
      client.routes['/api/v2/grids/steam/440'] = const AutoArtResponse(
        statusCode: 404,
      );
      // Make the retry pass find something to ask for.
      await tester.runAsync(() async {
        final dir = harness.paths.autoArtDirectory;
        await harness.controller.setAutoArtwork(false);
        final cover = autoArtFilePath(
          dir,
          const AutoArtIdentity.steam('440'),
          ArtSlot.cover,
        );
        await File(cover).delete();
        await harness.controller.setAutoArtwork(true);
      });
      await _flush(tester);
      await _press(tester, harness, GamepadButton.a);
      await _framesInside(tester, kSettingsAutoArtRunId, 'while running');
      await tester.runAsync(() => harness.controller.autoArt.idle);
      await _flush(tester);
      await _framesInside(tester, kSettingsAutoArtRunId, 'after the run');
      expect(_summary(tester), isNot(before));
      expect(_summary(tester), contains('not found'));
      expect(
        tester.getSize(find.byKey(const Key(kSettingsAutoArtRunId))).height,
        runHeight,
      );
      expect(_focusOn(kSettingsAutoArtRunId), isTrue);
      expect(find.byKey(const Key('settings-panel')), findsOneWidget);
      // Saved: a restart reads it back.
      final saved = HomeDeckState.fromJson(harness.controller.state.toJson());
      expect(saved.autoArtwork, isTrue);
      expect(harness.adapter.launchCount, 0);
    });

    testWidgets('$label: peers toggle and run only while Settings is open; '
        'the focused row stays inside after peer-driven changes', (
      tester,
    ) async {
      _setView(tester, size, dpr);
      final client = FakeAutoArtClient(sgdbRoutesFor('440'));
      final harness = await createHarnessForWidgets(
        tester,
        autoArt: (paths) => AutoArtService(
          root: paths.autoArtDirectory,
          client: () => client,
          credentials: MemoryCredentials(),
        ),
      );
      await addSampleAppsForWidgets(tester, harness);
      await _addSteamGame(tester, harness);
      await pumpHomeDeck(tester, harness);
      final peer = WindowsNativeBridge.onAutoArtPeer!;
      peer('toggle');
      await _flush(tester);
      expect(harness.controller.state.autoArtwork, isFalse);
      await _openSettings(tester, harness);
      await _focusRow(tester, kSettingsAutoArtToggleId);
      peer('toggle');
      await _framesInside(tester, kSettingsAutoArtToggleId, 'after peer On');
      await tester.runAsync(() => harness.controller.autoArt.idle);
      await _flush(tester);
      expect(_switchOn(tester), isTrue);
      _expectInside(tester, kSettingsAutoArtToggleId, 'after peer pass');
      expect(HomeScreen.autoArtRowPeerNames[0], 'Automatic artwork: On');
      await _focusRow(tester, kSettingsAutoArtRunId);
      peer('run');
      await _framesInside(tester, kSettingsAutoArtRunId, 'after peer run');
      await tester.runAsync(() => harness.controller.autoArt.idle);
      await _flush(tester);
      _expectInside(tester, kSettingsAutoArtRunId, 'after peer run settled');
      peer('bogus');
      await _flush(tester);
      expect(
        HomeScreen.autoArtRowPeerNames[1],
        'Download missing artwork now: Ready',
      );
      // Off again by peer: reading the cache stops at once.
      peer('toggle');
      await _flush(tester);
      expect(harness.controller.art.autoRoot, isNull);
      expect(find.byKey(const Key('settings-panel')), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      expect(WindowsNativeBridge.onAutoArtPeer, isNull);
      expect(HomeScreen.autoArtPeerStatus, isEmpty);
      expect(HomeScreen.autoArtRowPeerNames, ['', '']);
      expect(harness.adapter.launchCount, 0);
    });
  }
}
