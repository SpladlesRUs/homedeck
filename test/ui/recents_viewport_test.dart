import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/models/app_record.dart';
import 'package:homedeck/ui/recents_panel.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('bottom Recents row stays visible on every live resize frame', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 560);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final apps = List.generate(
      20,
      (i) => AppRecord(id: 'app-$i', displayName: 'Game $i', position: i),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: RecentsPanel(scale: 1, selected: 19, apps: apps, onClose: () {}),
      ),
    );
    await tester.pumpAndSettle();
    for (var cycle = 0; cycle < 7; cycle++) {
      for (final height in [680.0, 800.0, 680.0, 560.0]) {
        // Inject the transient out-of-range position that live native resize
        // can leave behind. Default physics defers it to ballistic recovery.
        // This is synthetic scroll-state coverage, not native qualification.
        final position = tester
            .state<ScrollableState>(find.byType(Scrollable))
            .position;
        position.correctPixels(position.maxScrollExtent + 58);
        tester.view.physicalSize = Size(1280, height);
        for (var frame = 0; frame < 70; frame++) {
          late Rect viewport;
          late Rect row;
          // Sample the completed layout before reveal callbacks registered
          // during this frame can repair it for a later paint.
          WidgetsBinding.instance.addPostFrameCallback((_) {
            viewport = tester.getRect(find.byType(SingleChildScrollView));
            row = tester.getRect(find.byKey(const Key('recents-line-19')));
          });
          WidgetsBinding.instance.scheduleFrame();
          await tester.pump(const Duration(milliseconds: 16));
          expect(
            row.top,
            greaterThanOrEqualTo(viewport.top),
            reason: 'cycle=$cycle height=$height frame=$frame',
          );
          expect(
            row.bottom,
            lessThanOrEqualTo(viewport.bottom),
            reason: 'cycle=$cycle height=$height frame=$frame',
          );
        }
      }
    }
  });
  for (final change in ['open', 'resize', 'text scale']) {
    testWidgets('Recents reveals the selected row after $change', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final apps = List.generate(
        20,
        (i) => AppRecord(
          id: 'app-$i',
          displayName: 'A long game title that wraps onto two lines $i',
          position: i,
        ),
      );
      final launches = <AppRecord>[];
      Future<void> show(int selected, {double textScale = 1}) async {
        await tester.pumpWidget(
          MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(textScale)),
              child: child!,
            ),
            home: RecentsPanel(
              scale: 1,
              apps: apps,
              selected: selected,
              onClose: () {},
              onLaunch: launches.add,
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      void expectVisible(int index) {
        final viewport = tester.getRect(find.byType(SingleChildScrollView));
        final row = tester.getRect(find.byKey(Key('recents-line-$index')));
        expect(row.top, greaterThanOrEqualTo(viewport.top));
        expect(row.bottom, lessThanOrEqualTo(viewport.bottom));
      }

      if (change == 'open') {
        await show(15);
        expectVisible(15);
      } else {
        await show(0);
        await show(change == 'text scale' ? 15 : 6);
        expectVisible(change == 'text scale' ? 15 : 6);
        if (change == 'resize') {
          tester.view.physicalSize = const Size(1280, 480);
          await tester.pumpAndSettle();
        } else {
          await show(15, textScale: 2.5);
        }
        expectVisible(change == 'text scale' ? 15 : 6);
      }
      expect(launches, isEmpty);
      final target = change == 'resize' ? 6 : 15;
      await tester.tap(find.byKey(Key('recents-line-$target')));
      await tester.pump();
      expect(launches, [apps[target]]);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
