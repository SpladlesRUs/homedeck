import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/global_search.dart';
import 'package:homedeck/core/library_groups.dart';
import 'package:homedeck/core/models/app_platform.dart';
import 'package:homedeck/core/models/app_record.dart';
import 'package:homedeck/core/models/launch_target.dart';

AppRecord _app(String id, String name) => AppRecord(
  id: id,
  displayName: name,
  position: 0,
  iconRef: 'icons/$id.png',
  targets: {
    AppPlatform.windows: LaunchTarget(
      platform: AppPlatform.windows,
      kind: LaunchTargetKind.windowsExecutable,
      value: 'C:\\Games\\$id.exe',
    ),
  },
);

List<SearchHit> _index(List<String> titles, {String folder = 'Steam'}) =>
    buildSearchIndex([
      LibrarySection(
        title: folder,
        apps: [for (var i = 0; i < titles.length; i++) _app('g$i', titles[i])],
      ),
    ]);

List<String> _titles(List<SearchHit> hits) => [
  for (final hit in hits)
    if (!hit.isFolder) hit.title,
];

String? _first(List<SearchHit> index, String query) {
  final titles = _titles(filterSearchIndex(index, query));
  return titles.isEmpty ? null : titles.first;
}

const _library = [
  'Hades',
  'Armored Core VI',
  'Armello',
  'Kindergarten',
  'Kingdom Two Crowns',
  'Thronefall',
  'The Binding of Isaac: Rebirth',
  'Binding Blade',
  'Isaac Newton Simulator',
  'Pokémon Legends: Arceus',
  'Half-Life 2',
  'Baba Is You',
  'Moon Kart',
  'Sun Kart',
  'Celeste',
  'Cities: Skylines',
  'Crusader Kings III',
];

void main() {
  final index = _index(_library);

  group('typos', () {
    test('a missing, extra, wrong or swapped letter finds the game first', () {
      expect(_first(index, 'armelo'), 'Armello');
      expect(_first(index, 'kindom'), 'Kingdom Two Crowns');
      expect(_first(index, 'thronfall'), 'Thronefall');
      expect(_first(index, 'bindng isaac'), 'The Binding of Isaac: Rebirth');
      expect(_first(index, 'celeset'), 'Celeste'); // swapped
      expect(_first(index, 'hadez'), 'Hades'); // wrong letter
      expect(_first(index, 'cellesste'), 'Celeste'); // two extra (9 letters)
    });

    test('short words get no typo budget', () {
      expect(searchTypoBudget(3), 0);
      expect(searchTypoBudget(4), 1);
      expect(searchTypoBudget(8), 1);
      expect(searchTypoBudget(9), 2);
      expect(filterSearchIndex(index, 'hdx'), isEmpty);
      // "sun kart" stays exact: "sun" may not drift to "moon".
      expect(_titles(filterSearchIndex(index, 'sun kart')), ['Sun Kart']);
    });

    test('unrelated titles stay out', () {
      expect(_titles(filterSearchIndex(index, 'armelo')), ['Armello']);
      expect(_titles(filterSearchIndex(index, 'thronfall')), ['Thronefall']);
      expect(filterSearchIndex(index, 'zzzzzz'), isEmpty);
    });
  });

  group('initials and word starts', () {
    test('initials find the game', () {
      expect(_first(index, 'boi'), 'The Binding of Isaac: Rebirth');
      expect(_first(index, 'tboi'), 'The Binding of Isaac: Rebirth');
      expect(_first(index, 'hl2'), 'Half-Life 2');
      expect(_first(index, 'cki'), 'Crusader Kings III');
    });

    test('a later word start ranks above a match inside a word', () {
      final hits = _titles(filterSearchIndex(index, 'isaac'));
      // Prefix (Isaac Newton) first, then word start (Binding of Isaac).
      expect(hits.take(2), [
        'Isaac Newton Simulator',
        'The Binding of Isaac: Rebirth',
      ]);
      expect(
        searchMatchOf(
          index.firstWhere((h) => h.title.startsWith('The Binding')),
          'isaac',
        ),
        SearchMatch.wordStart,
      );
    });

    test('every query word starting a title word is a word-start match', () {
      final binding = index.firstWhere((h) => h.title.startsWith('The Bin'));
      expect(searchMatchOf(binding, 'bind isaac'), SearchMatch.wordStart);
      expect(searchMatchOf(binding, 'isaac bind'), SearchMatch.wordStart);
      expect(_first(index, 'bind isaac'), 'The Binding of Isaac: Rebirth');
    });
  });

  group('accents', () {
    test('plain letters find accented titles and back', () {
      expect(_first(index, 'pokemon'), 'Pokémon Legends: Arceus');
      expect(_first(index, 'pokémon'), 'Pokémon Legends: Arceus');
      expect(_first(index, 'POKÉMON'), 'Pokémon Legends: Arceus');
      final cafe = _index(['Café International', 'Ñandú Run', 'Straße']);
      expect(_first(cafe, 'cafe'), 'Café International');
      expect(_first(cafe, 'nandu'), 'Ñandú Run');
      expect(_first(cafe, 'ñandú'), 'Ñandú Run');
      expect(_first(cafe, 'strasse'), 'Straße');
    });

    test('searchKeyOf folds accents but keeps other scripts', () {
      expect(searchKeyOf('Pokémon: Été'), 'pokemonete');
      expect(searchKeyOf('Ведьмак 3'), 'ведьмак3');
      expect(searchKeyOf('Half-Life 2'), 'halflife2');
    });
  });

  group('ordering guarantees', () {
    test('exact > prefix > word start > initials > contains > fuzzy', () {
      final hits = _index([
        'Zest Kart', // word start
        'Bokart', // contains
        'Kort Racing', // fuzzy (one typo)
        'Kick Ass Racing Team', // initials "kart"
        'Speed Kart', // word start
        'Kart Racer', // prefix
        'Kart', // exact
      ]);
      expect(_titles(filterSearchIndex(hits, 'kart')), [
        'Kart',
        'Kart Racer',
        'Zest Kart',
        'Speed Kart',
        'Kick Ass Racing Team',
        'Bokart',
        'Kort Racing',
      ]);
      SearchMatch? of(String title) =>
          searchMatchOf(hits.firstWhere((h) => h.title == title), 'kart');
      expect(of('Kart'), SearchMatch.exact);
      expect(of('Kart Racer'), SearchMatch.prefix);
      expect(of('Speed Kart'), SearchMatch.wordStart);
      expect(of('Kick Ass Racing Team'), SearchMatch.initials);
      expect(of('Bokart'), SearchMatch.contains);
      expect(of('Kort Racing'), SearchMatch.fuzzy);
    });

    test('an exact or prefix hit always beats any fuzzy one', () {
      final hits = _index(['Kingdom Rush', 'Kindom']);
      expect(_titles(filterSearchIndex(hits, 'kindom')), [
        'Kindom',
        'Kingdom Rush',
      ]);
      final prefix = _index(['Armello', 'Armel']);
      expect(_titles(filterSearchIndex(prefix, 'armel')), ['Armel', 'Armello']);
    });

    test('fewer typos first, then Library order', () {
      final hits = _index(['Thronfal', 'Thronefall', 'Thronefal']);
      // "thronfall": Thronefall and Thronfal are one typo away, Thronefal
      // two.
      final ranked = _titles(filterSearchIndex(hits, 'thronfall'));
      expect(ranked.take(2).toSet(), {'Thronefall', 'Thronfal'});
      expect(ranked.last, 'Thronefal');
    });

    test('ties keep Library order (M70)', () {
      final hits = _index(['Moon Kart', 'Sun Kart', 'Moon Kart Turbo']);
      expect(_titles(filterSearchIndex(hits, 'kart')), [
        'Moon Kart',
        'Sun Kart',
        'Moon Kart Turbo',
      ]);
    });
  });

  test('1000 titles: each keystroke filters well under 50 ms', () {
    const words = [
      'dark',
      'souls',
      'kingdom',
      'crowns',
      'legend',
      'zelda',
      'star',
      'wars',
      'racing',
      'moon',
      'sun',
      'binding',
      'isaac',
      'hollow',
      'knight',
      'city',
      'skylines',
      'tactics',
      'farm',
      'simulator',
      'galaxy',
      'quest',
      'dragon',
      'pokémon',
      'final',
      'fantasy',
    ];
    final titles = [
      for (var i = 0; i < 1000; i++)
        '${words[i % words.length]} ${words[(i * 7 + 3) % words.length]} '
            '${i % 9 == 0 ? 'the ' : ''}${words[(i * 13 + 5) % words.length]} '
            '${i % 50}',
    ];
    final big = _index(titles);
    const queries = [
      't',
      'th',
      'thr',
      'thro',
      'thron',
      'thronf',
      'thronfa',
      'thronfal',
      'thronfall',
      'kindom',
      'bindng isaac',
      'pokemon',
      'drgaon quets',
      'xyzzyq',
    ];
    // Warm up the JIT.
    for (final q in queries) {
      filterSearchIndex(big, q);
    }
    final watch = Stopwatch();
    var worst = Duration.zero;
    for (final q in queries) {
      watch
        ..reset()
        ..start();
      filterSearchIndex(big, q);
      watch.stop();
      if (watch.elapsed > worst) {
        worst = watch.elapsed;
      }
    }
    // printOnFailure keeps the number in CI logs when it regresses.
    printOnFailure('worst keystroke: ${worst.inMicroseconds} µs');
    expect(worst, lessThan(const Duration(milliseconds: 50)));
    expect(_first(big, 'kindom'), startsWith('kingdom'));
  });
}
