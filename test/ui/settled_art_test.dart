import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/ui/settled_art.dart';

Widget _host(String key, int data, List<String> built) => Directionality(
  textDirection: TextDirection.ltr,
  child: SettledArt<int>(
    settleKey: key,
    data: data,
    builder: (context, shownKey, shown) {
      built.add('$shownKey:$shown');
      return AnimatedSwitcher(
        duration: const Duration(milliseconds: 280),
        layoutBuilder: newestOutgoingLayout,
        child: SizedBox(key: ValueKey(shownKey), width: 10, height: 10),
      );
    },
  ),
);

int _layers(WidgetTester tester) => find
    .byWidgetPredicate((w) => w is SizedBox && w.key is ValueKey)
    .evaluate()
    .length;

void main() {
  testWidgets('first key shows immediately; a new key waits for focus to '
      'settle', (tester) async {
    final built = <String>[];
    await tester.pumpWidget(_host('a', 1, built));
    expect(built.last, 'a:1');

    await tester.pumpWidget(_host('b', 2, built));
    expect(built.last, 'a:1');
    await tester.pump(artSettleDelay - const Duration(milliseconds: 1));
    expect(built.last, 'a:1');
    await tester.pump(const Duration(milliseconds: 1));
    expect(built.last, 'b:2');
  });

  testWidgets('a D-pad sweep only swaps once, to where focus lands', (
    tester,
  ) async {
    final built = <String>[];
    await tester.pumpWidget(_host('g0', 0, built));
    for (var i = 1; i <= 20; i++) {
      await tester.pumpWidget(_host('g$i', i, built));
      await tester.pump(const Duration(milliseconds: 60));
    }
    expect(built.where((b) => b != 'g0:0'), isEmpty);
    await tester.pump(artSettleDelay);
    expect(built.last, 'g20:20');
    expect(built.toSet(), {'g0:0', 'g20:20'});
  });

  testWidgets('returning to the shown key cancels the pending swap and '
      'passes fresh data through', (tester) async {
    final built = <String>[];
    await tester.pumpWidget(_host('a', 1, built));
    await tester.pumpWidget(_host('b', 2, built));
    await tester.pumpWidget(_host('a', 3, built));
    expect(built.last, 'a:3');
    await tester.pump(artSettleDelay * 2);
    expect(built.last, 'a:3');
  });

  testWidgets('at most one outgoing layer fades under the current one', (
    tester,
  ) async {
    final built = <String>[];
    await tester.pumpWidget(_host('g0', 0, built));
    for (var i = 1; i <= 5; i++) {
      await tester.pumpWidget(_host('g$i', i, built));
      await tester.pump(artSettleDelay);
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(_layers(tester), lessThanOrEqualTo(2));
    await tester.pump(const Duration(milliseconds: 400));
    expect(_layers(tester), 1);
  });
}
