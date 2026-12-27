import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/display_toggles.dart';
import 'package:homedeck/core/gamepad.dart';
import 'package:homedeck/core/models/home_deck_state.dart';
import 'package:homedeck/platform/windows_native_bridge.dart';
import 'package:homedeck/ui/home_screen.dart';
import 'package:homedeck/ui/settings_stub.dart';
import 'package:material_ui/material_ui.dart';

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

/// Lets the async preference write behind a setting finish, and the
/// confirm debounce (220 ms of wall time) pass before the next A.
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

/// True when primary focus sits inside the widget keyed [id].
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
  for (var i = 0; i < 60 && !_focusOn(id); i++) {
    await sendArrow(tester, LogicalKeyboardKey.arrowDown);
  }
  expect(_focusOn(id), isTrue, reason: 'D-pad reaches $id');
}

bool _switchOn(WidgetTester tester, String id) => tester
    .widget<SwitchListTile>(
      find.descendant(
        of: find.byKey(Key(id)),
        matching: find.byType(SwitchListTile),
      ),
    )
    .value;

Rect _settingsViewport(WidgetTester tester) => tester.getRect(
  find
      .descendant(
        of: find.byKey(const Key('settings-panel')),
        matching: find.byType(Scrollable),
      )
      .first,
);

void _expectInside(WidgetTester tester, String id, String when) {
  final viewport = _settingsViewport(tester);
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

/// Whether the status readout part keyed [key] is shown (it is always laid
/// out; hidden means its [Visibility] is off).
bool _statusShown(WidgetTester tester, String key) => tester
    .widget<Visibility>(
      find
          .ancestor(of: find.byKey(Key(key)), matching: find.byType(Visibility))
          .first,
    )
    .visible;

/// Every chrome and content element that must not move or resize when the
/// status readout or the button hints are hidden.
const _fixed = <String>[
  'title-pill',
  'friends-open-hit',
  'notifications-open-hit',
  'home-edit-button',
  'status-pill',
  'dock-search',
  'tab-home',
  'tab-allApps',
];

Map<String, Rect> _rects(WidgetTester tester, Iterable<Key> keys) => {
  for (final key in keys)
    if (find.byKey(key).evaluate().isNotEmpty)
      '$key': tester.getRect(find.byKey(key).first),
};

Iterable<Key> _fixedKeys() => [
  for (final key in _fixed) Key(key),
  for (var i = 1; i <= 3; i++) ValueKey('tile-app-$i'),
];

void main() {
  testWidgets('the Display rows show both on by default; their peers only '
      'while Settings is open', (tester) async {
    _setView(tester);
    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness);
    await pumpHomeDeck(tester, harness);

    expect(HomeScreen.displayPeerStatus, 'hints=on status=on');
    expect(HomeScreen.displayRowPeerNames, ['', '']);
    expect(find.byKey(const Key('hint-back')), findsOneWidget);
    expect(find.byKey(const Key('hint-select')), findsOneWidget);
    expect(_statusShown(tester, 'status-time'), isTrue);
    expect(_statusShown(tester, 'battery-percent'), isTrue);
    expect(find.byKey(const Key('status-bell-chip')), findsNothing);
    await _openSettings(tester, harness);
    expect(find.byKey(const Key('settings-display-heading')), findsOneWidget);
    expect(_switchOn(tester, kSettingsButtonHintsId), isTrue);
    expect(_switchOn(tester, kSettingsSystemStatusId), isTrue);
    expect(find.text(kButtonHintsHint), findsOneWidget);
    expect(find.text(kSystemStatusHint), findsOneWidget);
    expect(HomeScreen.displayRowPeerNames, [
      'Button hints: On',
      'System status: On',
    ]);
    await _closeSettings(tester);
    expect(HomeScreen.displayRowPeerNames, ['', '']);
    final json = harness.controller.state.toJson();
    expect(json.containsKey('showButtonHints'), isFalse);
    expect(json.containsKey('showSystemStatus'), isFalse);
    expect(harness.adapter.launchCount, 0);
  });

  testWidgets('D-pad + A toggle both rows; focus stays on the row, Settings '
      'stays, nothing launches, values are saved and applied', (tester) async {
    _setView(tester);
    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness);
    await pumpHomeDeck(tester, harness);
    await _openSettings(tester, harness);
    await _focusRow(tester, kSettingsButtonHintsId);
    await _press(tester, harness, GamepadButton.a);
    await _flush(tester);
    expect(_switchOn(tester, kSettingsButtonHintsId), isFalse);
    expect(_focusOn(kSettingsButtonHintsId), isTrue);
    await _focusRow(tester, kSettingsSystemStatusId);
    await _press(tester, harness, GamepadButton.a);
    await _flush(tester);
    expect(_switchOn(tester, kSettingsSystemStatusId), isFalse);
    expect(_focusOn(kSettingsSystemStatusId), isTrue);
    expect(find.byKey(const Key('settings-panel')), findsOneWidget);
    expect(HomeScreen.displayRowPeerNames, [
      'Button hints: Off',
      'System status: Off',
    ]);
    expect(HomeScreen.displayPeerStatus, 'hints=off status=off');
    await _closeSettings(tester);
    expect(find.byKey(const Key('hint-back')), findsNothing);
    expect(find.byKey(const Key('hint-select')), findsNothing);
    expect(find.byKey(const Key('details-open-hit')), findsNothing);
    expect(_statusShown(tester, 'status-time'), isFalse);
    expect(_statusShown(tester, 'status-date'), isFalse);
    expect(_statusShown(tester, 'battery-percent'), isFalse);
    // The bell is a control, not status: it stays and still opens.
    expect(find.byKey(const Key('notifications-open-hit')), findsOneWidget);
    expect(find.byKey(const Key('status-bell-chip')), findsOneWidget);
    expect(find.bySemanticsLabel('Open notifications'), findsOneWidget);
    // Saved: a restart reads the same values back.
    final saved = HomeDeckState.fromJson(harness.controller.state.toJson());
    expect(saved.showButtonHints, isFalse);
    expect(saved.showSystemStatus, isFalse);
    // Back on.
    await _openSettings(tester, harness);
    await _focusRow(tester, kSettingsButtonHintsId);
    await _press(tester, harness, GamepadButton.a);
    await _flush(tester);
    await _focusRow(tester, kSettingsSystemStatusId);
    await _press(tester, harness, GamepadButton.a);
    await _flush(tester);
    await _closeSettings(tester);
    expect(find.byKey(const Key('hint-back')), findsOneWidget);
    expect(_statusShown(tester, 'status-time'), isTrue);
    final json = harness.controller.state.toJson();
    expect(json.containsKey('showButtonHints'), isFalse);
    expect(json.containsKey('showSystemStatus'), isFalse);
    expect(harness.adapter.launchCount, 0);
  });

  testWidgets('a hidden status is not painted, hit or read out', (
    tester,
  ) async {
    _setView(tester);
    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness);
    await tester.runAsync(() => harness.controller.setShowSystemStatus(false));
    await pumpHomeDeck(tester, harness);
    final handle = tester.ensureSemantics();
    expect(find.bySemanticsLabel('100%'), findsNothing);
    expect(find.text('100%').hitTestable(), findsNothing);
    expect(find.byKey(const Key('status-time')).hitTestable(), findsNothing);
    handle.dispose();
    expect(harness.adapter.launchCount, 0);
  });

  testWidgets('display-geometry reports the chrome boxes; hiding drops only '
      'the hint boxes', (tester) async {
    _setView(tester);
    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness);
    await pumpHomeDeck(tester, harness);
    await tester.pump(const Duration(seconds: 1));
    await _pumpMore(tester);
    Map<String, String> geo() => {
      for (final part in HomeScreen.displayGeometryStatus.split(' '))
        part.split('=')[0]: part.split('=')[1],
    };
    final before = geo();
    expect(before.keys, kDisplayGeometryKeys.keys.toList());
    for (final name in ['bell', 'title', 'profile', 'back', 'select']) {
      expect(before[name], isNot('none'), reason: name);
    }
    final bell = tester.getRect(
      find.byKey(const Key('notifications-open-hit')),
    );
    expect(
      before['bell'],
      '${bell.left.round()},${bell.top.round()},'
      '${bell.width.round()},${bell.height.round()}',
    );
    await tester.runAsync(() async {
      await harness.controller.setShowButtonHints(false);
      await harness.controller.setShowSystemStatus(false);
    });
    await _pumpMore(tester);
    await tester.pump(const Duration(seconds: 1));
    await _pumpMore(tester);
    final after = geo();
    for (final name in kDisplayGeometryKeys.keys) {
      expect(
        after[name],
        name == 'back' || name == 'select' ? 'none' : before[name],
        reason: name,
      );
    }
    expect(harness.adapter.launchCount, 0);
  });

  testWidgets('the row peers toggle only while Settings is open, and detach '
      'on dispose', (tester) async {
    _setView(tester);
    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness);
    await pumpHomeDeck(tester, harness);
    final peer = WindowsNativeBridge.onDisplayPeer!;
    peer('hints');
    await _flush(tester);
    expect(harness.controller.state.showButtonHints, isTrue);
    await _openSettings(tester, harness);
    peer('hints');
    await _flush(tester);
    peer('status');
    await _flush(tester);
    peer('bogus');
    await _flush(tester);
    expect(_switchOn(tester, kSettingsButtonHintsId), isFalse);
    expect(_switchOn(tester, kSettingsSystemStatusId), isFalse);
    expect(HomeScreen.displayRowPeerNames, [
      'Button hints: Off',
      'System status: Off',
    ]);
    expect(find.byKey(const Key('settings-panel')), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(WindowsNativeBridge.onDisplayPeer, isNull);
    expect(HomeScreen.displayPeerStatus, isEmpty);
    expect(HomeScreen.displayRowPeerNames, ['', '']);
    expect(harness.adapter.launchCount, 0);
  });

  // The whole focused row stays inside the Settings viewport after every
  // value change, by D-pad + Enter and by the native peers, on every frame;
  // the row height never changes (the description is the same for both
  // values).
  for (final (size, dpr) in [
    (const Size(1280, 800), 1.0),
    (const Size(1440, 900), 1.5),
  ]) {
    final label =
        '${size.width ~/ dpr}x${size.height ~/ dpr} @ ${(dpr * 96).round()} DPI';
    for (final route in ['keys', 'peers']) {
      testWidgets('each Display row stays fully inside the Settings viewport '
          'through every value ($route, $label)', (tester) async {
        _setView(tester, size: size, dpr: dpr);
        final harness = await createHarnessForWidgets(tester);
        await addSampleAppsForWidgets(tester, harness);
        await pumpHomeDeck(tester, harness);
        await _openSettings(tester, harness);
        const rows = {
          kSettingsButtonHintsId: 'hints',
          kSettingsSystemStatusId: 'status',
        };
        for (final MapEntry(key: id, value: peer) in rows.entries) {
          await _focusRow(tester, id);
          _expectInside(tester, id, 'when focused');
          final height = tester.getSize(find.byKey(Key(id))).height;
          for (var i = 0; i < 4; i++) {
            if (route == 'keys') {
              await tester.sendKeyEvent(LogicalKeyboardKey.enter);
            } else {
              WindowsNativeBridge.onDisplayPeer!(peer);
            }
            for (var frame = 0; frame < 4; frame++) {
              await tester.pump();
              _expectInside(tester, id, 'after change ${i + 1}, frame $frame');
            }
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 260)),
            );
            for (var frame = 0; frame < 4; frame++) {
              await tester.pump();
              _expectInside(
                tester,
                id,
                'after change ${i + 1} settled, frame $frame',
              );
            }
            expect(
              tester.getSize(find.byKey(Key(id))).height,
              height,
              reason: '$id height after change ${i + 1}',
            );
            expect(_focusOn(id), isTrue, reason: 'focus stays on $id');
          }
        }
        // Four toggles each: back to the defaults.
        expect(harness.controller.state.showButtonHints, isTrue);
        expect(harness.controller.state.showSystemStatus, isTrue);
        expect(find.byKey(const Key('settings-panel')), findsOneWidget);
        expect(tester.takeException(), isNull);
        expect(harness.adapter.launchCount, 0);
      });
    }
  }

  // Hiding the status readout or the hints never moves, resizes or clips
  // anything else in the top bar, the grid or the bottom band: Home and
  // Library, at both Ally sizes, and at 150 % text (the reflowed top bar).
  for (final (size, dpr, textScale) in [
    (const Size(1280, 800), 1.0, 1.0),
    (const Size(1440, 900), 1.5, 1.0),
    (const Size(1440, 900), 1.5, 1.5),
    (const Size(900, 600), 1.0, 1.0),
  ]) {
    final label =
        '${size.width ~/ dpr}x${size.height ~/ dpr} @ ${(dpr * 96).round()} '
        'DPI, text ${(textScale * 100).round()} %';
    testWidgets('hiding status / hints moves nothing else ($label)', (
      tester,
    ) async {
      _setView(tester, size: size, dpr: dpr);
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final harness = await createHarnessForWidgets(tester);
      await addSampleAppsForWidgets(tester, harness);
      await pumpHomeDeck(tester, harness);
      await _pumpMore(tester);
      await tester.pump(const Duration(seconds: 1));
      final screen = Offset.zero & tester.view.physicalSize / dpr;

      for (final tab in ['home', 'library']) {
        if (tab == 'library') {
          await tester.tap(find.byKey(const Key('tab-allApps')));
          await tester.pump();
          await tester.pump(const Duration(seconds: 1));
        }
        final keys = [
          ..._fixedKeys(),
          const Key('library-folders'),
          const Key('folder-native'),
        ];
        final before = _rects(tester, keys);
        expect(before.keys, contains("[<'notifications-open-hit'>]"));
        expect(before.keys, contains("[<'tab-home'>]"));
        final hintsBefore = _rects(tester, const [
          Key('hint-back'),
          Key('hint-select'),
        ]);
        expect(hintsBefore, hasLength(2));
        for (final (hints, status) in [
          (true, false),
          (false, true),
          (false, false),
          (true, true),
        ]) {
          await tester.runAsync(() async {
            await harness.controller.setShowButtonHints(hints);
            await harness.controller.setShowSystemStatus(status);
          });
          await _pumpMore(tester);
          await tester.pump(const Duration(milliseconds: 300));
          final when = '$tab hints=$hints status=$status';
          expect(_rects(tester, keys), before, reason: when);
          expect(
            find.byKey(const Key('hint-back')),
            hints ? findsOneWidget : findsNothing,
            reason: when,
          );
          if (hints) {
            expect(
              _rects(tester, const [Key('hint-back'), Key('hint-select')]),
              hintsBefore,
              reason: when,
            );
          }
          expect(_statusShown(tester, 'status-time'), status, reason: when);
          // Nothing in the chrome is pushed off screen (clipped).
          for (final entry in _rects(tester, [
            for (final key in _fixed) Key(key),
          ]).entries) {
            expect(
              screen.contains(entry.value.topLeft) &&
                  screen.contains(
                    entry.value.bottomRight - const Offset(0.01, 0.01),
                  ),
              isTrue,
              reason: '${entry.key} on screen ($when)',
            );
          }
          if (!status) {
            // The chip behind the bell sits inside the status pill and
            // around the bell.
            final chip = tester.getRect(
              find.byKey(const Key('status-bell-chip')),
            );
            final pill = tester.getRect(find.byKey(const Key('status-pill')));
            final bell = tester.getRect(
              find.byKey(const Key('notifications-open-hit')),
            );
            expect(pill.contains(chip.center), isTrue, reason: when);
            expect(chip.left, closeTo(pill.left, 0.5), reason: when);
            expect(chip.left, lessThanOrEqualTo(bell.left), reason: when);
            expect(chip.right, greaterThanOrEqualTo(bell.right), reason: when);
          }
        }
      }
      expect(tester.takeException(), isNull);
      expect(harness.adapter.launchCount, 0);
    });
  }
}
