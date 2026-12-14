import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/global_search.dart';
import 'package:homedeck/core/library_groups.dart';
import 'package:homedeck/core/models/app_record.dart';
import 'package:homedeck/core/models/app_platform.dart';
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
      value: 'C:\\Games\\$name.exe',
    ),
  },
);

List<LibrarySection> _sections() => [
  LibrarySection(
    title: 'Native',
    apps: [
      _app('a', 'Moon Kart'),
      _app('b', 'Half-Life'),
      _app('c', 'Sun Kart'),
      _app('d', 'Moon Kart Turbo'),
    ],
  ),
  LibrarySection(title: 'Steam', apps: [_app('e', "Assassin's Creed")]),
];

SearchSession _session({bool keyboard = false, Duration? debounce}) =>
    SearchSession(
      buildIndex: () => buildSearchIndex(_sections()),
      keyboardVisible: keyboard,
      debounce: debounce ?? Duration.zero,
    );

List<String> _titles(List<SearchHit> hits) => [for (final h in hits) h.title];

void main() {
  test('searchKeyOf ignores case, spaces and punctuation', () {
    expect(searchKeyOf('Half-Life 2'), 'halflife2');
    expect(searchKeyOf("Assassin's Creed"), 'assassinscreed');
    expect(searchKeyOf('  '), '');
  });

  test('index lists each folder before its games', () {
    final index = buildSearchIndex(_sections());
    expect(_titles(index), [
      'Native',
      'Moon Kart',
      'Half-Life',
      'Sun Kart',
      'Moon Kart Turbo',
      'Steam',
      "Assassin's Creed",
    ]);
    expect(index.first.isFolder, isTrue);
    expect(index.first.subtitle, 'Folder · 4');
    expect(index[1].app?.id, 'a');
  });

  test('filter: prefix matches first, then contains, Library order kept', () {
    final index = buildSearchIndex(_sections());
    expect(_titles(filterSearchIndex(index, 'kart')), [
      'Moon Kart',
      'Sun Kart',
      'Moon Kart Turbo',
    ]);
    expect(_titles(filterSearchIndex(index, 'moon kart')), [
      'Moon Kart',
      'Moon Kart Turbo',
    ]);
    expect(_titles(filterSearchIndex(index, 'half life')), ['Half-Life']);
    expect(_titles(filterSearchIndex(index, 'assassins')), [
      "Assassin's Creed",
    ]);
    expect(_titles(filterSearchIndex(index, 'steam')), ['Steam']);
    expect(filterSearchIndex(index, ''), hasLength(index.length));
  });

  testWidgets('typing is filtered after the debounce, not per keystroke', (
    tester,
  ) async {
    final session = _session(debounce: const Duration(milliseconds: 120));
    addTearDown(session.dispose);
    final total = session.results.length;
    session
      ..type('m')
      ..type('o');
    expect(session.query, 'mo');
    expect(session.results, hasLength(total));
    expect(session.filterPending, isTrue);
    await tester.pump(const Duration(milliseconds: 60));
    session.type('o');
    await tester.pump(const Duration(milliseconds: 100));
    expect(session.results, hasLength(total));
    await tester.pump(const Duration(milliseconds: 30));
    expect(session.filterPending, isFalse);
    expect(_titles(session.results), ['Moon Kart', 'Moon Kart Turbo']);
  });

  testWidgets('moving the result focus flushes a pending filter first', (
    tester,
  ) async {
    final session = _session(debounce: const Duration(seconds: 5));
    addTearDown(session.dispose);
    session.type('moon');
    expect(session.moveResult(1), isTrue);
    expect(session.focusedHit?.title, 'Moon Kart Turbo');
    expect(session.moveResult(1), isFalse);
  });

  test('status line for the search-state peer', () {
    final session = _session(keyboard: true);
    session.type('moon');
    session.flush();
    expect(
      session.status,
      'query=moon results=2 focused=Moon Kart keyboard=on key=q '
      'recent=0 mode=results',
    );
    session
      ..hideKeyboard()
      ..moveResult(1);
    expect(
      session.status,
      'query=moon results=2 focused=Moon Kart Turbo keyboard=off '
      'recent=0 mode=results',
    );
    session.type('zzz');
    session.flush();
    expect(
      session.status,
      'query=moonzzz results=0 focused= keyboard=off recent=0 mode=results',
    );
  });

  test('keyboard cursor: rows clamp the column, edges stop', () {
    final session = _session(keyboard: true);
    expect(session.focusedKey, 'q');
    expect(session.moveKey(TraversalDirection.left), isFalse);
    for (var i = 0; i < 9; i++) {
      session.moveKey(TraversalDirection.right);
    }
    expect(session.focusedKey, 'p');
    expect(session.moveKey(TraversalDirection.right), isFalse);
    session.moveKey(TraversalDirection.down);
    expect(session.focusedKey, 'l');
    session.moveKey(TraversalDirection.down);
    expect(session.focusedKey, 'm');
    session.moveKey(TraversalDirection.down);
    expect(session.focusedKey, SearchKeys.done);
    // M80: the accent row is last.
    session.moveKey(TraversalDirection.down);
    expect(session.focusedKey, 'ë');
    expect(session.moveKey(TraversalDirection.down), isFalse);
    session.moveKey(TraversalDirection.up);
    session.moveKey(TraversalDirection.up);
    expect(session.focusedKey, 'v');
  });

  test('keys type, space, delete, clear and done', () {
    final session = _session(keyboard: true);
    session.pressKey();
    session.pressAt(4, 0);
    session.pressAt(0, 1);
    expect(session.query, 'q 2');
    session.pressAt(4, 1);
    expect(session.query, 'q ');
    session.pressAt(4, 2);
    expect(session.query, '');
    session.pressAt(4, 3);
    expect(session.keyboardVisible, isFalse);
  });

  test('reindex keeps the focused result when it is still there', () {
    var sections = _sections();
    final session = SearchSession(
      buildIndex: () => buildSearchIndex(sections),
      debounce: Duration.zero,
    );
    session.type('kart');
    session
      ..flush()
      ..moveResult(1);
    expect(session.focusedHit?.title, 'Sun Kart');
    sections = [
      LibrarySection(
        title: 'Native',
        apps: [_app('x', 'Kart Zero'), _app('c', 'Sun Kart')],
      ),
    ];
    session.reindex();
    expect(_titles(session.results), ['Kart Zero', 'Sun Kart']);
    expect(session.focusedHit?.title, 'Sun Kart');
  });

  test('isSearchTypeable takes letters (any script), digits and space', () {
    expect(isSearchTypeable('é'), isTrue);
    expect(isSearchTypeable('Ñ'), isTrue);
    expect(isSearchTypeable('ß'), isTrue);
    expect(isSearchTypeable('ж'), isTrue);
    expect(isSearchTypeable('a'), isTrue);
    expect(isSearchTypeable('Z'), isTrue);
    expect(isSearchTypeable('7'), isTrue);
    expect(isSearchTypeable(' '), isTrue);
    expect(isSearchTypeable('-'), isFalse);
    expect(isSearchTypeable('ab'), isFalse);
    expect(isSearchTypeable(null), isFalse);
  });

  test('M80 dead keys compose with the next letter', () {
    expect(composeDeadKey('^', 'e'), 'ê');
    expect(composeDeadKey('^', 'E'), 'Ê');
    expect(composeDeadKey('¨', 'u'), 'ü');
    expect(composeDeadKey('"', 'o'), 'ö');
    expect(composeDeadKey('´', 'a'), 'á');
    expect(composeDeadKey("'", 'e'), 'é');
    expect(composeDeadKey('`', 'e'), 'è');
    expect(composeDeadKey('~', 'n'), 'ñ');
    expect(composeDeadKey('¸', 'c'), 'ç');
    expect(composeDeadKey('ˇ', 's'), 'š');
    expect(composeDeadKey('^', 'x'), 'x');
    expect(composeDeadKey('?', 'e'), 'e');

    final composer = DeadKeyComposer();
    expect(composer.feed('dead:^'), isNull);
    expect(composer.pending, '^');
    expect(composer.feed('e'), 'ê');
    expect(composer.pending, isNull);
    expect(composer.feed('e'), 'e');
    expect(composer.feed('dead:¨'), isNull);
    expect(composer.feed('back'), isNull);
    expect(composer.feed('back'), 'back');
    expect(composer.feed('u'), 'u');
    expect(composer.feed('dead:`'), isNull);
    expect(composer.feed('dead:^'), isNull);
    expect(composer.feed('a'), 'â');
    composer.feed('dead:~');
    composer.reset();
    expect(composer.feed('n'), 'n');
  });
}
