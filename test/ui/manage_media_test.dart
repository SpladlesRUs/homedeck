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

import '../helpers/art_decodes.dart';
import '../helpers/test_harness.dart';
import '../helpers/steamgriddb.dart' as sgdb;

import 'package:homedeck/core/steamgriddb.dart';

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
      final onlineCredentials = sgdb.MemoryCredentials();
      final onlineClient = sgdb.Client();
      HomeScreen.coverService = () => SteamGridDb(
        credentials: onlineCredentials,
        client: () => onlineClient,
      );
      addTearDown(() => HomeScreen.coverService = null);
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
      // The same controller route reaches the optional source. Opening it
      // neither reads the credential nor sends network requests.
      for (var i = 0; i < 5; i++) {
        harness.gamepad.emit(GamepadButton.dpadDown);
      }
      await tester.pump();
      await _mediaAction(tester, () => harness.gamepad.emit(GamepadButton.a));
      expect(find.byKey(const Key('media-online-search')), findsOneWidget);
      expect(onlineCredentials.reads, 0);
      harness.gamepad.emit(GamepadButton.dpadDown);
      harness.gamepad.emit(GamepadButton.dpadDown);
      await tester.pump();
      await _mediaAction(tester, () async {
        await Future<void>.delayed(const Duration(milliseconds: 250));
        harness.gamepad.emit(GamepadButton.a);
      });
      await tester.sendKeyEvent(LogicalKeyboardKey.digit1, character: '1');
      await tester.pump();
      expect(
        tester.widget<Text>(find.byKey(const Key('media-key-masked'))).data,
        '•',
      );
      expect(HomeScreen.mediaPeerStatus, isNot(contains(sgdb.synthetic)));
      harness.gamepad.emit(GamepadButton.b);
      await tester.pump();
      // Keyboard arrows/Enter search, then controller A selects a game and
      // cover; Save remains a separate explicit controller action.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      onlineClient.json([
        {'id': 10, 'name': 'Epic Game'},
      ]);
      await _mediaAction(tester, () async {
        await Future<void>.delayed(const Duration(milliseconds: 250));
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      });
      expect(find.byKey(const Key('media-online-choice-0')), findsOneWidget);
      onlineClient.json([
        {'id': 20, 'url': 'https://cdn2.steamgriddb.com/grid/synthetic.png'},
      ]);
      await _mediaAction(tester, () async {
        await Future<void>.delayed(const Duration(milliseconds: 250));
        harness.gamepad.emit(GamepadButton.a);
      });
      onlineClient.responses.add(
        sgdb.Response([img.encodePng(img.Image(width: 12, height: 18))]),
      );
      await _mediaAction(tester, () async {
        await Future<void>.delayed(const Duration(milliseconds: 250));
        harness.gamepad.emit(GamepadButton.a);
      });
      expect(harness.controller.artFor(app)!.cover, isNull);
      await _mediaAction(tester, () async {
        await Future<void>.delayed(const Duration(milliseconds: 250));
        harness.gamepad.emit(GamepadButton.a);
      });
      expect(File(cover).existsSync(), true);
      for (var i = 0; i < 3; i++) {
        harness.gamepad.emit(GamepadButton.dpadDown);
      }
      await _mediaAction(tester, () async {
        await Future<void>.delayed(const Duration(milliseconds: 250));
        harness.gamepad.emit(GamepadButton.a);
      });
      expect(onlineCredentials.value, isNull);
      expect(File(cover).existsSync(), true);
      harness.gamepad.emit(GamepadButton.b);
      await tester.pump();
      await _mediaAction(
        tester,
        () => tester.tap(find.byKey(const Key('media-reset-cover'))),
      );
      expect(File(cover).existsSync(), false);
      expect(harness.adapter.launched.length, launchesBefore);
      expect(onlineClient.requests.length, 3);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await drainArtDecodes(tester);
    },
  );

  testWidgets(
    'same-name cover overwrite 20x with an immediate focus move keeps live images',
    (tester) async {
      // Ally FAIL @ 4cbb04d: HomeDeck crashed (0xc0000005, null address) right
      // after replacing an already-overridden cover with a same-name file and
      // moving focus toward the hero slot.
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final temp = Directory.systemTemp.createTempSync('media-overwrite-');
      addTearDown(() {
        try {
          temp.deleteSync(recursive: true);
        } on FileSystemException {
          /* Windows decoder. */
        }
      });
      final images = Directory(p.join(temp.path, 'images'))..createSync();
      final source = File(p.join(images.path, 'a.png'));
      final root = p.join(temp.path, 'art');
      late final MediaSession session;
      var changes = 0;
      session = MediaSession(
        gameId: 'g',
        title: 'Epic Game',
        root: root,
        folders: [images.path],
        offThread: runInIsolate,
        onChanged: () async {
          changes++;
          for (final slot in ArtSlot.values) {
            ArtFileImage.changed(p.join(session.directory, '${slot.name}.png'));
          }
        },
      );
      addTearDown(session.dispose);
      final cover = p.join(session.directory, 'cover.png');
      // An unrelated surface's art (another game's tile) that is on screen.
      final other = File(p.join(temp.path, 'other.png'))
        ..writeAsBytesSync(img.encodePng(img.Image(width: 8, height: 8)));
      Future<void> settle() async {
        for (var i = 0; i < 6; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump();
        }
      }

      Future<void> overwrite(int round) async {
        var complete = false;
        Object? failure;
        await tester.runAsync(() async {
          unawaited(() async {
            try {
              source.writeAsBytesSync(
                img.encodePng(img.Image(width: 20 + round, height: 30)),
              );
              await session.choose(ArtSlot.cover);
              session.move(1, 0);
              await session.confirm();
            } catch (error) {
              failure = error;
            } finally {
              complete = true;
            }
          }());
        });
        // A read opened in the widget's fake-async zone needs pumps to close
        // its Windows handle while the real persistence worker retries.
        for (var attempt = 0; !complete && attempt < 400; attempt++) {
          await tester.pump();
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
        }
        expect(complete, true, reason: 'replace worker did not finish');
        if (failure != null) throw failure!;
      }

      await overwrite(0);
      await tester.pumpWidget(
        MaterialApp(
          home: ListenableBuilder(
            listenable: session,
            builder: (_, _) => Column(
              children: [
                SizedBox(
                  width: 40,
                  height: 40,
                  child: Image(
                    key: const Key('other-art'),
                    image: ArtFileImage(other),
                  ),
                ),
                Expanded(
                  child: GameMediaPanel(
                    session: session,
                    art: GameArt(
                      source: ArtSource.custom,
                      cover: cover,
                      overrides: const {ArtSlot.cover},
                    ),
                    onClose: () {},
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await settle();
      // FileImage is its own cache key (no ResizeImage on this surface).
      final otherKey = ArtFileImage(other);
      expect(PaintingBinding.instance.imageCache.containsKey(otherKey), isTrue);
      for (var round = 1; round <= 20; round++) {
        final before = ArtFileImage(File(cover));
        await overwrite(round);
        expect(session.message, 'cover updated.', reason: 'round $round');
        expect(session.browser, isFalse);
        // Immediately move toward hero while the replaced cover reloads.
        session.move(0, 1);
        await tester.pump();
        expect(session.slot, ArtSlot.hero);
        await settle();
        expect(tester.takeException(), isNull, reason: 'round $round');
        expect(ArtFileImage(File(cover)), isNot(before));
        expect(img.decodePng(File(cover).readAsBytesSync())!.width, 20 + round);
        // The replace must not tear down unrelated cached / live images.
        expect(
          PaintingBinding.instance.imageCache.containsKey(otherKey),
          isTrue,
          reason: 'round $round evicted another surface\'s art',
        );
        session.move(0, -1);
        await tester.pump();
      }
      expect(changes, 21);
      // Only the canonical override remains: no temp left behind.
      expect(
        Directory(session.directory)
            .listSync()
            .map((e) => p.basename(e.path))
            .toList(),
        ['cover.png'],
      );
      await tester.pumpWidget(const SizedBox.shrink());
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
  testWidgets('online controller choices keep the last result visible', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(960, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final session = MediaSession(
      gameId: 'a',
      title: 'Game',
      root: 'unused',
      onChanged: () async {},
    );
    addTearDown(session.dispose);
    session.openOnline();
    session.onlineChoices = [
      for (var i = 0; i < 30; i++) CoverChoice(i, 'Game $i'),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: ListenableBuilder(
          listenable: session,
          builder: (_, _) =>
              GameMediaPanel(session: session, art: null, onClose: () {}),
        ),
      ),
    );
    session.move(0, 33);
    await tester.pump();
    await tester.pump();
    final rect = tester.getRect(
      find.byKey(const Key('media-online-choice-29')),
    );
    expect(rect.top, greaterThanOrEqualTo(0));
    expect(rect.bottom, lessThan(600));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets(
    'empty games and covers leave a visible selected actionable Search',
    (tester) async {
      final client = sgdb.Client();
      final session = MediaSession(
        gameId: 'a',
        title: 'Game',
        root: 'unused',
        onChanged: () async {},
        onlineService: SteamGridDb(
          credentials: sgdb.MemoryCredentials(),
          client: () => client,
        ),
      )..openOnline();
      addTearDown(session.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: ListenableBuilder(
            listenable: session,
            builder: (_, _) => GameMediaPanel(
              session: session,
              art: null,
              onClose: session.back,
            ),
          ),
        ),
      );
      Future<void> expectSearch() async {
        await tester.pump();
        await tester.pump();
        final search = find.byKey(const Key('media-online-search'));
        expect(tester.widget<OutlinedButton>(search).onPressed, isNotNull);
        expect(
          find
              .ancestor(of: search, matching: find.byType(Semantics))
              .evaluate()
              .any(
                (element) =>
                    (element.widget as Semantics).properties.selected == true,
              ),
          true,
        );
        final rect = tester.getRect(search);
        expect(rect.top, greaterThanOrEqualTo(0));
        expect(rect.bottom, lessThan(tester.view.physicalSize.height));
      }

      client.json([]);
      await session.searchOnline();
      await expectSearch();
      client.json([
        {'id': 1, 'name': 'Game'},
      ]);
      await session.confirm();
      client.json([]);
      await session.selectOnline(0);
      await expectSearch();
      client.json([]);
      await session.confirm();
      expect(client.requests.length, 4);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'Back button immediately returns to local slots during a slow lookup',
    (tester) async {
      final client = sgdb.SlowClient();
      final session = MediaSession(
        gameId: 'a',
        title: 'Game',
        root: 'unused',
        onChanged: () async {},
        onlineService: SteamGridDb(
          credentials: sgdb.MemoryCredentials(),
          client: () => client,
        ),
      )..openOnline();
      addTearDown(session.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: ListenableBuilder(
            listenable: session,
            builder: (_, _) => GameMediaPanel(
              session: session,
              art: null,
              onClose: session.back,
            ),
          ),
        ),
      );
      final lookup = session.searchOnline();
      await tester.pump();
      expect(
        tester
            .widget<TextButton>(find.widgetWithText(TextButton, 'Back · B'))
            .onPressed,
        isNotNull,
      );
      await tester.tap(find.text('Back · B'));
      await tester.pump();
      expect(session.online, false);
      expect(find.byKey(const Key('media-slot-cover')), findsOneWidget);
      client.fail();
      await lookup;
      await tester.pump();
      expect(session.message, '');
      expect(session.busy, false);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
