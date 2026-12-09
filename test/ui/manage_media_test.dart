import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/art_file_image.dart';
import 'package:homedeck/core/game_art.dart';
import 'package:homedeck/core/game_art_cache.dart';
import 'package:homedeck/core/gamepad.dart';
import 'package:homedeck/core/manage_media.dart';
import 'package:homedeck/core/off_thread.dart';
import 'package:homedeck/core/models/app_platform.dart';
import 'package:homedeck/core/models/launch_target.dart';
import 'package:homedeck/ui/home_screen.dart';
import 'package:homedeck/ui/game_media_panel.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../helpers/test_harness.dart';

Future<void> _mediaAction(
  WidgetTester tester,
  FutureOr<void> Function() action,
) async {
  await tester.runAsync(() async {
    await action();
  });
  // Image reads were started in the widget's fake-async zone. Pump their
  // completion/close callbacks while the real worker replaces the file.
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

void main() {
  testWidgets('a live decoded art image does not lock its source file', (
    tester,
  ) async {
    final temp = Directory.systemTemp.createTempSync('media-lock-');
    addTearDown(() => temp.deleteSync(recursive: true));
    final file = File(p.join(temp.path, 'cover.png'))
      ..writeAsBytesSync(img.encodePng(img.Image(width: 24, height: 32)));
    await tester.runAsync(() async {
      final decoded = Completer<ImageInfo>();
      final stream = ArtFileImage(file).resolve(ImageConfiguration.empty);
      final listener = ImageStreamListener(
        (info, _) {
          if (!decoded.isCompleted) decoded.complete(info);
        },
        onError: (Object error, StackTrace? stack) {
          decoded.completeError(error, stack);
        },
      );
      stream.addListener(listener);
      final image = await decoded.future;
      try {
        // Keep the stream and codec alive while replacing and deleting.
        file.writeAsBytesSync(img.encodePng(img.Image(width: 16, height: 16)));
        file.deleteSync();
        expect(file.existsSync(), isFalse);
      } finally {
        stream.removeListener(listener);
        image.dispose();
      }
    });
  });
  testWidgets(
    'detail → media, controller chooses, replaces live and resets Epic art without launch',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final temp = Directory.systemTemp.createTempSync('media-ui-');
      final images = Directory(p.join(temp.path, 'images'))..createSync();
      final first = File(p.join(images.path, 'a.png'))
        ..writeAsBytesSync(img.encodePng(img.Image(width: 24, height: 32)));
      File(p.join(images.path, 'b.png'))
          .writeAsBytesSync(img.encodePng(img.Image(width: 30, height: 40)));
      final root = p.join(temp.path, 'art');
      HomeScreen.mediaRunner = runInIsolate;
      HomeScreen.mediaFolders = [images.path, temp.path];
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
      await tester.runAsync(
        () => harness.controller.addRecord(
          displayName: 'Epic Game',
          target: const LaunchTarget(
            platform: AppPlatform.windows,
            kind: LaunchTargetKind.windowsUri,
            value: 'com.epicgames.launcher://apps/epic?action=launch',
          ),
          pinToHome: true,
          homeSlot: 0,
        ),
      );
      await pumpHomeDeck(tester, harness);
      await tester.tap(find.byKey(const ValueKey('tile-app-1')));
      await tester.pump();
      final launchesBefore = harness.adapter.launched.length;
      await tester.sendKeyEvent(LogicalKeyboardKey.minus);
      await tester.pump();
      await tester.tap(find.byKey(const Key('game-detail-action-media')));
      await tester.pump();
      expect(find.byKey(const Key('game-media-panel')), findsOneWidget);
      expect(find.text('ICON · placeholder'), findsOneWidget);
      for (final slot in ArtSlot.values) {
        expect(find.byKey(Key('media-slot-${slot.name}')), findsOneWidget);
      }
      expect(HomeScreen.mediaPeerStatus, contains('slot=cover'));
      await _mediaAction(tester, () => harness.gamepad.emit(GamepadButton.a));
      expect(find.byKey(const Key('media-browser')), findsOneWidget);
      expect(HomeScreen.mediaPeerStatus, contains('ui=browser'));
      await _mediaAction(tester, () => harness.gamepad.emit(GamepadButton.rb));
      expect(HomeScreen.mediaPeerStatus, contains('path=${temp.path}'));
      await _mediaAction(tester, () => harness.gamepad.emit(GamepadButton.lb));
      expect(HomeScreen.mediaPeerStatus, contains('path=${images.path}'));
      // Parent folder is first, followed by a.png and b.png.
      harness.gamepad.emit(GamepadButton.dpadRight);
      await tester.pump();
      expect(HomeScreen.mediaPeerStatus, contains('focus=a.png'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 250)),
      );
      await _mediaAction(tester, () => harness.gamepad.emit(GamepadButton.a));
      expect(find.text('cover updated.'), findsOneWidget);
      final app = harness.controller.byId('app-1')!;
      final cover = harness.controller.artFor(app)!.cover!;
      final before = ArtFileImage(File(cover));
      await _mediaAction(
        tester,
        () => tester.tap(find.byKey(const Key('media-choose-cover'))),
      );
      harness.gamepad.emit(GamepadButton.dpadRight);
      harness.gamepad.emit(GamepadButton.dpadRight);
      await tester.pump();
      await _mediaAction(tester, () async {
        await Future<void>.delayed(const Duration(milliseconds: 250));
        harness.gamepad.emit(GamepadButton.a);
      });
      expect(
        ArtFileImage(File(cover)),
        isNot(before),
        reason: HomeScreen.mediaPeerStatus,
      );
      expect(img.decodePng(File(cover).readAsBytesSync())!.width, 30);
      harness.gamepad.emit(GamepadButton.b);
      await tester.pump();
      expect(find.byKey(const Key('game-detail-page')), findsOneWidget);
      harness.gamepad.emit(GamepadButton.b);
      await tester.pump();
      await tester.pump();
      expect(HomeScreen.gameArtPeerStatus, contains('source=override'));
      expect(find.byKey(const ValueKey('tile-cover-art')), findsOneWidget);
      expect(harness.adapter.launched.length, launchesBefore);
      await tester.sendKeyEvent(LogicalKeyboardKey.minus);
      await tester.pump();
      await tester.tap(find.byKey(const Key('game-detail-action-media')));
      await tester.pump();
      await _mediaAction(
        tester,
        () => tester.tap(find.byKey(const Key('media-reset-cover'))),
      );
      expect(
        find.text('cover reset to default.'),
        findsOneWidget,
        reason: tester
            .widget<Text>(find.byKey(const Key('media-feedback')))
            .data,
      );
      expect(harness.controller.artFor(app)!.cover, isNull);
      // B in browser only cancels; the panel and detail remain.
      await _mediaAction(
        tester,
        () => tester.tap(find.byKey(const Key('media-choose-hero'))),
      );
      harness.gamepad.emit(GamepadButton.b);
      await tester.pump();
      expect(find.byKey(const Key('media-browser')), findsNothing);
      expect(find.byKey(const Key('game-media-panel')), findsOneWidget);
      expect(first.existsSync(), isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );

  testWidgets('controller grid scrolls to an image beyond the first viewport', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final temp = Directory.systemTemp.createTempSync('media-grid-');
    addTearDown(() {
      try {
        temp.deleteSync(recursive: true);
      } on FileSystemException {
        /* Windows decoder. */
      }
    });
    final bytes = img.encodePng(img.Image(width: 4, height: 4));
    for (var i = 0; i < 60; i++) {
      File(p.join(temp.path, '${i.toString().padLeft(2, '0')}.png'))
          .writeAsBytesSync(bytes);
    }
    final session = MediaSession(
      gameId: 'a',
      title: 'A',
      root: p.join(temp.path, 'art'),
      folders: [temp.path],
      offThread: runInline,
      onChanged: () async {},
    );
    await session.choose(ArtSlot.cover);
    await tester.pumpWidget(
      MaterialApp(
        home: ListenableBuilder(
          listenable: session,
          builder: (_, _) =>
              GameMediaPanel(session: session, art: null, onClose: () {}),
        ),
      ),
    );
    session.move(0, 10);
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const Key('media-entry-40')), findsOneWidget);
    final rect = tester.getRect(find.byKey(const Key('media-entry-40')));
    expect(rect.top, greaterThanOrEqualTo(0));
    expect(rect.bottom, lessThan(800));
    await tester.pumpWidget(const SizedBox.shrink());
    session.dispose();
  });
}
