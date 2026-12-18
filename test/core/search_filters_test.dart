import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/global_search.dart';
import 'package:homedeck/core/library_groups.dart';
import 'package:homedeck/core/models/app_platform.dart';
import 'package:homedeck/core/models/app_record.dart';
import 'package:homedeck/core/models/game_source.dart';
import 'package:homedeck/core/models/launch_target.dart';
import 'package:homedeck/core/models/tile_kind.dart';

AppRecord _app(
  String id,
  String name, {
  Storefront? store,
  ConsoleSystem? console,
}) => AppRecord(
  id: id,
  displayName: name,
  position: 0,
  iconRef: 'icons/$id.png',
  kind: console == null ? TileKind.native : TileKind.emulated,
  store: store,
  console: console,
  targets: {
    AppPlatform.windows: LaunchTarget(
      platform: AppPlatform.windows,
      kind: LaunchTargetKind.windowsExecutable,
      value: 'C:\\Games\\$id.exe',
    ),
  },
);

final _moonKart = _app('g1', 'Moon Kart', store: Storefront.steam);
final _moonRacer = _app('g2', 'Moon Racer', store: Storefront.epic);
final _hades = _app('g3', 'Hades', store: Storefront.steam);
final _moonQuest = _app('g4', 'Moon Quest', console: ConsoleSystem.snes);

/// Store-mode Library: Steam, Epic, Emulated, plus two collections.
List<SearchHit> _index() => buildSearchIndex(
  groupLibrary([
    _moonKart,
    _moonRacer,
    _hades,
    _moonQuest,
  ], mode: LibraryGroupMode.store),
  collections: [
    LibrarySection(
      title: 'Moon Picks',
      collectionId: 'c1',
      apps: [_moonRacer, _moonKart],
    ),
    LibrarySection(title: 'Couch', collectionId: 'c2', apps: [_hades]),
    LibrarySection(title: 'Empty One', collectionId: 'c3', apps: const []),
  ],
  hasCover: (app) => app.id != 'g2',
);

List<String> _titles(List<SearchHit> hits) => [
  for (final hit in hits) hit.title,
];

const _steam = SearchFilter(SearchFilterKind.store, 'Steam');
const _epic = SearchFilter(SearchFilterKind.store, 'Epic');
const _snes = SearchFilter(SearchFilterKind.platform, 'SNES');

void main() {
  group('collections as results', () {
    test('one hit per collection, after the folders and games', () {
      final index = _index();
      final collections = [
        for (final hit in index)
          if (hit.isCollection) hit,
      ];
      expect(_titles(collections), ['Moon Picks', 'Couch', 'Empty One']);
      expect(index.last.title, 'Empty One');
      final picks = collections.first;
      expect(picks.isFolder, isTrue);
      expect(picks.collectionId, 'c1');
      expect(picks.kindLabel, 'Collection');
      expect(picks.id, folderFocusId('Moon Picks'));
      expect(picks.subtitle, 'Collection · 2 games');
      expect(collections[1].subtitle, 'Collection · 1 game');
      // The first game with art is the cover (Moon Racer has none here).
      expect(picks.coverApp?.id, 'g1');
      expect(picks.app, isNull);
      expect(collections.last.coverApp, isNull);
    });

    test('ranked by the same rules as games and folders', () {
      final index = _index();
      // Prefix matches keep Library order; the collection comes last.
      expect(_titles(filterSearchIndex(index, 'moon')), [
        'Moon Kart',
        'Moon Racer',
        'Moon Quest',
        'Moon Picks',
      ]);
      // Exact beats prefix.
      expect(
        _titles(filterSearchIndex(index, 'moon picks')).first,
        'Moon Picks',
      );
      expect(
        searchMatchOf(index.firstWhere((h) => h.title == 'Couch'), 'cuoch'),
        SearchMatch.fuzzy,
      );
      // Initials and typos.
      expect(_titles(filterSearchIndex(index, 'mp')), [
        // Initials beat a contains match ("eMPty one").
        'Moon Picks',
        'Empty One',
      ]);
      expect(_titles(filterSearchIndex(index, 'mooon pick')), ['Moon Picks']);
      expect(_titles(filterSearchIndex(index, 'couch')), ['Couch']);
    });
  });

  group('store / platform filters', () {
    test('offered in store then console order, only when present', () {
      final filters = searchFiltersOf(_index());
      expect(filters, [_steam, _epic, _snes]);
      expect(filters.map((f) => f.label), isNot(contains('Emulated')));
      expect(filters.map((f) => f.label), isNot(contains('Native')));
      expect(searchFiltersOf(const []), isEmpty);
    });

    test('a filter narrows to its games; folders and collections drop', () {
      final index = _index();
      expect(_titles(filterSearchIndex(index, '', filter: _steam)), [
        'Hades',
        'Moon Kart',
      ]);
      expect(_titles(filterSearchIndex(index, 'moon', filter: _steam)), [
        'Moon Kart',
      ]);
      expect(_titles(filterSearchIndex(index, 'moon', filter: _snes)), [
        'Moon Quest',
      ]);
      expect(filterSearchIndex(index, 'hades', filter: _epic), isEmpty);
      expect(
        filterSearchIndex(index, '', filter: _epic).any((hit) => hit.isFolder),
        isFalse,
      );
    });

    test('session: LB / RB cycle through All, empty query + filter lists '
        'the store, no recent list while filtered', () {
      final session = SearchSession(
        buildIndex: _index,
        debounce: Duration.zero,
        recent: const ['moon'],
      );
      addTearDown(session.dispose);
      expect(session.recentMode, isTrue);
      expect(session.cycleFilter(1), isTrue);
      expect(session.filter, _steam);
      expect(session.recentMode, isFalse);
      expect(_titles(session.results), ['Hades', 'Moon Kart']);
      expect(session.status, endsWith('mode=results filter=Steam'));
      session.cycleFilter(1);
      session.cycleFilter(1);
      expect(session.filter, _snes);
      session.cycleFilter(1);
      expect(session.filter, isNull);
      expect(session.recentMode, isTrue);
      expect(session.status, endsWith('recent=1 mode=recent'));
      session.cycleFilter(-1);
      expect(session.filter, _snes);
      expect(session.setFilter(null), isTrue);
      expect(session.setFilter(null), isFalse);
    });

    test('session: chips focus from the first row, move, pick and clear', () {
      final session = SearchSession(
        buildIndex: _index,
        debounce: Duration.zero,
      );
      addTearDown(session.dispose);
      expect(session.focusChips(), isTrue);
      expect(session.status, endsWith('mode=results chip=All'));
      expect(session.moveChip(-1), isFalse);
      expect(session.moveChip(1), isTrue);
      expect(session.moveChip(1), isTrue);
      expect(session.focusedChipLabel, 'Epic');
      expect(session.pickChip(), isTrue);
      expect(session.filter, _epic);
      expect(session.status, endsWith('filter=Epic chip=Epic'));
      expect(_titles(session.results), ['Moon Racer']);
      session.leaveChips();
      expect(session.status, endsWith('filter=Epic'));
      session.focusChips();
      expect(session.chipIndex, 2);
      expect(session.pickChip(0), isTrue);
      expect(session.filter, isNull);
      // The keyboard takes the D-pad back.
      session.showKeyboard();
      expect(session.chipsFocused, isFalse);
      expect(session.focusChips(), isFalse);
    });

    test('a starting filter that no longer exists is dropped; reindex drops '
        'one whose games left', () {
      var apps = [_moonKart, _moonRacer];
      final session = SearchSession(
        buildIndex: () =>
            buildSearchIndex(groupLibrary(apps, mode: LibraryGroupMode.store)),
        filter: _snes,
      );
      addTearDown(session.dispose);
      expect(session.filter, isNull);
      session.setFilter(_epic);
      expect(_titles(session.results), ['Moon Racer']);
      apps = [_moonKart];
      session.reindex();
      expect(session.filter, isNull);
      expect(session.filters, [_steam]);
    });
  });
}
