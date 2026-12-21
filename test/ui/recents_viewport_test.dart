import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/models/app_record.dart';
import 'package:homedeck/ui/recents_panel.dart';
import 'package:material_ui/material_ui.dart';

void main() {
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
