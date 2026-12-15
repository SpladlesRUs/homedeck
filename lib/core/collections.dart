import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:homedeck/core/library_groups.dart';
import 'package:homedeck/core/off_thread.dart';
import 'package:homedeck/core/scan_trace.dart';

/// One named collection (M73): games in the order they were added.
/// [gameIds] are library [AppRecord.id]s.
@immutable
class GameCollection {
  const GameCollection({
    required this.id,
    required this.name,
    this.gameIds = const [],
  });

  final String id;
  final String name;
  final List<String> gameIds;

  GameCollection copyWith({String? name, List<String>? gameIds}) =>
      GameCollection(
        id: id,
        name: name ?? this.name,
        gameIds: gameIds ?? this.gameIds,
      );

  Map<String, Object?> toJson() => {'id': id, 'name': name, 'games': gameIds};

  static GameCollection? fromJson(Object? raw) {
    if (raw is! Map) {
      return null;
    }
    final id = raw['id'];
    final rawName = raw['name'];
    final name = rawName is String ? normalizeCollectionName(rawName) : '';
    if (id is! String || id.isEmpty || name.isEmpty) {
      return null;
    }
    final games = raw['games'];
    final ids = <String>[];
    if (games is List) {
      for (final game in games) {
        if (game is String && game.isNotEmpty && !ids.contains(game)) {
          ids.add(game);
        }
      }
    }
    return GameCollection(
      id: id,
      name: name,
      gameIds: List<String>.unmodifiable(ids),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is GameCollection &&
      other.id == id &&
      other.name == name &&
      listEquals(other.gameIds, gameIds);

  @override
  int get hashCode => Object.hash(id, name, Object.hashAll(gameIds));
}

/// Longest collection name the on-screen keyboard accepts.
const collectionNameMaxLength = 32;

/// [raw] without `"` or `|` (they delimit names in `collections-state`),
/// trimmed, inner whitespace collapsed and cut to
/// [collectionNameMaxLength].
String normalizeCollectionName(String raw) {
  final collapsed = raw
      .replaceAll(RegExp(r'["|]'), '')
      .trim()
      .replaceAll(RegExp(r'\s+'), ' ');
  if (collapsed.length <= collectionNameMaxLength) {
    return collapsed;
  }
  return collapsed.substring(0, collectionNameMaxLength).trimRight();
}

/// Named collections, in creation order.
///
/// Persisted in `<support>/collections.json` next to `library.json`,
/// written atomically (temp file + rename) through [offThread]. Like
/// [RecentsStore], nothing touches the disk while [active] is false (the
/// app keeps it false while the library is empty or a scan is busy), so
/// collections never run on the scan / commit path or during the M60 empty
/// rescan. The file is first read when the store turns active; edits need
/// [loaded], and the UI only offers them then.
///
/// Every collection's folder title must stay unique among Library folders,
/// so names never reuse a store / console title or another collection's
/// name ([availableName]).
class CollectionsStore extends ChangeNotifier {
  CollectionsStore({
    this.path,
    OffThreadRunner offThread = runInline,
    Set<String> Function()? libraryIds,
  }) : _offThread = offThread,
       _libraryIds = libraryIds;

  /// `<support>/collections.json`, or null for memory only.
  final String? path;
  final OffThreadRunner _offThread;
  Set<String> Function()? _libraryIds;

  List<GameCollection> _collections = const [];
  bool _active = false;
  bool _loaded = false;
  bool _loading = false;
  bool _saveWanted = false;
  bool _pruneWanted = true;
  bool _saveQueued = false;
  int _nextId = 1;

  /// Read / write chain. Started on first use, so it runs in the zone of
  /// the first activation rather than the one that built the store.
  Future<void>? _work;

  /// Ids still in the library; games with any other id drop out of every
  /// collection when the store prunes (first activation, [requestPrune]).
  set libraryIds(Set<String> Function()? value) => _libraryIds = value;

  bool get active => _active;
  bool get loaded => _loaded;

  /// Creation order. Empty until [loaded].
  List<GameCollection> get collections => _collections;

  /// Completes when the read and every queued write have finished (tests).
  Future<void> get idle async {
    var seen = _work;
    if (seen == null) {
      return;
    }
    await seen;
    while (!identical(seen, _work)) {
      seen = _work;
      await seen;
    }
  }

  set active(bool value) {
    if (_active == value) {
      return;
    }
    _active = value;
    if (value) {
      scheduleMicrotask(_wake);
    }
  }

  GameCollection? byId(String id) {
    for (final collection in _collections) {
      if (collection.id == id) {
        return collection;
      }
    }
    return null;
  }

  /// The first free "Collection N".
  String defaultName() {
    for (var n = 1; ; n++) {
      final name = 'Collection $n';
      if (!_taken(name, null)) {
        return name;
      }
    }
  }

  /// [wanted] normalized; a default name when it is empty, and " 2", " 3",
  /// … appended while it clashes with a store / console folder or another
  /// collection (except [exceptId], the one being renamed).
  String availableName(String wanted, {String? exceptId}) {
    final base = normalizeCollectionName(wanted);
    if (base.isEmpty) {
      return defaultName();
    }
    if (!_taken(base, exceptId)) {
      return base;
    }
    for (var n = 2; ; n++) {
      final suffix = ' $n';
      final room = collectionNameMaxLength - suffix.length;
      final stem = base.length > room
          ? base.substring(0, room).trimRight()
          : base;
      final name = '$stem$suffix';
      if (!_taken(name, exceptId)) {
        return name;
      }
    }
  }

  bool _taken(String name, String? exceptId) {
    final slug = folderSlugOf(name);
    if (isKnownGroupTitle(name) || isReservedFolderSlug(slug)) {
      return true;
    }
    for (final collection in _collections) {
      if (collection.id != exceptId && folderSlugOf(collection.name) == slug) {
        return true;
      }
    }
    return false;
  }

  /// New collection named [name] (see [availableName]), holding [gameId]
  /// when given. Null until [loaded].
  GameCollection? create(String name, {String? gameId}) {
    if (!_loaded) {
      return null;
    }
    final collection = GameCollection(
      id: 'c${_nextId++}',
      name: availableName(name),
      gameIds: gameId == null || gameId.isEmpty
          ? const []
          : List<String>.unmodifiable([gameId]),
    );
    _set([..._collections, collection]);
    ScanTrace.write('collection_create n=${_collections.length}');
    return collection;
  }

  /// Renames [id]; returns the name it got (see [availableName]).
  String? rename(String id, String name) {
    final collection = byId(id);
    if (!_loaded || collection == null) {
      return null;
    }
    final next = availableName(name, exceptId: id);
    _replace(collection.copyWith(name: next));
    return next;
  }

  bool delete(String id) {
    if (!_loaded || byId(id) == null) {
      return false;
    }
    _set(_collections.where((c) => c.id != id));
    ScanTrace.write('collection_delete n=${_collections.length}');
    return true;
  }

  /// Appends [gameId] to collection [id]; false when it is already there.
  bool add(String id, String gameId) {
    final collection = byId(id);
    if (!_loaded || collection == null || collection.gameIds.contains(gameId)) {
      return false;
    }
    _replace(
      collection.copyWith(
        gameIds: List<String>.unmodifiable([...collection.gameIds, gameId]),
      ),
    );
    return true;
  }

  bool remove(String id, String gameId) {
    final collection = byId(id);
    if (!_loaded ||
        collection == null ||
        !collection.gameIds.contains(gameId)) {
      return false;
    }
    _replace(
      collection.copyWith(
        gameIds: List<String>.unmodifiable(
          collection.gameIds.where((g) => g != gameId),
        ),
      ),
    );
    return true;
  }

  /// M86: puts collection [id]'s games in [order]. [order] must hold
  /// exactly the games already in it (any order); anything else is
  /// ignored. False when nothing changed.
  bool reorder(String id, List<String> order) {
    final collection = byId(id);
    if (!_loaded || collection == null) {
      return false;
    }
    final current = collection.gameIds;
    if (order.length != current.length ||
        order.toSet().length != order.length ||
        !order.every(current.contains) ||
        listEquals(order, current)) {
      return false;
    }
    _replace(collection.copyWith(gameIds: List<String>.unmodifiable(order)));
    return true;
  }

  /// The game left the library (Library → Remove): drop it everywhere.
  void forget(String gameId) {
    if (!_loaded) {
      _pruneWanted = true;
      return;
    }
    if (!_collections.any((c) => c.gameIds.contains(gameId))) {
      return;
    }
    _set([
      for (final c in _collections)
        c.gameIds.contains(gameId)
            ? c.copyWith(
                gameIds: List<String>.unmodifiable(
                  c.gameIds.where((g) => g != gameId),
                ),
              )
            : c,
    ]);
  }

  /// Drop games that no longer exist, the next time the store is active
  /// (after a Rescan all has finished and committed).
  void requestPrune() {
    _pruneWanted = true;
    if (_active) {
      scheduleMicrotask(_wake);
    }
  }

  void _replace(GameCollection next) {
    _set([for (final c in _collections) c.id == next.id ? next : c]);
  }

  void _set(Iterable<GameCollection> next) {
    _collections = List<GameCollection>.unmodifiable(next);
    notifyListeners();
    _saveWanted = true;
    if (_active) {
      _queueSave();
    }
  }

  void _wake() {
    if (!_active) {
      return;
    }
    if (!_loaded) {
      _startLoad();
      return;
    }
    if (_pruneWanted) {
      _prune();
    }
    if (_saveWanted) {
      _queueSave();
    }
  }

  void _startLoad() {
    if (_loading) {
      return;
    }
    _loading = true;
    final file = path;
    _work = (_work ?? Future<void>.value()).then((_) async {
      var loaded = const <GameCollection>[];
      if (file != null) {
        try {
          final raw = await _offThread(_readTask(file));
          final seen = <String>{};
          loaded = [
            for (final entry in raw.map(GameCollection.fromJson))
              if (entry != null && seen.add(entry.id)) entry,
          ];
        } catch (_) {
          // Missing / corrupt file: start empty.
        }
      }
      _collections = List<GameCollection>.unmodifiable(loaded);
      for (final collection in loaded) {
        final n = int.tryParse(collection.id.substring(1));
        if (collection.id.startsWith('c') && n != null && n >= _nextId) {
          _nextId = n + 1;
        }
      }
      _loaded = true;
      _loading = false;
      ScanTrace.write('collections_loaded n=${loaded.length}');
      notifyListeners();
      _wake();
    });
  }

  void _prune() {
    _pruneWanted = false;
    final ids = _libraryIds?.call();
    if (ids == null || ids.isEmpty) {
      return;
    }
    var changed = false;
    final next = <GameCollection>[];
    for (final c in _collections) {
      final kept = c.gameIds.where(ids.contains).toList(growable: false);
      if (kept.length != c.gameIds.length) {
        changed = true;
        next.add(c.copyWith(gameIds: List<String>.unmodifiable(kept)));
      } else {
        next.add(c);
      }
    }
    if (changed) {
      _set(next);
    }
  }

  void _queueSave() {
    final file = path;
    _saveWanted = false;
    if (file == null || _saveQueued) {
      return;
    }
    _saveQueued = true;
    _work = (_work ?? Future<void>.value()).then((_) async {
      _saveQueued = false;
      final json = jsonEncode({
        'version': 1,
        'collections': [for (final c in _collections) c.toJson()],
      });
      try {
        await _offThread(_writeTask(file, json));
      } catch (_) {
        // Memory still serves this session; the next change retries.
      }
    });
  }

  static List<Object?> Function() _readTask(String path) => () {
    final file = File(path);
    if (!file.existsSync()) {
      return const [];
    }
    final decoded = jsonDecode(file.readAsStringSync());
    if (decoded is! Map || decoded['version'] != 1) {
      return const [];
    }
    final entries = decoded['collections'];
    return entries is List ? entries : const [];
  };

  static void Function() _writeTask(String path, String json) => () {
    final file = File(path);
    file.parent.createSync(recursive: true);
    final temp = File('$path.tmp');
    temp.writeAsStringSync(json, flush: true);
    temp.renameSync(path);
  };
}

/// M86: [order] (a collection's stored games) with [gameId] moved to
/// position [to] among [shown], the games its folder lists (hidden and
/// removed games are stored but not shown). Shown games are laid back
/// into the positions shown games held, so every game that is not shown
/// keeps its exact position. [to] is clamped; unchanged when [gameId] is
/// not shown.
List<String> movedInCollection(
  List<String> order,
  List<String> shown,
  String gameId,
  int to,
) {
  final from = shown.indexOf(gameId);
  if (from < 0 || shown.isEmpty) {
    return order;
  }
  final target = to.clamp(0, shown.length - 1);
  if (target == from) {
    return order;
  }
  final next = [...shown]
    ..removeAt(from)
    ..insert(target, gameId);
  final shownSet = shown.toSet();
  var i = 0;
  return [for (final id in order) shownSet.contains(id) ? next[i++] : id];
}

/// A name in `collections-state`: always in double quotes, which (like
/// `|`) can never appear inside one.
String quoteCollectionName(String name) => '"$name"';

/// `collections-state` UIA Name (M73):
/// `count=<n> names="<a>"|"<b>" focused="<name>" items=<k> ui=<mode>[ <detail>]`.
/// Every name is quoted
/// ([quoteCollectionName]); `names=` is empty with no collections and
/// `focused=""` when none is focused. [focused] is the collection focused
/// on the Library root or open; [ui] is `none`, `picker`, `options`,
/// `name`, `delete` or `remove`, and [detail] its selection (`row=…`,
/// `key=… text="…"`, `name="…"`, `game="…" from="…"`).
String collectionsStatus(
  List<GameCollection> collections, {
  GameCollection? focused,
  int focusedItems = 0,
  String ui = 'none',
  String detail = '',
}) {
  final names = [for (final c in collections) quoteCollectionName(c.name)];
  final buffer = StringBuffer()
    ..write('count=${collections.length} names=${names.join('|')} ')
    ..write('focused=${quoteCollectionName(focused?.name ?? '')} ')
    ..write('items=$focusedItems ui=$ui');
  if (detail.isNotEmpty) {
    buffer.write(' $detail');
  }
  return buffer.toString();
}

/// M86 `collection-home-state` UIA Name, e.g.
/// `pins=1 slots=3:c1 focus=c1 where=home pinned=yes reorder=off
/// last=pin order="Alpha"|"Bravo"` (`reorder=2/5` while the second of five
/// games is carried).
/// [slots] are Home slots (only collection slots are listed); [focusId] is
/// the collection Home or Library focus is on; [movingIndex] the carried
/// game's 1-based place while reordering; [order] its shown game names
/// (last, since a game name may hold a space).
String collectionHomeStatus({
  required List<String?> slots,
  String? focusId,
  String where = 'none',
  bool? pinned,
  int? movingIndex,
  List<String> order = const [],
  String last = 'none',
}) {
  final pins = [
    for (var i = 0; i < slots.length; i++)
      if (slots[i] case final id? when id.startsWith('collection:'))
        '$i:${id.substring('collection:'.length)}',
  ];
  return [
    'pins=${pins.length}',
    'slots=${pins.join(',')}',
    'focus=${focusId ?? 'none'}',
    'where=$where',
    'pinned=${pinned == null
        ? '-'
        : pinned
        ? 'yes'
        : 'no'}',
    'reorder=${movingIndex == null ? 'off' : '$movingIndex/${order.length}'}',
    'last=$last',
    'order=${[for (final name in order) '"$name"'].join('|')}',
  ].join(' ');
}
