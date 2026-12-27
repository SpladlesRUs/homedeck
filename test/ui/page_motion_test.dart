import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/motion.dart';
import 'package:homedeck/ui/page_motion.dart';
import 'package:material_ui/material_ui.dart';

Widget _host({required int page, required String style, Object? context}) =>
    Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: SizedBox(
          width: 400,
          height: 300,
          child: PageMotion(
            page: page,
            pages: 3,
            label: 'test',
            style: style,
            context: context,
            child: Column(
              children: [
                SizedBox(
                  key: const Key('cell'),
                  width: 100,
                  height: 80,
                  child: Semantics(
                    label: 'cell $page',
                    child: const ColoredBox(color: Color(0xFF00FFFF)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

RenderPageMotion _render(WidgetTester tester) =>
    tester.renderObject<RenderPageMotion>(
      find.byWidgetPredicate((w) => w.runtimeType.toString() == '_PaintMotion'),
    );

void main() {
  final played = <String>[];
  setUp(() {
    played.clear();
    PageMotion.onPlayed = (where, style) => played.add('$where $style');
  });
  tearDown(() => PageMotion.onPlayed = null);

  for (final style in [kPageTransitionSlide, kPageTransitionPop]) {
    testWidgets('$style plays on a page change, paint-only: layout, hit test '
        'and semantics rectangles stay on the settled page', (tester) async {
      await tester.pumpWidget(_host(page: 0, style: style));
      final settled = tester.getRect(find.byKey(const Key('cell')));
      final semantics = tester.getSemantics(find.byKey(const Key('cell')));
      final settledSemantics = semantics.rect;
      expect(_render(tester).moving, isFalse);

      await tester.pumpWidget(_host(page: 1, style: style));
      await tester.pump(const Duration(milliseconds: 60));
      expect(_render(tester).moving, isTrue);
      expect(tester.getRect(find.byKey(const Key('cell'))), settled);
      expect(
        tester.getSemantics(find.byKey(const Key('cell'))).rect,
        settledSemantics,
      );
      // A tap at the settled centre still lands on the cell.
      final hit = HitTestResult();
      WidgetsBinding.instance.hitTestInView(
        hit,
        settled.center,
        tester.view.viewId,
      );
      expect(
        hit.path.any(
          (entry) =>
              entry.target is RenderBox &&
              entry.target ==
                  tester.renderObject(find.byKey(const Key('cell'))),
        ),
        isTrue,
      );
      expect(tester.layers.whereType<OpacityLayer>(), isNotEmpty);

      await tester.pump(kPageTransitionDuration);
      expect(_render(tester).moving, isFalse);
      expect(tester.layers.whereType<OpacityLayer>(), isEmpty);
      expect(played, ['test page=2/3 $style']);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Off never moves or composites', (tester) async {
    await tester.pumpWidget(_host(page: 0, style: kPageTransitionOff));
    await tester.pumpWidget(_host(page: 1, style: kPageTransitionOff));
    await tester.pump(const Duration(milliseconds: 60));
    expect(_render(tester).moving, isFalse);
    expect(tester.layers.whereType<OpacityLayer>(), isEmpty);
    expect(played, isEmpty);
  });

  testWidgets('a changed context (another folder or grouping) shows the new '
      'page at once', (tester) async {
    await tester.pumpWidget(
      _host(page: 0, style: kPageTransitionPop, context: 'console'),
    );
    await tester.pumpWidget(
      _host(page: 1, style: kPageTransitionPop, context: 'app'),
    );
    await tester.pump(const Duration(milliseconds: 60));
    expect(_render(tester).moving, isFalse);
    expect(played, isEmpty);
  });

  testWidgets('changing the style mid-transition finishes it at once', (
    tester,
  ) async {
    await tester.pumpWidget(_host(page: 0, style: kPageTransitionPop));
    await tester.pumpWidget(_host(page: 1, style: kPageTransitionPop));
    await tester.pump(const Duration(milliseconds: 40));
    expect(_render(tester).moving, isTrue);
    await tester.pumpWidget(_host(page: 1, style: kPageTransitionOff));
    expect(_render(tester).moving, isFalse);
  });

  testWidgets('paging back plays too; the same page does not', (tester) async {
    await tester.pumpWidget(_host(page: 2, style: kPageTransitionSlide));
    await tester.pumpWidget(_host(page: 2, style: kPageTransitionSlide));
    await tester.pump(const Duration(milliseconds: 40));
    expect(_render(tester).moving, isFalse);
    await tester.pumpWidget(_host(page: 1, style: kPageTransitionSlide));
    await tester.pump(const Duration(milliseconds: 40));
    expect(_render(tester).moving, isTrue);
    await tester.pump(kPageTransitionDuration);
    expect(played, ['test page=2/3 slide']);
  });
}
