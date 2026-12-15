import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/app_paths.dart';
import 'package:homedeck/core/icon_cache.dart';
import 'package:homedeck/core/library_controller.dart';
import 'package:homedeck/core/models/app_platform.dart';
import 'package:homedeck/core/models/launch_outcome.dart';
import 'package:homedeck/core/models/launch_target.dart';
import 'package:homedeck/core/notifications.dart';
import 'package:homedeck/core/preferences_repository.dart';
import 'package:homedeck/platform/platform_adapter.dart';
import 'package:path/path.dart' as p;

import '../helpers/fake_platform_adapter.dart';
import '../helpers/test_harness.dart';

DiscoveredApp _steam(String name, int id) => DiscoveredApp(
  displayName: name,
  target: LaunchTarget(
    platform: AppPlatform.windows,
    kind: LaunchTargetKind.windowsUri,
    value: 'steam://rungameid/$id',
  ),
);

class _ThrowingAdapter extends FakePlatformAdapter {
  @override
  Future<List<DiscoveredApp>> discoverGog() async =>
      throw const FileSystemException('GOG index locked');
}

void main() {
  group('NotificationsStore', () {
    test('posts newest first, unread, capped at 50', () {
      var now = DateTime(2026, 12, 14, 10);
      final store = NotificationsStore(clock: () => now);
      for (var i = 0; i < 60; i++) {
        now = now.add(const Duration(minutes: 2));
        store.scanError('Steam', 'boom $i');
      }
      expect(store.entries, hasLength(NotificationsStore.capacity));
      expect(store.entries.first.detail, 'boom 59');
      expect(store.unreadCount, 50);
      store.markAllRead();
      expect(store.unreadCount, 0);
      expect(store.entries.every((entry) => entry.read), isTrue);
    });

    test('a repeat launch failure of the same game collapses', () {
      var now = DateTime(2026, 12, 14, 10);
      final store = NotificationsStore(clock: () => now);
      store.launchFailed('g1', 'Hades', 'missing');
      now = now.add(const Duration(seconds: 5));
      store.launchFailed('g1', 'Hades', 'missing');
      expect(store.entries, hasLength(1));
      store.launchFailed('g2', 'Celeste', 'missing');
      expect(store.entries, hasLength(2));
      now = now.add(const Duration(minutes: 5));
      store.launchFailed('g2', 'Celeste', 'missing');
      expect(store.entries, hasLength(3));
    });

    test('every kind has a title, wire name and round-trips JSON', () {
      final store = NotificationsStore(clock: () => DateTime(2026, 12, 14));
      store.gamesAdded([(id: 'a', name: 'Hades'), (id: 'b', name: 'Celeste')]);
      store.gameRemoved('c', 'Portal');
      store.launchFailed('d', 'Doom', 'This app was moved or is missing.');
      store.scanError('Epic Games', 'locked');
      store.setupError('saving your look', 'disk full');
      store.achievementUnlocked('e', 'Hades', count: 2, newest: 'Olympian');
      final kinds = [for (final entry in store.entries) entry.kind];
      expect(kinds.toSet(), NotificationKind.values.toSet());
      expect(store.entries.last.title, '2 new games added');
      expect(store.entries.last.detail, 'Hades and Celeste');
      expect(store.entries.first.title, 'Hades: 2 new achievements');
      expect(store.entries.first.detail, 'Newest: Olympian');
      for (final entry in store.entries) {
        final copy = HomeDeckNotification.fromJson(
          jsonDecode(jsonEncode(entry.toJson())),
        );
        expect(copy, entry);
      }
    });

    test('dismiss removes one, clear removes all', () {
      final store = NotificationsStore();
      final a = store.scanError('Steam', 'a');
      store.scanError('GOG', 'b');
      store.dismiss(a.id);
      expect(store.entries.map((entry) => entry.title), ['GOG scan failed']);
      store.clear();
      expect(store.entries, isEmpty);
    });

    test('persists only while active and merges events posted before the '
        'read', () async {
      final dir = Directory.systemTemp.createTempSync('notif_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = p.join(dir.path, 'notifications.json');
      final first = NotificationsStore(path: file);
      first.gameRemoved('x', 'Portal');
      await first.idle;
      expect(File(file).existsSync(), isFalse, reason: 'inactive: no IO');
      first.active = true;
      await pumpEventQueue();
      await first.idle;
      expect(File(file).existsSync(), isTrue);

      final second = NotificationsStore(path: file);
      second.scanError('Steam', 'late');
      expect(second.entries, hasLength(1));
      second.active = true;
      await pumpEventQueue();
      await second.idle;
      expect(second.entries.map((entry) => entry.kind), [
        NotificationKind.scanError,
        NotificationKind.gameRemoved,
      ]);
      second.markAllRead();
      await second.idle;

      final third = NotificationsStore(path: file)..active = true;
      await pumpEventQueue();
      await third.idle;
      expect(third.entries, hasLength(2));
      expect(third.unreadCount, 0);
    });

    test('a corrupt file starts empty', () async {
      final dir = Directory.systemTemp.createTempSync('notif_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = p.join(dir.path, 'notifications.json');
      File(file).writeAsStringSync('{not json');
      final store = NotificationsStore(path: file)..active = true;
      await pumpEventQueue();
      await store.idle;
      expect(store.loaded, isTrue);
      expect(store.entries, isEmpty);
    });

    test('status line for the UIA peer', () {
      final store = NotificationsStore();
      expect(
        notificationsStatus(
          open: false,
          entries: store.entries,
          unread: 0,
          focus: 0,
        ),
        'open=0 unread=0 count=0 focus=none kind=none first=none',
      );
      final entry = store.scanError('Steam', 'x');
      expect(
        notificationsStatus(
          open: true,
          entries: store.entries,
          unread: 1,
          focus: 0,
        ),
        'open=1 unread=1 count=1 focus=${entry.id} kind=scan-error '
        'first=scan-error',
      );
      expect(
        notificationsStatus(
          open: true,
          entries: store.entries,
          unread: 1,
          focus: 1,
        ),
        contains('focus=clear'),
      );
    });

    test('time labels', () {
      final now = DateTime(2026, 12, 14, 15, 30);
      expect(notificationTimeLabel(now, now), 'Just now');
      expect(
        notificationTimeLabel(now.subtract(const Duration(minutes: 5)), now),
        '5 min ago',
      );
      expect(
        notificationTimeLabel(now.subtract(const Duration(hours: 3)), now),
        '3 h ago',
      );
      expect(
        notificationTimeLabel(DateTime(2026, 12, 13, 9), now),
        'Yesterday',
      );
      expect(
        notificationTimeLabel(DateTime(2026, 12, 10, 9, 5), now),
        'Thu 09:05',
      );
      expect(notificationTimeLabel(DateTime(2026, 11, 2), now), '11/02');
    });
  });

  group('LibraryController events', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('notif_lib_'));
    tearDown(() {
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });

    Future<LibraryController> controller(FakePlatformAdapter adapter) async {
      final paths = AppPaths(dir);
      final library = LibraryController(
        adapter: adapter,
        preferences: PreferencesRepository(paths),
        icons: IconCache(paths),
        idFactory: SequentialIds().call,
      );
      await library.load();
      return library;
    }

    test('one scan posts one "N new games added"; nothing when none', () async {
      final adapter = FakePlatformAdapter(
        discoverResult: [_steam('Hades', 1), _steam('Celeste', 2)],
      );
      final library = await controller(adapter);
      await library.importDiscovered();
      expect(library.notifications.entries, hasLength(1));
      final entry = library.notifications.entries.single;
      expect(entry.kind, NotificationKind.gamesAdded);
      expect(entry.title, '2 new games added');
      expect(entry.gameIds, ['app-1', 'app-2']);
      await library.importDiscovered();
      expect(library.notifications.entries, hasLength(1));
    });

    test('a batch (Rescan all / setup) posts once for every store', () async {
      final adapter = FakePlatformAdapter(
        discoverResult: [_steam('Hades', 1)],
        discoverEpicResult: [_steam('Fortnite', 2)],
      );
      final library = await controller(adapter);
      library.beginScanBatch();
      await library.importEpic();
      await library.importDiscovered();
      expect(library.notifications.entries, isEmpty);
      library.endScanBatch();
      expect(library.notifications.entries.single.title, '2 new games added');
    });

    test('background rescan posts once', () async {
      final adapter = FakePlatformAdapter(
        discoverResult: [_steam('Hades', 1)],
        discoverGogResult: [_steam('Witcher', 3)],
      );
      final library = await controller(adapter);
      await library.backgroundRescan();
      expect(library.notifications.entries.single.gameIds, hasLength(2));
    });

    test('a failing store posts a scan error and the batch goes on', () async {
      final adapter = _ThrowingAdapter()..discoverResult = [_steam('Hades', 1)];
      final library = await controller(adapter);
      await library.backgroundRescan();
      final kinds = [
        for (final entry in library.notifications.entries) entry.kind,
      ];
      expect(kinds, [NotificationKind.gamesAdded, NotificationKind.scanError]);
      expect(library.notifications.entries.last.title, 'GOG scan failed');
      expect(library.notifications.entries.last.detail, contains('locked'));
    });

    test('remove posts "Game removed" with the name', () async {
      final library = await controller(FakePlatformAdapter());
      final app = await library.addRecord(
        displayName: 'Portal',
        target: windowsTarget(p.join(dir.path, 'portal.exe')),
      );
      await library.remove(app.id);
      final entry = library.notifications.entries.single;
      expect(entry.kind, NotificationKind.gameRemoved);
      expect(entry.detail, 'Portal');
    });

    test('a failed launch posts the game and the reason; success does '
        'not', () async {
      final adapter = FakePlatformAdapter();
      final library = await controller(adapter);
      final app = await library.addRecord(
        displayName: 'Doom',
        target: windowsTarget(p.join(dir.path, 'doom.exe')),
      );
      await library.launch(app.id);
      expect(library.notifications.entries, isEmpty);
      adapter.validation = LaunchFailure.missingFile(
        detail: 'Working folder not found',
      );
      await library.launch(app.id);
      final entry = library.notifications.entries.single;
      expect(entry.kind, NotificationKind.launchFailed);
      expect(entry.title, "Couldn't start Doom");
      expect(entry.detail, contains('Working folder not found'));
      expect(entry.gameIds, [app.id]);
    });
  });
}
