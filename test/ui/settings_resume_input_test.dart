import 'dart:convert';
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
        (w) => w is Actions && w.actions.containsKey(intent.runtimeType),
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
}
