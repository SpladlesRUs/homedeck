import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/app.dart';
import 'package:homedeck/platform/platform_adapter.dart';
import 'package:homedeck/platform/windows_native_bridge.dart';
import 'package:homedeck/ui/home_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../helpers/fake_platform_adapter.dart';
import '../helpers/test_harness.dart';

class _CountingAdapter extends FakePlatformAdapter {
  int discovers = 0;

  @override
  Future<List<DiscoveredApp>> discover() {
    discovers += 1;
    return super.discover();
  }
}

Future<Harness> _libraryOnly(
  WidgetTester tester,
  int count, {
  FakePlatformAdapter? adapter,
}) async {
  final harness = await createHarnessForWidgets(tester, adapter: adapter);
  await tester.runAsync(() async {
    for (var i = 1; i <= count; i++) {
      final name = 'Game ${i.toString().padLeft(2, '0')}';
      await harness.controller.addRecord(
        displayName: name,
        target: windowsTarget(p.join(harness.directory.path, '$name.exe')),
      );
    }
  });
  return harness;
}

void _setView(WidgetTester tester) {
  tester.view.physicalSize = const Size(1280, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void _foreground(bool Function() front) {
  HomeDeckApp.isForeground = () async => front();
  addTearDown(
    () => HomeDeckApp.isForeground = WindowsNativeBridge.isForeground,
  );
  HomeDeckApp.powerStatus = '';
}

String _pageLabel(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const Key('folder-page-label'))).data!;

Future<void> _openNativeFolder(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('tab-allApps')));
  await tester.pump();
  await tester.tap(find.byKey(const Key('folder-native')));
  await tester.pump();
  expect(find.byKey(const Key('folder-interior')), findsOneWidget);
}

Future<void> _suspend(WidgetTester tester) async {
  WindowsNativeBridge.onPowerSuspend!('apm');
  await tester.pump();
  await tester.pump();
}

Future<void> _resume(
  WidgetTester tester, {
  bool front = true,
  bool game = false,
}) async {
  WindowsNativeBridge.onPowerResume!(
    PowerResumeEvent(src: 'automatic', front: front, game: game),
  );
  await tester.pump();
  await tester.pump();
}

/// Lets the background rescan's real file IO finish.
Future<void> _settleRescan(WidgetTester tester) async {
  for (var i = 0; i < 40; i++) {
    if (HomeDeckApp.powerStatus.contains('rescan=ran') ||
        HomeDeckApp.powerStatus.contains('rescan=skipped')) {
      return;
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump();
  }
}

void main() {
  testWidgets('resume heals the focus ring onto the same tile on folder '
      'page 2', (tester) async {
    _setView(tester);
    _foreground(() => true);
    final harness = await _libraryOnly(tester, 14);
    await pumpHomeDeck(tester, harness);
    await _openNativeFolder(tester);
    for (var i = 0; i < 3; i++) {
      await sendArrow(tester, LogicalKeyboardKey.arrowDown);
    }
    expect(focusOn(tester, const ValueKey('tile-app-10')), isTrue);
    expect(_pageLabel(tester), startsWith('Page 2 of 2'));

    await _suspend(tester);
    expect(HomeDeckApp.powerStatus, startsWith('last=suspend count=0 '));
    // The display went off: the focus ring is lost.
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    expect(focusOn(tester, const ValueKey('tile-app-10')), isFalse);

    await _resume(tester);
    expect(focusOn(tester, const ValueKey('tile-app-10')), isTrue);
    expect(find.byKey(const ValueKey('tile-app-10')), findsOneWidget);
    expect(find.byKey(const ValueKey('tile-app-1')), findsNothing);
    expect(_pageLabel(tester), startsWith('Page 2 of 2'));
    expect(
      HomeDeckApp.powerStatus,
      'last=resume count=1 rescan=pending heal=ok',
    );

    // Library scanned moments ago (startup counts): no rescan.
    await tester.pump(const Duration(seconds: 6));
    await _settleRescan(tester);
    expect(
      HomeDeckApp.powerStatus,
      'last=resume count=1 rescan=skipped reason=recent heal=ok',
    );
  });

  testWidgets('M75: resume on XMB Home keeps focus on a Library-only game',
      (tester) async {
    _setView(tester);
    _foreground(() => true);
    final harness = await _libraryOnly(tester, 4);
    await tester.runAsync(() async {
      await harness.controller.pinToHome('app-1');
      await harness.controller.updateAppearance(
        (s) => s.copyWith(layoutSelection: 'xmb'),
      );
    });
    await pumpHomeDeck(tester, harness);
    await tester.pump();
    expect(HomeScreen.homeLayoutPeerStatus, contains('category=home '));
    // Right to the Library column, Down to a game that is not pinned.
    await sendArrow(tester, LogicalKeyboardKey.arrowRight);
    await sendArrow(tester, LogicalKeyboardKey.arrowDown);
    final before = HomeScreen.homeLayoutPeerStatus;
    expect(before, contains('category=library:'));
    expect(before, contains('index=2/4'));

    await _suspend(tester);
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    await _resume(tester);
    await tester.pump();
    expect(HomeScreen.homeLayoutPeerStatus, before);
    expect(HomeDeckApp.powerStatus, endsWith('heal=ok'));
  });

  testWidgets('suspend pauses the music; resume in front restores it and '
      're-polls the pad', (tester) async {
    _setView(tester);
    _foreground(() => true);
    final harness = await createHarnessForWidgets(tester);
    await pumpHomeDeck(tester, harness);
    await tester.pump();
    expect(harness.music.isDucked, isFalse);
    expect(harness.musicPlayer.playing, isTrue);

    await _suspend(tester);
    expect(harness.music.isDucked, isTrue);
    expect(harness.musicPlayer.playing, isFalse);

    // HomeDeck stays "in front" while the display is off; the foreground
    // poll must not bring the music back.
    await tester.pump(HomeDeckApp.foregroundPoll);
    await tester.pump();
    expect(harness.music.isDucked, isTrue);

    await _resume(tester);
    expect(harness.music.isDucked, isFalse);
    expect(harness.musicPlayer.playing, isTrue);
    expect(harness.music.outputVolume, harness.music.musicVolume);
    expect(harness.music.stateLabel, endsWith('ducked=false'));
    expect(harness.gamepad.resyncCount, 1);
    await tester.pump(const Duration(seconds: 6));
    await _settleRescan(tester);
  });

  testWidgets('a game in front on resume is left alone: music stays ducked, '
      'no heal, no rescan', (tester) async {
    _setView(tester);
    var front = true;
    _foreground(() => front);
    final adapter = _CountingAdapter();
    final harness = await _libraryOnly(tester, 3, adapter: adapter);
    await pumpHomeDeck(
      tester,
      harness,
      powerRescanAfter: Duration.zero,
      powerRescanDelay: const Duration(seconds: 1),
    );
    await tester.pump();

    // The game takes the foreground; the poll ducks.
    front = false;
    await tester.pump(HomeDeckApp.foregroundPoll);
    await tester.pump();
    expect(harness.music.isDucked, isTrue);

    await _suspend(tester);
    await _resume(tester, front: false, game: true);
    for (var i = 0; i < 3; i++) {
      await tester.pump(HomeDeckApp.foregroundPoll);
    }
    expect(harness.music.isDucked, isTrue);
    expect(harness.musicPlayer.playing, isFalse);
    expect(
      HomeDeckApp.powerStatus,
      'last=resume count=1 rescan=skipped reason=game heal=game',
    );
    expect(adapter.discovers, 0);
  });

  testWidgets('resumes debounce into one background rescan with no busy '
      'chrome over the library', (tester) async {
    _setView(tester);
    _foreground(() => true);
    final adapter = _CountingAdapter();
    final harness = await _libraryOnly(tester, 5, adapter: adapter);
    adapter.discoverResult = [
      DiscoveredApp(
        displayName: 'New After Sleep',
        target: windowsTarget(p.join(harness.directory.path, 'new.exe')),
      ),
    ];
    await pumpHomeDeck(
      tester,
      harness,
      powerRescanAfter: Duration.zero,
      powerRescanDelay: const Duration(seconds: 1),
    );
    await tester.tap(find.byKey(const Key('tab-allApps')));
    await tester.pump();

    for (var i = 0; i < 3; i++) {
      await _suspend(tester);
      await _resume(tester);
      await tester.pump(const Duration(milliseconds: 300));
      expect(adapter.discovers, 0);
    }
    expect(HomeDeckApp.powerStatus, contains('count=3 rescan=pending'));

    await tester.pump(const Duration(seconds: 1));
    await _settleRescan(tester);
    expect(find.byKey(const Key('library-rescanning')), findsNothing);
    expect(HomeDeckApp.powerStatus, contains('count=3 rescan=ran'));
    expect(adapter.discovers, 1);
    expect(harness.controller.apps, hasLength(6));
    expect(harness.controller.backgroundScanBusy, isFalse);
  });

  testWidgets('an empty library never rescans after resume (the M60 empty '
      'rescan owns it)', (tester) async {
    _setView(tester);
    _foreground(() => true);
    final adapter = _CountingAdapter();
    final harness = await createHarnessForWidgets(tester, adapter: adapter);
    await pumpHomeDeck(
      tester,
      harness,
      powerRescanAfter: Duration.zero,
      powerRescanDelay: const Duration(seconds: 1),
    );
    await _suspend(tester);
    await _resume(tester);
    await tester.pump(const Duration(seconds: 2));
    await _settleRescan(tester);
    expect(HomeDeckApp.powerStatus, contains('rescan=skipped reason=empty'));
    expect(adapter.discovers, 0);
    expect(find.byKey(const Key('library-rescanning')), findsNothing);
  });

  testWidgets('a suspend inside the rescan delay cancels the rescan', (
    tester,
  ) async {
    _setView(tester);
    _foreground(() => true);
    final adapter = _CountingAdapter();
    final harness = await _libraryOnly(tester, 2, adapter: adapter);
    await pumpHomeDeck(
      tester,
      harness,
      powerRescanAfter: Duration.zero,
      powerRescanDelay: const Duration(seconds: 1),
    );
    await _suspend(tester);
    await _resume(tester);
    await tester.pump(const Duration(milliseconds: 500));
    await _suspend(tester);
    await tester.pump(const Duration(seconds: 2));
    expect(
      HomeDeckApp.powerStatus,
      startsWith('last=suspend count=1 rescan=skipped reason=suspend'),
    );
    expect(adapter.discovers, 0);
  });
}
