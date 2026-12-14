import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/art_file_image.dart';
import 'package:homedeck/core/game_art.dart';
import 'package:homedeck/core/game_art_cache.dart';
import 'package:homedeck/core/gamepad.dart';
import 'package:homedeck/core/off_thread.dart';
import 'package:homedeck/platform/windows_native_bridge.dart';
import 'package:homedeck/ui/home_screen.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../helpers/test_harness.dart';

/// M75 × M77: Manage Media opens from Carousel and XMB (Details action and
/// the `media-open` peer on the focused tile), and a custom cover written
/// there shows on the layout's tile with the new per-write revision key.

Future<void> _mediaAction(
  WidgetTester tester,
  FutureOr<void> Function() action,
) async {
  await tester.runAsync(() async {
    await action();
  });
  for (
    var i = 0;
    i < 400 && HomeScreen.mediaPeerStatus.contains('busy=true');
    i++
  ) {
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
  }
  await tester.pump();
  await tester.pump();
  expect(HomeScreen.mediaPeerStatus, isNot(contains('busy=true')));
}

ImageProvider _coverProvider(WidgetTester tester) {
  final image = tester.widget<Image>(
    find.byKey(const ValueKey('tile-cover-art')).first,
  );
  return (image.image as ResizeImage).imageProvider;
}

void main() {
  for (final layout in ['carousel', 'xmb']) {
    testWidgets('$layout: Details → Manage Media sets a cover the layout tile '
        'shows, and media-open works from the focused tile', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final temp = Directory.systemTemp.createTempSync('layout-media-');
      final images = Directory(p.join(temp.path, 'images'))..createSync();
      File(p.join(images.path, 'a.png'))
          .writeAsBytesSync(img.encodePng(img.Image(width: 24, height: 32)));
      final root = p.join(temp.path, 'art');
      HomeScreen.mediaRunner = runInIsolate;
      HomeScreen.mediaFolders = [images.path];
      addTearDown(() {
        HomeScreen.mediaRunner = runInIsolate;
        HomeScreen.mediaFolders = null;
        try {
          temp.deleteSync(recursive: true);
        } on FileSystemException {
          /* Windows image handle. */
        }
      });
      final cache = GameArtCache(
        customRoot: root,
        discoverRoots: () => ArtRoots(customRoot: root),
      );
      final harness = await createHarnessForWidgets(tester, art: cache);
      await tester.runAsync(() async {
        for (var i = 1; i <= 2; i++) {
          await harness.controller.addRecord(
            displayName: 'Game 0$i',
            target: windowsTarget(p.join(harness.directory.path, 'g$i.exe')),
            pinToHome: true,
          );
        }
        await harness.controller.updateAppearance(
          (s) => s.copyWith(layoutSelection: layout),
        );
      });
      await pumpHomeDeck(tester, harness);
      await tester.pump();
      await tester.pump();
      expect(HomeScreen.homeLayoutPeerStatus, contains('layout=$layout'));
      expect(HomeScreen.homeLayoutPeerStatus, contains('focus=app-1 '));
      expect(find.byKey(const ValueKey('tile-cover-art')), findsNothing);
      final launchesBefore = harness.adapter.launchCount;

      // Details (−) → Manage Media.
      await tester.sendKeyEvent(LogicalKeyboardKey.minus);
      await tester.pump();
      expect(find.byKey(const Key('game-detail-page')), findsOneWidget);
      await tester.tap(find.byKey(const Key('game-detail-action-media')));
      await tester.pump();
      expect(find.byKey(const Key('game-media-panel')), findsOneWidget);
      expect(HomeScreen.mediaPeerStatus, contains('game=app-1 slot=cover'));

      // Choose a.png as the cover with the controller.
      await _mediaAction(tester, () => harness.gamepad.emit(GamepadButton.a));
      expect(HomeScreen.mediaPeerStatus, contains('ui=browser'));
      harness.gamepad.emit(GamepadButton.dpadRight);
      await tester.pump();
      expect(HomeScreen.mediaPeerStatus, contains('focus=a.png'));
      await _mediaAction(tester, () async {
        await Future<void>.delayed(const Duration(milliseconds: 250));
        harness.gamepad.emit(GamepadButton.a);
      });
      expect(find.text('cover updated.'), findsOneWidget);
      final app = harness.controller.byId('app-1')!;
      final cover = harness.controller.artFor(app)!.cover!;

      // B closes the panel, B closes Details: back on the layout tile.
      harness.gamepad.emit(GamepadButton.b);
      await tester.pump();
      expect(find.byKey(const Key('game-detail-page')), findsOneWidget);
      harness.gamepad.emit(GamepadButton.b);
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const Key('game-detail-page')), findsNothing);
      expect(HomeScreen.homeLayoutPeerStatus, contains('layout=$layout'));
      expect(HomeScreen.homeLayoutPeerStatus, contains('focus=app-1 '));
      expect(find.byKey(const ValueKey('tile-cover-art')), findsOneWidget);
      final shown = _coverProvider(tester);
      expect(shown, ArtFileImage(File(cover)));
      expect(harness.adapter.launchCount, launchesBefore);

      // media-open peer from the focused layout tile; a second write gets a
      // new revision key on the layout tile.
      // (Peers are wired on Windows only; elsewhere reopen through Details.)
      final peer = WindowsNativeBridge.onMediaPeer;
      if (peer != null) {
        peer('open');
        await tester.pump();
      } else {
        await tester.sendKeyEvent(LogicalKeyboardKey.minus);
        await tester.pump();
        await tester.tap(find.byKey(const Key('game-detail-action-media')));
        await tester.pump();
      }
      expect(find.byKey(const Key('game-media-panel')), findsOneWidget);
      expect(HomeScreen.mediaPeerStatus, contains('game=app-1'));
      await tester.runAsync(
        () async => File(p.join(images.path, 'a.png'))
            .writeAsBytesSync(img.encodePng(img.Image(width: 30, height: 40))),
      );
      await _mediaAction(
        tester,
        () => peer != null
            ? peer('choose-cover')
            : tester.tap(find.byKey(const Key('media-choose-cover'))),
      );
      harness.gamepad.emit(GamepadButton.dpadRight);
      await tester.pump();
      await _mediaAction(tester, () async {
        await Future<void>.delayed(const Duration(milliseconds: 250));
        harness.gamepad.emit(GamepadButton.a);
      });
      expect(img.decodePng(File(cover).readAsBytesSync())!.width, 30);
      harness.gamepad.emit(GamepadButton.b);
      await tester.pump();
      if (peer == null) {
        harness.gamepad.emit(GamepadButton.b);
        await tester.pump();
      }
      await tester.pump();
      expect(find.byKey(const Key('game-media-panel')), findsNothing);
      expect(HomeScreen.homeLayoutPeerStatus, contains('focus=app-1 '));
      final reshown = _coverProvider(tester);
      expect(reshown, ArtFileImage(File(cover)));
      expect(reshown, isNot(shown));
      expect(harness.adapter.launchCount, launchesBefore);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  }
}
