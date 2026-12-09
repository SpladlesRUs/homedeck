import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/models/game_source.dart';
import 'package:homedeck/ui/branding.dart';
import 'package:homedeck/ui/library_empty_view.dart';
import 'package:homedeck/ui/library_view.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_harness.dart';

void main() {
  testWidgets(
    'empty scan retains the owner that restores the native rescan peer',
    (tester) async {
      final harness = await createHarnessForWidgets(tester);
      const channel = MethodChannel('homedeck/win32');
      final visibility = <bool>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        if (call.method == 'setEmptyRescanPeer') {
          visibility.add((call.arguments as Map)['visible'] as bool);
        }
        return null;
      });
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          null,
        ),
      );
      var invokes = 0;
      final nodes = <String, FocusNode>{};
      addTearDown(() {
        for (final node in nodes.values) {
          node.dispose();
        }
      });
      void rescan() => invokes++;
      Future<void> render(bool busy) => tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LibraryView(
              controller: harness.controller,
              metrics: HomeDeckMetrics.of(const Size(1280, 800)),
              mode: LibraryGroupMode.store,
              focusedId: null,
              hoveredId: null,
              onFocus: (_) {},
              onHover: (_) {},
              onLaunch: (_) {},
              onAdd: () {},
              onMode: (_) {},
              focusNodeFor: (id) => nodes.putIfAbsent(id, FocusNode.new),
              onRescanAll: rescan,
              rescanning: busy,
            ),
          ),
        ),
      );

      await render(false);
      final owner = tester.state(find.byType(LibraryEmptyView));
      await tester.tap(find.byKey(const Key('library-empty-rescan')));
      await render(true);
      await render(false); // First scan added zero games.

      if (Platform.isWindows) {
        expect(
          visibility.last,
          isTrue,
          reason:
              'A disposed old owner must not hide the restored native peer: $visibility',
        );
      }
      expect(tester.state(find.byType(LibraryEmptyView)), same(owner));
      expect(harness.controller.apps, isEmpty);
      await tester.tap(find.byKey(const Key('library-empty-rescan')));
      expect(invokes, 2);
      await render(true);
      await addSampleAppsForWidgets(tester, harness, count: 2);
      await render(
        false,
      ); // Second scan populated without any native UIA query.
      expect(harness.controller.apps, hasLength(2));
      expect(find.byType(LibraryEmptyView), findsNothing);
      if (Platform.isWindows) {
        expect(visibility.last, isFalse);
      }
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
