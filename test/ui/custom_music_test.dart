import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/custom_music.dart';
import 'package:homedeck/core/gamepad.dart';
import 'package:homedeck/core/home_music.dart';
import 'package:homedeck/core/menu_playlist.dart';
import 'package:homedeck/platform/windows_native_bridge.dart';
import 'package:homedeck/ui/custom_music_picker.dart';
import 'package:homedeck/ui/home_screen.dart';
import 'package:homedeck/ui/settings_stub.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../helpers/test_harness.dart';

void _setView(WidgetTester tester, {Size size = const Size(1280, 800)}) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

String _asset(int i) => MenuPlaylist.playerAsset(MenuPlaylist.tracks[i]);

/// A real music folder (the controller checks the file exists) behind the
/// browser seams: one starting place, listed on the test isolate.
({String root, String song, String other}) _musicFolder(Harness harness) {
  final root = p.join(harness.directory.path, 'MyMusic');
  Directory(p.join(root, 'Albums')).createSync(recursive: true);
  final song = p.join(root, 'Theme Song.mp3');
  final other = p.join(root, 'Zed.wav');
  File(song).writeAsStringSync('x');
  File(other).writeAsStringSync('x');
  File(p.join(root, 'notes.txt')).writeAsStringSync('x');
  HomeScreen.musicRoots = () => [root];
  HomeScreen.musicLister = (path) async => listMusicFolderSync(path);
  addTearDown(() {
    HomeScreen.musicRoots = null;
    HomeScreen.musicLister = null;
  });
  return (root: root, song: song, other: other);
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

Future<void> _pumpMore(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump();
  }
}

Future<void> _tapCustomRow(WidgetTester tester) async {
  final row = find.byKey(const Key(kSettingsCustomMusicId));
  await tester.ensureVisible(row);
  await tester.pump();
  await tester.tap(row);
  await _pumpMore(tester);
}

Finder get _picker => find.byKey(const Key(kCustomMusicPickerId));

String _customValue(WidgetTester tester) => tester
    .widget<Text>(find.byKey(const Key('settings-custom-music-value')))
    .data!;

String _homeValue(WidgetTester tester) => tester
    .widget<Text>(find.byKey(const Key('settings-home-music-value')))
    .data!;

Map<String, Object?> _audioJson(Harness harness) =>
    harness.controller.state.toJson()['audio']! as Map<String, Object?>;

bool _focusOn(String key) {
  final context = FocusManager.instance.primaryFocus?.context;
  return context?.findAncestorWidgetOfExactType<ListTile>()?.key == Key(key);
}

void main() {
  testWidgets('the row shows None, and its peer only while Settings is open', (
    tester,
  ) async {
    _setView(tester);
    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness);
    await pumpHomeDeck(tester, harness);

    expect(
      HomeScreen.customMusicPeerStatus,
      'file=none failed=false picker=closed',
    );
    expect(HomeScreen.customMusicRowPeerName, isEmpty);
    await _openSettings(tester, harness);
    expect(_customValue(tester), 'None');
    expect(HomeScreen.customMusicRowPeerName, 'Custom music: None');
    expect(_audioJson(harness).containsKey('customMusic'), isFalse);
    expect(harness.adapter.launchCount, 0);
  });

  testWidgets('D-pad + A pick a song: it plays now, loops, is saved, and '
      'Settings stays open on the row without launching', (tester) async {
    _setView(tester);
    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness);
    final music = _musicFolder(harness);
    await pumpHomeDeck(tester, harness);
    await _openSettings(tester, harness);

    for (var i = 0; i < 30 && !_focusOn(kSettingsCustomMusicId); i++) {
      await sendArrow(tester, LogicalKeyboardKey.arrowDown);
    }
    expect(_focusOn(kSettingsCustomMusicId), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await _pumpMore(tester);
    expect(_picker, findsOneWidget);
    expect(HomeScreen.customMusicRowPeerName, isEmpty);
    expect(
      HomeScreen.customMusicPeerStatus,
      'file=none failed=false picker=roots path= focus=MyMusic items=1 '
      'busy=false',
    );

    // A opens the folder and lands on its first song (past Albums).
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await _pumpMore(tester);
    expect(
      HomeScreen.customMusicPeerStatus,
      'file=none failed=false picker=folder path=${music.root} '
      'focus=Theme Song.mp3 items=3 busy=false',
    );
    expect(find.text('notes.txt'), findsNothing);
    // Down then Up: the selection moves and comes back.
    await sendArrow(tester, LogicalKeyboardKey.arrowDown);
    expect(HomeScreen.customMusicPeerStatus, contains('focus=Zed.wav'));
    await sendArrow(tester, LogicalKeyboardKey.arrowUp);
    expect(HomeScreen.customMusicPeerStatus, contains('focus=Theme Song.mp3'));

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await _pumpMore(tester);
    expect(_picker, findsNothing);
    expect(harness.music.customMusic, music.song);
    expect(harness.music.homeTrack, kHomeMusicCustom);
    expect(harness.musicPlayer.plays.last, music.song);
    expect(_audioJson(harness)['customMusic'], music.song);
    expect(_audioJson(harness)['homeTrack'], kHomeMusicCustom);
    expect(_customValue(tester), 'Theme Song');
    expect(_homeValue(tester), 'Theme Song (custom)');
    expect(HomeScreen.homeMusicPeerStatus, 'pick=custom now=custom');
    expect(HomeScreen.customMusicRowPeerName, 'Custom music: Theme Song');
    expect(
      HomeScreen.customMusicPeerStatus,
      'file=Theme Song failed=false picker=closed',
    );
    expect(find.byKey(const Key('settings-panel')), findsOneWidget);
    expect(_focusOn(kSettingsCustomMusicId), isTrue);

    harness.musicPlayer.emitComplete();
    await _pumpMore(tester);
    expect(harness.musicPlayer.plays.last, music.song);
    expect(harness.adapter.launchCount, 0);
  });

  testWidgets('B goes up a folder, then closes the browser; Settings stays', (
    tester,
  ) async {
    _setView(tester);
    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness);
    _musicFolder(harness);
    await pumpHomeDeck(tester, harness);
    await _openSettings(tester, harness);
    await _tapCustomRow(tester);
    expect(_picker, findsOneWidget);
    harness.gamepad.emit(GamepadButton.a);
    await _pumpMore(tester);
    expect(HomeScreen.customMusicPeerStatus, contains('picker=folder'));

    harness.gamepad.emit(GamepadButton.b);
    await _pumpMore(tester);
    expect(HomeScreen.customMusicPeerStatus, contains('picker=roots'));
    expect(HomeScreen.customMusicPeerStatus, contains('focus=MyMusic'));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await _pumpMore(tester);
    expect(_picker, findsNothing);
    expect(find.byKey(const Key('settings-panel')), findsOneWidget);
    expect(HomeScreen.customMusicRowPeerName, 'Custom music: None');
    expect(harness.music.customMusic, isNull);
    expect(harness.musicPlayer.plays, [_asset(0)]);

    // The next B closes Settings as before.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await _pumpMore(tester);
    expect(find.byKey(const Key('settings-panel')), findsNothing);
    expect(harness.adapter.launchCount, 0);
  });

  testWidgets('taps select a row, a second tap picks it', (tester) async {
    _setView(tester);
    final harness = await createHarnessForWidgets(tester);
    final music = _musicFolder(harness);
    await pumpHomeDeck(tester, harness);
    await _openSettings(tester, harness);
    await _tapCustomRow(tester);
    await tester.tap(find.byKey(const Key('custom-music-row-0')));
    await _pumpMore(tester);
    expect(HomeScreen.customMusicPeerStatus, contains('picker=folder'));
    // Row 2 is Zed.wav (Albums, Theme Song.mp3, Zed.wav).
    await tester.tap(find.byKey(const Key('custom-music-row-2')));
    await _pumpMore(tester);
    expect(HomeScreen.customMusicPeerStatus, contains('focus=Zed.wav'));
    expect(harness.music.customMusic, isNull);
    await tester.tap(find.byKey(const Key('custom-music-row-2')));
    await _pumpMore(tester);
    expect(_picker, findsNothing);
    expect(harness.music.customMusic, music.other);
    expect(harness.musicPlayer.plays.last, music.other);
  });

  testWidgets('the remove row forgets the file and the playlist resumes', (
    tester,
  ) async {
    _setView(tester);
    final harness = await createHarnessForWidgets(tester);
    final music = _musicFolder(harness);
    await pumpHomeDeck(tester, harness);
    await tester.runAsync(() => harness.music.setCustomMusic(music.song));
    await tester.pump();
    expect(harness.musicPlayer.plays.last, music.song);
    await _openSettings(tester, harness);
    await _tapCustomRow(tester);
    expect(find.text(kCustomMusicRemoveLabel), findsOneWidget);
    expect(HomeScreen.customMusicPeerStatus, contains('focus=remove'));
    harness.gamepad.emit(GamepadButton.a);
    await _pumpMore(tester);
    expect(_picker, findsNothing);
    expect(harness.music.customMusic, isNull);
    expect(harness.music.homeTrack, kHomeMusicShuffle);
    expect(harness.musicPlayer.plays.last, _asset(0));
    expect(_customValue(tester), 'None');
    expect(_homeValue(tester), 'Shuffle');
    expect(_audioJson(harness).containsKey('customMusic'), isFalse);
    expect(harness.adapter.launchCount, 0);
  });

  testWidgets('the Home music row cycles through the custom file', (
    tester,
  ) async {
    _setView(tester);
    final harness = await createHarnessForWidgets(tester);
    final music = _musicFolder(harness);
    await pumpHomeDeck(tester, harness);
    await tester.runAsync(() => harness.music.setCustomMusic(music.song));
    await tester.pump();
    await _openSettings(tester, harness);
    expect(_homeValue(tester), 'Theme Song (custom)');
    // Custom → Shuffle → track 1 … track 10 → custom.
    WindowsNativeBridge.onHomeMusicPeer!();
    await _pumpMore(tester);
    expect(_homeValue(tester), 'Shuffle');
    expect(harness.music.customMusic, music.song);
    for (var i = 0; i < kHomeMusicTrackCount; i++) {
      WindowsNativeBridge.onHomeMusicPeer!();
      await _pumpMore(tester);
    }
    expect(harness.music.homeTrack, 9);
    WindowsNativeBridge.onHomeMusicPeer!();
    await _pumpMore(tester);
    expect(harness.music.homeTrack, kHomeMusicCustom);
    expect(harness.musicPlayer.plays.last, music.song);
    expect(HomeScreen.homeMusicRowPeerName, 'Home music: Theme Song (custom)');
  });

  testWidgets('peers open, move and pick only while Settings is open', (
    tester,
  ) async {
    _setView(tester);
    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness);
    final music = _musicFolder(harness);
    await pumpHomeDeck(tester, harness);
    final invoke = WindowsNativeBridge.onCustomMusicPeer;
    expect(invoke, isNotNull);
    invoke!('open');
    invoke('select');
    await _pumpMore(tester);
    expect(_picker, findsNothing);

    await _openSettings(tester, harness);
    WindowsNativeBridge.onCustomMusicPeer!('open');
    await _pumpMore(tester);
    expect(_picker, findsOneWidget);
    // While the browser is open the Home music peer is ignored.
    WindowsNativeBridge.onHomeMusicPeer!();
    await _pumpMore(tester);
    expect(harness.music.homeTrack, kHomeMusicShuffle);
    WindowsNativeBridge.onCustomMusicPeer!('select');
    await _pumpMore(tester);
    WindowsNativeBridge.onCustomMusicPeer!('select');
    await _pumpMore(tester);
    expect(harness.music.customMusic, music.song);
    expect(_picker, findsNothing);

    WindowsNativeBridge.onCustomMusicPeer!('open');
    await _pumpMore(tester);
    WindowsNativeBridge.onCustomMusicPeer!('back');
    await _pumpMore(tester);
    expect(_picker, findsNothing);
    expect(find.byKey(const Key('settings-panel')), findsOneWidget);
    expect(harness.adapter.launchCount, 0);
  });

  testWidgets('the saved file plays on the next start', (tester) async {
    _setView(tester);
    final harness = await createHarnessForWidgets(tester);
    final music = _musicFolder(harness);
    await pumpHomeDeck(tester, harness);
    await tester.runAsync(() => harness.music.setCustomMusic(music.song));
    await tester.pump();

    final dir = harness.directory;
    await tester.pumpWidget(const SizedBox());
    final reopened = await createHarnessForWidgets(tester, reuseDirectory: dir);
    expect(reopened.controller.state.audio.customMusic, music.song);
    expect(reopened.music.homeTrack, kHomeMusicCustom);
    await pumpHomeDeck(tester, reopened);
    await tester.pump();
    expect(reopened.musicPlayer.plays, [music.song]);
    expect(HomeScreen.homeMusicPeerStatus, 'pick=custom now=custom');
  });

  testWidgets('the browser covers Settings (a tap behind it does nothing); '
      'after B, B Home launches with one tap', (tester) async {
    _setView(tester);
    final harness = await createHarnessForWidgets(tester);
    await addSampleAppsForWidgets(tester, harness);
    _musicFolder(harness);
    await pumpHomeDeck(tester, harness);
    await _openSettings(tester, harness);
    await _tapCustomRow(tester);
    expect(_picker, findsOneWidget);
    // The Settings close button sits under the browser's scrim.
    await tester.tap(
      find.descendant(
        of: find.byKey(const Key('settings-panel')),
        matching: find.byIcon(Icons.close),
      ),
      warnIfMissed: false,
    );
    await _pumpMore(tester);
    expect(_picker, findsOneWidget);
    expect(find.byKey(const Key('settings-panel')), findsOneWidget);

    harness.gamepad.emit(GamepadButton.b);
    await _pumpMore(tester);
    harness.gamepad.emit(GamepadButton.b);
    await _pumpMore(tester);
    expect(_picker, findsNothing);
    expect(find.byKey(const Key('settings-panel')), findsNothing);
    expect(HomeScreen.customMusicPeerStatus, endsWith('picker=closed'));
    expect(HomeScreen.customMusicRowPeerName, isEmpty);

    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const Key('tile-app-1')));
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();
    expect(harness.adapter.launchCount, 1);
  });

  testWidgets('a long list keeps the selection on screen at 960x600 / 150%', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.5;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final harness = await createHarnessForWidgets(tester);
    final root = p.join(harness.directory.path, 'Big');
    Directory(root).createSync();
    for (var i = 0; i < 40; i++) {
      File(
        p.join(
          root,
          'Track ${i.toString().padLeft(2, '0')} with a long name.mp3',
        ),
      ).writeAsStringSync('x');
    }
    HomeScreen.musicRoots = () => [root];
    HomeScreen.musicLister = (path) async => listMusicFolderSync(path);
    addTearDown(() {
      HomeScreen.musicRoots = null;
      HomeScreen.musicLister = null;
    });
    await pumpHomeDeck(tester, harness);
    await _openSettings(tester, harness);
    await _tapCustomRow(tester);
    harness.gamepad.emit(GamepadButton.a);
    await _pumpMore(tester);
    for (var i = 0; i < 30; i++) {
      await sendArrow(tester, LogicalKeyboardKey.arrowDown);
    }
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(HomeScreen.customMusicPeerStatus, contains('focus=Track 30'));
    final panel = tester.getRect(_picker);
    final row = tester.getRect(find.byKey(const Key('custom-music-row-30')));
    expect(row.top, greaterThanOrEqualTo(panel.top));
    expect(row.bottom, lessThanOrEqualTo(panel.bottom));
    final screen = tester.view.physicalSize / tester.view.devicePixelRatio;
    expect(panel.bottom, lessThanOrEqualTo(screen.height));
    final label = tester.renderObject<RenderParagraph>(
      find.descendant(
        of: find.byKey(const Key('custom-music-row-30')),
        matching: find.byType(RichText),
      ).first,
    );
    expect(label.size.width, greaterThan(0));
  });

  testWidgets('disposing Home releases its custom music callback', (
    tester,
  ) async {
    _setView(tester);
    final harness = await createHarnessForWidgets(tester);
    _musicFolder(harness);
    await pumpHomeDeck(tester, harness);
    await _openSettings(tester, harness);
    await _tapCustomRow(tester);
    final callback = WindowsNativeBridge.onCustomMusicPeer;
    expect(callback, isNotNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(WindowsNativeBridge.onCustomMusicPeer, isNull);
    expect(HomeScreen.customMusicPeerStatus, isEmpty);
    expect(HomeScreen.customMusicRowPeerName, isEmpty);
    callback!('select');
    expect(harness.music.customMusic, isNull);
  });

  // Ally #124 @ 7d19e7f C2: after the pick the Custom music row grew (its
  // value went from None to the file name and the description wrapped) and
  // its bottom was clipped by the Settings viewport.
  for (final (size, dpr) in [
    (const Size(1440, 900), 1.5),
    (const Size(1280, 800), 1.0),
  ]) {
    for (final route in ['keys', 'peers']) {
      testWidgets('after a pick the Custom music row is fully inside the '
          'Settings viewport ($route, ${size.width ~/ dpr}x'
          '${size.height ~/ dpr} @ ${(dpr * 96).round()} DPI)', (
        tester,
      ) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = dpr;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final harness = await createHarnessForWidgets(tester);
        await addSampleAppsForWidgets(tester, harness);
        final root = p.join(harness.directory.path, 'Songs');
        Directory(p.join(root, 'More')).createSync(recursive: true);
        File(p.join(root, 'Fixture Theme.wav')).writeAsStringSync('x');
        File(p.join(root, 'Zed.wav')).writeAsStringSync('x');
        HomeScreen.musicRoots = () => [root];
        HomeScreen.musicLister = (path) async => listMusicFolderSync(path);
        addTearDown(() {
          HomeScreen.musicRoots = null;
          HomeScreen.musicLister = null;
        });
        await pumpHomeDeck(tester, harness);
        await _openSettings(tester, harness);
        if (route == 'keys') {
          for (var i = 0; i < 40 && !_focusOn(kSettingsCustomMusicId); i++) {
            await sendArrow(tester, LogicalKeyboardKey.arrowDown);
          }
          expect(_focusOn(kSettingsCustomMusicId), isTrue);
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        } else {
          WindowsNativeBridge.onCustomMusicPeer!('open');
        }
        await _pumpMore(tester);
        expect(_picker, findsOneWidget);
        if (route == 'keys') {
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        } else {
          WindowsNativeBridge.onCustomMusicPeer!('select');
        }
        await _pumpMore(tester);
        expect(HomeScreen.customMusicPeerStatus, contains('focus=Fixture'));
        if (route == 'keys') {
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        } else {
          WindowsNativeBridge.onCustomMusicPeer!('select');
        }
        await _pumpMore(tester);
        await tester.pump(const Duration(milliseconds: 300));
        expect(_picker, findsNothing);
        expect(_customValue(tester), 'Fixture Theme');

        final viewport = tester.getRect(
          find
              .descendant(
                of: find.byKey(const Key('settings-panel')),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        final row = tester.getRect(find.byKey(const Key(kSettingsCustomMusicId)));
        final description = tester.getRect(
          find.text('Loop one of your own songs as home music. A picks a file'),
        );
        expect(row.top, greaterThanOrEqualTo(viewport.top - 0.5));
        expect(row.bottom, lessThanOrEqualTo(viewport.bottom + 0.5));
        expect(description.bottom, lessThanOrEqualTo(viewport.bottom + 0.5));
        expect(tester.takeException(), isNull);
        expect(harness.adapter.launchCount, 0);
      });
    }
  }
}
