import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:homedeck/core/auto_art.dart';
import 'package:homedeck/core/collections.dart';
import 'package:homedeck/core/game_art.dart';
import 'package:homedeck/core/game_art_cache.dart';
import 'package:homedeck/core/game_settings.dart';
import 'package:homedeck/core/generated_icon.dart';
import 'package:homedeck/core/home_layouts.dart';
import 'package:homedeck/core/icon_cache.dart';
import 'package:homedeck/core/library_groups.dart';
import 'package:homedeck/core/models/app_platform.dart';
import 'package:homedeck/core/models/app_record.dart';
import 'package:homedeck/core/models/audio_prefs.dart';
import 'package:homedeck/core/models/game_overrides.dart';
import 'package:homedeck/core/models/game_source.dart';
import 'package:homedeck/core/models/home_deck_state.dart';
import 'package:homedeck/core/models/home_layout.dart';
import 'package:homedeck/core/models/launch_outcome.dart';
import 'package:homedeck/core/models/launch_target.dart';
import 'package:homedeck/core/models/tile_kind.dart';
import 'package:homedeck/core/models/tile_layout.dart';
import 'package:homedeck/core/notifications.dart';
import 'package:homedeck/core/off_thread.dart';
import 'package:homedeck/core/placeholder_png.dart';
import 'package:homedeck/core/preferences_repository.dart';
import 'package:homedeck/core/recents.dart';
import 'package:homedeck/core/rom_folders.dart';
import 'package:homedeck/core/search_history.dart';
import 'package:homedeck/core/scan_trace.dart';
import 'package:homedeck/core/windows_paths.dart';
import 'package:homedeck/platform/epic_library.dart';
import 'package:homedeck/platform/platform_adapter.dart';
import 'package:homedeck/platform/rom_library.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

typedef IdFactory = String Function();

/// Shared library behavior. Widgets talk to this, never to a platform adapter.
class LibraryController extends ChangeNotifier {
  LibraryController({
    required PlatformAdapter adapter,
    required PreferencesRepository preferences,
    required IconCache icons,
    IdFactory? idFactory,
    this.seedDemo = false,
    OffThreadRunner offThread = runInline,
    GameArtCache? art,
    RecentsStore? recents,
    CollectionsStore? collections,
    SearchHistoryStore? searchHistory,
    NotificationsStore? notifications,
    AutoArtService? autoArt,
  }) : art = art ?? GameArtCache.disabled(),
       autoArt = autoArt ?? AutoArtService.disabled(),
       notifications = notifications ?? NotificationsStore(),
       searchHistory = searchHistory ?? SearchHistoryStore(),
       recents = recents ?? RecentsStore(),
       collections = collections ?? CollectionsStore(),
       _adapter = adapter,
       _preferences = preferences,
       _icons = icons,
       _offThread = offThread,
       _idFactory = idFactory ?? const Uuid().v4 {
    this.recents.libraryIds = () => {for (final app in _state.apps) app.id};
    this.collections.libraryIds = () => {for (final app in _state.apps) app.id};
    this.collections.addListener(_dropDeletedCollectionSlots);
    this.autoArt
      ..queries = _autoArtQueries
      ..roots = (() => this.art.roots ?? ArtRoots(customRoot: this.art.customRoot))
      ..onArtChanged = this.art.revalidate;
  }

  /// Tiles per scan-import commit (M63). Small enough that each UI-isolate
  /// turn stays short; large enough that library.json is not rewritten per
  /// tile.
  static const importChunkSize = 8;

  final PlatformAdapter _adapter;
  final PreferencesRepository _preferences;
  final IconCache _icons;
  final IdFactory _idFactory;
  final OffThreadRunner _offThread;

  /// Cover / hero art per game (M65). Disabled unless the app passes one.
  final GameArtCache art;

  /// M98 automatic artwork downloader (opt-in). Disabled (no root, never
  /// fetches) unless the app passes one.
  final AutoArtService autoArt;

  List<ArtQuery> _autoArtQueries() => [
    for (final app in _state.apps) artQueryFor(app),
  ];

  /// Push the saved "Automatic artwork" choice into the downloader and the
  /// art cache (which reads `art-auto` only while it is on).
  void _syncAutoArt() {
    autoArt.enabled = _state.autoArtwork;
    art.autoRoot = autoArt.readRoot;
  }

  /// M98 Settings "Automatic artwork".
  Future<void> setAutoArtwork(bool value) async {
    if (value == _state.autoArtwork) {
      return;
    }
    final done = _commit((state) => state.copyWith(autoArtwork: value));
    _syncAutoArt();
    await done;
  }

  /// Recently launched games (M67). Memory only unless the app passes one.
  final RecentsStore recents;

  /// Recent Global Search queries (M80). Memory only unless the app passes
  /// one.
  final SearchHistoryStore searchHistory;

  /// Named collections (M73). Memory only unless the app passes one.
  final CollectionsStore collections;

  /// Local notifications (M83). Memory only unless the app passes one.
  final NotificationsStore notifications;

  /// Open scan batches (M83). Every [importDiscovered] is one; Rescan all,
  /// first-run setup and [backgroundRescan] wrap theirs in an outer one so
  /// the whole run posts a single "N new games added".
  int _scanBatchDepth = 0;
  final List<String> _scanBatchAdded = [];

  /// Starts (or nests into) a scan batch.
  void beginScanBatch() {
    _scanBatchDepth++;
  }

  /// Ends a scan batch; the outermost posts what the batch added (games
  /// removed again before the end are left out).
  void endScanBatch() {
    if (_scanBatchDepth == 0) {
      return;
    }
    _scanBatchDepth--;
    if (_scanBatchDepth > 0 || _scanBatchAdded.isEmpty) {
      return;
    }
    final ids = List<String>.of(_scanBatchAdded);
    _scanBatchAdded.clear();
    final byId = _effective().byId;
    notifications.gamesAdded([
      for (final id in ids)
        if (byId[id] case final app?) (id: id, name: app.displayName),
    ]);
  }

  static String _scanLabelName(String label) => switch (label) {
    'steam' => 'Steam',
    'start_menu' => 'Start Menu',
    'roms' => 'ROM folder',
    'epic' => 'Epic Games',
    'gog' => 'GOG',
    'ubisoft' => 'Ubisoft Connect',
    'ea' => 'EA app',
    'battlenet' => 'Battle.net',
    'xbox' => 'Xbox',
    _ => label,
  };
  bool _importSaveQueued = false;
  Future<void> _iconQueue = Future<void>.value();

  /// Debug/test only. Release builds never pass true.
  final bool seedDemo;

  HomeDeckState _state = const HomeDeckState();
  bool _loaded = false;

  /// Serializes disk writes. Ally Phase2 at 4996779 saw `apps=[]` at close
  /// after successful adds because overlapping `_commit`s built from a stale
  /// empty `_state` (window/audio prefs) finished after the add write.
  Future<void> _writeChain = Future<void>.value();
  int _commitGeneration = 0;

  bool get isLoaded => _loaded;

  HomeDeckState get state => _state;

  /// Full library, in library order, as every screen shows it (M82
  /// renames, folder moves and launch options applied; hidden games
  /// included). Not the Home desktop.
  List<AppRecord> get apps => _effective().ordered;

  /// What the scans found, without M82 per-game settings. Import dedupe
  /// and art use this so a rename or Steam launch options never re-import
  /// or re-key a game.
  List<AppRecord> get rawApps => _state.orderedApps;

  /// [apps] minus hidden games, unless Settings → "Show hidden games".
  /// Library folders, Search and collections are built from this.
  List<AppRecord> get visibleApps => _effective().visible;

  HomeDeckState? _effectiveFor;
  ({
    List<AppRecord> ordered,
    List<AppRecord> visible,
    Map<String, AppRecord> byId,
  })?
  _effectiveCache;

  ({
    List<AppRecord> ordered,
    List<AppRecord> visible,
    Map<String, AppRecord> byId,
  })
  _effective() {
    final cached = _effectiveCache;
    if (cached != null && identical(_effectiveFor, _state)) {
      return cached;
    }
    final overrides = _state.gameOverrides;
    final ordered = List<AppRecord>.unmodifiable([
      for (final app in _state.orderedApps)
        applyGameOverrides(app, overrides[app.id]),
    ]);
    final showHidden = _state.showHiddenGames;
    final visible = overrides.isEmpty || showHidden
        ? ordered
        : List<AppRecord>.unmodifiable(
            ordered.where((app) => !(overrides[app.id]?.hidden ?? false)),
          );
    final next = (
      ordered: ordered,
      visible: visible,
      byId: {for (final app in ordered) app.id: app},
    );
    _effectiveFor = _state;
    _effectiveCache = next;
    return next;
  }

  /// M82 per-game settings for [id] ([GameOverrides.none] when unset).
  GameOverrides overridesFor(String id) =>
      _state.gameOverrides[id] ?? GameOverrides.none;

  /// Hidden from Home, Library, Search, Recents and collections.
  bool isHidden(String id) => _state.gameOverrides[id]?.hidden ?? false;

  bool _shownInLists(String id) => _state.showHiddenGames || !isHidden(id);

  /// The game as the scan found it (no M82 settings), or null.
  AppRecord? rawById(String id) {
    for (final app in _state.apps) {
      if (app.id == id) {
        return app;
      }
    }
    return null;
  }

  HomeLayout get home => _state.home;

  AppPlatform get hostPlatform => _adapter.platform;

  /// Home slots. A hidden game is taken off Home when it is hidden (the
  /// page closes up; its slot is kept in [GameOverrides.homeSlot]) and put
  /// back while "Show hidden games" is on. Any hidden id still in the
  /// layout without that setting reads empty. M86: a collection slot reads
  /// empty until the collections file is read, and when its collection is
  /// gone.
  List<String?> homeSlots({required int minLength}) {
    final slots = _state.home.padded(minLength);
    final hides = _state.gameOverrides.isNotEmpty && !_state.showHiddenGames;
    if (!hides && !slots.any(isCollectionSlotId)) {
      return slots;
    }
    return [
      for (final id in slots)
        id == null
            ? null
            : isCollectionSlotId(id)
            ? (homeCollection(id) == null ? null : id)
            : hides && isHidden(id)
            ? null
            : id,
    ];
  }

  /// M86: the collection folder a Home collection slot shows (its games
  /// as the Library folder lists them), or null when the slot is not a
  /// collection slot, the collections file is not read yet or the
  /// collection is gone.
  LibrarySection? homeCollection(String slotId) {
    final id = collectionIdOfSlot(slotId);
    if (id == null || !collections.loaded || collections.byId(id) == null) {
      return null;
    }
    for (final section in collectionSections()) {
      if (section.collectionId == id) {
        return section;
      }
    }
    return null;
  }

  /// M86: collection [collectionId] has a Home slot.
  bool isCollectionOnHome(String collectionId) =>
      _state.home.contains(collectionSlotId(collectionId));

  /// M86: pin collection [collectionId] to Home (first empty slot, or
  /// [at]). No-op until the collections file is read or when it is gone.
  Future<void> pinCollectionToHome(String collectionId, {int? at}) async {
    if (!collections.loaded || collections.byId(collectionId) == null) {
      return;
    }
    final slot = collectionSlotId(collectionId);
    await _commit(
      (state) => state.copyWith(home: state.home.pinning(slot, at: at)),
    );
  }

  /// M86: take collection [collectionId]'s slot off Home.
  Future<void> unpinCollectionFromHome(String collectionId) async {
    final slot = collectionSlotId(collectionId);
    if (!_state.home.contains(slot)) {
      return;
    }
    await _commit((state) => state.copyWith(home: state.home.unpinning(slot)));
  }

  /// M86: a deleted collection leaves Home (its slot empties). Runs on
  /// every collections change once the file is read; only writes when a
  /// slot points at a collection that is gone.
  void _dropDeletedCollectionSlots() {
    if (!_loaded || !collections.loaded) {
      return;
    }
    final gone = [
      for (final id in _state.home.slots)
        if (collectionIdOfSlot(id) case final c?
            when collections.byId(c) == null)
          id!,
    ];
    if (gone.isEmpty) {
      return;
    }
    unawaited(
      _commit((state) {
        var home = state.home;
        for (final id in gone) {
          home = home.unpinning(id);
        }
        return state.copyWith(home: home);
      }).catchError((_) {}),
    );
  }

  /// Pinned to Home. A hidden game that was pinned still counts (it goes
  /// back in its slot when unhidden).
  bool isOnHome(String id) =>
      _state.home.contains(id) ||
      (_state.gameOverrides[id]?.homeSlot != null && isHidden(id));

  List<LibrarySection> librarySections(LibraryGroupMode mode) {
    final grouped = groupLibrary(visibleApps, mode: mode);
    final order = mode == LibraryGroupMode.console
        ? _state.consoleFolderOrder
        : _state.storeFolderOrder;
    return applyFolderOrder(
      grouped,
      order,
      includeEmptyFromOrder: !_state.hideEmptyPlatforms,
    );
  }

  /// One Library folder per collection (after the store / console
  /// folders), holding the games still in the library in the order they
  /// were added. Empty until the collections file has been read.
  List<LibrarySection> collectionSections() {
    final all = collections.collections;
    if (!collections.loaded || all.isEmpty) {
      return const [];
    }
    // M86: Home reads this per collection slot on every frame; rebuild
    // only when the library state or the collections changed.
    final cached = _collectionSectionsCache;
    if (cached != null &&
        identical(_collectionSectionsFor, _state) &&
        identical(_collectionSectionsOf, all)) {
      return cached;
    }
    _collectionSectionsFor = _state;
    _collectionSectionsOf = all;
    final byId = {for (final app in visibleApps) app.id: app};
    return _collectionSectionsCache = [
      for (final collection in all)
        LibrarySection(
          title: collection.name,
          collectionId: collection.id,
          apps: List<AppRecord>.unmodifiable([
            for (final id in collection.gameIds) ?byId[id],
          ]),
        ),
    ];
  }

  List<LibrarySection>? _collectionSectionsCache;
  HomeDeckState? _collectionSectionsFor;
  List<GameCollection>? _collectionSectionsOf;

  /// Library root folders: [librarySections] then [collectionSections].
  List<LibrarySection> libraryFolders(LibraryGroupMode mode) {
    final sections = librarySections(mode);
    final named = collectionSections();
    if (named.isEmpty) {
      return sections;
    }
    return [...sections, ...named];
  }

  Future<void> load() async {
    await _icons.ensureReady();
    _state = await _preferences.load();
    if (seedDemo && _state.apps.isEmpty) {
      _state = await _buildDemoState();
      await _preferences.save(_state);
    }
    _loaded = true;
    _syncAutoArt();
    notifyListeners();
  }

  Future<void> persist() => _preferences.save(_state);

  /// M74 suspend flush: write library.json (window and audio prefs
  /// included) off the UI isolate, after any queued write. An empty library
  /// is skipped: every commit already wrote it synchronously.
  Future<void> flushOffThread() {
    final done = _writeChain.catchError((_) {}).then((_) async {
      final snapshot = _state;
      if (snapshot.apps.isEmpty) {
        return;
      }
      try {
        await _preferences.saveOffThread(snapshot, _offThread);
      } catch (_) {
        // The next commit writes again.
      }
    });
    _writeChain = done.catchError((_) {});
    return done;
  }

  DateTime? _lastScanAt;

  /// When the last store scan finished (any store, any path), or null.
  DateTime? get lastScanAt => _lastScanAt;

  bool _backgroundScanBusy = false;

  /// True while [backgroundRescan] runs. It shows no busy chrome.
  bool get backgroundScanBusy => _backgroundScanBusy;

  /// M74 after-resume rescan: every store in the Rescan all order, with no
  /// busy chrome, so a populated library stays on screen. Returns the
  /// number of tiles added. A store that fails does not stop the rest.
  Future<int> backgroundRescan() async {
    if (_backgroundScanBusy) {
      return 0;
    }
    _backgroundScanBusy = true;
    notifyListeners();
    final trace = ScanTrace.begin('background_rescan');
    var added = 0;
    beginScanBatch();
    try {
      final scans = <Future<int> Function()>[
        importEpic,
        importDiscovered,
        importGog,
        importUbisoft,
        importEa,
        importBattlenet,
        importXbox,
        importRoms,
        importStartMenu,
      ];
      for (final scan in scans) {
        try {
          added += await scan();
        } catch (_) {
          // Next store.
        }
      }
    } finally {
      endScanBatch();
      trace.end(added: added);
      _backgroundScanBusy = false;
      notifyListeners();
    }
    return added;
  }

  Future<AppRecord?> addFromPicker({bool pinToHome = true}) async {
    final picked = await _adapter.pickLaunchTarget();
    if (picked == null) {
      return null;
    }
    // pinToHome defaults true so Ally Phase2 (SendKeys 'a' → Open → Add to
    // HomeDeck) leaves a Home pin Enter can launch without a second Confirm.
    final record = await addRecord(
      displayName: picked.displayName,
      target: picked.target,
      kind: picked.kind,
      pinToHome: pinToHome,
    );
    // Refuse "success" without a durable tile PNG (Ally false PASS with
    // apps=[] / only _homedeck_ready.png).
    final tile =
        _icons.absoluteFile(record.iconRef) ??
        _icons.absoluteFile('icons/${record.id}.png');
    if (tile == null) {
      await _icons.writePng(record.id, placeholderPng);
      final again = _icons.absoluteFile('icons/${record.id}.png');
      if (again == null) {
        throw StateError('addFromPicker produced no icons/${record.id}.png');
      }
    }
    return record;
  }

  Future<String?> pickFile({
    required String label,
    required List<String> extensions,
  }) {
    return _adapter.pickFile(label: label, extensions: extensions);
  }

  /// Platform Steam library scan on Windows.
  Future<List<DiscoveredApp>> discoverInstalled() => _adapter.discover();

  /// Platform Start Menu Programs scan on Windows.
  Future<List<DiscoveredApp>> discoverStartMenu() =>
      _adapter.discoverStartMenu();

  /// Platform ROM-folder scan on Windows.
  Future<List<DiscoveredApp>> discoverRoms() => _adapter.discoverRoms(
    romRoot: _state.romRoot,
    extraRomFolders: _state.extraRomFolders,
    emulator: resolveRomEmulator(),
  );

  /// Platform Epic Games Launcher manifest scan on Windows.
  Future<List<DiscoveredApp>> discoverEpic() => _adapter.discoverEpic();

  /// Platform GOG Galaxy install scan on Windows.
  Future<List<DiscoveredApp>> discoverGog() => _adapter.discoverGog();

  /// Platform Ubisoft Connect install scan on Windows.
  Future<List<DiscoveredApp>> discoverUbisoft() => _adapter.discoverUbisoft();

  /// Platform EA App / Origin install scan on Windows.
  Future<List<DiscoveredApp>> discoverEa() => _adapter.discoverEa();

  /// Platform Battle.net install scan on Windows.
  Future<List<DiscoveredApp>> discoverBattlenet() =>
      _adapter.discoverBattlenet();

  /// Platform Xbox / Microsoft Store / Game Pass PC install scan on Windows.
  Future<List<DiscoveredApp>> discoverXbox() => _adapter.discoverXbox();

  /// Adds discovered apps that are not already in the library. Does not pin
  /// to Home — Library / By app holds them.
  ///
  /// Dedupes native / URI / shortcut tiles by launch [LaunchTarget.value], and
  /// emulated tiles by [LaunchTarget.romPath] so multiple ROMs sharing one
  /// emulator (or an empty emulator) still import.
  ///
  /// [discover] defaults to Steam ([PlatformAdapter.discover]); use
  /// [importStartMenu] / [importRoms] / [importEpic] / [importGog] /
  /// [importUbisoft] / [importEa] / [importBattlenet] / [importXbox] for the
  /// other scanners.
  Future<int> importDiscovered({
    bool pinToHome = false,
    Future<List<DiscoveredApp>> Function()? discover,
    String label = 'steam',
  }) async {
    final trace = ScanTrace.begin(label);
    beginScanBatch();
    try {
      final found = await (discover ?? _adapter.discover)();
      trace.phase('discover');
      final added = await _importFound(found, pinToHome: pinToHome);
      trace.phase('import');
      trace.end(found: found.length, added: added);
      return added;
    } catch (error) {
      trace.end(error: error);
      // M83: memory only here; the store writes once scans are done.
      notifications.scanError(_scanLabelName(label), error);
      rethrow;
    } finally {
      _lastScanAt = DateTime.now();
      endScanBatch();
    }
  }

  Future<int> _importFound(
    List<DiscoveredApp> found, {
    required bool pinToHome,
  }) async {
    if (found.isEmpty) {
      return 0;
    }
    final existing = <String>{};
    for (final app in rawApps) {
      for (final target in app.targets.values) {
        final key = _importDedupeKey(kind: app.kind, target: target);
        if (key.isNotEmpty) {
          existing.add(key);
        }
      }
    }
    final fresh = <DiscoveredApp>[];
    for (final discovery in found) {
      final key = _importDedupeKey(
        kind: discovery.kind,
        target: discovery.target,
      );
      if (key.isEmpty || existing.contains(key)) {
        continue;
      }
      existing.add(key);
      fresh.add(discovery);
    }
    // M63: tiles land in chunks — placeholder PNGs and library.json are
    // written off the UI isolate, one in-memory commit per chunk, and the
    // event loop gets a turn between chunks so frames / input keep flowing.
    var added = 0;
    for (var start = 0; start < fresh.length; start += importChunkSize) {
      final chunk = fresh.sublist(
        start,
        start + importChunkSize > fresh.length
            ? fresh.length
            : start + importChunkSize,
      );
      final records = <AppRecord>[];
      for (final discovery in chunk) {
        final id = _idFactory();
        records.add(
          AppRecord(
            id: id,
            displayName: discovery.displayName,
            iconRef: _icons.paths.iconRelativeRef(id),
            position: apps.length + records.length,
            kind: discovery.kind,
            console: discovery.kind == TileKind.emulated
                ? SourceInference.consoleFor(discovery.target)
                : null,
            store: discovery.kind == TileKind.native
                ? SourceInference.storeFor(discovery.target)
                : null,
            targets: {discovery.target.platform: discovery.target},
          ),
        );
      }
      await _icons.writePngsOffThread({
        for (final record in records) record.id: placeholderPng,
      });
      _commitImported(records, pinToHome: pinToHome);
      if (_scanBatchDepth > 0) {
        _scanBatchAdded.addAll([for (final record in records) record.id]);
      }
      for (final record in records) {
        _queueIconUpgrade(record);
      }
      added += records.length;
      if (start + importChunkSize < fresh.length) {
        await Future<void>.delayed(Duration.zero);
      }
    }
    // Callers (and Ally / CI library.json polls) expect a durable file once
    // the import returns.
    await _writeChain;
    return added;
  }

  /// Start Menu Programs discover → same import path as Steam (no Home pins).
  Future<int> importStartMenu({bool pinToHome = false}) {
    return importDiscovered(
      pinToHome: pinToHome,
      discover: _adapter.discoverStartMenu,
      label: 'start_menu',
    );
  }

  /// ROM-folder discover → Library emulated tiles (no Home pins).
  Future<int> importRoms({bool pinToHome = false}) {
    return importDiscovered(
      pinToHome: pinToHome,
      discover: discoverRoms,
      label: 'roms',
    );
  }

  /// Epic Games Launcher discover → Library native tiles (no Home pins).
  Future<int> importEpic({bool pinToHome = false}) {
    return importDiscovered(
      pinToHome: pinToHome,
      discover: _adapter.discoverEpic,
      label: 'epic',
    );
  }

  /// Sync `HOMEDECK_EPIC_ROOT` fixture → Library (placeholder icons).
  ///
  /// Ally empty-rescan populate must finish inside the MethodChannel /
  /// busy-peer GETOBJECT turn — async discover + `resolveIcon` await the
  /// event loop that Ally's SendMessage flood starves (~104s @ e66e193).
  int importEpicFixtureSync({bool pinToHome = false, String? epicRoot}) {
    final trace = ScanTrace.begin('epic_fixture_sync');
    final found = EpicLibraryScanner.discoverEpicFixtureSync(
      epicRoot: epicRoot,
    );
    trace.phase('discover');
    if (found.isEmpty) {
      trace.end(found: 0, added: 0);
      return 0;
    }
    final existing = <String>{};
    for (final app in rawApps) {
      for (final target in app.targets.values) {
        final key = _importDedupeKey(kind: app.kind, target: target);
        if (key.isNotEmpty) {
          existing.add(key);
        }
      }
    }
    var added = 0;
    for (final discovery in found) {
      final key = _importDedupeKey(
        kind: discovery.kind,
        target: discovery.target,
      );
      if (key.isEmpty || existing.contains(key)) {
        continue;
      }
      final id = _idFactory();
      final relative = _icons.paths.iconRelativeRef(id);
      try {
        final file = _icons.fileInIconsDir(p.posix.basename(relative));
        _icons.writeBytesSync(file, placeholderPng, flush: false);
      } catch (_) {
        // Still commit the tile — icon backfill can retry later.
      }
      final record = AppRecord(
        id: id,
        displayName: discovery.displayName,
        iconRef: relative,
        position: apps.length + added,
        kind: discovery.kind,
        store: SourceInference.storeFor(discovery.target),
        targets: {discovery.target.platform: discovery.target},
      );
      // ignore: discarded_futures — saveSync inside _commit; chain is best-effort.
      _commit((state) {
        var home = state.home;
        if (pinToHome) {
          home = home.pinning(id);
        }
        return state.copyWith(
          apps: List<AppRecord>.unmodifiable([...state.apps, record]),
          layout: state.layout.placing(id),
          home: home,
        );
      });
      existing.add(key);
      added++;
    }
    trace.phase('import');
    trace.end(found: found.length, added: added);
    return added;
  }

  /// GOG Galaxy discover → Library native tiles (no Home pins).
  Future<int> importGog({bool pinToHome = false}) {
    return importDiscovered(
      pinToHome: pinToHome,
      discover: _adapter.discoverGog,
      label: 'gog',
    );
  }

  /// Ubisoft Connect discover → Library native tiles (no Home pins).
  Future<int> importUbisoft({bool pinToHome = false}) {
    return importDiscovered(
      pinToHome: pinToHome,
      discover: _adapter.discoverUbisoft,
      label: 'ubisoft',
    );
  }

  /// EA App / Origin discover → Library native tiles (no Home pins).
  Future<int> importEa({bool pinToHome = false}) {
    return importDiscovered(
      pinToHome: pinToHome,
      discover: _adapter.discoverEa,
      label: 'ea',
    );
  }

  /// Battle.net discover → Library native tiles (no Home pins).
  Future<int> importBattlenet({bool pinToHome = false}) {
    return importDiscovered(
      pinToHome: pinToHome,
      discover: _adapter.discoverBattlenet,
      label: 'battlenet',
    );
  }

  /// Xbox / Microsoft Store discover → Library native tiles (no Home pins).
  Future<int> importXbox({bool pinToHome = false}) {
    return importDiscovered(
      pinToHome: pinToHome,
      discover: _adapter.discoverXbox,
      label: 'xbox',
    );
  }

  /// Persist the setup-chosen (primary) ROM folder (Ally may override via
  /// env). M94: a folder already linked as an extra moves to the front.
  Future<void> setRomRoot(String? path) async {
    final trimmed = path?.trim();
    if (trimmed == null || trimmed.isEmpty) {
      await _commit((state) => state.copyWith(clearRomRoot: true));
      return;
    }
    final root = WindowsPaths.normalize(trimmed);
    final key = romFolderKey(root);
    await _commit(
      (state) => state.copyWith(
        romRoot: root,
        extraRomFolders: List<String>.unmodifiable(
          state.extraRomFolders.where((f) => romFolderKey(f) != key),
        ),
      ),
    );
  }

  /// M94 Settings "ROM folders": every linked ROM folder, primary first.
  List<String> get romFolders => _state.romFolders;

  /// M94: link [path] as one more ROM folder (the primary when none is
  /// linked). Nothing changes unless the result is [RomFolderAdd.added].
  Future<RomFolderAdd> addRomFolder(String path) async {
    final trimmed = path.trim();
    if (trimmed.isEmpty) {
      return RomFolderAdd.duplicate;
    }
    final folder = WindowsPaths.normalize(trimmed);
    final result = checkRomFolderAdd(_state.romFolders, folder);
    if (result != RomFolderAdd.added) {
      return result;
    }
    await _commit((state) {
      final all = [...state.romFolders, folder];
      return state.copyWith(
        romRoot: all.first,
        extraRomFolders: List<String>.unmodifiable(all.skip(1)),
      );
    });
    return result;
  }

  /// M94: Library games whose ROM lies in [folder] and in no other linked
  /// folder (they leave with it when it is removed).
  List<AppRecord> romFolderGames(String folder) {
    final key = romFolderKey(folder);
    final others = [
      for (final f in _state.romFolders)
        if (romFolderKey(f) != key) f,
    ];
    return [
      for (final app in _state.apps)
        if (app.kind == TileKind.emulated &&
            app.targets.values.any((target) {
              final rom = target.romPath?.trim() ?? '';
              return rom.isNotEmpty &&
                  isInsideRomFolder(rom, folder) &&
                  !others.any((other) => isInsideRomFolder(rom, other));
            }))
          app,
    ];
  }

  /// M94: unlink [folder] and remove its games ([romFolderGames]) from the
  /// Library, Home, Recents and collections in one commit (one "N games
  /// removed" notification). The ROM files are never touched. Returns the
  /// number of games removed; -1 when [folder] was not linked.
  Future<int> removeRomFolder(String folder) async {
    final key = romFolderKey(folder);
    if (!_state.romFolders.any((f) => romFolderKey(f) == key)) {
      return -1;
    }
    final gone = romFolderGames(folder);
    final ids = {for (final app in gone) app.id};
    _scanBatchAdded.removeWhere(ids.contains);
    await _commit((state) {
      final rest = [
        for (final f in state.romFolders)
          if (romFolderKey(f) != key) f,
      ];
      var layout = state.layout;
      var home = state.home;
      for (final id in ids) {
        layout = layout.removing(id);
        home = home.unpinning(id);
      }
      final overrides = Map<String, GameOverrides>.of(state.gameOverrides)
        ..removeWhere((id, _) => ids.contains(id));
      var next = state.copyWith(
        romRoot: rest.isEmpty ? null : rest.first,
        clearRomRoot: rest.isEmpty,
        extraRomFolders: List<String>.unmodifiable(rest.skip(1)),
        apps: List<AppRecord>.unmodifiable(
          state.apps.where((app) => !ids.contains(app.id)),
        ),
        layout: layout,
        home: home,
        gameOverrides: overrides.length == state.gameOverrides.length
            ? null
            : overrides,
      );
      for (final app in gone) {
        next = _retainEmptyFolderTitles(next, app);
      }
      return next;
    });
    for (final id in ids) {
      recents.forget(id);
      collections.forget(id);
    }
    notifications.gamesRemoved([for (final app in gone) app.displayName]);
    ScanTrace.write('rom_folder_removed games=${gone.length}');
    return gone.length;
  }

  /// Emulator for ROM imports: `HOMEDECK_EMULATOR`, else the single obvious
  /// emulator `.exe` already on an emulated library tile, else null/empty.
  String? resolveRomEmulator() {
    final fromEnv = RomFolderScanner.defaultEmulatorPath();
    if (fromEnv != null && fromEnv.isNotEmpty) {
      return fromEnv;
    }
    return _singleLibraryEmulator();
  }

  /// When exactly one distinct non-empty emulator path exists among emulated
  /// library tiles, reuse it. No console taxonomy — ambiguous → leave unset.
  String? _singleLibraryEmulator() {
    final found = <String, String>{};
    for (final app in rawApps) {
      if (app.kind != TileKind.emulated) {
        continue;
      }
      for (final target in app.targets.values) {
        if (target.kind != LaunchTargetKind.windowsEmulated) {
          continue;
        }
        final raw = target.value.trim();
        if (raw.isEmpty) {
          continue;
        }
        final normalized = WindowsPaths.normalize(raw);
        found.putIfAbsent(normalized.toLowerCase(), () => normalized);
      }
    }
    if (found.length != 1) {
      return null;
    }
    return found.values.single;
  }

  static String _importDedupeKey({
    required TileKind kind,
    required LaunchTarget target,
  }) {
    if (kind == TileKind.emulated || target.isEmulated) {
      final rom = target.romPath?.trim() ?? '';
      if (rom.isNotEmpty) {
        return 'rom:${rom.toLowerCase()}';
      }
    }
    return target.value.trim().toLowerCase();
  }

  Future<AppRecord> addRecord({
    required String displayName,
    required LaunchTarget target,
    TileKind kind = TileKind.native,
    ConsoleSystem? console,
    Storefront? store,
    String? category,
    bool favorite = false,
    bool pinToHome = false,
    int? homeSlot,
  }) async {
    final id = _idFactory();
    // Guarantee a PNG under icons\ before platform resolve (Ally 10fe4ac
    // saw empty icons\ when resolveIcon stalled in dart:ui / extract).
    await _icons.writePng(id, placeholderPng);
    final iconRef = await _adapter.resolveIcon(
      target: target,
      cache: _icons,
      appId: id,
      displayName: displayName,
    );
    final resolvedConsole = kind == TileKind.emulated
        ? (console ?? SourceInference.consoleFor(target))
        : null;
    final resolvedStore = kind == TileKind.native
        ? (store ?? SourceInference.storeFor(target))
        : null;
    final record = AppRecord(
      id: id,
      displayName: displayName,
      iconRef: iconRef,
      position: apps.length,
      category: category,
      favorite: favorite,
      kind: kind,
      console: resolvedConsole,
      store: resolvedStore,
      targets: {target.platform: target},
    );
    // Capture pin/home against the latest state inside the write queue so a
    // concurrent window/audio prefs commit cannot overwrite the new tile.
    await _commit((state) {
      var home = state.home;
      if (pinToHome) {
        home = home.pinning(id, at: homeSlot);
      }
      return state.copyWith(
        apps: List<AppRecord>.unmodifiable([...state.apps, record]),
        layout: state.layout.placing(id),
        home: home,
      );
    });
    return record;
  }

  Future<void> pinToHome(String id, {int? at}) async {
    if (byId(id) == null) {
      return;
    }
    if (isHidden(id) && !_state.showHiddenGames) {
      // M82: a hidden game stays off Home; remember where to put it back.
      await _commit(
        (state) => _withOverride(
          state,
          id,
          (current) => current.copyWith(
            homeSlot: _toFullSlot(state, id, at ?? state.home.slots.length),
          ),
        ),
      );
      return;
    }
    await _commit((state) {
      var next = state.copyWith(home: state.home.pinning(id, at: at));
      if (next.gameOverrides[id]?.hidden ?? false) {
        next = _withOverride(
          next,
          id,
          (current) => current.copyWith(homeSlot: next.home.indexOf(id)),
        );
      }
      return next;
    });
  }

  Future<void> unpinFromHome(String id) async {
    await _commit((state) {
      var next = state.copyWith(home: state.home.unpinning(id));
      if (next.gameOverrides[id]?.homeSlot != null) {
        next = _withOverride(
          next,
          id,
          (current) => current.copyWith(clearHomeSlot: true),
        );
      }
      return next;
    });
  }

  /// [state] with [id]'s overrides replaced by [update] (dropped when
  /// empty).
  static HomeDeckState _withOverride(
    HomeDeckState state,
    String id,
    GameOverrides Function(GameOverrides current) update,
  ) {
    final current = state.gameOverrides[id] ?? GameOverrides.none;
    final next = update(current);
    final map = Map<String, GameOverrides>.of(state.gameOverrides);
    if (next.isEmpty) {
      map.remove(id);
    } else {
      map[id] = next;
    }
    return state.copyWith(
      gameOverrides: Map<String, GameOverrides>.unmodifiable(map),
    );
  }

  /// Remembered slots of the other hidden games that are off Home,
  /// ascending. [GameOverrides.homeSlot] is an index in the "full" Home,
  /// the layout with every hidden game put back, so hiding / unhiding games
  /// in any order restores each exactly.
  static List<int> _collapsedSlots(HomeDeckState state, String except) => [
    for (final entry in state.gameOverrides.entries)
      if (entry.key != except &&
          entry.value.hidden &&
          entry.value.homeSlot != null &&
          !state.home.contains(entry.key))
        entry.value.homeSlot!,
  ]..sort();

  /// Current-layout [index] → full-layout slot.
  static int _toFullSlot(HomeDeckState state, String id, int index) {
    var full = index;
    for (final slot in _collapsedSlots(state, id)) {
      if (slot <= full) {
        full++;
      }
    }
    return full;
  }

  /// Full-layout [slot] → current-layout index.
  static int _toCurrentSlot(HomeDeckState state, String id, int slot) =>
      slot - _collapsedSlots(state, id).where((s) => s < slot).length;

  /// M82: takes hidden [id] off Home (the page closes up) and remembers
  /// its slot in [GameOverrides.homeSlot].
  static HomeDeckState _collapseHidden(HomeDeckState state, String id) {
    final index = state.home.indexOf(id);
    if (index == null) {
      return state;
    }
    final full = _toFullSlot(state, id, index);
    final next = state.copyWith(home: state.home.collapsing(id));
    return _withOverride(
      next,
      id,
      (current) => current.copyWith(homeSlot: full),
    );
  }

  /// M82: puts [id] back on Home at its remembered slot (shifting later
  /// tiles forward, the inverse of [_collapseHidden]).
  static HomeDeckState _restoreHidden(HomeDeckState state, String id) {
    final slot = state.gameOverrides[id]?.homeSlot;
    if (slot == null || state.home.contains(id)) {
      return state;
    }
    return state.copyWith(
      home: state.home.inserting(id, _toCurrentSlot(state, id, slot)),
    );
  }

  Future<void> remove(String id) async {
    final gone = byId(id);
    _scanBatchAdded.remove(id);
    await _commit((state) {
      AppRecord? removed;
      for (final app in state.apps) {
        if (app.id == id) {
          removed = app;
          break;
        }
      }
      final nextApps = List<AppRecord>.unmodifiable(
        state.apps.where((app) => app.id != id),
      );
      var next = state.copyWith(
        apps: nextApps,
        layout: state.layout.removing(id),
        home: state.home.unpinning(id),
        gameOverrides: state.gameOverrides.containsKey(id)
            ? (Map<String, GameOverrides>.of(state.gameOverrides)..remove(id))
            : null,
      );
      if (removed != null) {
        next = _retainEmptyFolderTitles(next, removed);
      }
      return next;
    });
    recents.forget(id);
    collections.forget(id);
    if (gone != null) {
      notifications.gameRemoved(id, gone.displayName);
    }
  }

  /// Recents that are still in the library, most recent first.
  List<AppRecord> get recentApps {
    final entries = recents.entries;
    if (entries.isEmpty) {
      return const [];
    }
    final byId = _effective().byId;
    return [
      for (final entry in entries)
        if (_shownInLists(entry.id)) ?byId[entry.id],
    ];
  }

  /// Record a successful launch of [id] that did not go through [launch]
  /// (the runner's native Enter ShellExecute).
  void recordLaunch(String id) {
    final app = byId(id);
    if (app != null) {
      recents.recordLaunch(app.id, app.displayName);
    }
  }

  /// The runner launched [path] itself; record the library game it belongs
  /// to, preferring [preferId] (the focused tile) when its target matches.
  AppRecord? recordLaunchByPath(String path, {String? preferId}) {
    final wanted = path.trim().toLowerCase();
    if (wanted.isEmpty) {
      return null;
    }
    bool matches(AppRecord app) => app.targets.values.any(
      (target) => target.value.trim().toLowerCase() == wanted,
    );
    AppRecord? found;
    final preferred = preferId == null ? null : byId(preferId);
    if (preferred != null && matches(preferred)) {
      found = preferred;
    } else {
      // Effective records: the runner launched the M82 target (Steam
      // launch options change the URI, a shortcut may run its target).
      for (final app in apps) {
        if (matches(app)) {
          found = app;
          break;
        }
      }
    }
    if (found != null) {
      recents.recordLaunch(found.id, found.displayName);
    }
    return found;
  }

  /// Persist [value] so Library root can hide/show tracked empty folders.
  Future<void> setHideEmptyPlatforms(bool value) async {
    await _commit((state) => state.copyWith(hideEmptyPlatforms: value));
  }

  /// Settings → "Show Jump back in" (M76 Home strip).
  Future<void> setShowJumpBack(bool value) async {
    await _commit((state) => state.copyWith(showJumpBack: value));
  }

  /// Settings → "Start on": `home` or `library` for the next fresh start.
  Future<void> setStartPage(String value) async {
    await _commit((state) => state.copyWith(startPage: value));
  }

  /// M91 Settings → "Swap A/B and X/Y" (controller face buttons).
  Future<void> setSwapFaceButtons(bool value) async {
    await _commit((state) => state.copyWith(swapFaceButtons: value));
  }

  /// M93 Settings → "Right stick pages" (right stick turns pages).
  Future<void> setRightStickPaging(bool value) async {
    await _commit((state) => state.copyWith(rightStickPaging: value));
  }

  /// M95 Settings → Motion "Page transition" (Off / Slide / Pop).
  Future<void> setPageTransition(String value) async {
    await _commit((state) => state.copyWith(pageTransition: value));
  }

  /// M95 Settings → Motion "Animate heroes".
  Future<void> setAnimateHeroes(bool value) async {
    await _commit((state) => state.copyWith(animateHeroes: value));
  }

  /// M95 Settings → Motion "Art settle" (Standard / Calm / Slow).
  Future<void> setArtSettle(String value) async {
    await _commit((state) => state.copyWith(artSettle: value));
  }

  /// M96 Settings → Display "Button hints".
  Future<void> setShowButtonHints(bool value) async {
    await _commit((state) => state.copyWith(showButtonHints: value));
  }

  /// M96 Settings → Display "System status".
  Future<void> setShowSystemStatus(bool value) async {
    await _commit((state) => state.copyWith(showSystemStatus: value));
  }

  /// Appearance → Dynamic borders (focused ring follows the art colour).
  Future<void> setDynamicBorders(bool value) async {
    await _commit((state) => state.copyWith(dynamicBorders: value));
  }

  /// Persist Manage Media hints stub (panel toggle; no scrape or replace).
  Future<void> setManageMediaHints(bool value) async {
    await _commit((state) => state.copyWith(manageMediaHints: value));
  }

  /// Home layout (M75): `standard`, `carousel` or `xmb`.
  Future<void> setLayoutSelection(String value) async {
    await _commit(
      (state) => state.copyWith(layoutSelection: normalizeHomeLayout(value)),
    );
  }

  /// Bundled app font (`system` / `cal-sans` / `rounded`).
  Future<void> setFontSelection(String value) async {
    final normalized = switch (value.trim().toLowerCase()) {
      'cal-sans' => 'cal-sans',
      'rounded' => 'rounded',
      _ => 'system',
    };
    await _commit((state) => state.copyWith(fontSelection: normalized));
  }

  /// Glass blur on overlays and the dock.
  Future<void> setGlassBlur(bool value) async {
    await _commit((state) => state.copyWith(glassBlur: value));
  }

  /// Heroes: sharp (on) or soft (off) backdrop hero.
  Future<void> setHeroesEnabled(bool value) async {
    await _commit((state) => state.copyWith(heroesEnabled: value));
  }

  /// Platform icons: store / console badge on game tiles.
  Future<void> setDarkModePlatformIcons(bool value) async {
    await _commit((state) => state.copyWith(darkModePlatformIcons: value));
  }

  /// Hero backdrop dim, clamped to 0–100.
  Future<void> setBackgroundOpacity(int value) async {
    final clamped = value < 0 ? 0 : (value > 100 ? 100 : value);
    await _commit((state) => state.copyWith(backgroundOpacity: clamped));
  }

  /// Apply an Appearance edit (panel row or UIA peer) and persist it.
  Future<void> updateAppearance(
    HomeDeckState Function(HomeDeckState state) edit,
  ) async {
    await _commit(edit);
  }

  Future<void> reorder(int from, int to) async {
    await _commit(
      (state) => state.copyWith(layout: state.layout.reordering(from, to)),
    );
  }

  Future<void> moveHomeSlot(
    int from,
    TraversalDirection direction,
    int columns,
  ) async {
    await _commit(
      (state) =>
          state.copyWith(home: state.home.moving(from, direction, columns)),
    );
  }

  Future<void> swapHomeSlots(int from, int to) async {
    await _commit(
      (state) => state.copyWith(home: state.home.swapping(from, to)),
    );
  }

  /// M79 Home edit mode: persist how many pages beyond the minimum exist.
  Future<void> setHomeExtraPages(int value) async {
    await _commit(
      (state) => state.copyWith(home: state.home.withExtraPages(value)),
    );
  }

  /// M79: remove an empty Home page (slots [start, start + count)), shifting
  /// later pages back, and store [extraPages] in the same write.
  Future<void> removeEmptyHomePage(
    int start,
    int count, {
    required int extraPages,
  }) async {
    await _commit(
      (state) => state.copyWith(
        home: state.home
            .removingEmptyRange(start, count)
            .withExtraPages(extraPages),
      ),
    );
  }

  /// M79: put back the Home slots captured when a tile was picked up (B
  /// cancels the move). Games no longer in the library stay off Home.
  Future<void> restoreHomeSlots(List<String?> slots) async {
    await _commit((state) {
      final known = {for (final app in state.apps) app.id};
      // M86: a collection slot comes back while its collection exists.
      bool keep(String id) => isCollectionSlotId(id)
          ? collections.byId(collectionIdOfSlot(id) ?? '') != null
          : known.contains(id);
      return state.copyWith(
        home: HomeLayout(
          slots: List<String?>.unmodifiable([
            for (final id in slots) id != null && keep(id) ? id : null,
          ]),
          extraPages: state.home.extraPages,
        ),
      );
    });
  }

  /// Swap two Library folder sections and persist the custom title order.
  Future<void> swapLibraryFolders(
    LibraryGroupMode mode,
    int from,
    int to,
  ) async {
    final sections = librarySections(mode);
    if (from < 0 ||
        to < 0 ||
        from >= sections.length ||
        to >= sections.length ||
        from == to) {
      return;
    }
    final titles = [for (final section in sections) section.title];
    final stored = titles[from];
    titles[from] = titles[to];
    titles[to] = stored;
    // Keep tracked empty titles that hide-empty currently omits from the grid.
    final prior = mode == LibraryGroupMode.console
        ? _state.consoleFolderOrder
        : _state.storeFolderOrder;
    final merged = <String>[
      ...titles,
      for (final title in prior)
        if (!titles.contains(title)) title,
    ];
    final ordered = List<String>.unmodifiable(merged);
    await _commit((state) {
      if (mode == LibraryGroupMode.console) {
        return state.copyWith(consoleFolderOrder: ordered);
      }
      return state.copyWith(storeFolderOrder: ordered);
    });
  }

  /// Ally M38: thin libraries often have one Native console folder and a
  /// single By-app storefront — `swapLibraryFolders` no-ops and leaves
  /// `storeFolderOrder` / `consoleFolderOrder` empty after VK_RIGHT. Seed
  /// missing Steam/Epic URI placeholders (not pinned to Home) until By-app
  /// has ≥2 folders so Reorder consoles can persist a swap.
  Future<int> ensureSwappableStoreFolders() async {
    var sections = librarySections(LibraryGroupMode.store);
    if (sections.length >= 2) {
      return 0;
    }
    const seeds = <({Storefront store, String uri, String name})>[
      (
        store: Storefront.steam,
        uri: 'steam://rungameid/homedeck-reorder-seed-steam',
        name: 'HomeDeck Reorder Seed (Steam)',
      ),
      (
        store: Storefront.epic,
        uri: 'com.epicgames.launcher://apps/homedeck-reorder-seed',
        name: 'HomeDeck Reorder Seed (Epic)',
      ),
      (
        store: Storefront.xbox,
        uri: 'msxbox://game/?id=homedeck-reorder-seed',
        name: 'HomeDeck Reorder Seed (Xbox)',
      ),
    ];
    final presentTitles = {for (final section in sections) section.title};
    var added = 0;
    for (final seed in seeds) {
      sections = librarySections(LibraryGroupMode.store);
      if (sections.length >= 2) {
        break;
      }
      presentTitles.addAll({for (final section in sections) section.title});
      if (presentTitles.contains(seed.store.label)) {
        continue;
      }
      final uri = seed.uri.toLowerCase();
      final already = rawApps.any((app) {
        for (final target in app.targets.values) {
          if (target.value.trim().toLowerCase() == uri) {
            return true;
          }
        }
        return false;
      });
      if (already) {
        continue;
      }
      await addRecord(
        displayName: seed.name,
        target: LaunchTarget(
          platform: AppPlatform.windows,
          kind: LaunchTargetKind.windowsUri,
          value: seed.uri,
        ),
        store: seed.store,
        pinToHome: false,
      );
      presentTitles.add(seed.store.label);
      added++;
    }
    return added;
  }

  /// When the last game leaves a platform folder, keep its title in the
  /// matching order list so Hide empty platforms off can restore it.
  HomeDeckState _retainEmptyFolderTitles(
    HomeDeckState state,
    AppRecord removed,
  ) {
    final consoleTitle = SourceInference.groupTitle(
      kind: removed.kind,
      mode: LibraryGroupMode.console,
      console: removed.console,
      store: removed.store,
    );
    final storeTitle = SourceInference.groupTitle(
      kind: removed.kind,
      mode: LibraryGroupMode.store,
      console: removed.console,
      store: removed.store,
    );
    final remaining = state.orderedApps;
    final consoleStillHas = remaining.any(
      (app) =>
          SourceInference.groupTitle(
            kind: app.kind,
            mode: LibraryGroupMode.console,
            console: app.console,
            store: app.store,
          ) ==
          consoleTitle,
    );
    final storeStillHas = remaining.any(
      (app) =>
          SourceInference.groupTitle(
            kind: app.kind,
            mode: LibraryGroupMode.store,
            console: app.console,
            store: app.store,
          ) ==
          storeTitle,
    );
    var consoleOrder = state.consoleFolderOrder;
    var storeOrder = state.storeFolderOrder;
    if (!consoleStillHas && isKnownGroupTitle(consoleTitle)) {
      consoleOrder = _appendUnique(consoleOrder, consoleTitle);
    }
    if (!storeStillHas && isKnownGroupTitle(storeTitle)) {
      storeOrder = _appendUnique(storeOrder, storeTitle);
    }
    if (identical(consoleOrder, state.consoleFolderOrder) &&
        identical(storeOrder, state.storeFolderOrder)) {
      return state;
    }
    return state.copyWith(
      consoleFolderOrder: consoleOrder,
      storeFolderOrder: storeOrder,
    );
  }

  static List<String> _appendUnique(List<String> order, String title) {
    if (order.contains(title)) {
      return order;
    }
    return List<String>.unmodifiable([...order, title]);
  }

  Future<void> toggleFavorite(String id) async {
    await _commit((state) {
      final next = state.apps
          .map(
            (app) => app.id == id ? app.copyWith(favorite: !app.favorite) : app,
          )
          .toList(growable: false);
      return state.copyWith(apps: List<AppRecord>.unmodifiable(next));
    });
  }

  Future<void> setWindowPrefs(WindowPrefs prefs) async {
    await _commit((state) => state.copyWith(window: prefs));
  }

  Future<void> setAudioPrefs(AudioPrefs prefs) async {
    await _commit((state) => state.copyWith(audio: prefs));
  }

  /// Append scan results in memory now; persist via a coalesced off-thread
  /// save on [_writeChain] so a later sync [_commit]'s chained save still
  /// lands after it.
  void _commitImported(List<AppRecord> records, {required bool pinToHome}) {
    var next = _state;
    for (final record in records) {
      next = next.copyWith(
        apps: List<AppRecord>.unmodifiable([...next.apps, record]),
        layout: next.layout.placing(record.id),
        home: pinToHome ? next.home.pinning(record.id) : next.home,
      );
    }
    ++_commitGeneration;
    _state = next;
    notifyListeners();
    if (_importSaveQueued) {
      return;
    }
    _importSaveQueued = true;
    final done = _writeChain.catchError((_) {}).then((_) async {
      _importSaveQueued = false;
      final snapshot = _state;
      try {
        await _preferences.saveOffThread(snapshot, _offThread);
      } catch (_) {
        // Background write failed — fall back to the UI-isolate path.
        _preferences.saveSync(_state);
      }
    });
    _writeChain = done.catchError((_) {});
  }

  /// One tile at a time so icon generate / extract never piles up on the
  /// UI isolate during a large scan.
  void _queueIconUpgrade(AppRecord record) {
    final target = record.targets.values.first;
    _iconQueue = _iconQueue.then((_) async {
      try {
        await _adapter.upgradeIcon(
          target: target,
          cache: _icons,
          appId: record.id,
          displayName: record.displayName,
        );
      } catch (_) {
        // Placeholder PNG stays.
      }
    });
  }

  /// Completes when queued scan icon upgrades have finished (tests / proof).
  Future<void> get iconUpgradesIdle => _iconQueue;

  Future<void> _commit(HomeDeckState Function(HomeDeckState state) update) {
    // Publish in-memory immediately so one `tester.pump()` sees pins/unpins.
    // Flush library.json synchronously so Ally M38 VK_RIGHT → libFinger sees
    // storeFolderOrder without waiting on a microtask write chain (also keeps
    // fake-async widget tests from hanging on await swap/ensure).
    // Icon backfill stays on the chain: Ally @9800850 still saw apps=[] at
    // close when a queued window/audio prefs write held an empty snapshot.
    final prior = _state;
    final next = update(_state);
    final generation = ++_commitGeneration;
    _state = next;
    notifyListeners();
    try {
      // Complete on disk now, flushed below off the UI isolate.
      _preferences.saveSync(_state, flush: false);
    } catch (error) {
      if (generation == _commitGeneration) {
        _state = prior;
        notifyListeners();
      }
      return Future<void>.error(error);
    }
    final done = _writeChain.catchError((_) {}).then((_) async {
      try {
        // Re-save live state after prior chain work so overlapping commits
        // cannot leave a stale snapshot on disk.
        _preferences.saveSync(_state, flush: false);
        await _preferences.flushOffThread(_offThread);
        // Ally b630dc3: ready marker on disk but no per-tile PNG after add.
        for (final app in _state.apps) {
          final existing = _icons.absoluteFile(
            app.iconRef ?? 'icons/${app.id}.png',
          );
          if (existing == null) {
            try {
              await _icons.writePng(app.id, placeholderPng);
            } catch (_) {
              // Best-effort; library.json already saved.
            }
          }
        }
      } catch (error) {
        if (generation == _commitGeneration) {
          _state = prior;
          notifyListeners();
        }
        throw error;
      }
    });
    _writeChain = done.catchError((_) {});
    // Callers (swap / ensure / Ally nudge) may proceed; library.json is
    // already current on disk.
    return Future<void>.value();
  }

  Future<LaunchOutcome> launch(String id) async {
    // M82: the effective record carries the per-game launch options.
    final app = byId(id);
    if (app == null) {
      return LaunchFailure.missingFile(
        detail: 'Tile is no longer in the library.',
      );
    }
    final target =
        app.targetFor(_adapter.platform) ?? app.targets[AppPlatform.windows];
    if (target == null) {
      return LaunchFailure.launchFailed(
        detail: 'This tile has no launch target for this device.',
      );
    }
    // M72: the runner launches off the UI thread, so a second confirm can
    // arrive while the first launch is still in ShellExecute. Drop it.
    if (_launching) {
      ScanTrace.write('launch_dropped in_flight path=dart');
      return const LaunchInFlight();
    }
    _launching = true;
    final LaunchOutcome outcome;
    try {
      outcome = await _adapter.launch(target);
    } finally {
      _launching = false;
    }
    if (outcome is LaunchSuccess) {
      recents.recordLaunch(app.id, app.displayName);
    } else if (outcome is LaunchFailure) {
      // M83: every failed launch (Dart path and the runner's Enter, which
      // asks Dart to validate) lands here.
      notifications.launchFailed(
        app.id,
        app.displayName,
        outcome.detail == null || outcome.detail!.isEmpty
            ? outcome.message
            : '${outcome.message} ${outcome.detail}',
      );
    }
    return outcome;
  }

  var _launching = false;

  /// The game as screens show it (M82 settings applied, hidden included).
  AppRecord? byId(String id) => _effective().byId[id];

  File? iconFile(AppRecord app) {
    final custom = artFor(app)?.icon;
    return custom == null ? _icons.absoluteFile(app.iconRef) : File(custom);
  }

  /// Resolved art for [app], or null while it is first being resolved
  /// (never does IO here; see [GameArtCache.lookup]). Keyed by what the
  /// scan found, so a rename or launch options never change the art.
  GameArt? artFor(AppRecord app) {
    return art.lookup(artQueryFor(app));
  }

  /// What the art resolver is asked for [app]: keyed by what the scan
  /// found, so a rename or launch options never change the art.
  ArtQuery artQueryFor(AppRecord app) {
    final raw = _state.gameOverrides.containsKey(app.id)
        ? (rawById(app.id) ?? app)
        : app;
    return ArtQuery.forApp(raw, iconPath: _icons.pathFor(raw.iconRef));
  }

  // ---------------------------------------------------------------------
  // M82 per-game settings.

  Future<void> _updateOverrides(
    String id,
    GameOverrides Function(GameOverrides current) update,
  ) async {
    if (rawById(id) == null) {
      return;
    }
    await _commit((state) {
      final current = state.gameOverrides[id] ?? GameOverrides.none;
      final next = update(current);
      final map = Map<String, GameOverrides>.of(state.gameOverrides);
      if (next.isEmpty) {
        map.remove(id);
      } else {
        map[id] = next;
      }
      return state.copyWith(
        gameOverrides: Map<String, GameOverrides>.unmodifiable(map),
      );
    });
  }

  /// Display name; null / empty / the store name resets it.
  Future<void> setGameName(String id, String? name) {
    final raw = rawById(id);
    final trimmed = name?.trim() ?? '';
    final reset = trimmed.isEmpty || trimmed == raw?.displayName;
    return _updateOverrides(
      id,
      (current) => reset
          ? current.copyWith(clearName: true)
          : current.copyWith(name: trimmed),
    );
  }

  /// Hide / unhide [id]. Hiding takes a pinned game off Home so the page
  /// closes up (unless "Show hidden games" is on); unhiding puts it back in
  /// its slot.
  Future<void> setGameHidden(String id, bool hidden) async {
    if (rawById(id) == null) {
      return;
    }
    await _commit((state) {
      if (hidden) {
        var next = _withOverride(
          state,
          id,
          (current) => current.copyWith(hidden: true),
        );
        if (next.showHiddenGames) {
          final index = next.home.indexOf(id);
          return index == null
              ? next
              : _withOverride(
                  next,
                  id,
                  (current) => current.copyWith(homeSlot: index),
                );
        }
        return _collapseHidden(next, id);
      }
      final next = _restoreHidden(state, id);
      return _withOverride(
        next,
        id,
        (current) => current.copyWith(hidden: false, clearHomeSlot: true),
      );
    });
  }

  /// Library folder (`store:<wire>` / `console:<wire>`); the scanned
  /// folder (or null) resets it.
  Future<void> setGameFolder(String id, String? folder) {
    final raw = rawById(id);
    final reset =
        folder == null || raw == null || folder == gameFolderWire(raw);
    if (!reset && !gameFolderOptions(raw).contains(folder)) {
      return Future<void>.value();
    }
    return _updateOverrides(
      id,
      (current) => reset
          ? current.copyWith(clearFolder: true)
          : current.copyWith(folder: folder),
    );
  }

  /// Extra arguments (ROM: the emulator template; Steam: launch options).
  Future<void> setGameArgs(String id, String? args) {
    final trimmed = args?.trim() ?? '';
    return _updateOverrides(
      id,
      (current) => trimmed.isEmpty
          ? current.copyWith(clearArgs: true)
          : current.copyWith(args: trimmed),
    );
  }

  /// Working folder; null / empty resets it. A `.lnk` game resolves its
  /// shortcut once here (the shell ignores a caller's folder for
  /// shortcuts, so the launch runs the target).
  Future<void> setGameWorkingDirectory(String id, String? folder) async {
    final trimmed = folder?.trim() ?? '';
    final raw = rawById(id);
    String? target;
    String? targetArgs;
    if (trimmed.isNotEmpty &&
        raw != null &&
        gameLaunchKind(raw) == GameLaunchKind.shortcut) {
      final lnk =
          raw.targets[AppPlatform.windows]?.value ??
          raw.targets.values.first.value;
      final resolved = await _adapter.resolveShortcut(lnk);
      target = resolved?.target;
      targetArgs = resolved?.arguments;
    }
    await _updateOverrides(
      id,
      (current) => trimmed.isEmpty
          ? current.copyWith(clearWorkingDirectory: true, clearShortcut: true)
          : current
                .copyWith(clearShortcut: true)
                .copyWith(
                  workingDirectory: trimmed,
                  shortcutTarget: target,
                  shortcutArgs: target == null ? null : (targetArgs ?? ''),
                ),
    );
  }

  Future<void> setGameMaximized(String id, bool maximized) =>
      _updateOverrides(id, (current) => current.copyWith(maximized: maximized));

  /// Drop every per-game setting for [id] (a hidden pinned game goes back
  /// on Home first).
  Future<void> resetGameSettings(String id) async {
    if (rawById(id) == null) {
      return;
    }
    await _commit((state) {
      final next = _restoreHidden(state, id);
      return _withOverride(next, id, (_) => GameOverrides.none);
    });
  }

  /// Settings → "Show hidden games". On: pinned hidden games go back on
  /// Home (dimmed, with a hidden badge) in their slots. Off: they come off
  /// Home again and their current slot is remembered.
  Future<void> setShowHiddenGames(bool value) async {
    await _commit((state) {
      var next = state.copyWith(showHiddenGames: value);
      final pinned = [
        for (final entry in next.gameOverrides.entries)
          if (entry.value.hidden && entry.value.homeSlot != null) entry.key,
      ];
      if (value) {
        // Lowest slot first, so each goes back where it was.
        pinned.sort(
          (a, b) => next.gameOverrides[a]!.homeSlot!.compareTo(
            next.gameOverrides[b]!.homeSlot!,
          ),
        );
        for (final id in pinned) {
          next = _restoreHidden(next, id);
        }
      } else {
        // Highest slot first, so the remembered slots stay exact.
        pinned.sort(
          (a, b) => (next.home.indexOf(b) ?? -1).compareTo(
            next.home.indexOf(a) ?? -1,
          ),
        );
        for (final id in pinned) {
          next = _collapseHidden(next, id);
        }
      }
      return next;
    });
  }

  Future<HomeDeckState> _buildDemoState() async {
    final records = <AppRecord>[];
    final ids = <String>[];
    final homeSlots = List<String?>.filled(24, null);
    for (var i = 0; i < _demoEntries.length; i++) {
      final entry = _demoEntries[i];
      final id = _idFactory();
      ids.add(id);
      final iconRef = await _icons.writePng(
        id,
        await generateInitialIcon(displayName: entry.name, key: id),
      );
      final target = await _demoTarget(entry);
      records.add(
        AppRecord(
          id: id,
          displayName: entry.name,
          iconRef: iconRef,
          position: i,
          favorite: i == 1,
          kind: entry.kind,
          console: entry.console,
          store: entry.store,
          targets: {AppPlatform.windows: target},
        ),
      );
      if (entry.homeSlot != null && entry.homeSlot! < homeSlots.length) {
        homeSlots[entry.homeSlot!] = id;
      }
    }
    return HomeDeckState(
      apps: List<AppRecord>.unmodifiable(records),
      layout: TileLayout(orderedIds: List<String>.unmodifiable(ids)),
      home: HomeLayout(slots: List<String?>.unmodifiable(homeSlots)),
    );
  }

  Future<LaunchTarget> _demoTarget(_DemoEntry entry) async {
    if (entry.uri != null) {
      return LaunchTarget(
        platform: AppPlatform.windows,
        kind: LaunchTargetKind.windowsUri,
        value: entry.uri!,
      );
    }
    if (entry.kind == TileKind.emulated) {
      final emulator = await DemoTargetFiles.materialize(
        supportRoot: _icons.paths.supportRoot,
        fileName: '${entry.name} emu.exe',
      );
      final rom = await DemoTargetFiles.materialize(
        supportRoot: _icons.paths.supportRoot,
        fileName: entry.romFile ?? '${entry.name}.rom',
      );
      return LaunchTarget(
        platform: AppPlatform.windows,
        kind: LaunchTargetKind.windowsEmulated,
        value: emulator,
        romPath: rom,
        argsTemplate: '{rom}',
      );
    }
    final path = await DemoTargetFiles.materialize(
      supportRoot: _icons.paths.supportRoot,
      fileName: '${entry.name}.exe',
    );
    return LaunchTarget(
      platform: AppPlatform.windows,
      kind: LaunchTargetKind.windowsExecutable,
      value: path,
    );
  }
}

class _DemoEntry {
  const _DemoEntry(
    this.name, {
    this.kind = TileKind.native,
    this.store,
    this.console,
    this.uri,
    this.romFile,
    this.homeSlot,
  });

  final String name;
  final TileKind kind;
  final Storefront? store;
  final ConsoleSystem? console;
  final String? uri;
  final String? romFile;
  final int? homeSlot;
}

const _demoEntries = <_DemoEntry>[
  _DemoEntry('Arcade Cabinet', store: Storefront.other, homeSlot: 0),
  _DemoEntry(
    'Star Pilot',
    kind: TileKind.emulated,
    console: ConsoleSystem.n64,
    romFile: 'Star Pilot.z64',
    homeSlot: 2,
  ),
  _DemoEntry(
    'Photo Deck',
    store: Storefront.steam,
    uri: 'steam://rungameid/400',
    homeSlot: 3,
  ),
  _DemoEntry('Workshop', store: Storefront.other),
  _DemoEntry(
    'Music Box',
    kind: TileKind.emulated,
    console: ConsoleSystem.snes,
    romFile: 'Music Box.sfc',
    homeSlot: 5,
  ),
  _DemoEntry(
    'Racing Night',
    store: Storefront.epic,
    uri: 'com.epicgames.launcher://apps/race',
  ),
  _DemoEntry(
    'Puzzle Garden',
    kind: TileKind.emulated,
    console: ConsoleSystem.gamecube,
    romFile: 'Puzzle Garden.gcm',
    homeSlot: 8,
  ),
  _DemoEntry('Sketch Pad', store: Storefront.gog),
  _DemoEntry(
    'Film Reel',
    store: Storefront.xbox,
    uri: 'msxbox://game/?id=film',
    homeSlot: 10,
  ),
  _DemoEntry(
    'Weather Atlas',
    kind: TileKind.emulated,
    console: ConsoleSystem.ps2,
    romFile: 'Weather Atlas.iso',
  ),
  _DemoEntry(
    'Recipe Book',
    store: Storefront.ea,
    uri: 'origin://launch/recipe',
  ),
  _DemoEntry('Mail Drop', store: Storefront.battlenet, uri: 'battlenet://mail'),
  _DemoEntry('Browser', store: Storefront.other, homeSlot: 16),
  _DemoEntry('Calculator', store: Storefront.other),
  _DemoEntry('Notes', store: Storefront.other),
  _DemoEntry(
    'Star Chart',
    kind: TileKind.emulated,
    console: ConsoleSystem.nes,
    romFile: 'Star Chart.nes',
    homeSlot: 18,
  ),
  _DemoEntry(
    'Harbor Watch',
    kind: TileKind.emulated,
    console: ConsoleSystem.gba,
    romFile: 'Harbor Watch.gba',
  ),
  _DemoEntry(
    'Comet Run',
    store: Storefront.steam,
    uri: 'steam://rungameid/440',
    homeSlot: 20,
  ),
  _DemoEntry(
    'Paper Kite',
    kind: TileKind.emulated,
    console: ConsoleSystem.genesis,
    romFile: 'Paper Kite.md',
  ),
  _DemoEntry('Glacier', store: Storefront.ubisoft),
  _DemoEntry(
    'Drumline',
    kind: TileKind.emulated,
    console: ConsoleSystem.arcade,
    romFile: 'Drumline.zip',
  ),
  _DemoEntry('Lanterns', store: Storefront.other),
  _DemoEntry(
    'Meadow',
    kind: TileKind.emulated,
    console: ConsoleSystem.dreamcast,
    romFile: 'Meadow.gdi',
  ),
  _DemoEntry('Copper Mine', store: Storefront.other, homeSlot: 23),
];

/// Placeholder files for debug/test demo tiles. Not used in release.
class DemoTargetFiles {
  static Future<String> materialize({
    required String supportRoot,
    required String fileName,
  }) async {
    final dir = Directory(p.join(supportRoot, 'demo_targets'));
    await dir.create(recursive: true);
    final file = File(p.join(dir.path, fileName));
    if (!await file.exists()) {
      await file.writeAsString('HomeDeck demo placeholder', flush: true);
    }
    return file.path;
  }
}
