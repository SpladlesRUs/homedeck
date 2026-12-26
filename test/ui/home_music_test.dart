import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/gamepad.dart';
import 'package:homedeck/core/home_music.dart';
import 'package:homedeck/core/menu_playlist.dart';
import 'package:homedeck/platform/windows_native_bridge.dart';
import 'package:homedeck/ui/home_screen.dart';
import 'package:homedeck/ui/settings_stub.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_harness.dart';

void _setView(WidgetTester tester, {Size size = const Size(1280, 800)}) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _openSettings(WidgetTester tester, Harness harness) async {
  harness.gamepad.emit(GamepadButton.start);
  await tester.pump();
  await tester.ensureVisible(find.byKey(const Key('menu-settings')));
  await tester.pump();
  await tester.tap(find.byKey(const Key('menu-settings')));
  await tester.pump();
  expect(find.byKey(const Key('settings-panel')), findsOneWidget);
}

Future<void> _tapRow(WidgetTester tester) async {
  final row = find.byKey(const Key(kSettingsHomeMusicId));
  await tester.ensureVisible(row);
  await tester.pump();
  await tester.tap(row);
  await tester.pump();
  await tester.pump();
}

String _rowValue(WidgetTester tester) => tester
    .widget<Text>(find.byKey(const Key('settings-home-music-value')))
    .data!;

String _asset(int i) => MenuPlaylist.playerAsset(MenuPlaylist.tracks[i]);

Map<String, Object?> _audioJson(Harness harness) =>
    harness.controller.state.toJson()['audio']! as Map<String, Object?>;

void main() {
  testWidgets('default Home music is Shuffle and is not written', (
    tester,
  ) async {
    _setView(tester);
    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness);
    await pumpHomeDeck(tester, harness);

    expect(harness.music.homeTrack, kHomeMusicShuffle);
    expect(_audioJson(harness).containsKey('homeTrack'), isFalse);
    // Harness random start is track 0.
    expect(harness.musicPlayer.plays, [_asset(0)]);
    expect(HomeScreen.homeMusicPeerStatus, 'pick=shuffle now=menu-01');
    // Settings is closed: the row peer is hidden.
    expect(HomeScreen.homeMusicRowPeerName, isEmpty);

    await _openSettings(tester, harness);
    expect(_rowValue(tester), 'Shuffle');
    expect(HomeScreen.homeMusicRowPeerName, 'Home music: Shuffle');
    expect(harness.adapter.launchCount, 0);
  });

  testWidgets('the row picks a track that plays now, loops and is saved, '
      'without leaving Settings or launching', (tester) async {
    _setView(tester);
    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness);
    await pumpHomeDeck(tester, harness);
    await _openSettings(tester, harness);

    // Shuffle → track 1 (already playing: no restart).
    await _tapRow(tester);
    expect(harness.music.homeTrack, 0);
    expect(harness.controller.state.audio.homeTrack, 0);
    expect(_audioJson(harness)['homeTrack'], 0);
    expect(_rowValue(tester), MenuPlaylist.titles[0]);
    expect(harness.musicPlayer.plays, [_asset(0)]);
    expect(
      HomeScreen.homeMusicRowPeerName,
      'Home music: ${MenuPlaylist.titles[0]}',
    );

    // Track 1 → track 2 plays at once.
    await _tapRow(tester);
    expect(harness.music.homeTrack, 1);
    expect(harness.musicPlayer.plays.last, _asset(1));
    expect(harness.music.isPlaying, isTrue);
    expect(HomeScreen.homeMusicPeerStatus, 'pick=menu-02 now=menu-02');
    expect(_rowValue(tester), MenuPlaylist.titles[1]);

    // The end of the track replays it.
    harness.musicPlayer.emitComplete();
    await tester.pump();
    await tester.pump();
    expect(harness.musicPlayer.plays.last, _asset(1));
    expect(harness.music.currentIndex, 1);

    expect(find.byKey(const Key('settings-panel')), findsOneWidget);
    expect(harness.adapter.launchCount, 0);

    // Escape closes Settings on Home; the row peer hides.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('settings-panel')), findsNothing);
    expect(HomeScreen.homeMusicRowPeerName, isEmpty);
    expect(HomeScreen.homeMusicPeerStatus, 'pick=menu-02 now=menu-02');
    expect(find.byKey(const Key('dock-home')), findsOneWidget);
    expect(harness.adapter.launchCount, 0);
  });

  testWidgets('the row wraps from the last track back to Shuffle', (
    tester,
  ) async {
    _setView(tester);
    final harness = await createHarnessForWidgets(tester);
    await pumpHomeDeck(tester, harness);
    await _openSettings(tester, harness);

    for (var i = 0; i < kHomeMusicTrackCount; i++) {
      await _tapRow(tester);
    }
    expect(harness.music.homeTrack, kHomeMusicTrackCount - 1);
    expect(_rowValue(tester), 'Save Game');
    expect(harness.musicPlayer.plays.last, _asset(9));

    await _tapRow(tester);
    expect(harness.music.homeTrack, kHomeMusicShuffle);
    expect(_rowValue(tester), 'Shuffle');
    expect(_audioJson(harness).containsKey('homeTrack'), isFalse);
    // Shuffle keeps the current track, then walks on from it.
    expect(harness.musicPlayer.plays.last, _asset(9));
    harness.musicPlayer.emitComplete();
    await tester.pump();
    await tester.pump();
    expect(harness.musicPlayer.plays.last, _asset(0));
    expect(HomeScreen.homeMusicPeerStatus, 'pick=shuffle now=menu-01');
    expect(harness.adapter.launchCount, 0);
  });

  testWidgets('the next start plays the saved track, not a random one', (
    tester,
  ) async {
    _setView(tester);
    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness);
    await pumpHomeDeck(tester, harness);
    await _openSettings(tester, harness);
    for (var i = 0; i < 5; i++) {
      await _tapRow(tester);
    }
    expect(harness.music.homeTrack, 4);

    // "Restart": a fresh controller over the same profile.
    final dir = harness.directory;
    await tester.pumpWidget(const SizedBox());
    final reopened = await createHarnessForWidgets(tester, reuseDirectory: dir);
    expect(reopened.controller.state.audio.homeTrack, 4);
    expect(reopened.music.homeTrack, 4);
    await pumpHomeDeck(tester, reopened);
    await tester.pump();
    expect(reopened.musicPlayer.plays, [_asset(4)]);
    expect(HomeScreen.homeMusicPeerStatus, 'pick=menu-05 now=menu-05');
    expect(reopened.adapter.launchCount, 0);
  });

  testWidgets('with Menu music off the pick is saved but nothing plays', (
    tester,
  ) async {
    _setView(tester);
    final harness = await createHarnessForWidgets(tester);
    await pumpHomeDeck(tester, harness);
    await tester.runAsync(() => harness.music.setEnabled(false));
    await tester.pump();
    final plays = harness.musicPlayer.plays.length;
    await _openSettings(tester, harness);

    await _tapRow(tester);
    await _tapRow(tester);
    expect(harness.music.homeTrack, 1);
    expect(harness.musicPlayer.plays, hasLength(plays));

    await tester.runAsync(() => harness.music.setEnabled(true));
    await tester.pump();
    expect(harness.musicPlayer.plays.last, _asset(1));
  });

  testWidgets('Enter does nothing until a row is focused, then cycles', (
    tester,
  ) async {
    _setView(tester);
    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness);
    await pumpHomeDeck(tester, harness);
    await _openSettings(tester, harness);

    // Owner rule: Enter does nothing until a row is focused.
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(harness.music.homeTrack, kHomeMusicShuffle);
    expect(harness.adapter.launchCount, 0);

    bool onRow() {
      final context = FocusManager.instance.primaryFocus?.context;
      return context?.findAncestorWidgetOfExactType<ListTile>()?.key ==
          const Key(kSettingsHomeMusicId);
    }

    for (var i = 0; i < 20 && !onRow(); i++) {
      await sendArrow(tester, LogicalKeyboardKey.arrowDown);
    }
    expect(onRow(), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.pump();
    expect(harness.music.homeTrack, 0);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.pump();
    expect(harness.music.homeTrack, 1);
    expect(harness.musicPlayer.plays.last, _asset(1));
    // Focus stays on the row and Settings stays open.
    expect(onRow(), isTrue);
    expect(find.byKey(const Key('settings-panel')), findsOneWidget);
    expect(harness.adapter.launchCount, 0);
  });

  testWidgets('settings-home-music peer cycles only while Settings is open', (
    tester,
  ) async {
    _setView(tester);
    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness);
    await pumpHomeDeck(tester, harness);

    final invoke = WindowsNativeBridge.onHomeMusicPeer;
    expect(invoke, isNotNull);
    // Closed: a stale Invoke is ignored.
    invoke!();
    await tester.pump();
    expect(harness.music.homeTrack, kHomeMusicShuffle);

    await _openSettings(tester, harness);
    WindowsNativeBridge.onHomeMusicPeer!();
    await tester.pump();
    await tester.pump();
    expect(harness.music.homeTrack, 0);
    WindowsNativeBridge.onHomeMusicPeer!();
    await tester.pump();
    await tester.pump();
    expect(harness.music.homeTrack, 1);
    expect(_rowValue(tester), MenuPlaylist.titles[1]);
    expect(
      HomeScreen.homeMusicRowPeerName,
      'Home music: ${MenuPlaylist.titles[1]}',
    );
    expect(HomeScreen.homeMusicPeerStatus, 'pick=menu-02 now=menu-02');
    expect(harness.adapter.launchCount, 0);
  });

  testWidgets('disposing Home releases its Home music callback', (
    tester,
  ) async {
    _setView(tester);
    final harness = await createHarnessForWidgets(tester);
    await pumpHomeDeck(tester, harness);
    await _openSettings(tester, harness);
    final callback = WindowsNativeBridge.onHomeMusicPeer;
    expect(callback, isNotNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(find.byType(HomeScreen), findsNothing);
    expect(WindowsNativeBridge.onHomeMusicPeer, isNull);
    expect(HomeScreen.homeMusicPeerStatus, isEmpty);
    expect(HomeScreen.homeMusicRowPeerName, isEmpty);
    // An already queued Invoke cannot write after its owner is disposed.
    callback!();
    expect(harness.music.homeTrack, kHomeMusicShuffle);
    expect(harness.adapter.launchCount, 0);
  });

  testWidgets('disposing Home preserves a replacement Home music callback', (
    tester,
  ) async {
    _setView(tester);
    final harness = await createHarnessForWidgets(tester);
    await pumpHomeDeck(tester, harness);
    final original = WindowsNativeBridge.onHomeMusicPeer;
    var replacementCalls = 0;
    void replacement() => replacementCalls++;
    WindowsNativeBridge.onHomeMusicPeer = replacement;
    addTearDown(() {
      if (WindowsNativeBridge.onHomeMusicPeer == replacement) {
        WindowsNativeBridge.onHomeMusicPeer = null;
      }
    });

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(WindowsNativeBridge.onHomeMusicPeer, same(replacement));
    original!();
    expect(replacementCalls, 0);
    expect(harness.music.homeTrack, kHomeMusicShuffle);
  });

  testWidgets('the longest title fits a 960x600 window at 150%', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.5;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness);
    await pumpHomeDeck(tester, harness);
    await _openSettings(tester, harness);

    // Track 4 is "Cozy Rainy Afternoon (take 2)", the longest title.
    for (var i = 0; i < 4; i++) {
      await _tapRow(tester);
    }
    expect(_rowValue(tester), 'Cozy Rainy Afternoon (take 2)');
    expect(tester.takeException(), isNull);
    final row = tester.getRect(find.byKey(const Key(kSettingsHomeMusicId)));
    final panel = tester.getRect(find.byKey(const Key('settings-panel')));
    expect(row.left, greaterThanOrEqualTo(panel.left));
    expect(row.right, lessThanOrEqualTo(panel.right));
    final value = tester.renderObject<RenderParagraph>(
      find.byKey(const Key('settings-home-music-value')),
    );
    expect(value.size.width, greaterThan(0));
    // The Start on row below keeps its place in D-pad order.
    expect(find.byKey(const Key(kSettingsStartPageId)), findsOneWidget);
  });

  testWidgets('after picking music, closing Settings leaves one-tap Home '
      'launches intact', (tester) async {
    _setView(tester);
    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness);
    await pumpHomeDeck(tester, harness);
    await _openSettings(tester, harness);
    await _tapRow(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('settings-panel')), findsNothing);
    expect(harness.adapter.launchCount, 0);

    await tester.tap(find.byKey(const Key('tile-app-1')));
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();
    expect(harness.adapter.launchCount, 1);
  });
}
