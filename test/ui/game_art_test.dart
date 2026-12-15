import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/game_art.dart';
import 'package:homedeck/core/game_art_cache.dart';
import 'package:homedeck/core/models/app_platform.dart';
import 'package:homedeck/core/models/launch_target.dart';
import 'package:homedeck/core/placeholder_png.dart';
import 'package:homedeck/ui/home_screen.dart';
import 'package:homedeck/ui/menu_chrome.dart';
import 'package:homedeck/ui/settled_art.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../helpers/test_harness.dart';

Future<void> _deleteArtFixture(WidgetTester tester, Directory directory) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
  // Alternate real IO with fake-async pumps so pending read/close callbacks
  // finish before removing a Windows fixture. A persistent leak still fails.
  for (var attempt = 0; ; attempt++) {
    var removed = false;
    FileSystemException? failure;
    await tester.runAsync(() async {
      try {
        directory.deleteSync(recursive: true);
        removed = true;
      } on FileSystemException catch (error) {
        failure = error;
      }
    });
    if (removed) return;
    if (!Platform.isWindows ||
        attempt >= 80 ||
        !{5, 32, 33}.contains(failure?.osError?.errorCode))
      throw failure!;
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
  }
}

/// M84: hero / backdrop / portrait swaps wait for focus to settle, then
/// crossfade.
Future<void> _settleArt(WidgetTester tester, Duration fade) async {
  await tester.pump(artSettleDelay);
  await tester.pump(fade);
}

LaunchTarget _steam(String appId) => LaunchTarget(
  platform: AppPlatform.windows,
  kind: LaunchTargetKind.windowsUri,
  value: 'steam://rungameid/$appId',
);

void main() {
  testWidgets('Steam art covers Home tiles and heroes the backdrop; a game '
      'without art keeps the placeholder', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final tmp = Directory.systemTemp.createTempSync('homedeck_art_ui_');
    addTearDown(() => _deleteArtFixture(tester, tmp));
    final cache = p.join(tmp.path, 'Steam', 'appcache', 'librarycache');
    for (final name in ['620_library_600x900.jpg', '620_library_hero.jpg']) {
      File(p.join(cache, name))
        ..parent.createSync(recursive: true)
        ..writeAsBytesSync(placeholderPng);
    }
    final art = GameArtCache(
      discoverRoots: () => discoverArtRootsSync(
        steamRoots: [p.join(tmp.path, 'Steam')],
        gogWebcacheRoots: const [],
      ),
    );
    final harness = await createHarnessForWidgets(tester, art: art);
    await tester.runAsync(() async {
      await harness.controller.addRecord(
        displayName: 'Portal 2',
        target: _steam('620'),
        pinToHome: true,
        homeSlot: 0,
      );
      await harness.controller.addRecord(
        displayName: 'No Art Game',
        target: _steam('999'),
        pinToHome: true,
        homeSlot: 1,
      );
    });

    await pumpHomeDeck(tester, harness);
    await tester.tap(find.byKey(const ValueKey('tile-app-1')));
    await tester.pump();
    await tester.pump();

    final portal = harness.controller.byId('app-1')!;
    final noArt = harness.controller.byId('app-2')!;
    expect(harness.controller.artFor(portal)!.source, ArtSource.steam);
    expect(harness.controller.artFor(noArt), GameArt.placeholder);

    // One real cover (Portal 2); the other tile keeps its generated face.
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('tile-app-1')),
        matching: find.byKey(const ValueKey('tile-cover-art')),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('tile-app-2')),
        matching: find.byKey(const ValueKey('tile-cover-art')),
      ),
      findsNothing,
    );
    await _settleArt(tester, const Duration(milliseconds: 400));
    expect(find.byKey(const Key('backdrop-hero-art')), findsOneWidget);
    final backdrop = tester.widget<ArtBackdrop>(find.byType(ArtBackdrop));
    expect(backdrop.heroFile!.path, p.join(cache, '620_library_hero.jpg'));

    // Focus the art-less game: the hero crossfades out to the placeholder.
    await tester.tap(find.byKey(const ValueKey('tile-app-2')));
    await tester.pump();
    // Still the settled hero until focus has rested artSettleDelay.
    expect(find.byKey(const Key('backdrop-hero-art')), findsOneWidget);
    await _settleArt(tester, const Duration(milliseconds: 400));
    expect(find.byKey(const Key('backdrop-hero-art')), findsNothing);
  });

  testWidgets('folder hero portrait shows the focused game cover', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final tmp = Directory.systemTemp.createTempSync('homedeck_art_ui_');
    addTearDown(() => _deleteArtFixture(tester, tmp));
    final cache = p.join(tmp.path, 'Steam', 'appcache', 'librarycache');
    File(p.join(cache, '620', 'library_600x900.jpg'))
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync(placeholderPng);
    final art = GameArtCache(
      discoverRoots: () => discoverArtRootsSync(
        steamRoots: [p.join(tmp.path, 'Steam')],
        gogWebcacheRoots: const [],
      ),
    );
    final harness = await createHarnessForWidgets(tester, art: art);
    await tester.runAsync(() async {
      await harness.controller.addRecord(
        displayName: 'Portal 2',
        target: _steam('620'),
      );
      await harness.controller.addRecord(
        displayName: 'Zz No Art',
        target: _steam('999'),
      );
    });

    await pumpHomeDeck(tester, harness);
    await tester.tap(find.byKey(const Key('tab-allApps')));
    await tester.pump();
    final folder = find.byWidgetPredicate(
      (w) =>
          w.key is ValueKey<String> &&
          (w.key! as ValueKey<String>).value.startsWith('folder-') &&
          w.key != const Key('folder-interior'),
    );
    await tester.tap(folder.first);
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const Key('folder-interior')), findsOneWidget);
    // The initially focused game leaves pending with no focus move.
    await tester.runAsync(() => art.idle);
    expect(HomeScreen.gameArtPeerStatus, 'art=steam hero=no game=Portal 2');
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byKey(const Key('folder-hero-cover-art')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('tile-app-1')),
        matching: find.byKey(const ValueKey('tile-cover-art')),
      ),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('tile-app-2')));
    await tester.pump();
    await _settleArt(tester, const Duration(milliseconds: 500));
    expect(find.byKey(const Key('folder-hero-cover-art')), findsNothing);
  });
}
