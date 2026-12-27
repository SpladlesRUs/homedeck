import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/gamepad.dart';
import 'package:homedeck/core/models/app_platform.dart';
import 'package:homedeck/core/models/app_record.dart';
import 'package:homedeck/core/models/launch_target.dart';
import 'package:homedeck/core/models/tile_kind.dart';
import 'package:homedeck/core/retro_achievements.dart';
import 'package:homedeck/core/retro_service.dart';
import 'package:homedeck/platform/retro_credentials.dart';
import 'package:homedeck/platform/windows_native_bridge.dart';
import 'package:homedeck/ui/home_screen.dart';
import 'package:homedeck/ui/settings_stub.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../helpers/retro_fake.dart';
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
  harness.gamepad.emit(button);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

Future<void> _pumpMore(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump();
  }
}

/// Lets async work (fake transport, store) finish and the confirm debounce
/// (220 ms of wall time) pass before the next A.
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

Rect _settingsViewport(WidgetTester tester) => tester.getRect(
  find
      .descendant(
        of: find.byKey(const Key('settings-panel')),
        matching: find.byType(Scrollable),
      )
      .first,
);

/// The whole RetroAchievements section (heading, description, status,
/// message, button) is inside the Settings viewport.
void _expectInside(WidgetTester tester, String when) {
  final viewport = _settingsViewport(tester);
  final row = tester.getRect(find.byKey(const Key(kSettingsRetroRowId)));
  expect(
    row.top,
    greaterThanOrEqualTo(viewport.top - 0.5),
    reason: 'RetroAchievements row top inside the viewport $when',
  );
  expect(
    row.bottom,
    lessThanOrEqualTo(viewport.bottom + 0.5),
    reason: 'RetroAchievements row bottom inside the viewport $when',
  );
}

String _buttonLabel(WidgetTester tester) => tester
    .widget<Text>(
      find.descendant(
        of: find.byKey(const Key(kSettingsRetroButtonId)),
        matching: find.byType(Text),
      ),
    )
    .data!;

String _status(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const Key('settings-retro-status'))).data!;

void _typeRunner(String text) {
  for (final ch in text.split('')) {
    WindowsNativeBridge.onSearchChar!(ch);
  }
}

/// Every label / value / hint in the semantics tree.
List<String> _semanticsText(WidgetTester tester) {
  final out = <String>[];
  void visit(SemanticsNode node) {
    final data = node.getSemanticsData();
    out
      ..add(data.label)
      ..add(data.value)
      ..add(data.hint)
      ..add(data.identifier);
    node.visitChildren((child) {
      visit(child);
      return true;
    });
  }

  final root =
      tester.binding.rootPipelineOwner.semanticsOwner?.rootSemanticsNode;
  if (root != null) {
    visit(root);
  }
  return out;
}

class _Rig {
  _Rig(this.store, this.transport);
  final MemoryRetroCredentialStore store;
  final FakeRetroTransport transport;
}

_Rig _install({RetroCredentials? saved, FakeRetroTransport? transport}) {
  final rig = _Rig(
    MemoryRetroCredentialStore(saved),
    transport ?? FakeRetroTransport(),
  );
  final previous = RetroService.create;
  RetroService.create = () => RetroService(
    store: rig.store,
    client: RetroClient(transport: rig.transport),
  );
  addTearDown(() => RetroService.create = previous);
  return rig;
}

Future<AppRecord> _addRom(WidgetTester tester, Harness harness) async {
  final path = p.join(harness.directory.path, 'Synthetic Quest.gb');
  final app = await tester.runAsync(() async {
    await File(path).writeAsBytes(fakeRomBytes());
    return harness.controller.addRecord(
      displayName: 'Synthetic Quest',
      kind: TileKind.emulated,
      target: LaunchTarget(
        platform: AppPlatform.windows,
        kind: LaunchTargetKind.windowsEmulated,
        value: '',
        romPath: path,
        argsTemplate: '{rom}',
      ),
      pinToHome: true,
      homeSlot: 3,
    );
  });
  return app!;
}

Future<void> _signInThroughSheet(
  WidgetTester tester,
  Harness harness,
  String when,
) async {
  await _press(tester, harness, GamepadButton.a);
  await _pumpMore(tester);
  expect(find.byKey(const Key('retro-signin-sheet')), findsOneWidget);
  expect(_focusOn(kSettingsRetroButtonId), isTrue);
  _expectInside(tester, 'with the sheet open $when');
  expect(
    HomeScreen.retroRowPeerNames.first,
    'Submit RetroAchievements sign-in',
  );
  _typeRunner(kFakeRetroUser);
  await _pumpMore(tester);
  // Next (peer) from the user name with no key: moves to the key field.
  WindowsNativeBridge.onRetroPeer!('signin');
  await _pumpMore(tester);
  expect(HomeScreen.retroPeerStatus, contains('field=key'));
  _typeRunner(kFakeRetroKey);
  await _pumpMore(tester);
  expect(
    HomeScreen.retroPeerStatus,
    contains('key_len=${kFakeRetroKey.length}'),
  );
  WindowsNativeBridge.onRetroPeer!('signin');
  await _flush(tester);
}

Future<void> _containmentFlow(
  WidgetTester tester, {
  required Size size,
  required double dpr,
}) async {
  _setView(tester, size: size, dpr: dpr);
  final rig = _install();
  final harness = await createHarnessForWidgets(tester);
  await addSampleAppsForWidgets(tester, harness);
  await pumpHomeDeck(tester, harness);
  await _openSettings(tester, harness);
  await _focusRow(tester, kSettingsRetroButtonId);
  final when = '(${size.width.round()}x${size.height.round()} @$dpr)';
  _expectInside(tester, 'when focused $when');
  expect(_buttonLabel(tester), 'Sign in');
  expect(_status(tester), 'Not signed in');

  await _signInThroughSheet(tester, harness, when);
  expect(find.byKey(const Key('retro-signin-sheet')), findsNothing);
  expect(_status(tester), 'Signed in as $kFakeRetroUser');
  expect(_buttonLabel(tester), 'Sign out');
  expect(_focusOn(kSettingsRetroButtonId), isTrue);
  expect(rig.store.value?.apiKey, kFakeRetroKey);
  _expectInside(tester, 'after sign-in $when');

  await _press(tester, harness, GamepadButton.a);
  await _flush(tester);
  expect(_buttonLabel(tester), 'Press again to sign out');
  expect(
    HomeScreen.retroRowPeerNames.last,
    'Confirm sign out of RetroAchievements',
  );
  _expectInside(tester, 'armed $when');

  // Moving away disarms; coming back shows the row in full again.
  await sendArrow(tester, LogicalKeyboardKey.arrowDown);
  await _pumpMore(tester);
  await sendArrow(tester, LogicalKeyboardKey.arrowUp);
  await _pumpMore(tester);
  expect(_focusOn(kSettingsRetroButtonId), isTrue);
  expect(_buttonLabel(tester), 'Sign out');
  _expectInside(tester, 'after disarm $when');

  await _press(tester, harness, GamepadButton.a);
  await _flush(tester);
  await _press(tester, harness, GamepadButton.a);
  await _flush(tester);
  expect(_status(tester), 'Not signed in');
  expect(_buttonLabel(tester), 'Sign in');
  expect(rig.store.value, isNull);
  expect(find.byKey(const Key('settings-retro-message')), findsOneWidget);
  expect(_focusOn(kSettingsRetroButtonId), isTrue);
  _expectInside(tester, 'after sign-out $when');

  // Open and cancel the sheet: the row stays in full, nothing saved.
  await _press(tester, harness, GamepadButton.a);
  await _pumpMore(tester);
  _typeRunner('abc');
  await _press(tester, harness, GamepadButton.b);
  await _flush(tester);
  expect(find.byKey(const Key('retro-signin-sheet')), findsNothing);
  expect(find.byKey(const Key('settings-panel')), findsOneWidget);
  expect(_focusOn(kSettingsRetroButtonId), isTrue);
  _expectInside(tester, 'after cancel $when');
  expect(rig.store.writes, 1);
  expect(harness.adapter.launchCount, 0);
}

void main() {
  testWidgets('signed out: the row says optional / network, Sign in only; '
      'peers only while Settings is open; retro-state never names anyone', (
    tester,
  ) async {
    _setView(tester);
    final rig = _install();
    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness);
    await pumpHomeDeck(tester, harness);
    expect(HomeScreen.retroPeerStatus, startsWith('signed_in=no '));
    expect(HomeScreen.retroPeerStatus, contains('requests=0'));
    expect(HomeScreen.retroRowPeerNames, ['', '']);
    await _openSettings(tester, harness);
    expect(find.byKey(const Key('settings-retro-heading')), findsOneWidget);
    expect(find.text(kRetroSettingsHint), findsOneWidget);
    expect(kRetroSettingsHint, contains('Optional'));
    expect(kRetroSettingsHint, contains('network'));
    expect(_buttonLabel(tester), 'Sign in');
    expect(HomeScreen.retroRowPeerNames, ['Sign in to RetroAchievements', '']);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await _pumpMore(tester);
    expect(HomeScreen.retroRowPeerNames, ['', '']);
    expect(rig.transport.requests, isEmpty);
    final json = harness.controller.state.toJson().toString();
    expect(json.toLowerCase(), isNot(contains('retro')));
  });

  testWidgets('1280x800 @1: the RetroAchievements row stays fully inside the '
      'Settings viewport through sign-in, arm, disarm, sign-out, cancel', (
    tester,
  ) async {
    await _containmentFlow(tester, size: const Size(1280, 800), dpr: 1);
  });

  testWidgets('960x600 @1.5: the RetroAchievements row stays fully inside '
      'the Settings viewport through sign-in, arm, disarm, sign-out, cancel', (
    tester,
  ) async {
    await _containmentFlow(tester, size: const Size(960, 600), dpr: 1.5);
  });

  testWidgets('960x600 @1.5: the sign-in sheet fits; D-pad walks its keys '
      'and A types; Settings focus does not move', (tester) async {
    _setView(tester, size: const Size(960, 600), dpr: 1.5);
    _install();
    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness);
    await pumpHomeDeck(tester, harness);
    await _openSettings(tester, harness);
    await _focusRow(tester, kSettingsRetroButtonId);
    await _press(tester, harness, GamepadButton.a);
    await _flush(tester);
    final sheet = tester.getRect(find.byKey(const Key('retro-signin-sheet')));
    final screen = Offset.zero & tester.view.physicalSize / 1.5;
    expect(screen.contains(sheet.topLeft), isTrue);
    expect(sheet.bottom, lessThanOrEqualTo(screen.bottom + 0.5));
    expect(sheet.right, lessThanOrEqualTo(screen.right + 0.5));
    for (final key in ['retro-signin-key-done', 'retro-signin-key-shift']) {
      final rect = tester.getRect(find.byKey(Key(key)));
      expect(
        sheet.contains(rect.topLeft) && sheet.contains(rect.bottomRight),
        isTrue,
        reason: '$key inside the sheet',
      );
    }
    // Selection starts on q (row 1); right, then A types w.
    await sendArrow(tester, LogicalKeyboardKey.arrowRight);
    await _pumpMore(tester);
    expect(HomeScreen.retroPeerStatus, contains('kb=1,1'));
    expect(_focusOn(kSettingsRetroButtonId), isTrue);
    await _press(tester, harness, GamepadButton.a);
    await _flush(tester);
    expect(HomeScreen.retroPeerStatus, contains('user_len=1'));
    expect(find.byKey(const Key('settings-panel')), findsOneWidget);
    expect(harness.adapter.launchCount, 0);
  });

  testWidgets('Ally #129 RA3: the Next peer Invoke keeps focus on the '
      'RetroAchievements button like the open Invoke, and the key types', (
    tester,
  ) async {
    _setView(tester);
    _install();
    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness);
    await pumpHomeDeck(tester, harness);
    await _openSettings(tester, harness);
    await _focusRow(tester, kSettingsRetroButtonId);
    WindowsNativeBridge.onRetroPeer!('signin');
    await _pumpMore(tester);
    expect(HomeScreen.retroPeerStatus, contains('sheet=open'));
    expect(_focusOn(kSettingsRetroButtonId), isTrue, reason: 'after open');
    _typeRunner(kFakeRetroUser);
    await _pumpMore(tester);
    WindowsNativeBridge.onRetroPeer!('signin');
    await _flush(tester);
    expect(HomeScreen.retroPeerStatus, contains('field=key'));
    expect(HomeScreen.retroPeerStatus, contains('user_len=10'));
    expect(_focusOn(kSettingsRetroButtonId), isTrue, reason: 'after Next');
    // Hardware keys reach the key field (hosts without the runner hook).
    for (final key in [LogicalKeyboardKey.keyA, LogicalKeyboardKey.digit1]) {
      await tester.sendKeyEvent(key);
    }
    await _pumpMore(tester);
    expect(HomeScreen.retroPeerStatus, contains('key_len=2'));
    expect(find.byKey(const Key('settings-panel')), findsOneWidget);
    expect(harness.adapter.launchCount, 0);
  });

  testWidgets('a refused key keeps the sheet with the reason; nothing is '
      'saved and the key draft is cleared', (tester) async {
    _setView(tester);
    final rig = _install(
      transport: FakeRetroTransport(
        answers: {'API_GetUserProfile': const FakeAnswer.status(401)},
      ),
    );
    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness);
    await pumpHomeDeck(tester, harness);
    await _openSettings(tester, harness);
    await _focusRow(tester, kSettingsRetroButtonId);
    await _signInThroughSheet(tester, harness, '(bad key)');
    expect(find.byKey(const Key('retro-signin-sheet')), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('retro-signin-message'))).data,
      RetroFailure(RetroFailureKind.badKey).message,
    );
    expect(HomeScreen.retroPeerStatus, contains('key_len=0'));
    expect(HomeScreen.retroPeerStatus, contains('last=bad_key'));
    expect(rig.store.value, isNull);
    expect(_status(tester), 'Not signed in');
  });

  testWidgets('offline / rate limited / timeout at sign-in: the reason shows, '
      'Settings stays responsive', (tester) async {
    _setView(tester);
    final rig = _install(
      transport: FakeRetroTransport(
        answers: {'API_GetUserProfile': const FakeAnswer.offline()},
      ),
    );
    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness);
    await pumpHomeDeck(tester, harness);
    await _openSettings(tester, harness);
    await _focusRow(tester, kSettingsRetroButtonId);
    await _signInThroughSheet(tester, harness, '(offline)');
    expect(
      tester.widget<Text>(find.byKey(const Key('retro-signin-message'))).data,
      RetroFailure(RetroFailureKind.offline).message,
    );
    rig.transport.answers['API_GetUserProfile'] = const FakeAnswer.status(429);
    _typeRunner(kFakeRetroKey);
    WindowsNativeBridge.onRetroPeer!('signin');
    await _flush(tester);
    expect(
      tester.widget<Text>(find.byKey(const Key('retro-signin-message'))).data,
      RetroFailure(RetroFailureKind.rateLimited).message,
    );
    // B still closes the sheet, then Settings.
    await _press(tester, harness, GamepadButton.b);
    await _flush(tester);
    expect(find.byKey(const Key('retro-signin-sheet')), findsNothing);
    await _press(tester, harness, GamepadButton.b);
    await _flush(tester);
    expect(find.byKey(const Key('settings-panel')), findsNothing);
    expect(rig.store.value, isNull);
  });

  testWidgets('no UIA / semantics Name carries the user name or key', (
    tester,
  ) async {
    _setView(tester);
    final handle = tester.ensureSemantics();
    _install(saved: fakeCredentials);
    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness);
    await pumpHomeDeck(tester, harness);
    await _openSettings(tester, harness);
    await _focusRow(tester, kSettingsRetroButtonId);
    await _pumpMore(tester);
    expect(_status(tester), 'Signed in as $kFakeRetroUser');
    for (final text in [
      ..._semanticsText(tester),
      HomeScreen.retroPeerStatus,
      ...HomeScreen.retroRowPeerNames,
    ]) {
      expect(text, isNot(contains(kFakeRetroUser)), reason: text);
      expect(text, isNot(contains(kFakeRetroKey)), reason: text);
    }
    expect(HomeScreen.retroPeerStatus, contains('signed_in=yes'));
    expect(HomeScreen.retroRowPeerNames, ['', 'Sign out of RetroAchievements']);
    // Sign out, open the sheet and type: still nothing in semantics.
    await _press(tester, harness, GamepadButton.a);
    await _flush(tester);
    await _press(tester, harness, GamepadButton.a);
    await _flush(tester);
    await _press(tester, harness, GamepadButton.a);
    await _pumpMore(tester);
    _typeRunner(kFakeRetroUser);
    WindowsNativeBridge.onRetroPeer!('signin');
    _typeRunner(kFakeRetroKey);
    await _pumpMore(tester);
    expect(find.byKey(const Key('retro-signin-sheet')), findsOneWidget);
    for (final text in [
      ..._semanticsText(tester),
      HomeScreen.retroPeerStatus,
      ...HomeScreen.retroRowPeerNames,
    ]) {
      expect(text, isNot(contains(kFakeRetroUser)), reason: text);
      expect(text, isNot(contains(kFakeRetroKey)), reason: text);
    }
    handle.dispose();
  });

  testWidgets('signed out: Trophies and a ROM game detail make zero requests '
      'and look exactly as before', (tester) async {
    _setView(tester);
    final rig = _install();
    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness);
    final rom = await _addRom(tester, harness);
    await pumpHomeDeck(tester, harness);
    // A pointer tap focuses and launches the tile (as in
    // game_detail_test); count launches from here on.
    await tester.tap(find.byKey(ValueKey('tile-${rom.id}')));
    await tester.pump();
    final launches = harness.adapter.launchCount;
    await tester.sendKeyEvent(LogicalKeyboardKey.minus);
    await _flush(tester);
    expect(find.byKey(const Key('game-detail-page')), findsOneWidget);
    expect(find.byKey(const Key('game-detail-retro')), findsNothing);
    await _press(tester, harness, GamepadButton.b);
    await _flush(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await _flush(tester);
    expect(find.text('Steam games'), findsNothing);
    expect(find.text('No achievements yet'), findsOneWidget);
    expect(rig.transport.requests, isEmpty);
    expect(HomeScreen.retroPeerStatus, contains('requests=0'));
    expect(harness.adapter.launchCount, launches);
  });

  testWidgets('signed in: the ROM game shows RetroAchievements progress on '
      'its detail page and the Trophies tab', (tester) async {
    _setView(tester);
    final rig = _install(saved: fakeCredentials);
    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness);
    final rom = await _addRom(tester, harness);
    await pumpHomeDeck(tester, harness);
    // A pointer tap focuses and launches the tile (as in
    // game_detail_test); count launches from here on.
    await tester.tap(find.byKey(ValueKey('tile-${rom.id}')));
    await tester.pump();
    final launches = harness.adapter.launchCount;
    await tester.sendKeyEvent(LogicalKeyboardKey.minus);
    await _flush(tester);
    await _flush(tester);
    expect(
      tester
          .widget<Text>(
            find.descendant(
              of: find.byKey(const Key('game-detail-retro')),
              matching: find.text('12 / 40 unlocked  ·  30%'),
            ),
          )
          .data,
      isNotNull,
    );
    await _press(tester, harness, GamepadButton.b);
    await _flush(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await _flush(tester);
    expect(
      find.byKey(const Key('achievements-game-ra:$kFakeRetroGameId')),
      findsOneWidget,
    );
    expect(find.text('Games'), findsOneWidget);
    expect(find.text('First Synthetic Step'), findsOneWidget);
    expect(HomeScreen.achievementsPeerStatus, contains('games=1'));
    // Cached: the detail page and the tab together asked 3 times.
    expect(rig.transport.requests, hasLength(3));
    expect(harness.adapter.launchCount, launches);
  });
}
