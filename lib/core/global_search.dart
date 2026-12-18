import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:homedeck/core/library_groups.dart';
import 'package:homedeck/core/models/app_record.dart';
import 'package:homedeck/core/models/game_source.dart';

class SearchHit {
  const SearchHit({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.isFolder,
    this.key = '',
    this.wordStarts = const [0],
    this.initials = '',
    this.app,
    this.collectionId,
    this.coverApp,
    this.store = '',
    this.platform = '',
  });

  final String id;
  final String title;
  final String subtitle;

  /// A store / console folder or (M87) a named collection.
  final bool isFolder;
  final AppRecord? app;

  /// M87: set for a named collection ([GameCollection.id]); [isFolder] is
  /// true too, [title] is the collection's folder title.
  final String? collectionId;

  /// The game whose box art stands for the row: [app] for a game, the first
  /// game with art for a collection (one bounded decode, not a mosaic).
  final AppRecord? coverApp;

  /// M87: the game's store-mode folder title ("Steam", "Epic", "Emulated")
  /// and console-mode title ("Native", "SNES"); empty for folders.
  final String store;
  final String platform;

  bool get isCollection => collectionId != null;

  /// "Game", "Folder" or "Collection".
  String get kindLabel => isCollection
      ? 'Collection'
      : isFolder
      ? 'Folder'
      : 'Game';

  /// [searchKeyOf] the title, filled in by [buildSearchIndex].
  final String key;

  /// Offsets in [key] where a title word starts ("The Binding of Isaac":
  /// 0, 3, 10, 12).
  final List<int> wordStarts;

  /// First letter of every title word ("tboi").
  final String initials;
}

final _notLetterOrDigit = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

/// Lowercase accented Latin letters → their plain letters (M80), so
/// "pokemon" finds "Pokémon" and "café" finds "Cafe".
const Map<int, String> _accentFold = {
  0xe0: 'a', 0xe1: 'a', 0xe2: 'a', 0xe3: 'a', 0xe4: 'a', 0xe5: 'a', //
  0x101: 'a', 0x103: 'a', 0x105: 'a', 0xe6: 'ae', //
  0xe7: 'c', 0x107: 'c', 0x10d: 'c', 0x10f: 'd', 0x111: 'd', //
  0xe8: 'e', 0xe9: 'e', 0xea: 'e', 0xeb: 'e', 0x113: 'e', 0x117: 'e', //
  0x119: 'e', 0x11b: 'e', 0x11f: 'g', //
  0xec: 'i', 0xed: 'i', 0xee: 'i', 0xef: 'i', 0x12b: 'i', 0x12f: 'i', //
  0x131: 'i', 0x142: 'l', 0xf1: 'n', 0x144: 'n', 0x148: 'n', //
  0xf2: 'o', 0xf3: 'o', 0xf4: 'o', 0xf5: 'o', 0xf6: 'o', 0xf8: 'o', //
  0x14d: 'o', 0x151: 'o', 0x153: 'oe', 0x155: 'r', 0x159: 'r', //
  0x15b: 's', 0x15f: 's', 0x161: 's', 0xdf: 'ss', 0x163: 't', 0x165: 't', //
  0xf9: 'u', 0xfa: 'u', 0xfb: 'u', 0xfc: 'u', 0x16b: 'u', 0x16f: 'u', //
  0x171: 'u', 0xfd: 'y', 0xff: 'y', 0x17a: 'z', 0x17c: 'z', 0x17e: 'z',
};

/// Lowercases [text] and folds accented Latin letters (see [_accentFold]).
/// Other scripts are kept as they are.
String foldForSearch(String text) {
  final lower = text.toLowerCase();
  var ascii = true;
  for (var i = 0; i < lower.length; i++) {
    if (lower.codeUnitAt(i) > 0x7f) {
      ascii = false;
      break;
    }
  }
  if (ascii) {
    return lower;
  }
  final out = StringBuffer();
  for (final rune in lower.runes) {
    final folded = _accentFold[rune];
    if (folded != null) {
      out.write(folded);
    } else {
      out.writeCharCode(rune);
    }
  }
  return out.toString();
}

/// Lowercase letters and digits only, accents folded: "half life" finds
/// "Half-Life", "assassins" finds "Assassin's Creed", "pokemon" finds
/// "Pokémon".
String searchKeyOf(String text) =>
    foldForSearch(text).replaceAll(_notLetterOrDigit, '');

/// The words of [text] as [searchKeyOf] sees them.
List<String> searchWordsOf(String text) => [
  for (final word in foldForSearch(text).split(_notLetterOrDigit))
    if (word.isNotEmpty) word,
];

SearchHit _hit({
  required String id,
  required String title,
  required String subtitle,
  required bool isFolder,
  AppRecord? app,
  String? collectionId,
  AppRecord? coverApp,
}) {
  final words = searchWordsOf(title);
  final starts = <int>[];
  var offset = 0;
  for (final word in words) {
    starts.add(offset);
    offset += word.length;
  }
  return SearchHit(
    id: id,
    title: title,
    subtitle: subtitle,
    isFolder: isFolder,
    key: words.join(),
    wordStarts: List<int>.unmodifiable(starts.isEmpty ? const [0] : starts),
    initials: String.fromCharCodes([
      for (final word in words) word.runes.first,
    ]),
    app: app,
    collectionId: collectionId,
    coverApp: coverApp ?? app,
    store: app == null
        ? ''
        : SourceInference.groupTitle(
            kind: app.kind,
            mode: LibraryGroupMode.store,
            console: app.console,
            store: app.store,
          ),
    platform: app == null
        ? ''
        : SourceInference.groupTitle(
            kind: app.kind,
            mode: LibraryGroupMode.console,
            console: app.console,
            store: app.store,
          ),
  );
}

/// Every folder (with its game count) followed by its games, in Library
/// order, then (M87) one hit per named collection in [collections] (the
/// Library puts them after the store / console folders too). Built once
/// per Search session, not per keystroke.
///
/// [hasCover] picks a collection's cover game (the first with art); without
/// it the first game stands in.
List<SearchHit> buildSearchIndex(
  List<LibrarySection> sections, {
  List<LibrarySection> collections = const [],
  bool Function(AppRecord app)? hasCover,
}) {
  final hits = <SearchHit>[];
  final seen = <String>{};
  for (final section in sections) {
    hits.add(
      _hit(
        id: folderFocusId(section.title),
        title: section.title,
        subtitle: 'Folder · ${section.apps.length}',
        isFolder: true,
      ),
    );
    for (final app in section.apps) {
      if (!seen.add(app.id)) {
        continue;
      }
      hits.add(
        _hit(
          id: app.id,
          title: app.displayName,
          subtitle: section.title,
          isFolder: false,
          app: app,
        ),
      );
    }
  }
  for (final collection in collections) {
    final id = collection.collectionId;
    if (id == null) {
      continue;
    }
    AppRecord? cover;
    for (final app in collection.apps) {
      if (hasCover == null || hasCover(app)) {
        cover = app;
        break;
      }
    }
    final count = collection.apps.length;
    hits.add(
      _hit(
        id: folderFocusId(collection.title),
        title: collection.title,
        subtitle: 'Collection · $count ${count == 1 ? 'game' : 'games'}',
        isFolder: true,
        collectionId: id,
        coverApp: cover,
      ),
    );
  }
  return hits;
}

/// What a Search filter narrows to (M87).
enum SearchFilterKind {
  /// A store folder title (Steam, Epic, …) in [SearchHit.store].
  store,

  /// A console folder title (SNES, …) in [SearchHit.platform].
  platform,
}

/// One store / platform filter chip (M87). [label] is the Library folder
/// title it matches.
@immutable
class SearchFilter {
  const SearchFilter(this.kind, this.label);

  final SearchFilterKind kind;
  final String label;

  /// Games only: folders and collections never match a filter.
  bool matches(SearchHit hit) =>
      !hit.isFolder &&
      (kind == SearchFilterKind.store ? hit.store : hit.platform) == label;

  @override
  bool operator ==(Object other) =>
      other is SearchFilter && other.kind == kind && other.label == label;

  @override
  int get hashCode => Object.hash(kind, label);

  @override
  String toString() => label;
}

/// The filters [index] offers (M87): every store with a game (Storefront
/// order), then every ROM console with a game (ConsoleSystem order). The
/// catch-all "Emulated" and "Native" groups are left out; the console
/// chips cover ROMs and the store chips cover PC games.
List<SearchFilter> searchFiltersOf(List<SearchHit> index) {
  final stores = <String>{};
  final platforms = <String>{};
  for (final hit in index) {
    if (hit.isFolder) {
      continue;
    }
    stores.add(hit.store);
    platforms.add(hit.platform);
  }
  return List<SearchFilter>.unmodifiable([
    for (final store in Storefront.values)
      if (stores.contains(store.label))
        SearchFilter(SearchFilterKind.store, store.label),
    for (final console in ConsoleSystem.values)
      if (platforms.contains(console.label))
        SearchFilter(SearchFilterKind.platform, console.label),
  ]);
}

/// How a hit matched a query (M80); lower ranks first. Every exact or
/// prefix match beats every fuzzy one.
enum SearchMatch {
  /// The whole title ("moon kart" → Moon Kart).
  exact,

  /// The start of the title ("moon" → Moon Kart Turbo).
  prefix,

  /// The start of a later word, or every query word starts a title word
  /// ("isaac", "bind isaac" → The Binding of Isaac).
  wordStart,

  /// The first letters of the title's words ("boi" → The Binding of
  /// Isaac).
  initials,

  /// Anywhere in the title ("art" → Moon Kart).
  contains,

  /// Within a few typos of a word start ("armelo" → Armello, "bindng
  /// isaac" → The Binding of Isaac).
  fuzzy,
}

/// Typos allowed in a query word of [length] letters: none up to 3, one up
/// to 8, then two.
int searchTypoBudget(int length) => length < 4
    ? 0
    : length < 9
    ? 1
    : 2;

/// A query prepared once per filter: its key and its words.
class _Query {
  _Query(String raw) : needle = searchKeyOf(raw), words = searchWordsOf(raw);

  final String needle;
  final List<String> words;
}

/// The best match of [query] against [hit] as `match * 1000 + cost`
/// (lower is better), or null when it does not match at all.
int? _rank(SearchHit hit, _Query query, _Scratch scratch) {
  final key = hit.key;
  final needle = query.needle;
  if (key.isEmpty || needle.isEmpty) {
    return null;
  }
  if (key == needle) {
    return SearchMatch.exact.index * 1000;
  }
  if (key.startsWith(needle)) {
    return SearchMatch.prefix.index * 1000;
  }
  final words = query.words;
  if (words.length <= 1) {
    for (final start in hit.wordStarts) {
      if (start > 0 && key.startsWith(needle, start)) {
        return SearchMatch.wordStart.index * 1000;
      }
    }
  } else if (words.every(
    (word) => hit.wordStarts.any((start) => key.startsWith(word, start)),
  )) {
    return SearchMatch.wordStart.index * 1000;
  }
  if (needle.length >= 2 && hit.initials.contains(needle)) {
    return SearchMatch.initials.index * 1000;
  }
  if (key.contains(needle)) {
    return SearchMatch.contains.index * 1000;
  }
  // Fuzzy: the query as one word, or every query word, within its typo
  // budget of some word start.
  int? best;
  final budget = searchTypoBudget(needle.length);
  if (budget > 0) {
    final cost = _bestStartDistance(needle, hit, budget, scratch);
    if (cost != null) {
      best = cost;
    }
  }
  if (words.length > 1) {
    var total = 0;
    for (final word in words) {
      final cost = _bestStartDistance(
        word,
        hit,
        searchTypoBudget(word.length),
        scratch,
      );
      if (cost == null) {
        total = -1;
        break;
      }
      total += cost;
    }
    if (total >= 0 && (best == null || total < best)) {
      best = total;
    }
  }
  if (best == null) {
    return null;
  }
  // Fewer typos first, then a match on the first title word, then shorter
  // titles.
  return SearchMatch.fuzzy.index * 1000 + best * 50 + key.length.clamp(0, 49);
}

/// `2 * typos (+ 1 when not on the first title word)` for the closest of
/// [word] to the title at one of its word starts, with at most [budget]
/// typos, or null.
int? _bestStartDistance(
  String word,
  SearchHit hit,
  int budget,
  _Scratch scratch,
) {
  int? best;
  for (final start in hit.wordStarts) {
    final later = start == 0 ? 0 : 1;
    if (budget == 0) {
      if (hit.key.startsWith(word, start)) {
        return later;
      }
      continue;
    }
    final typos = _prefixDistance(word, hit.key, start, budget, scratch);
    final cost = typos == null ? null : typos * 2 + later;
    if (cost != null && (best == null || cost < best)) {
      best = cost;
      if (best == 0) {
        break;
      }
    }
  }
  return best;
}

/// Reused DP rows so a keystroke does not allocate per title.
class _Scratch {
  List<int> a = List<int>.filled(64, 0);
  List<int> b = List<int>.filled(64, 0);
  List<int> c = List<int>.filled(64, 0);

  void ensure(int length) {
    if (a.length < length) {
      a = List<int>.filled(length, 0);
      b = List<int>.filled(length, 0);
      c = List<int>.filled(length, 0);
    }
  }
}

/// Edit distance (insert, delete, substitute, swap two neighbours) between
/// [pattern] and the closest prefix of `text.substring(start)`, or null
/// when it is more than [budget].
int? _prefixDistance(
  String pattern,
  String text,
  int start,
  int budget,
  _Scratch scratch,
) {
  final m = pattern.length;
  final n = (text.length - start).clamp(0, m + budget);
  if (n < m - budget) {
    return null;
  }
  scratch.ensure(n + 1);
  // prev2 = row i-2, prev = row i-1, row = row i.
  var prev2 = scratch.a;
  var prev = scratch.b;
  var row = scratch.c;
  for (var j = 0; j <= n; j++) {
    prev[j] = j;
  }
  for (var i = 1; i <= m; i++) {
    row[0] = i;
    var rowMin = i;
    final pc = pattern.codeUnitAt(i - 1);
    for (var j = 1; j <= n; j++) {
      final tc = text.codeUnitAt(start + j - 1);
      var value = prev[j - 1] + (pc == tc ? 0 : 1);
      final delete = prev[j] + 1;
      if (delete < value) {
        value = delete;
      }
      final insert = row[j - 1] + 1;
      if (insert < value) {
        value = insert;
      }
      if (i > 1 &&
          j > 1 &&
          pc == text.codeUnitAt(start + j - 2) &&
          pattern.codeUnitAt(i - 2) == tc) {
        final swap = prev2[j - 2] + 1;
        if (swap < value) {
          value = swap;
        }
      }
      row[j] = value;
      if (value < rowMin) {
        rowMin = value;
      }
    }
    if (rowMin > budget) {
      return null;
    }
    final spare = prev2;
    prev2 = prev;
    prev = row;
    row = spare;
  }
  var best = prev[0];
  for (var j = 1; j <= n; j++) {
    if (prev[j] < best) {
      best = prev[j];
    }
  }
  return best <= budget ? best : null;
}

/// Hits that match [query] (see [SearchMatch]), best first: exact, prefix,
/// word start, initials, contains, then fuzzy matches by typo count. Ties
/// keep Library order. Cheap enough to run per keystroke on 1000+ titles.
///
/// M87: a [filter] first narrows [index] to that store's / platform's
/// games; with an empty query they all show, in Library order.
List<SearchHit> filterSearchIndex(
  List<SearchHit> index,
  String query, {
  SearchFilter? filter,
}) {
  if (filter != null) {
    index = [
      for (final hit in index)
        if (filter.matches(hit)) hit,
    ];
  }
  final prepared = _Query(query);
  if (prepared.needle.isEmpty) {
    return List<SearchHit>.unmodifiable(index);
  }
  final scratch = _Scratch();
  final ranked = <(int, int, SearchHit)>[];
  for (var i = 0; i < index.length; i++) {
    final rank = _rank(index[i], prepared, scratch);
    if (rank != null) {
      ranked.add((rank, i, index[i]));
    }
  }
  ranked.sort((x, y) {
    final byRank = x.$1.compareTo(y.$1);
    return byRank != 0 ? byRank : x.$2.compareTo(y.$2);
  });
  return List<SearchHit>.unmodifiable([for (final r in ranked) r.$3]);
}

/// How [hit] matches [query], or null (tests, diagnostics).
SearchMatch? searchMatchOf(SearchHit hit, String query) {
  final rank = _rank(hit, _Query(query), _Scratch());
  return rank == null ? null : SearchMatch.values[rank ~/ 1000];
}

/// On-screen keyboard keys. Single characters type themselves.
abstract final class SearchKeys {
  static const space = 'space';
  static const backspace = 'back';
  static const clear = 'clear';
  static const done = 'done';

  static const rows = <List<String>>[
    ['1', '2', '3', '4', '5', '6', '7', '8', '9', '0'],
    ['q', 'w', 'e', 'r', 't', 'y', 'u', 'i', 'o', 'p'],
    ['a', 's', 'd', 'f', 'g', 'h', 'j', 'k', 'l'],
    ['z', 'x', 'c', 'v', 'b', 'n', 'm'],
    [space, backspace, clear, done],
    // M80: common accented letters, below the action row so Space / ⌫ /
    // Done stay one press below the letters.
    ['é', 'è', 'ê', 'ë', 'à', 'á', 'â', 'ä', 'ö', 'ü', 'ñ', 'ç'],
  ];

  /// Row of Space / ⌫ / Clear / Done.
  static const actionRow = 4;

  /// Space / ⌫ / Clear / Done (wide keys).
  static bool isAction(String key) =>
      key == space || key == backspace || key == clear || key == done;

  static String label(String key) => switch (key) {
    space => 'Space',
    backspace => '⌫',
    clear => 'Clear',
    done => 'Done',
    _ => key.toUpperCase(),
  };
}

/// Lowercase letters each dead-key accent combines with (M80). Keys are the
/// accent as the runner reports it (the layout's spacing form).
const Map<String, Map<String, String>> _deadKeyCompositions = {
  '^': {'a': 'â', 'e': 'ê', 'i': 'î', 'o': 'ô', 'u': 'û'},
  '`': {'a': 'à', 'e': 'è', 'i': 'ì', 'o': 'ò', 'u': 'ù'},
  '´': {'a': 'á', 'e': 'é', 'i': 'í', 'o': 'ó', 'u': 'ú', 'y': 'ý'},
  '¨': {'a': 'ä', 'e': 'ë', 'i': 'ï', 'o': 'ö', 'u': 'ü', 'y': 'ÿ'},
  '~': {'a': 'ã', 'n': 'ñ', 'o': 'õ'},
  '¸': {'c': 'ç'},
  '°': {'a': 'å', 'u': 'ů'},
  'ˇ': {'c': 'č', 'e': 'ě', 'n': 'ň', 'r': 'ř', 's': 'š', 'z': 'ž'},
};

/// Other spacing forms layouts report for the same accents.
const Map<String, String> _deadKeyAliases = {
  'ˆ': '^', "'": '´', '"': '¨', '˜': '~', '˚': '°',
};

/// The letter a dead key [accent] followed by [base] types: `^` + `e` →
/// `ê`, `¨` + `U` → `Ü`. A base the accent does not combine with types
/// itself (Windows would also print the accent, which Search ignores).
String composeDeadKey(String accent, String base) {
  final table = _deadKeyCompositions[_deadKeyAliases[accent] ?? accent];
  final lower = base.toLowerCase();
  final composed = table?[lower];
  if (composed == null) {
    return base;
  }
  return lower == base ? composed : composed.toUpperCase();
}

/// Runner `searchChar` keys with dead keys (M80): `dead:<accent>` is held
/// and combined with the next letter; Backspace cancels just the accent, and
/// any other key types itself.
class DeadKeyComposer {
  String? _pending;

  /// The accent waiting for its letter, if any.
  String? get pending => _pending;

  /// The key to type for runner [key] (`back`, a character or
  /// `dead:<accent>`), or null when nothing types yet.
  String? feed(String key) {
    if (key.startsWith('dead:')) {
      _pending = key.substring(5);
      return null;
    }
    final accent = _pending;
    _pending = null;
    if (accent != null && key == 'back') {
      // Backspace cancels the accent only.
      return null;
    }
    if (accent == null || !isSearchTypeable(key)) {
      return key;
    }
    return composeDeadKey(accent, key);
  }

  void reset() => _pending = null;
}

final _typeable = RegExp(r'^[\p{L}\p{N} ]$', unicode: true);

/// True for characters Search accepts from a physical keyboard: one letter
/// in any script (M80: é, ñ, ß, …), a digit or a space.
bool isSearchTypeable(String? character) =>
    character != null && _typeable.hasMatch(character);

/// One open Global Search: the query, the results (filtered off the
/// keystroke after [debounce]), the focused result and the on-screen
/// keyboard cursor.
///
/// Controller layout: while the keyboard shows, the D-pad moves the key
/// cursor and A presses the key; LB / RB always move the focused result.
/// With the keyboard hidden the D-pad moves the focused result.
class SearchSession extends ChangeNotifier {
  SearchSession({
    required List<SearchHit> Function() buildIndex,
    bool keyboardVisible = false,
    Duration? debounce,
    List<String> recent = const [],
    SearchFilter? filter,
  }) : _buildIndex = buildIndex,
       _keyboardVisible = keyboardVisible,
       _debounce = debounce ?? defaultDebounce,
       _recent = List<String>.unmodifiable(recent) {
    _index = _buildIndex();
    _filters = searchFiltersOf(_index);
    _filter = filter != null && _filters.contains(filter) ? filter : null;
    _results = filterSearchIndex(_index, '', filter: _filter);
  }

  /// Quiet time after the last keystroke before the results are filtered.
  static Duration defaultDebounce = const Duration(milliseconds: 120);

  final List<SearchHit> Function() _buildIndex;
  final Duration _debounce;
  late List<SearchHit> _index;
  late List<SearchHit> _results;
  String _query = '';
  int _resultIndex = 0;
  bool _keyboardVisible;
  int _keyRow = 1;
  int _keyCol = 0;
  Timer? _filterTimer;
  bool _disposed = false;
  List<String> _recent;
  int _recentIndex = 0;
  late List<SearchFilter> _filters;
  SearchFilter? _filter;
  bool _chipsFocused = false;
  int _chipIndex = 0;

  /// M87: the store / platform chips this library offers (chip 0 is All).
  List<SearchFilter> get filters => _filters;

  /// M87: the active filter, or null for everything.
  SearchFilter? get filter => _filter;

  /// M87: the D-pad is on the chip row (reached with Up from the first
  /// row while the keyboard is hidden).
  bool get chipsFocused => _chipsFocused;

  /// Focused chip: 0 is All, `i` is `filters[i - 1]`.
  int get chipIndex => _chipIndex;

  /// The focused chip's label ("All" or a filter).
  String get focusedChipLabel =>
      _chipIndex == 0 ? 'All' : _filters[_chipIndex - 1].label;

  String get query => _query;
  List<SearchHit> get results => _results;
  int get resultIndex => _resultIndex;
  bool get keyboardVisible => _keyboardVisible;
  int get keyRow => _keyRow;
  int get keyCol => _keyCol;
  String get focusedKey => SearchKeys.rows[_keyRow][_keyCol];

  /// True while [results] are still for an older query.
  bool get filterPending => _filterTimer != null;

  /// The focused result; null while [recentMode] (A re-runs a recent
  /// query there instead).
  SearchHit? get focusedHit =>
      recentMode || _results.isEmpty ? null : _results[_resultIndex];

  /// Recent queries (M80), most recent first.
  List<String> get recent => _recent;
  int get recentIndex => _recentIndex;

  /// The query is empty, no filter is set and there are recent queries: the
  /// sheet lists them instead of the whole library. (M87: an empty query
  /// with a filter lists that store's games.)
  bool get recentMode =>
      _query.isEmpty && _filter == null && _recent.isNotEmpty;

  String? get focusedRecent => recentMode ? _recent[_recentIndex] : null;

  /// UIA `search-state` Name, e.g.
  /// `query=moon results=2 focused=Moon Kart keyboard=on key=m recent=1
  /// mode=results`. In `mode=recent`, `focused` is the focused recent query.
  String get status {
    final buffer = StringBuffer()
      ..write('query=$_query results=${_results.length} ')
      ..write('focused=${focusedRecent ?? focusedHit?.title ?? ''} ')
      ..write('keyboard=${_keyboardVisible ? 'on' : 'off'}');
    if (_keyboardVisible) {
      buffer.write(' key=$focusedKey');
    }
    buffer.write(
      ' recent=${_recent.length} mode=${recentMode ? 'recent' : 'results'}',
    );
    // M87 tails only when used, so the M70 / M80 Name is unchanged.
    if (_filter != null) {
      buffer.write(' filter=${_filter!.label}');
    }
    if (_chipsFocused) {
      buffer.write(' chip=$focusedChipLabel');
    }
    return buffer.toString();
  }

  /// M87: narrows the results to [filter] (null = everything). Focus goes
  /// to the first result. Returns false when nothing changed.
  bool setFilter(SearchFilter? filter) {
    if (filter != null && !_filters.contains(filter)) {
      return false;
    }
    if (filter == _filter) {
      return false;
    }
    _filter = filter;
    _chipIndex = filter == null ? 0 : _filters.indexOf(filter) + 1;
    _recentIndex = 0;
    _filterTimer?.cancel();
    _filterTimer = null;
    _refilter();
    return true;
  }

  /// M87 LB / RB with the keyboard hidden: the next / previous filter,
  /// wrapping through All. Returns false when there are no filters.
  bool cycleFilter(int delta) {
    if (_filters.isEmpty || delta == 0) {
      return false;
    }
    final count = _filters.length + 1;
    final current = _filter == null ? 0 : _filters.indexOf(_filter!) + 1;
    final next = ((current + delta) % count + count) % count;
    return setFilter(next == 0 ? null : _filters[next - 1]);
  }

  /// M87: D-pad Up from the first row (keyboard hidden) focuses the chip
  /// row on the active filter.
  bool focusChips() {
    if (_chipsFocused || _keyboardVisible || _filters.isEmpty) {
      return false;
    }
    _chipsFocused = true;
    _chipIndex = _filter == null ? 0 : _filters.indexOf(_filter!) + 1;
    _notify();
    return true;
  }

  /// M87: D-pad Down / B / Y leave the chip row for the results.
  bool leaveChips() {
    if (!_chipsFocused) {
      return false;
    }
    _chipsFocused = false;
    _notify();
    return true;
  }

  /// M87: Left / Right on the chip row; returns false at an end.
  bool moveChip(int delta) {
    if (!_chipsFocused) {
      return false;
    }
    final next = (_chipIndex + delta).clamp(0, _filters.length);
    if (next == _chipIndex) {
      return false;
    }
    _chipIndex = next;
    _notify();
    return true;
  }

  /// M87: A on the chip row (or a tap on chip [index]) applies that chip;
  /// All clears the filter. Returns false when nothing changed.
  bool pickChip([int? index]) {
    if (index != null) {
      if (index < 0 || index > _filters.length) {
        return false;
      }
      _chipIndex = index;
    }
    final changed = setFilter(
      _chipIndex == 0 ? null : _filters[_chipIndex - 1],
    );
    if (!changed) {
      _notify();
    }
    return changed;
  }

  /// The recent-query list changed (recorded, removed, cleared).
  void setRecent(List<String> recent) {
    if (_listEquals(recent, _recent)) {
      return;
    }
    _recent = List<String>.unmodifiable(recent);
    _recentIndex = _recent.isEmpty
        ? 0
        : _recentIndex.clamp(0, _recent.length - 1);
    _notify();
  }

  /// Focuses recent row [index] (pointer tap).
  void focusRecent(int index) {
    if (!recentMode || index < 0 || index >= _recent.length) {
      return;
    }
    if (index != _recentIndex) {
      _recentIndex = index;
      _notify();
    }
  }

  /// A on a recent row: types that query and filters at once. Returns the
  /// query, or null outside [recentMode].
  String? runRecent() {
    final query = focusedRecent;
    if (query == null) {
      return null;
    }
    _filterTimer?.cancel();
    _filterTimer = null;
    _query = query;
    _refilter();
    return query;
  }

  void type(String text) {
    final add = text.toLowerCase();
    if (add.isEmpty) {
      return;
    }
    _setQuery(_query + add);
  }

  void backspace() {
    if (_query.isEmpty) {
      return;
    }
    _setQuery(_query.substring(0, _query.length - 1));
  }

  void clear() => _setQuery('');

  void showKeyboard() {
    if (_keyboardVisible) {
      return;
    }
    _keyboardVisible = true;
    _chipsFocused = false;
    _notify();
  }

  /// B / Done: the D-pad goes back to the results.
  void hideKeyboard() {
    if (!_keyboardVisible) {
      return;
    }
    _keyboardVisible = false;
    _notify();
  }

  /// Moves the keyboard cursor; returns false at an edge.
  bool moveKey(TraversalDirection direction) {
    final rows = SearchKeys.rows;
    var row = _keyRow;
    var col = _keyCol;
    switch (direction) {
      case TraversalDirection.left:
        col--;
      case TraversalDirection.right:
        col++;
      case TraversalDirection.up:
        row--;
      case TraversalDirection.down:
        row++;
    }
    if (row < 0 || row >= rows.length) {
      return false;
    }
    if (row != _keyRow) {
      col = col.clamp(0, rows[row].length - 1);
    } else if (col < 0 || col >= rows[row].length) {
      return false;
    }
    _keyRow = row;
    _keyCol = col;
    _notify();
    return true;
  }

  /// Presses the key under the cursor.
  void pressKey() {
    switch (focusedKey) {
      case SearchKeys.space:
        type(' ');
      case SearchKeys.backspace:
        backspace();
      case SearchKeys.clear:
        clear();
      case SearchKeys.done:
        hideKeyboard();
      case final key:
        type(key);
    }
  }

  /// Pointer tap on a key: moves the cursor there and presses it.
  void pressAt(int row, int col) {
    if (row < 0 ||
        row >= SearchKeys.rows.length ||
        col < 0 ||
        col >= SearchKeys.rows[row].length) {
      return;
    }
    _keyRow = row;
    _keyCol = col;
    pressKey();
    _notify();
  }

  /// Moves the focused result (or recent row) by [delta]; returns false
  /// at an end.
  bool moveResult(int delta) {
    flush();
    if (recentMode) {
      final next = (_recentIndex + delta).clamp(0, _recent.length - 1);
      if (next == _recentIndex) {
        return false;
      }
      _recentIndex = next;
      _notify();
      return true;
    }
    if (_results.isEmpty) {
      return false;
    }
    final next = (_resultIndex + delta).clamp(0, _results.length - 1);
    if (next == _resultIndex) {
      return false;
    }
    _resultIndex = next;
    _notify();
    return true;
  }

  /// Focuses result [index] (pointer tap).
  void focusResult(int index) {
    if (index < 0 || index >= _results.length || index == _resultIndex) {
      return;
    }
    _resultIndex = index;
    _notify();
  }

  /// Runs a pending filter now (A right after typing acts on the new list).
  void flush() {
    if (_filterTimer == null) {
      return;
    }
    _filterTimer!.cancel();
    _filterTimer = null;
    _refilter();
  }

  /// The library changed under an open Search.
  void reindex() {
    _index = _buildIndex();
    _filters = searchFiltersOf(_index);
    if (_filter != null && !_filters.contains(_filter)) {
      // Its last game left the library.
      _filter = null;
    }
    _chipIndex = _chipIndex.clamp(0, _filters.length);
    if (_filters.isEmpty) {
      _chipsFocused = false;
    }
    _filterTimer?.cancel();
    _filterTimer = null;
    _refilter(keepFocus: true);
  }

  void _setQuery(String next) {
    if (next == _query) {
      return;
    }
    if (next.isEmpty) {
      // Back to the recent list: start on its first row.
      _recentIndex = 0;
    }
    _query = next;
    _filterTimer?.cancel();
    _filterTimer = Timer(_debounce, () {
      _filterTimer = null;
      _refilter();
    });
    _notify();
  }

  void _refilter({bool keepFocus = false}) {
    final focused = keepFocus ? focusedHit : null;
    _results = filterSearchIndex(_index, _query, filter: _filter);
    var index = 0;
    if (focused != null) {
      // Collection result widget keys follow their labels; selection follows
      // the stable collection identity across a rename.
      index = _results.indexWhere(
        (hit) => focused.collectionId != null
            ? hit.collectionId == focused.collectionId
            : hit.id == focused.id,
      );
      if (index < 0) {
        index = 0;
      }
    }
    _resultIndex = index;
    _notify();
  }

  void _notify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _filterTimer?.cancel();
    _filterTimer = null;
    super.dispose();
  }
}

bool _listEquals(List<String> a, List<String> b) {
  if (a.length != b.length) {
    return false;
  }
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) {
      return false;
    }
  }
  return true;
}
