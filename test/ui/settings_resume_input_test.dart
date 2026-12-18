import 'dart:convert';
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/recents.dart';
import 'package:homedeck/platform/windows_native_bridge.dart';
import 'package:homedeck/ui/home_screen.dart';
import 'package:homedeck/ui/intents.dart';
import 'package:homedeck/ui/settings_stub.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_harness.dart';

class _Recents extends RecentsStore {
  _Recents(String path) : super(path: path);
  int clears = 0;
  @override
  void clear() {
    clears++;
    super.clear();
  }
}

class _Shortcut extends Intent {
  const _Shortcut();
}

class _Rig {
  _Rig(this.t, this.h, this.store);
  final WidgetTester t;
  final Harness h;
  final _Recents store;
  DateTime now = DateTime(2026);
  String? mirror;

  Future<void> frames() async {
    await t.pump();
    await t.pump();
    await t.pump();
  }

  Future<void> key(LogicalKeyboardKey key) async {
    now = now.add(const Duration(seconds: 1));
    await t.sendKeyEvent(key);
  }

  void action(Intent intent) {
    final actions = t.widget<Actions>(
      find.byWidgetPredicate(
        (w) =>
            w is Actions &&
            w.actions.containsKey(intent.runtimeType) &&
            w.actions.containsKey(OpenSettingsIntent),
      ),
    );
    const ActionDispatcher().invokeAction(
      actions.actions[intent.runtimeType]!,
      intent,
    );
  }

  void open() => action(const OpenSettingsIntent());

  Future<void> down(bool native) async {
    now = now.add(const Duration(seconds: 1));
    if (native) {
      await WindowsNativeBridge.onNudge!('down');
    } else {
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    }
  }

  Future<void> confirm(String input) async {
    now = now.add(const Duration(seconds: 1));
    if (input == 'native') {
      await WindowsNativeBridge.onConfirmFocused!();
    } else {
      await t.sendKeyEvent(
        input == 'numpad'
            ? LogicalKeyboardKey.numpadEnter
            : LogicalKeyboardKey.enter,
        platform: input == 'numpad' ? 'linux' : null,
      );
    }
  }

  Future<void> persisted(int count) async {
    await frames();
    final data =
        jsonDecode(File(h.paths.recentsFile).readAsStringSync()) as Map;
    final restart = RecentsStore(path: h.paths.recentsFile)..active = true;
    await frames();
    final restartedCount = restart.entries.length;
    expect(restart.loaded, isTrue);
    restart.dispose();
    expect(
      data['entries'],
      hasLength(count),
      reason: 'Independent restart read $restartedCount entries',
    );
    expect(restartedCount, count);
    expect(h.adapter.launchCount, 1);
  }
}

Future<_Rig> _start(WidgetTester t) async {
  debugDefaultTargetPlatformOverride = TargetPlatform.windows;
  FocusManager.instance.listenToApplicationLifecycleChangesIfSupported();
  t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  addTearDown(() {
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    debugDefaultTargetPlatformOverride = null;
  });
  t.view.physicalSize = const Size(1280, 800);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  late _Recents store;
  final h = await createHarnessForWidgets(
    t,
    recents: (p) => store = _Recents(p.recentsFile),
  );
  final r = _Rig(t, h, store);
  HomeScreen.confirmationClock = () => r.now;
  WindowsNativeBridge.focusedLaunchObserver = (s) => r.mirror = s;
  addTearDown(() {
    HomeScreen.confirmationClock = DateTime.now;
    WindowsNativeBridge.focusedLaunchObserver = null;
  });
  await addSampleAppsForWidgets(t, h, count: 2);
  await pumpHomeDeck(t, h);
  await t.tap(find.byKey(const Key('tab-allApps')));
  await t.pump();
  await t.tap(find.byKey(const Key('folder-native')));
  await r.frames();
  await r.confirm('keyboard'); // The real UI launch path, fake adapter only.
  await r.frames();
  await t.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 30)),
  );
  await r.frames();
  expect(h.adapter.launchCount, 1);
  expect(store.entries.single.id, 'app-1');
  h.windowMode.emitFocus(false);
  t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
  store.endSession();
  await r.frames();
  expect(store.entries.single.endedAt, isNotNull);
  await h.music.unduck();
  await h.windowMode.apply(false, false);
  h.windowMode.emitFocus(true);
  t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  await r.frames();
  r.now = r.now.add(const Duration(seconds: 5));
  expect(focusOn(t, const ValueKey('tile-app-1')), isTrue);
  await r.persisted(1);
  return r;
}

void main() {
  for (final change in [
    'none',
    'resumed',
    'resumed-inactive',
    'hidden-inactive',
  ]) {
    testWidgets('foreground proof lifecycle interval: $change', (t) async {
      final r = await _start(t);
      final first = Completer<bool?>();
      var checks = 0;
      final original = HomeScreen.isForeground;
      HomeScreen.isForeground = () =>
          ++checks == 1 ? first.future : Future<bool?>.value(true);
      addTearDown(() => HomeScreen.isForeground = original);
      r.open();
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await r.down(true);
      await r.confirm('native');
      await r.frames();
      expect(checks, 1);
      if (change == 'resumed' || change == 'resumed-inactive') {
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      }
      if (change == 'resumed-inactive') {
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      }
      if (change == 'hidden-inactive') {
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      }
      first.complete(true);
      await r.frames();
      await r.persisted(change == 'none' ? 0 : 1);
      expect(r.store.clears, change == 'none' ? 1 : 0);
    });
  }

  for (final hidden in [false, true]) {
    testWidgets('fresh interval input does not wait for old proof: $hidden', (
      t,
    ) async {
      final r = await _start(t);
      final old = Completer<bool?>();
      var checks = 0;
      final original = HomeScreen.isForeground;
      HomeScreen.isForeground = () =>
          ++checks == 1 ? old.future : Future<bool?>.value(true);
      addTearDown(() => HomeScreen.isForeground = original);
      r.open();
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await r.down(true);
      await r.confirm('native');
      await r.frames();
      expect(checks, 1);
      t.binding.handleAppLifecycleStateChanged(
        hidden ? AppLifecycleState.hidden : AppLifecycleState.resumed,
      );
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await r.down(true);
      await r.confirm('native');
      await r.frames();
      expect(r.store.clears, 1);
      await r.persisted(0);
      old.complete(true);
      await r.frames();
      expect(r.store.clears, 1);
      expect(checks, 3);
      await r.persisted(0);
    });

    testWidgets('queued inactive actions expire across an interval: $hidden', (
      t,
    ) async {
      final r = await _start(t);
      var checks = 0;
      final original = HomeScreen.isForeground;
      HomeScreen.isForeground = () async {
        checks++;
        return true;
      };
      addTearDown(() => HomeScreen.isForeground = original);
      r.open();
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await r.down(true);
      await r.confirm('native');
      t.binding.handleAppLifecycleStateChanged(
        hidden ? AppLifecycleState.hidden : AppLifecycleState.resumed,
      );
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await r.frames();
      expect(checks, 0);
      expect(r.store.clears, 0);
      await r.persisted(1);
    });
  }

  testWidgets(
    'queued activation expires but accepted active Down survives resume',
    (t) async {
      final r = await _start(t);
      r.open();
      await r.down(true);
      await r.confirm('native');
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await r.frames();
      expect(r.store.clears, 0);
      await r.persisted(1);
      await r.confirm('keyboard');
      await r.frames();
      expect(r.store.clears, 1);
      await r.persisted(0);
    },
  );

  testWidgets('hidden interval also expires a queued active direction', (
    t,
  ) async {
    final r = await _start(t);
    r.open();
    await r.down(true);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await r.confirm('native');
    await r.frames();
    expect(r.store.clears, 0);
    await r.persisted(1);
    await r.down(true);
    await r.confirm('keyboard');
    await r.frames();
    expect(r.store.clears, 1);
    await r.persisted(0);
  });

  for (final seeded in [false, true]) {
    for (final first in ['keyboard', 'native']) {
      for (final enter in ['keyboard', 'native']) {
        testWidgets('owned window inactive smoke: $seeded / $first / $enter', (
          t,
        ) async {
          final r = await _start(t);
          final original = HomeScreen.isForeground;
          HomeScreen.isForeground = () async => true;
          addTearDown(() => HomeScreen.isForeground = original);
          if (!seeded) {
            r.store.clear();
            await r.frames();
          }
          r.store.clears = 0;
          final before = r.h.controller.state.showJumpBack;
          r.open();
          // Focus moves to an owned native peer; the real foreground probe
          // still identifies HomeDeck, independently of Flutter's lifecycle.
          t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
          await r.confirm(first);
          await r.frames();
          expect(r.store.clears, 0);
          r.now = r.now.add(const Duration(milliseconds: 1500));
          await r.down(true);
          await r.confirm(enter);
          await r.frames();
          expect(r.h.adapter.launchCount, 1);
          if (seeded) {
            expect(r.store.clears, 1);
            await r.persisted(0);
          } else {
            expect(r.h.controller.state.showJumpBack, !before);
          }
        });
      }
    }
  }

  for (final proof in ['background', 'unknown', 'error']) {
    testWidgets('inactive input rejects $proof ownership', (t) async {
      final r = await _start(t);
      final original = HomeScreen.isForeground;
      HomeScreen.isForeground = () async {
        if (proof == 'error') throw StateError('synthetic unavailable');
        return proof == 'unknown' ? null : false;
      };
      addTearDown(() => HomeScreen.isForeground = original);
      r.open();
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await r.down(true);
      await r.confirm('native');
      await r.frames();
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await r.frames();
      expect(r.store.clears, 0);
      await r.persisted(1);
    });
  }

  testWidgets('late foreground proof cannot activate a reopened Settings', (
    t,
  ) async {
    final r = await _start(t);
    final proof = Completer<bool?>();
    final original = HomeScreen.isForeground;
    HomeScreen.isForeground = () => proof.future;
    addTearDown(() => HomeScreen.isForeground = original);
    r.open();
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await r.down(true);
    await r.confirm('native');
    await r.frames();
    r.action(const DismissOverlayIntent());
    r.open();
    proof.complete(true);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await r.frames();
    expect(r.store.clears, 0);
    await r.persisted(1);
  });

  testWidgets('foreground is checked again between Down and Enter', (t) async {
    final r = await _start(t);
    final original = HomeScreen.isForeground;
    var checks = 0;
    HomeScreen.isForeground = () async => ++checks == 1;
    addTearDown(() => HomeScreen.isForeground = original);
    r.open();
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await r.down(true);
    await r.confirm('native');
    await r.frames();
    expect(checks, 2);
    expect(r.store.clears, 0);
    await r.persisted(1);
  });

  testWidgets('foreground reply from an earlier lifecycle is discarded', (
    t,
  ) async {
    final r = await _start(t);
    final proof = Completer<bool?>();
    final original = HomeScreen.isForeground;
    HomeScreen.isForeground = () => proof.future;
    addTearDown(() => HomeScreen.isForeground = original);
    r.open();
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await r.down(true);
    await r.confirm('native');
    await r.frames();
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    proof.complete(true);
    await r.frames();
    expect(r.store.clears, 0);
    await r.persisted(1);
  });

  for (final state in [
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
    AppLifecycleState.detached,
  ]) {
    testWidgets('Settings rejects $state even with foreground proof', (
      t,
    ) async {
      final r = await _start(t);
      final original = HomeScreen.isForeground;
      HomeScreen.isForeground = () async => true;
      addTearDown(() => HomeScreen.isForeground = original);
      r.open();
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      if (state != AppLifecycleState.hidden) {
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      }
      if (state == AppLifecycleState.detached) {
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.detached);
      }
      await r.down(true);
      await r.confirm('keyboard');
      await r.confirm('native');
      await r.frames();
      if (state != AppLifecycleState.detached) {
        if (state == AppLifecycleState.paused) {
          t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        }
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      }
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await r.frames();
      expect(r.store.clears, 0);
      await r.persisted(1);
    });
  }

  for (final nativeDown in [false, true]) {
    for (final confirm in ['keyboard', 'numpad', 'native']) {
      testWidgets(
        'desktop resume after accepted Down: $nativeDown / $confirm',
        (t) async {
          final r = await _start(t);
          r.open();
          await r.down(nativeDown);
          // A valid Down was received while resumed. The transient desktop
          // focus suspension/resume happens before Enter and the first frame.
          t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
          t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
          expect(
            FocusManager.instance.primaryFocus,
            FocusManager.instance.rootScope,
          );
          await r.confirm(confirm);
          await r.frames();
          await r.persisted(0);
          expect(r.store.clears, 1);
          expect(r.store.entries, isEmpty);
          expect(r.mirror, isNull);
        },
      );
    }
  }

  for (final input in ['keyboard', 'numpad', 'native']) {
    testWidgets('Settings $input without a selection does not clear', (
      t,
    ) async {
      final r = await _start(t);
      r.open();
      await r.confirm(input);
      await r.frames();
      expect(r.store.clears, 0);
      await r.persisted(1);
    });
  }

  testWidgets('inactive Settings input is dropped and never replayed', (
    t,
  ) async {
    final r = await _start(t);
    r.open();
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await r.down(false);
    await r.down(true);
    await r.confirm('keyboard');
    await r.confirm('native');
    await r.frames();
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await r.frames();
    expect(r.store.clears, 0);
    await r.confirm('keyboard'); // No inactive Down selected a row.
    expect(r.store.clears, 0);
    await r.persisted(1);
  });

  testWidgets('close/reopen discards queued Settings input', (t) async {
    final r = await _start(t);
    r.open();
    await r.down(true);
    await r.confirm('keyboard');
    r.action(const DismissOverlayIntent());
    r.open();
    await r.frames();
    expect(r.store.clears, 0);
    await r.confirm('keyboard');
    expect(r.store.clears, 0);
    await r.persisted(1);
  });

  testWidgets('queued input drained while inactive is not replayed on resume', (
    t,
  ) async {
    final r = await _start(t);
    r.open();
    await r.down(true);
    await r.confirm('keyboard');
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await r.frames();
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await r.frames();
    expect(r.store.clears, 0);
    await r.persisted(1);
  });

  for (final nativeFirst in [false, true]) {
    testWidgets(
      'Settings single activation and repeat suppression: $nativeFirst',
      (t) async {
        final r = await _start(t);
        r.open();
        await r.frames();
        await r.down(false);
        await r.frames();
        await r.down(false); // Show Jump back in.
        await r.frames();
        expect(r.h.controller.state.showJumpBack, isTrue);
        r.now = r.now.add(const Duration(seconds: 1));
        if (nativeFirst) await WindowsNativeBridge.onConfirmFocused!();
        await t.sendKeyDownEvent(LogicalKeyboardKey.enter);
        if (!nativeFirst) await WindowsNativeBridge.onConfirmFocused!();
        await r.frames();
        expect(r.h.controller.state.showJumpBack, isFalse);
        r.now = r.now.add(const Duration(seconds: 1));
        await t.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
        await t.sendKeyUpEvent(LogicalKeyboardKey.enter);
        await r.frames();
        expect(r.h.controller.state.showJumpBack, isFalse);
        expect(r.store.clears, 0);
        await r.persisted(1);
      },
    );
  }

  testWidgets('ordinary keyboard clear and cancel retain the Library origin', (
    t,
  ) async {
    final r = await _start(t);
    r.open();
    await r.frames();
    await r.down(false);
    await r.frames();
    await r.key(LogicalKeyboardKey.escape);
    await r.frames();
    expect(focusOn(t, const ValueKey('tile-app-1')), isTrue);
    expect(r.mirror, r.h.controller.byId('app-1')!.targets.values.single.value);
    expect(r.store.clears, 0);
    r.open();
    await r.frames();
    await r.down(false);
    await r.frames();
    await r.confirm('keyboard');
    await r.frames();
    expect(r.store.clears, 1);
    await r.persisted(0);
  });

  testWidgets('Settings yields Enter and arrows to text entry', (t) async {
    final r = await _start(t);
    r.open();
    await r.frames();
    final scope = t.widget<SettingsStub>(find.byType(SettingsStub)).focusScope!;
    final field = FocusNode();
    final text = TextEditingController(text: 'synthetic');
    addTearDown(field.dispose);
    addTearDown(text.dispose);
    var submitted = 0;
    final entry = OverlayEntry(
      builder: (_) => FocusScope(
        parentNode: scope,
        child: Material(
          child: TextField(
            focusNode: field,
            controller: text,
            autofocus: true,
            onSubmitted: (_) => submitted++,
          ),
        ),
      ),
    );
    Overlay.of(t.element(find.byType(HomeScreen))).insert(entry);
    await r.frames();
    expect(field.hasFocus, isTrue);
    await r.key(LogicalKeyboardKey.arrowDown);
    expect(field.hasFocus, isTrue);
    await r.confirm('keyboard');
    await r.frames();
    await r.confirm(
      'native',
    ); // A runner callback must not activate Settings here.
    await t.testTextInput.receiveAction(TextInputAction.done);
    await r.frames();
    expect(submitted, 1);
    expect(r.store.clears, 0);
    entry.remove();
    await r.frames();
    await r.persisted(1);
  });

  testWidgets('Settings yields to a nested dialog', (t) async {
    final r = await _start(t);
    r.open();
    await r.frames();
    var activations = 0;
    final dialogFocus = FocusNode();
    addTearDown(dialogFocus.dispose);
    late BuildContext dialog;
    showDialog<void>(
      context: t.element(find.byType(HomeScreen)),
      builder: (c) {
        dialog = c;
        return AlertDialog(
          actions: [
            TextButton(
              autofocus: true,
              focusNode: dialogFocus,
              onPressed: () => activations++,
              child: const Text('Synthetic action'),
            ),
          ],
        );
      },
    );
    await t.pump(const Duration(milliseconds: 300));
    await r.frames();
    dialogFocus.requestFocus();
    await r.frames();
    await r.confirm('native');
    expect(activations, 0);
    await r.confirm('keyboard');
    await r.frames();
    expect(activations, 1);
    expect(r.store.clears, 0);
    Navigator.of(dialog).pop();
    await t.pump(const Duration(milliseconds: 300));
    await r.frames();
    await r.persisted(1);
  });

  for (final modifier in [
    LogicalKeyboardKey.controlLeft,
    LogicalKeyboardKey.altLeft,
    LogicalKeyboardKey.metaLeft,
    LogicalKeyboardKey.shiftLeft,
  ]) {
    testWidgets('Settings does not capture modified Enter: $modifier', (
      t,
    ) async {
      final r = await _start(t);
      r.open();
      await r.frames();
      var shortcuts = 0;
      final shortcutFocus = FocusNode();
      addTearDown(shortcutFocus.dispose);
      final entry = OverlayEntry(
        builder: (_) => Shortcuts(
          shortcuts: {
            SingleActivator(
              LogicalKeyboardKey.enter,
              control: modifier == LogicalKeyboardKey.controlLeft,
              alt: modifier == LogicalKeyboardKey.altLeft,
              meta: modifier == LogicalKeyboardKey.metaLeft,
              shift: modifier == LogicalKeyboardKey.shiftLeft,
            ): const _Shortcut(),
          },
          child: Actions(
            actions: {
              _Shortcut: CallbackAction<_Shortcut>(
                onInvoke: (_) {
                  shortcuts++;
                  return null;
                },
              ),
            },
            child: Focus(
              focusNode: shortcutFocus,
              autofocus: true,
              child: const SizedBox(),
            ),
          ),
        ),
      );
      Overlay.of(t.element(find.byType(HomeScreen))).insert(entry);
      await r.frames();
      shortcutFocus.requestFocus();
      await r.frames();
      expect(shortcutFocus.hasFocus, isTrue);
      await t.sendKeyDownEvent(modifier);
      await r.confirm('keyboard');
      await t.sendKeyUpEvent(modifier);
      expect(shortcuts, 1);
      expect(r.store.clears, 0);
      entry.remove();
      await r.frames();
      await r.persisted(1);
    });
  }

  testWidgets('Enter outside Settings still deliberately fake-launches', (
    t,
  ) async {
    final r = await _start(t);
    await r.confirm('keyboard');
    await r.frames();
    expect(r.h.adapter.launchCount, 2);
    expect(r.store.clears, 0);
  });

  for (final seeded in [false, true]) {
    for (final first in ['keyboard', 'native']) {
      for (final finalInput in ['keyboard', 'native', 'batched native']) {
        testWidgets(
          'smoke ordering empty=${!seeded} first=$first final=$finalInput',
          (t) async {
            final r = await _start(t);
            if (!seeded) {
              r.store.clear();
              await r.frames();
            }
            r.store.clears = 0;
            for (var round = 0; round < 5; round++) {
              if (seeded && r.store.entries.isEmpty) {
                r.store.recordLaunch('app-1', 'Tile 1');
                r.store.endSession();
                await r.frames();
              }
              final beforeClears = r.store.clears;
              final beforeToggle = r.h.controller.state.showJumpBack;
              r.open();
              await r.confirm(first); // Immediate Enter with no selected row.
              await r.frames();
              expect(
                r.store.clears,
                beforeClears,
                reason: 'first Enter round=$round',
              );
              expect(r.store.entries, hasLength(seeded ? 1 : 0));
              r.now = r.now.add(const Duration(milliseconds: 1500));
              if (finalInput == 'batched native') {
                final down = WindowsNativeBridge.onNudge!('down');
                final enter = WindowsNativeBridge.onConfirmFocused!();
                await Future.wait([down, enter]);
              } else if (finalInput == 'native') {
                await WindowsNativeBridge.onNudge!('down');
                await WindowsNativeBridge.onConfirmFocused!();
              } else {
                await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
                await t.sendKeyEvent(LogicalKeyboardKey.enter);
              }
              await r.frames();
              expect(r.h.adapter.launchCount, 1);
              expect(find.byType(SettingsStub), findsOneWidget);
              if (seeded) {
                expect(
                  r.store.clears,
                  beforeClears + 1,
                  reason: 'Down/Enter round=$round',
                );
                await r.persisted(0);
              } else {
                expect(
                  r.h.controller.state.showJumpBack,
                  !beforeToggle,
                  reason: 'one toggle round=$round',
                );
              }
              await r.key(LogicalKeyboardKey.escape);
              await r.frames();
            }
          },
        );
      }
    }
  }
}
