import 'package:flutter/widgets.dart';

/// M86: a Home slot holding a collection is stored as
/// `collection:<collection id>`. Game ids are UUIDs, so the prefix never
/// collides with one, and a profile without collection slots loads and
/// saves byte for byte as before. An older build reads the string as an
/// unknown game id (an empty cell) and writes it back unchanged.
const collectionSlotPrefix = 'collection:';

/// The Home slot id for collection [collectionId].
String collectionSlotId(String collectionId) =>
    '$collectionSlotPrefix$collectionId';

bool isCollectionSlotId(String? id) =>
    id != null && id.startsWith(collectionSlotPrefix);

/// The collection id in a collection slot id, else null.
String? collectionIdOfSlot(String? id) {
  if (!isCollectionSlotId(id)) {
    return null;
  }
  final rest = id!.substring(collectionSlotPrefix.length);
  return rest.isEmpty ? null : rest;
}

/// One stored slot entry → slot id (null = empty). Strings are kept as
/// they are (game ids, `collection:<id>`); `{"collection": "<id>"}` maps
/// read as a collection slot; a `collection:` with no id reads empty.
String? _slotFromJson(Object? entry) {
  if (entry == null) {
    return null;
  }
  if (entry is Map) {
    final id = entry['collection'];
    if (id is String && id.isNotEmpty) {
      return collectionSlotId(id);
    }
  }
  final value = '$entry';
  if (isCollectionSlotId(value) && collectionIdOfSlot(value) == null) {
    return null;
  }
  return value;
}

/// Sparse desktop-style Home grid. Null slots stay empty; unpinning does
/// not compact neighbors. A slot holds a game id or (M86) a collection
/// slot id ([collectionSlotId]).
class HomeLayout {
  const HomeLayout({this.slots = const [], this.extraPages = 0});

  final List<String?> slots;

  /// Pages added from Home edit mode / "New Home page" beyond the minimum
  /// (M79: persisted so an added empty page survives relaunch).
  final int extraPages;

  HomeLayout _with(List<String?> next) => HomeLayout(
    slots: List<String?>.unmodifiable(next),
    extraPages: extraPages,
  );

  HomeLayout withExtraPages(int value) =>
      HomeLayout(slots: slots, extraPages: value < 0 ? 0 : value);

  /// Removes the empty slots [start, start + count) and shifts every later
  /// slot back (removing an empty Home page). No-op when any is occupied.
  HomeLayout removingEmptyRange(int start, int count) {
    if (start < 0 || count <= 0) {
      return this;
    }
    for (var i = start; i < start + count && i < slots.length; i++) {
      if (slots[i] != null) {
        return this;
      }
    }
    if (start >= slots.length) {
      return this;
    }
    final next = List<String?>.from(slots);
    final end = start + count > next.length ? next.length : start + count;
    next.removeRange(start, end);
    return _with(next);
  }

  /// M82 hide: takes [id]'s slot out and shifts every later slot back one,
  /// so Home closes up around a hidden game. See [inserting].
  HomeLayout collapsing(String id) {
    final index = slots.indexOf(id);
    if (index < 0) {
      return this;
    }
    final next = List<String?>.from(slots)..removeAt(index);
    return _with(next);
  }

  /// M82 unhide: puts [id] back at [at], shifting every later slot forward
  /// one (the inverse of [collapsing]). Already pinned: unchanged.
  HomeLayout inserting(String id, int at) {
    if (contains(id)) {
      return this;
    }
    final next = List<String?>.from(slots);
    final index = at < 0 ? 0 : at;
    while (next.length < index) {
      next.add(null);
    }
    next.insert(index, id);
    return _with(next);
  }

  int get length => slots.length;

  String? operator [](int index) {
    if (index < 0 || index >= slots.length) {
      return null;
    }
    return slots[index];
  }

  List<String?> padded(int minLength) {
    if (minLength <= slots.length) {
      return slots;
    }
    return [...slots, ...List<String?>.filled(minLength - slots.length, null)];
  }

  bool contains(String id) => slots.contains(id);

  int? indexOf(String id) {
    final index = slots.indexOf(id);
    return index < 0 ? null : index;
  }

  int get lastOccupiedIndex {
    for (var i = slots.length - 1; i >= 0; i--) {
      if (slots[i] != null) {
        return i;
      }
    }
    return -1;
  }

  HomeLayout pinning(String id, {int? at}) {
    final next = List<String?>.from(slots);
    for (var i = 0; i < next.length; i++) {
      if (next[i] == id) {
        next[i] = null;
      }
    }
    var slot = at;
    if (slot == null) {
      slot = next.indexWhere((value) => value == null);
      if (slot < 0) {
        slot = next.length;
      }
    }
    while (next.length <= slot) {
      next.add(null);
    }
    next[slot] = id;
    return _with(next);
  }

  HomeLayout unpinning(String id) {
    if (!contains(id)) {
      return this;
    }
    final next = [for (final value in slots) value == id ? null : value];
    return _with(next);
  }

  HomeLayout swapping(int from, int to) {
    if (from < 0 || to < 0 || from == to) {
      return this;
    }
    final maxIndex = from > to ? from : to;
    final next = padded(maxIndex + 1).toList();
    final stored = next[from];
    next[from] = next[to];
    next[to] = stored;
    return _with(next);
  }

  HomeLayout moving(int from, TraversalDirection direction, int columns) {
    if (from < 0 || columns <= 0) {
      return this;
    }
    final to = switch (direction) {
      TraversalDirection.left => from - 1,
      TraversalDirection.right => from + 1,
      TraversalDirection.up => from - columns,
      TraversalDirection.down => from + columns,
    };
    if (to < 0) {
      return this;
    }
    return swapping(from, to);
  }

  Map<String, Object?> toJson() => {
    'slots': slots,
    if (extraPages > 0) 'extraPages': extraPages,
  };

  factory HomeLayout.fromJson(Map<String, Object?> json) {
    final raw = json['slots'];
    if (raw is! List) {
      return const HomeLayout();
    }
    final extra = json['extraPages'];
    return HomeLayout(
      slots: List<String?>.unmodifiable([
        for (final entry in raw) _slotFromJson(entry),
      ]),
      extraPages: extra is int && extra > 0 ? extra : 0,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is HomeLayout &&
        other.extraPages == extraPages &&
        _nullableEquals(other.slots, slots);
  }

  @override
  int get hashCode => Object.hash(extraPages, Object.hashAll(slots));
}

bool _nullableEquals(List<String?> a, List<String?> b) {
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
