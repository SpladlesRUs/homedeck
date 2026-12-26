import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/art_file_image.dart';
import 'package:homedeck/core/collections.dart';
import 'package:homedeck/core/library_groups.dart';
import 'package:homedeck/core/models/game_source.dart';
import 'package:homedeck/ui/branding.dart';
import 'package:homedeck/ui/library_view.dart';
import 'package:homedeck/ui/platform_folder.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/art_decodes.dart';
import '../helpers/test_harness.dart';

void main() {
  for (final view in [
    (size: const Size(960, 600), dpr: 1.5),
    (size: const Size(1280, 800), dpr: 1.5),
    (size: const Size(1280, 800), dpr: 1.0),
  ]) {
    for (final factor in [1.0, 2.0, 2.25, 2.5]) {
      testWidgets('pager30 ${view.size}@${view.dpr} scale=$factor', (t) async {
        t.view.physicalSize = view.size;
        t.view.devicePixelRatio = view.dpr;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        final local = Directory.systemTemp.createTempSync(
          'library-pager-scale-',
        );
        addTearDown(() => local.deleteSync(recursive: true));
        for (final file in Directory(
          'test/fixtures/library-pager30',
        ).listSync().whereType<File>()) {
          file.copySync('${local.path}/${file.uri.pathSegments.last}');
        }
        final h = await createHarnessForWidgets(
          t,
          reuseDirectory: local,
          collections: (p) => CollectionsStore(path: p.collectionsFile),
        );
        h.controller.collections.active = true;
        await t.runAsync(() => h.controller.collections.idle);
        expect(h.controller.apps, hasLength(30));
        expect(
          h.controller.libraryFolders(LibraryGroupMode.console),
          hasLength(19),
        );
        final nodes = <String, FocusNode>{};
        addTearDown(() {
          for (final node in nodes.values) {
            node.dispose();
          }
        });
        final metrics = HomeDeckMetrics.of(view.size / view.dpr);
        String? open;
        String? selected;
        var mode = LibraryGroupMode.console;
        var pins = 0;
        late StateSetter update;
        // LibraryView starts real icon reads (ArtFileImage) in the fake-async
        // zone. Left pending they keep files in [local] open, which Windows
        // refuses to delete (errno 32), and hold the shared decode slots for
        // later cases. Unmount and finish them inside the body, also when an
        // expectation fails, before the LIFO tear-down deletes [local].
        expect(ArtFileImage.decodesInFlight, 0);
        try {
          await t.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: StatefulBuilder(
                  builder: (context, setState) {
                    update = setState;
                    return Align(
                      alignment: Alignment.topLeft,
                      child: SizedBox(
                        width: view.size.width / view.dpr - 24 * metrics.scale,
                        height:
                            view.size.height / view.dpr - 176 * metrics.scale,
                        child: LibraryView(
                          controller: h.controller,
                          metrics: metrics,
                          mode: mode,
                          focusedId: selected,
                          hoveredId: null,
                          onFocus: (id) => update(() => selected = id),
                          onHover: (_) {},
                          onLaunch: (_) =>
                              fail('Inert Library control must not launch'),
                          onAdd: () => fail('Must not open Add'),
                          onMode: (value) => update(() => mode = value),
                          focusNodeFor: (id) =>
                              nodes.putIfAbsent(id, FocusNode.new),
                          openFolderTitle: open,
                          onOpenFolder: (title) => update(() {
                            open = title;
                            selected = 'app-1';
                          }),
                          onCloseFolder: () => update(() {
                            open = null;
                            selected = null;
                          }),
                          onPinToHome: () => pins++,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          );
          await t.pump();
          // Retain the mounted Library while the platform text setting changes.
          t.platformDispatcher.textScaleFactorTestValue = factor;
          await t.pump();
          await t.pump();
          for (final value in LibraryGroupMode.values) {
            final chip = find.byKey(Key('library-mode-${value.name}'));
            await t.ensureVisible(chip);
            await t.pump();
            await t.tap(chip);
            await t.pump();
            expect(t.widget<ChoiceChip>(chip).selected, isTrue);
          }
          update(() => mode = LibraryGroupMode.console);
          await t.pump();
          for (final route in ['root', 'folder']) {
            if (route == 'folder') {
              update(() {
                open = 'Native';
                selected = 'app-1';
              });
              await t.pump();
              await t.pump();
            }
            final key = Key(
              route == 'root'
                  ? 'library-root-scroll'
                  : 'folder-interior-scroll',
            );
            final scrollable = find.descendant(
              of: find.byKey(key),
              matching: find.byType(Scrollable),
            );
            final position = t.state<ScrollableState>(scrollable).position;
            position.jumpTo(0);
            await t.pump();
            final extent = position.maxScrollExtent;
            if (factor == 1 && route == 'root') {
              expect(extent, view.size.width == 960 ? greaterThan(0) : 0);
            }
            t.binding.handlePointerEvent(
              PointerScrollEvent(
                position: t.getRect(scrollable).center,
                scrollDelta: const Offset(0, 480),
                kind: PointerDeviceKind.mouse,
              ),
            );
            await t.pump();
            expect(position.pixels, extent > 0 ? greaterThan(0) : 0);
            expect(t.takeException(), isNull);
            expect(
              MediaQuery.textScalerOf(t.element(find.byKey(key))).scale(10),
              factor * 10,
            );
            final pageKey = Key(
              '${route == 'root' ? 'library' : 'folder'}-page-label',
            );
            final pageBefore = t.widget<Text>(find.byKey(pageKey)).data;
            expect(
              pageBefore,
              startsWith('Page 1 of ${route == 'root' ? 2 : 4}'),
            );
            final pagerBefore = t.getRect(find.byKey(pageKey));
            update(() => selected = null);
            await t.pump();
            position.jumpTo(position.maxScrollExtent);
            await t.pump();
            update(
              () => selected = route == 'root'
                  ? folderFocusId('Native')
                  : 'app-1',
            );
            await t.pump();
            await t.pump();
            final tile = find.byKey(
              route == 'root'
                  ? const Key('folder-native')
                  : const ValueKey('tile-app-1'),
            );
            final bounds = t.getRect(tile);
            final viewport = t.getRect(scrollable).inflate(0.5);
            expect(
              viewport.contains(bounds.topLeft) &&
                  viewport.contains(bounds.bottomRight),
              isTrue,
              reason: '$bounds outside $viewport after selection recovery',
            );
            expect(t.getRect(find.byKey(pageKey)), pagerBefore);
            expect(t.widget<Text>(find.byKey(pageKey)).data, pageBefore);
            update(
              () => selected = route == 'root'
                  ? folderFocusId('Shelf 18')
                  : 'app-30',
            );
            await t.pump();
            await t.pump();
            expect(
              t.widget<Text>(find.byKey(pageKey)).data,
              startsWith('Page ${route == 'root' ? 2 : 4} of'),
            );
            position.jumpTo(0);
            await t.pump();
            final cta = find.byKey(const Key('library-pin-home-cta'));
            await t.ensureVisible(cta);
            await t.pump();
            await t.tap(cta);
            await t.pump();
          }
          expect(find.byType(FolderTile), findsNothing);
          expect(pins, 2);
          expect(h.adapter.launchCount, 0);
          // The checked-in fixture must remain inert and unchanged by the test.
          final data = jsonDecode(
            File('test/fixtures/library-pager30/library.json')
                .readAsStringSync(),
          ) as Map;
          expect(
            (data['apps'] as List).every(
              (app) => (app['targets'] as Map).isEmpty,
            ),
            isTrue,
          );
        } finally {
          await t.pumpWidget(const SizedBox.shrink());
          await drainArtDecodes(t);
        }
      });
    }
  }
}
