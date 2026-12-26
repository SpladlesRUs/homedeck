import 'dart:io';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:homedeck/ui/platform_folder.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/notifications.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_harness.dart';

void main() {
  for (final small in [false, true]) {
    for (final factor in [2.0, 2.25]) {
      testWidgets('retained phases small=$small factor=$factor', (t) async {
        t.view.physicalSize = small
            ? const Size(960, 600)
            : const Size(1280, 800);
        t.view.devicePixelRatio = small ? 1.5 : 1;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        final local = Directory.systemTemp.createTempSync('retained-phases-');
        addTearDown(() => local.deleteSync(recursive: true));
        for (final file in Directory(
          'test/fixtures/library-scale-one-app',
        ).listSync().whereType<File>()) {
          file.copySync('${local.path}/${file.uri.pathSegments.last}');
        }
        final library = File('${local.path}/library.json');
        final data =
            jsonDecode(library.readAsStringSync()) as Map<String, dynamic>;
        const target = r'C:\Synthetic\LibraryIdentity.exe';
        data['apps'][0]['targets'] = {
          'windows': windowsTarget(target).toJson(),
        };
        library.writeAsStringSync(jsonEncode(data));
        final h = await createHarnessForWidgets(
          t,
          reuseDirectory: local,
          notifications: (p) =>
              NotificationsStore(path: p.notificationsFile)..active = true,
        );
        await t.runAsync(() => h.controller.notifications.idle);
        await pumpHomeDeck(t, h);
        await t.tap(find.byKey(const Key('home-empty-cta')));
        await t.pump();
        t.platformDispatcher.textScaleFactorTestValue = factor;
        await t.pump();
        await t.pump(const Duration(milliseconds: 1000));
        expect(find.byKey(const Key('home-empty')), findsNothing);
        expect(
          MediaQuery.textScalerOf(
            t.element(find.byKey(const Key('library-mode-console'))),
          ).scale(10),
          factor * 10,
        );
        expect(h.adapter.launchCount, 0);
        for (final mode in ['store', 'console']) {
          final chip = find.byKey(Key('library-mode-$mode'));
          await t.ensureVisible(chip);
          await t.pump(const Duration(milliseconds: 400));
          await t.tap(chip);
          await t.pump();
          expect(t.widget<ChoiceChip>(chip).selected, isTrue);
          expect(h.adapter.launchCount, 0);
        }
        // A taller header can leave the grid just past the scroll viewport:
        // built in the cache extent but offstage until revealed.
        final folder = find.byType(FolderTile, skipOffstage: false).first;
        await t.ensureVisible(folder);
        await t.pump(const Duration(milliseconds: 400));
        await t.tap(
          find.descendant(
            of: folder,
            matching: find.text(t.widget<FolderTile>(folder).title),
          ),
        );
        await t.pump();
        expect(find.byKey(const Key('folder-interior')), findsOneWidget);
        expect(h.adapter.launchCount, 0);
        expect(
          MediaQuery.textScalerOf(
            t.element(find.byKey(const Key('folder-interior'))),
          ).scale(10),
          factor * 10,
        );
        await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await t.pump();
        expect(h.adapter.launchCount, 0);
        final tile = find.byKey(
          const ValueKey('tile-inert-notifications-seed'),
        );
        await t.ensureVisible(tile);
        await t.pump(const Duration(milliseconds: 400));
        await t.tap(tile);
        await t.pump();
        expect(h.adapter.launchCount, 1);
        expect(h.adapter.launched.single.value, target);
      });
    }
  }
}
