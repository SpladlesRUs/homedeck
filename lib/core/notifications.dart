import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:homedeck/core/off_thread.dart';
import 'package:homedeck/core/scan_trace.dart';

/// What a local notification is about (M83). Every kind is something
/// HomeDeck itself saw; nothing comes from the network.
enum NotificationKind {
  /// One scan (or Rescan all / setup scan / background rescan) added games.
  gamesAdded,

  /// A game left the library (Remove).
  gameRemoved,

  /// A launch failed (missing file, bad working folder, permission, drive).
  launchFailed,

  /// A store / ROM scan threw.
  scanError,

  /// First-run setup could not save a step.
  setupError,

  /// Steam achievements unlocked since the last snapshot (M85), one entry
  /// per game per refresh.
  achievementUnlocked;

  /// Stable wire name for `notifications.json` and the UIA state.
  String get wire => switch (this) {
    NotificationKind.gamesAdded => 'games-added',
    NotificationKind.gameRemoved => 'game-removed',
    NotificationKind.launchFailed => 'launch-failed',
    NotificationKind.scanError => 'scan-error',
    NotificationKind.setupError => 'setup-error',
    NotificationKind.achievementUnlocked => 'achievement',
  };

  static NotificationKind? fromWire(Object? value) {
    for (final kind in NotificationKind.values) {
      if (kind.wire == value) {
        return kind;
      }
    }
    return null;
  }
}

/// One entry in the Notifications panel.
@immutable
class HomeDeckNotification {
  const HomeDeckNotification({
    required this.id,
    required this.kind,
    required this.at,
    required this.title,
    this.detail = '',
    this.gameIds = const [],
    this.read = false,
  });

  final String id;
  final NotificationKind kind;
  final DateTime at;
  final String title;
  final String detail;

  /// Games it is about (added games, the failed launch's game, the removed
  /// game's old id). The first one with art gives the row its picture.
  final List<String> gameIds;
  final bool read;

  HomeDeckNotification copyWith({bool? read, DateTime? at, String? id}) {
    return HomeDeckNotification(
      id: id ?? this.id,
      kind: kind,
      at: at ?? this.at,
      title: title,
      detail: detail,
      gameIds: gameIds,
      read: read ?? this.read,
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'kind': kind.wire,
    'at': at.toUtc().toIso8601String(),
    'title': title,
    if (detail.isNotEmpty) 'detail': detail,
    if (gameIds.isNotEmpty) 'games': gameIds,
    'read': read,
  };

  static HomeDeckNotification? fromJson(Object? json) {
    if (json is! Map) {
      return null;
    }
    final kind = NotificationKind.fromWire(json['kind']);
    final id = json['id'];
    final title = json['title'];
    final at = DateTime.tryParse('${json['at']}');
    if (kind == null || id is! String || title is! String || at == null) {
      return null;
    }
    final games = json['games'];
    final detail = json['detail'];
    return HomeDeckNotification(
      id: id,
      kind: kind,
      at: at.toLocal(),
      title: title,
      detail: detail is String ? detail : '',
      gameIds: [
        if (games is List)
          for (final game in games)
            if (game is String) game,
      ],
      read: json['read'] == true,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is HomeDeckNotification &&
      other.id == id &&
      other.kind == kind &&
      other.at == at &&
      other.title == title &&
      other.detail == detail &&
      listEquals(other.gameIds, gameIds) &&
      other.read == read;

  @override
  int get hashCode =>
      Object.hash(id, kind, at, title, detail, Object.hashAll(gameIds), read);
}

/// Local notifications (M83), newest first, at most [capacity].
///
/// Persisted in `<support>/notifications.json`, written atomically (temp
/// file + rename) through [offThread]. Like [SearchHistoryStore], nothing
/// touches the disk while [active] is false (the app keeps it false while
/// a scan is busy or at cold empty rest), so it never runs on the scan /
/// commit path or during the M60 empty rescan. Events posted before the
/// first read are shown at once and merged with the file after it.
///
/// Posting never opens anything or moves focus: the screen only shows the
/// unread badge on the bell.
class NotificationsStore extends ChangeNotifier {
  NotificationsStore({
    this.path,
    OffThreadRunner offThread = runInline,
    DateTime Function()? clock,
  }) : _offThread = offThread,
       _clock = clock ?? DateTime.now;

  static const int capacity = 50;

  /// A repeat of the newest entry (same kind and game) inside this window
  /// replaces it instead of stacking (a launch failing on every press).
  static const Duration collapseWindow = Duration(minutes: 1);

  /// Longest detail kept (error text).
  static const int maxDetail = 200;

  /// `<support>/notifications.json`, or null for memory only.
  final String? path;
  final OffThreadRunner _offThread;
  final DateTime Function() _clock;

  List<HomeDeckNotification> _entries = const [];
  final List<List<HomeDeckNotification> Function(List<HomeDeckNotification>)>
  _pending = [];
  bool _active = false;
  bool _loaded = false;
  bool _loading = false;
  bool _saveWanted = false;
  bool _saveQueued = false;
  int _seq = 0;
  Future<void> _work = Future<void>.value();

  bool get active => _active;
  bool get loaded => _loaded || path == null;

  /// Newest first.
  List<HomeDeckNotification> get entries => _entries;

  int get unreadCount => _entries.where((entry) => !entry.read).length;

  /// Completes when the read and every queued write have finished (tests).
  Future<void> get idle async {
    var seen = _work;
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

  /// Adds an unread entry at the top and returns it.
  HomeDeckNotification post(
    NotificationKind kind,
    String title, {
    String detail = '',
    List<String> gameIds = const [],
  }) {
    final now = _clock();
    final trimmed = detail.trim().replaceAll(RegExp(r'\s+'), ' ');
    final entry = HomeDeckNotification(
      id: '${now.millisecondsSinceEpoch.toRadixString(36)}-${_seq++}',
      kind: kind,
      at: now,
      title: title,
      detail: trimmed.length <= maxDetail
          ? trimmed
          : '${trimmed.substring(0, maxDetail - 1)}…',
      gameIds: List<String>.unmodifiable(gameIds),
    );
    ScanTrace.write('notification_post kind=${kind.wire} id=${entry.id}');
    _apply((entries) {
      final rest = [...entries];
      if (rest.isNotEmpty) {
        final top = rest.first;
        // Achievement entries never collapse: each carries distinct
        // unlocks (the M85 snapshot already dedups them).
        if (top.kind == entry.kind &&
            entry.kind != NotificationKind.achievementUnlocked &&
            listEquals(top.gameIds, entry.gameIds) &&
            entry.gameIds.isNotEmpty &&
            entry.at.difference(top.at).abs() < collapseWindow) {
          rest.removeAt(0);
        }
      }
      return [entry, ...rest].take(capacity).toList();
    });
    return entry;
  }

  /// "N new games added" for one scan batch.
  HomeDeckNotification? gamesAdded(List<({String id, String name})> games) {
    if (games.isEmpty) {
      return null;
    }
    final count = games.length;
    return post(
      NotificationKind.gamesAdded,
      count == 1 ? '1 new game added' : '$count new games added',
      detail: _nameList([for (final game in games) game.name]),
      gameIds: [for (final game in games) game.id],
    );
  }

  /// M94: one entry for the games that left with an unlinked ROM folder.
  HomeDeckNotification? gamesRemoved(List<String> names) {
    if (names.isEmpty) {
      return null;
    }
    final count = names.length;
    return post(
      NotificationKind.gameRemoved,
      count == 1 ? 'Game removed' : '$count games removed',
      detail: _nameList(names),
    );
  }

  HomeDeckNotification gameRemoved(String id, String name) => post(
    NotificationKind.gameRemoved,
    'Game removed',
    detail: name,
    gameIds: [id],
  );

  HomeDeckNotification launchFailed(String id, String name, String reason) =>
      post(
        NotificationKind.launchFailed,
        "Couldn't start $name",
        detail: reason,
        gameIds: [id],
      );

  HomeDeckNotification scanError(String store, Object error) =>
      post(NotificationKind.scanError, '$store scan failed', detail: '$error');

  HomeDeckNotification setupError(String step, Object error) => post(
    NotificationKind.setupError,
    'Setup: $step failed',
    detail: '$error',
  );

  /// M85: `<Game>: N new achievements`, naming the [newest] unlock (an
  /// unlocked hidden achievement shows its real name).
  HomeDeckNotification achievementUnlocked(
    String gameId,
    String gameName, {
    required int count,
    String newest = '',
  }) => post(
    NotificationKind.achievementUnlocked,
    count == 1
        ? '$gameName: 1 new achievement'
        : '$gameName: $count new achievements',
    detail: newest.isEmpty ? '' : 'Newest: $newest',
    gameIds: [gameId],
  );

  /// Opening the panel reads everything.
  void markAllRead() {
    if (unreadCount == 0) {
      return;
    }
    _apply(
      (entries) => [for (final entry in entries) entry.copyWith(read: true)],
    );
  }

  /// X on a row.
  void dismiss(String id) {
    _apply((entries) => entries.where((entry) => entry.id != id).toList());
  }

  /// "Clear all".
  void clear() => _apply((_) => const []);

  void _apply(
    List<HomeDeckNotification> Function(List<HomeDeckNotification>) change,
  ) {
    if (!_loaded && path != null) {
      _pending.add(change);
      _entries = List<HomeDeckNotification>.unmodifiable(change(_entries));
      notifyListeners();
      return;
    }
    final next = List<HomeDeckNotification>.unmodifiable(change(_entries));
    if (listEquals(next, _entries)) {
      return;
    }
    _entries = next;
    notifyListeners();
    _saveWanted = true;
    if (_active) {
      _queueSave();
    }
  }

  void _wake() {
    if (!_active || path == null) {
      return;
    }
    if (!_loaded) {
      _startLoad();
      return;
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
    final file = path!;
    _work = _work.then((_) async {
      var next = <HomeDeckNotification>[];
      try {
        final raw = await _offThread(_readTask(file));
        next = [for (final item in raw) ?HomeDeckNotification.fromJson(item)]
            .take(capacity)
            .toList();
      } catch (_) {
        // Missing / corrupt file: start empty.
      }
      for (final change in _pending) {
        next = change(next);
      }
      if (_pending.isNotEmpty) {
        _saveWanted = true;
      }
      _pending.clear();
      _entries = List<HomeDeckNotification>.unmodifiable(next);
      _loaded = true;
      _loading = false;
      ScanTrace.write('notifications_loaded n=${_entries.length}');
      notifyListeners();
      _wake();
    });
  }

  void _queueSave() {
    final file = path;
    _saveWanted = false;
    if (file == null || _saveQueued) {
      return;
    }
    _saveQueued = true;
    _work = _work.then((_) async {
      _saveQueued = false;
      final json = jsonEncode({
        'version': 1,
        'notifications': [for (final entry in _entries) entry.toJson()],
      });
      try {
        for (var attempt = 0; ; attempt++) {
          try {
            await _offThread(_writeTask(file, json));
            break;
          } on FileSystemException catch (error) {
            final code = error.osError?.errorCode;
            if ((code != 5 && code != 32) || attempt == 4) {
              rethrow;
            }
            await Future<void>.delayed(Duration(milliseconds: 10 << attempt));
          }
        }
        ScanTrace.write('notifications_saved n=${_entries.length}');
      } catch (error) {
        _saveWanted = true;
        ScanTrace.write('notifications_save_failed error=$error');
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
    final items = decoded['notifications'];
    return items is List ? items : const [];
  };

  static void Function() _writeTask(String path, String json) => () {
    final file = File(path);
    file.parent.createSync(recursive: true);
    final temp = File('$path.tmp');
    temp.writeAsStringSync(json, flush: true);
    temp.renameSync(path);
  };
}

/// "Hades", "Hades and Celeste", "Hades, Celeste and 3 more".
String _nameList(List<String> names) {
  if (names.isEmpty) {
    return '';
  }
  if (names.length == 1) {
    return names.first;
  }
  if (names.length == 2) {
    return '${names[0]} and ${names[1]}';
  }
  return '${names[0]}, ${names[1]} and ${names.length - 2} more';
}

/// Row time: "Just now", "5 min ago", "3 h ago", "Yesterday", "Mon 14:05"
/// within a week, else "12/03".
String notificationTimeLabel(DateTime at, DateTime now) {
  final age = now.difference(at);
  if (age < const Duration(minutes: 1)) {
    return 'Just now';
  }
  if (age < const Duration(hours: 1)) {
    return '${age.inMinutes} min ago';
  }
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(at.year, at.month, at.day);
  final days = today.difference(day).inDays;
  if (days == 0) {
    return '${age.inHours} h ago';
  }
  if (days == 1) {
    return 'Yesterday';
  }
  final hhmm =
      '${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}';
  if (days < 7) {
    const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return '${names[at.weekday - 1]} $hhmm';
  }
  return '${at.month.toString().padLeft(2, '0')}/${at.day.toString().padLeft(2, '0')}';
}

/// `notifications-state` UIA Name, for example
/// `open=1 unread=0 count=2 focus=m3x-0 kind=games-added first=games-added`
/// (`focus=clear` on Clear all, `none` while closed or empty).
String notificationsStatus({
  required bool open,
  required List<HomeDeckNotification> entries,
  required int unread,
  required int focus,
}) {
  final focused = open && focus >= 0 && focus < entries.length
      ? entries[focus]
      : null;
  final onClear = open && entries.isNotEmpty && focus == entries.length;
  final focusId = focused?.id ?? (onClear ? 'clear' : 'none');
  return 'open=${open ? 1 : 0} unread=$unread count=${entries.length} '
      'focus=$focusId kind=${focused?.kind.wire ?? 'none'} '
      'first=${entries.isEmpty ? 'none' : entries.first.kind.wire}';
}
