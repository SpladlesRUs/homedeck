import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/home_layouts.dart';
import 'package:homedeck/core/models/app_platform.dart';
import 'package:homedeck/core/models/app_record.dart';
import 'package:homedeck/core/models/launch_target.dart';

AppRecord _app(String id) => AppRecord(
  id: id,
  displayName: 'Game $id',
  position: 0,
  targets: {
    AppPlatform.windows: LaunchTarget(
      platform: AppPlatform.windows,
      kind: LaunchTargetKind.windowsExecutable,
      value: 'C:\\Games\\$id.exe',
    ),
  },
);

void main() {
  test('unknown layouts load as standard', () {
    expect(normalizeHomeLayout('XMB'), 'xmb');
    expect(normalizeHomeLayout(' carousel '), 'carousel');
    expect(normalizeHomeLayout('grid'), 'standard');
    expect(normalizeHomeLayout(null), 'standard');
  });

  test('carousel steps stop at both ends, for single steps and pages', () {
    expect(carouselStep(0, 10, -1), isNull);
    expect(carouselStep(0, 10, 1), 1);
    expect(carouselStep(9, 10, 1), isNull);
    expect(carouselStep(2, 10, kCarouselPageStep), 7);
    expect(carouselStep(7, 10, kCarouselPageStep), 9);
    expect(carouselStep(9, 10, kCarouselPageStep), isNull);
    expect(carouselStep(3, 10, -kCarouselPageStep), 0);
    expect(carouselStep(0, 0, 1), isNull);
  });

  test('XMB categories: Home, Recents, Library folders, Settings', () {
    final a = _app('a');
    final b = _app('b');
    final c = _app('c');
    final categories = buildXmbCategories(
      pins: [a],
      recents: [b],
      sections: [
        ('Steam', [a, b]),
        ('Empty', const []),
        ('Start Menu', [c]),
      ],
    );
    expect(
      [for (final cat in categories) cat.id],
      ['home', 'recents', 'library:Steam', 'library:Start Menu', 'settings'],
    );
    expect(categories.last.items.first.id, '${xmbActionPrefix}settings');
    expect(isXmbActionId(categories.last.items.first.id), isTrue);
    // Home pins win, then Recents, then the folder.
    expect(xmbLocate(categories, 'a'), (category: 0, item: 0));
    expect(xmbLocate(categories, 'b'), (category: 1, item: 0));
    expect(xmbLocate(categories, 'c'), (category: 3, item: 0));
    expect(xmbLocate(categories, 'zzz'), isNull);

    final bare = buildXmbCategories(pins: [], recents: [], sections: []);
    expect([for (final cat in bare) cat.id], ['settings']);
  });

  test('home-layout-state Name', () {
    expect(
      homeLayoutStatus(
        layout: 'xmb',
        category: 'library:Start Menu',
        focusId: 'a',
        index: 2,
        total: 5,
        title: 'Game a',
      ),
      'layout=xmb category=library:Start_Menu focus=a index=2/5 game=Game a',
    );
    expect(
      homeLayoutStatus(layout: 'carousel', focusId: null, index: 0, total: 0),
      'layout=carousel focus=none index=0/0 game=',
    );
  });
}
