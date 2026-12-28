import 'package:homedeck/core/recents_fixture_diagnostic.dart';
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:homedeck/core/achievement_notify.dart';
import 'package:homedeck/core/appearance.dart';
import 'package:homedeck/core/auto_art.dart';
import 'package:homedeck/core/autostart.dart';
import 'package:homedeck/core/border_colors.dart';
import 'package:homedeck/core/collection_name_entry.dart';
import 'package:homedeck/core/collections.dart';
import 'package:homedeck/core/device_status.dart';
import 'package:homedeck/core/empty_rescan_requests.dart';
import 'package:homedeck/core/game_art.dart';
import 'package:homedeck/core/art_file_image.dart';
import 'package:homedeck/core/manage_media.dart';
import 'package:homedeck/core/steamgriddb.dart';
import 'package:homedeck/core/off_thread.dart';
import 'package:homedeck/ui/game_media_panel.dart';
import 'package:homedeck/core/game_detail_info.dart';
import 'package:homedeck/core/game_settings.dart';
import 'package:homedeck/core/gamepad.dart';
import 'package:homedeck/core/global_search.dart';
import 'package:homedeck/core/grid_pager.dart';
import 'package:homedeck/core/home_layouts.dart';
import 'package:homedeck/core/library_controller.dart';
import 'package:homedeck/core/library_groups.dart';
import 'package:homedeck/core/menu_music.dart';
import 'package:homedeck/core/motion.dart';
import 'package:homedeck/core/models/app_record.dart';
import 'package:homedeck/core/models/game_source.dart';
import 'package:homedeck/core/models/home_deck_state.dart';
import 'package:homedeck/core/models/home_layout.dart';
import 'package:homedeck/core/models/launch_outcome.dart';
import 'package:homedeck/core/power_resume.dart';
import 'package:homedeck/core/face_buttons.dart';
import 'package:homedeck/core/display_toggles.dart';
import 'package:homedeck/core/right_stick.dart';
import 'package:homedeck/core/scan_trace.dart';
import 'package:homedeck/core/home_music.dart';
import 'package:homedeck/core/custom_music.dart';
import 'package:homedeck/core/start_page.dart';
import 'package:homedeck/core/rom_folders.dart';
import 'package:homedeck/core/ui_clicks.dart';
import 'package:homedeck/core/window_mode.dart';
import 'package:homedeck/core/models/app_platform.dart';
import 'package:homedeck/platform/windows_adapter.dart';
import 'package:homedeck/platform/windows_native_bridge.dart';
import 'package:homedeck/platform/windows_shell.dart';
import 'package:homedeck/ui/add_tile_sheet.dart';
import 'package:homedeck/ui/appearance_panel.dart';
import 'package:homedeck/ui/appearance_scope.dart';
import 'package:homedeck/ui/branding.dart';
import 'package:homedeck/ui/carousel_home.dart';
import 'package:homedeck/ui/collection_sheets.dart';
import 'package:homedeck/ui/game_detail_page.dart';
import 'package:homedeck/ui/game_settings_panel.dart';
import 'package:homedeck/ui/home_edit_bar.dart';
import 'package:homedeck/ui/home_grid.dart';
import 'package:homedeck/ui/home_pager.dart';
import 'package:homedeck/ui/intents.dart';
import 'package:homedeck/ui/launch_error_view.dart';
import 'package:homedeck/ui/library_view.dart';
import 'package:homedeck/ui/menu_chrome.dart';
import 'package:homedeck/ui/achievements_view.dart';
import 'package:homedeck/core/launch_return.dart';
import 'package:homedeck/core/retro_service.dart';
import 'package:homedeck/core/retro_signin.dart';
import 'package:homedeck/core/steam_achievements.dart';
import 'package:homedeck/ui/friends_panel.dart';
import 'package:homedeck/ui/friends_view.dart';
import 'package:homedeck/ui/games_view.dart';
import 'package:homedeck/ui/home_empty_view.dart';
import 'package:homedeck/ui/notifications_panel.dart';
import 'package:homedeck/core/notifications.dart';
import 'package:homedeck/ui/recents_panel.dart';
import 'package:homedeck/ui/now_playing_tile.dart';
import 'package:homedeck/ui/page_motion.dart';
import 'package:homedeck/ui/settled_art.dart';
import 'package:homedeck/ui/search_sheet.dart';
import 'package:homedeck/ui/jump_back_strip.dart';
import 'package:homedeck/ui/settings_stub.dart';
import 'package:homedeck/ui/custom_music_picker.dart';
import 'package:homedeck/ui/retro_signin_sheet.dart';
import 'package:homedeck/ui/rom_folder_browser.dart';
import 'package:homedeck/ui/tile_menu.dart';
import 'package:homedeck/ui/manage_media_panel.dart';
import 'package:homedeck/ui/widgets_panel.dart';
import 'package:homedeck/ui/xmb_home.dart';
import 'package:material_ui/material_ui.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.controller,
    required this.windowMode,
    this.gamepad,
    this.deviceStatus,
    this.music,
    this.power,
    this.onRunSetup,
    this.startPage = kStartPageHome,
  });

  /// Widget tests disable the clock so `pumpAndSettle` can finish.
  static bool tickClock = true;

  /// Tests supply synthetic credentials and mocked HTTP only.
  static SteamGridDb Function()? coverService;

  /// Last `game-art-state` Name computed (empty = hidden); read by tests.
  static String gameArtPeerStatus = '';

  /// Last `recents-state` Name computed (empty = hidden); read by tests.
  static String recentsPeerStatus = '';

  /// Last `game-detail-state` Name computed (empty = page closed); tests.
  static String gameDetailPeerStatus = '';

  /// Last `search-state` Name computed (empty = Search closed); tests.
  static String searchPeerStatus = '';

  /// Last `game-settings-state` Name computed (empty = closed); tests.
  static String gameSettingsPeerStatus = '';

  /// Last `notifications-state` Name computed (empty = hidden); tests.
  static String notificationsPeerStatus = '';

  /// Last `achievement-notify-state` Name computed (empty = hidden); tests.
  static String achievementNotifyPeerStatus = '';

  /// Last `collections-state` Name computed (empty = hidden); tests.
  static String collectionsPeerStatus = '';

  /// Last `tile-menu-state` Name computed (empty = menu closed); tests.
  static String tileMenuPeerStatus = '';

  /// Last `collection-home-state` Name computed (M86; empty = hidden).
  static String collectionHomePeerStatus = '';

  /// Last `dock-reveal-hit` peer visibility computed; read by tests.
  static bool dockRevealPeerVisible = false;

  /// Last `start-page-state` Name computed (e.g. `start=home tab=home`);
  /// read by tests.
  static String startPagePeerStatus = '';

  /// Last `settings-start-page` peer Name computed (empty = hidden); read
  /// by tests.
  static String startPageRowPeerName = '';

  /// Last `home-music-state` Name computed (e.g. `pick=shuffle
  /// now=menu-01`); read by tests.
  static String homeMusicPeerStatus = '';

  /// Last `settings-home-music` peer Name computed (empty = hidden); read
  /// by tests.
  static String homeMusicRowPeerName = '';

  /// Last M91 `face-buttons-state` Name computed (e.g.
  /// `swap=on select=B back=A search=X group=Y`); read by tests.
  static String faceButtonsPeerStatus = '';

  /// Last M91 `settings-swap-buttons` peer Name computed (empty = hidden);
  /// read by tests.
  static String faceButtonsRowPeerName = '';

  /// Last M93 `right-stick-state` Name computed (e.g.
  /// `paging=on last=library-folder page=2/5`); read by tests.
  static String rightStickPeerStatus = '';

  /// Last M93 `settings-right-stick` peer Name computed (empty = hidden);
  /// read by tests.
  static String rightStickRowPeerName = '';

  /// Last M95 `motion-state` Name computed (e.g. `transition=pop
  /// heroes=on settle=standard played=1 last=home page=2/3 style=pop`);
  /// read by tests.
  static String motionPeerStatus = '';

  /// Last M95 Settings "Motion" row peer Names computed (empty = hidden):
  /// `settings-page-transition`, `settings-animate-heroes`,
  /// `settings-art-settle`; read by tests.
  static List<String> motionRowPeerNames = const ['', '', ''];

  /// Last M97 `retro-state` Name computed (e.g. `signed_in=no busy=no
  /// requests=0 last=none matched=0 sheet=closed`); read by tests. Never
  /// carries the user name or key.
  static String retroPeerStatus = '';

  /// Last M97 Settings "RetroAchievements" peer Names computed (empty =
  /// hidden): `settings-retro-signin`, `settings-retro-signout`.
  static List<String> retroRowPeerNames = const ['', ''];

  /// Last M96 `display-state` Name computed (e.g. `hints=on status=off`);
  /// read by tests.
  static String displayPeerStatus = '';

  /// Last M96 Settings "Display" row peer Names computed (empty = hidden):
  /// `settings-button-hints`, `settings-system-status`; read by tests.
  static List<String> displayRowPeerNames = const ['', ''];

  /// Last M98 `autoart-state` Name computed; read by tests.
  static String autoArtPeerStatus = '';

  /// Last M98 Settings "Artwork" row peer Names computed (empty = hidden):
  /// `settings-autoart-toggle`, `settings-autoart-run`; read by tests.
  static List<String> autoArtRowPeerNames = const ['', ''];

  /// Last M96 `display-geometry` Name measured (e.g. `bell=816,29,18,18
  /// title=602,14,76,26 … back=15,700,140,30 select=…`); read by tests.
  static String displayGeometryStatus = '';

  /// Last `custom-music-state` Name computed (e.g. `file=none
  /// picker=closed`); read by tests.
  static String customMusicPeerStatus = '';

  /// Last `settings-custom-music` peer Name computed (empty = hidden);
  /// read by tests.
  static String customMusicRowPeerName = '';

  /// Test seams for the M92 custom music browser: its starting places and
  /// one folder's listing (null = the real disk, listed off-thread).
  static List<String> Function()? musicRoots;
  static Future<List<MusicEntry>> Function(String path)? musicLister;
  /// Last M94 `rom-folders-state` Name computed (e.g. `folders=2
  /// armed=none scan=idle last=added browse=closed`); read by tests.
  static String romFoldersPeerStatus = '';

  /// Last M94 `settings-rom-remove` peer Name computed (empty = hidden);
  /// read by tests.
  static String romRemovePeerName = '';

  /// Test seams for the M94 ROM folder browser: its starting places and
  /// one folder's subfolders (null = the real disk, listed off-thread).
  static List<String> Function()? romBrowseRoots;
  static Future<List<String>> Function(String path)? romBrowseLister;

  /// Last `appearance-state` Name computed; read by tests.
  static String appearancePeerStatus = '';

  /// Last `home-layout-state` Name computed (empty = Home not shown).
  static String homeLayoutPeerStatus = '';

  /// Last `jump-back-state` Name computed (empty = hidden); read by tests.
  static String jumpBackPeerStatus = '';

  /// Last `achievements-state` / `game-achievements-state` Names computed
  /// (empty = hidden); read by tests.
  static String achievementsPeerStatus = '';
  static String gameAchievementsPeerStatus = '';

  /// Last `home-edit-state` Name computed (empty = hidden); read by tests.
  static String homeEditPeerStatus = '';

  /// Whether the `home-edit-add-page` / `-remove-page` peers are shown.
  static bool homeEditPagePeersVisible = false;
  static String mediaPeerStatus = '';

  /// M78 launch-return sampling: whether HomeDeck is in front (null =
  /// unknown, use focus / lifecycle events) and the sample period.
  static Future<bool?> Function() isForeground =
      WindowsNativeBridge.isForeground;
  static Future<({bool self, bool shell, String exe})?> Function()
  foregroundProcess = WindowsNativeBridge.foregroundProcess;
  static Duration returnPoll = const Duration(seconds: 1);
  static OffThreadRunner mediaRunner = runInIsolate;
  static List<String>? mediaFolders;

  /// Dynamic borders colour sampler; tests swap in a fake.
  static ArtColorReader borderColorReader = sampleArtColor;

  /// Tests freeze the clock for screenshots.
  static DateTime Function() clock = DateTime.now;

  /// Input confirmation time; tests advance it independently of rendering
  /// and filesystem latency, keeping copies of one press in one window.
  static DateTime Function() confirmationClock = DateTime.now;

  /// Idle delay before the tab dock auto-hides on Home / Library root.
  /// Inside folders the dock stays on the `_dockForced` path instead.
  /// Chosen: 2.5s (iiSU-like short idle; documented in docs/DECISIONS.md).
  /// Tests may shorten or zero this.
  static Duration dockIdleHideDelay = const Duration(milliseconds: 2500);

  /// Opens a Windows Settings URI (`ms-settings:…`). Tests may replace this
  /// to count invocations without ShellExecute.
  static Future<void> Function(String uri) openSystemSettingsUri =
      _defaultOpenSystemSettingsUri;

  static Future<void> _defaultOpenSystemSettingsUri(String uri) async {
    if (!Platform.isWindows) {
      return;
    }
    try {
      if (await WindowsNativeBridge.launch(uri)) {
        return;
      }
    } on LaunchInFlightException {
      return;
    }
    WindowsShell.open(uri);
  }

  final LibraryController controller;
  final WindowModeController windowMode;
  final GamepadSource? gamepad;
  final DeviceStatus? deviceStatus;
  final MenuMusicController? music;

  /// M74 sleep / resume: Home heals the focus ring and reports its scans.
  final PowerResumeController? power;

  /// M69 Settings "Run setup again"; null hides the row.
  final VoidCallback? onRunSetup;

  /// Settings "Start on" for this process start: `library` opens on the
  /// Library root (focus on the first folder). Read once in initState, so
  /// later rebuilds and Settings changes never switch tabs.
  final String startPage;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  String? _focusedId;
  String? _hoveredId;
  bool _moveMode = false;

  /// M79 Home edit mode (pencil icon). [_editPickedId] is the tile being
  /// carried and [_editPickedFrom] the Home slots when it was picked up (B
  /// puts them back). [_editFromMove]: entered from the tile menu Move / M,
  /// so dropping or cancelling also leaves edit mode (the old move mode).
  bool _currentHomeEditing = false;
  int _homeEditEpoch = 0;
  bool get _homeEditing => _currentHomeEditing;
  set _homeEditing(bool value) {
    // Restoring the same surface after B or Done must not revive a
    // Carousel callback from before entering edit mode.
    if (_currentHomeEditing != value) {
      _homeEditEpoch++;
    }
    _currentHomeEditing = value;
  }
  String? _editPickedId;
  List<String?>? _editPickedFrom;
  bool _editFromMove = false;
  String? _editMessage;
  DateTime _homeEditToggledAt = DateTime.fromMillisecondsSinceEpoch(0);

  /// Home chrome focus (0 = pencil, 1 = notifications bell) and edit bar
  /// focus; while set, `_focusedId` keeps the grid tile, like the strip.
  int? _chromeIndex;
  int? _editBarIndex;
  bool _settingsOpen = false;
  bool _steamScanBusy = false;
  String? _steamScanMessage;
  bool _startMenuScanBusy = false;
  String? _startMenuScanMessage;
  bool _romScanBusy = false;
  String? _romScanMessage;
  bool _epicScanBusy = false;
  String? _epicScanMessage;
  bool _gogScanBusy = false;
  String? _gogScanMessage;
  bool _ubisoftScanBusy = false;
  String? _ubisoftScanMessage;
  bool _eaScanBusy = false;
  String? _eaScanMessage;
  bool _battlenetScanBusy = false;
  String? _battlenetScanMessage;
  bool _xboxScanBusy = false;
  String? _xboxScanMessage;

  /// M58-core: Rescan all batch busy (Library chrome; not an Esc overlay).
  bool _rescanAllBusy = false;
  final EmptyRescanRequests _emptyRescanRequests = EmptyRescanRequests();
  bool _detailsOpen = false;

  /// M68: game whose full-screen detail page is open (over the unchanged
  /// tab / page / focused tile), and the selected action on it.
  String? _detailGameId;
  GameDetailAction _detailAction = GameDetailAction.play;
  DateTime _detailConfirmedAt = DateTime.fromMillisecondsSinceEpoch(0);
  final _detailInfo = GameDetailInfoLoader();

  /// M78: Steam achievements (read off-thread, cached for the session).
  /// M85: every batch also reports unlocks since the persisted snapshot.
  late final _achievements = AchievementsLoader(
    onBatch: _onAchievementsBatch,
  );

  /// M85 session counters for `achievement-notify-state`.
  int _achNotifySeeded = 0;
  int _achNotifyPosted = 0;
  String? _achNotifyLast;
  String _achNotifyStatus = '';
  String _sentAchNotifyStatus = '';

  /// Achievements tab focus: a game row (Steam app id) or, with
  /// [_achRecentColumn], row [_achRecentIndex] of "Recent unlocks".
  String? _achFocus;
  bool _achRecentColumn = false;
  int _achRecentIndex = 0;

  /// Detail page achievements section (open, D-pad row, and whether the
  /// page was opened from the Achievements tab so B goes straight back).
  bool _detailAchievementsOpen = false;
  int _detailAchIndex = 0;
  bool _detailFromAchievements = false;
  DateTime _achievementsReadAt = DateTime.fromMillisecondsSinceEpoch(0);
  AppLifecycleListener? _lifecycle;

  /// M78: waits for the real return from a launched game (see
  /// [LaunchReturnTracker]); sampled by [_returnPoll] while armed.
  final _launchReturn = LaunchReturnTracker();
  Timer? _returnPoll;
  bool _returnSampling = false;

  /// A confirmed return waiting for a scan to finish before it refreshes.
  String? _returnReady;

  /// Last focus / lifecycle state, used when the runner cannot say whether
  /// HomeDeck is in front (tests, non-Windows hosts).
  bool _lastKnownFront = true;
  /// M82 Game settings panel (over the detail page or a tile).
  GameSettingsSession? _gameSettings;
  DateTime _gameSettingsConfirmedAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _addOpen = false;
  bool _menuOpen = false;

  /// D-pad row in the Start / `+` menu ([TileMenu.entries]); -1 = none, so
  /// A on a fresh open does nothing (same rule as Settings).
  int _menuRow = -1;
  DateTime _menuConfirmedAt = DateTime.fromMillisecondsSinceEpoch(0);

  /// Bumped on every menu close / new open so delayed open retries cannot
  /// re-show TileMenu after Esc / row navigation under Ally FG churn.
  int _menuOpenEpoch = 0;
  Timer? _menuOpenRetry;
  bool _chipsFocused = false;

  /// M70: the open Global Search (null = closed) and the library state its
  /// index was built from.
  SearchSession? _search;
  Object? _searchIndexedState;
  DateTime _searchConfirmedAt = DateTime.fromMillisecondsSinceEpoch(0);
  String? _searchFolderHomeReturn;
  bool get _searchOpen => _search != null;

  /// M87: the store / platform filter last used in Search. Kept for this
  /// run of the app (a new Search starts on it), never written to disk.
  SearchFilter? _searchFilter;

  /// M87: Search set aside while a collection it opened is on screen. B on
  /// that collection brings the same session (query, filter, focused row)
  /// back over the tab / folder / tile Search was opened from.
  ({
    SearchSession session,
    String collectionId,
    String? originCollectionId,
    String? rootCollectionId,
    HomeTab tab,
    String? folderTitle,
    String? focusedId,
  })?
  _searchCollectionReturn;

  /// M73: Add to collection (game + selected row; row 0 is New
  /// collection), a collection's options (Rename / Delete), the name
  /// keyboard and the delete confirm. At most one is open.
  ({String gameId, int row})? _collectionPicker;
  ({String id, int row})? _collectionOptions;
  CollectionNameEntry? _naming;
  String? _collectionDeleteId;

  /// Remove-from-collection confirm (Delete / `collection-remove` inside a
  /// collection).
  ({String collectionId, String gameId})? _collectionRemove;
  DateTime _collectionConfirmedAt = DateTime.fromMillisecondsSinceEpoch(0);
  /// M86: the Home collection tile A opened (its slot, and the XMB column
  /// it was in); B / Back from that collection's folder returns to it.
  ({String slotId, String xmbCategory})? _collectionHomeReturn;

  /// M86: reorder mode inside a collection folder: the carried game and
  /// the stored order B restores.
  ({String collectionId, String gameId, List<String> before})?
  _collectionReorder;

  /// M86 `collection-home-state` last action (session).
  String _collectionHomeLast = 'none';
  bool get _collectionOverlayOpen =>
      _collectionPicker != null ||
      _collectionOptions != null ||
      _naming != null ||
      _collectionDeleteId != null ||
      _collectionRemove != null;
  bool _notificationsOpen = false;

  /// M83: D-pad row in the Notifications panel (`entries.length` = Clear
  /// all) and the ids that were unread when it opened (shown as new).
  int _notificationsFocus = 0;
  Set<String> _notificationsFresh = const {};
  bool _friendsOpen = false;
  bool _recentsOpen = false;

  /// Selected row in the Recents drawer (D-pad / arrows).
  int _recentsIndex = 0;

  /// M76: game focused in the Home "Jump back in" strip (null = the grid
  /// has focus). `_focusedId` keeps the grid tile, so B / Down return to it.
  String? _jumpBackId;

  /// Settings rows; D-pad up/down walks it, A activates the focused row.
  final _settingsFocus = FocusScopeNode(debugLabel: 'settings');
  bool _widgetsOpen = false;
  bool _manageMediaOpen = false;
  MediaSession? _media;

  /// M71: open Appearance panel and its selected row (D-pad owned here).
  AppearancePanelKind? _appearancePanel;
  int _appearanceRow = 0;
  DateTime _appearanceConfirmedAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _dockForced = false;
  bool _dockIdleHidden = false;

  /// Bumped on every force-show / tab shift so a stale idle timer cannot
  /// hide the dock during an in-progress reveal or PageDown/LB cycle.
  int _dockShowEpoch = 0;
  // Invalidate at navigation time, not only when Flutter reconciles the
  // subtree. Even a same-value restore starts a new callback lifetime.
  int _libraryFocusEpoch = 0;
  LibraryGroupMode _currentLibraryMode = LibraryGroupMode.console;
  LibraryGroupMode get _libraryMode => _currentLibraryMode;
  set _libraryMode(LibraryGroupMode value) {
    _libraryFocusEpoch++;
    _currentLibraryMode = value;
  }

  String? _currentFolderTitle;
  // Recorded when the folder is selected, not re-resolved from its old label
  // after a store event. Renames preserve identity; a new visit replaces it.
  String? _currentFolderCollectionId;
  String? get _folderTitle => _currentFolderTitle;
  set _folderTitle(String? value) {
    _libraryFocusEpoch++;
    _currentFolderTitle = value;
    _currentFolderCollectionId = value == null
        ? null
        : _sectionByTitle(value)?.collectionId;
  }
  LaunchFailure? _failure;
  String? _failureApp;
  String? _pendingRemoveId;
  int _page = 0;
  HomeTab _currentTab = HomeTab.home;
  HomeTab get _tab => _currentTab;
  set _tab(HomeTab value) {
    _libraryFocusEpoch++;
    _currentTab = value;
  }
  Timer? _clock;
  Timer? _dockIdleTimer;
  DateTime _now = HomeScreen.clock();
  DateTime _lastConfirm = DateTime.fromMillisecondsSinceEpoch(0);
  bool _lastConfirmFromRunner = false;
  final _focusNodes = <String, FocusNode>{};
  // Chrome selection must not leave real focus on a tile that can unmount.
  final _homeEditBarFocus = FocusNode(debugLabel: 'Home edit bar');
  final _clicks = UiClickPlayer();

  /// M75 XMB: focused category id and the last item index per category.
  String _xmbCategoryId = 'home';
  int _xmbFocusEpoch = 0;
  final _xmbItemIndex = <String, int>{};

  /// M75 Carousel: last focused index, so an unpin lands on a neighbour.
  int _carouselIndex = 0;

  // A rendered overlay ends the underlying Carousel callbacks' lifetime,
  // even when closing it restores the same tab, layout and selected pin.
  bool _carouselOverlayOpen = false;
  int _carouselOverlayEpoch = 0;

  /// Last game selected in Home, independent of the Library tab selection.
  String? _homeGameFocus;

  static final _layoutTiming =
      Platform.environment['HOMEDECK_LAYOUT_TIMING'] == '1';
  Stopwatch? _layoutFocusClock;
  String? _layoutTimedId;
  final _layoutRasterFrames = <int, String>{};

  LibraryController get _library => widget.controller;
  WindowModeController get _window => widget.windowMode;
  GamepadSource get _gamepad => widget.gamepad ?? IdleGamepadSource();
  DeviceStatus get _status => widget.deviceStatus ?? MemoryDeviceStatus();

  @override
  void initState() {
    super.initState();
    if (_layoutTiming) {
      WidgetsBinding.instance.addTimingsCallback(_onLayoutRasterTiming);
    }
    if (normalizeStartPage(widget.startPage) == kStartPageLibrary) {
      _tab = HomeTab.allApps;
    }
    ScanTrace.write(
      'start_page page=${normalizeStartPage(widget.startPage)} '
      'tab=${_startPageTabName(_tab)}',
    );
    _library.addListener(_onLibrary);
    _library.art.addListener(_onArt);
    _library.autoArt.addListener(_onAutoArt);
    _library.recents.addListener(_onRecents);
    _library.collections.addListener(_onCollections);
    _library.searchHistory.addListener(_onSearchHistory);
    _library.notifications.addListener(_onNotifications);
    _detailInfo.addListener(_onDetailInfo);
    _achievements.addListener(_onAchievements);
    _retro.addListener(_onRetro);
    unawaited(_retro.load());
    // M78: Steam writes new unlocks while a game runs; Steam launches are
    // not waited on, so re-read when HomeDeck comes back to the front.
    _lifecycle = AppLifecycleListener(
      onResume: () => _achievementsFrontEvent(true, 'lifecycle'),
      onInactive: () => _achievementsFrontEvent(false, 'lifecycle'),
      onHide: () => _achievementsFrontEvent(false, 'lifecycle'),
    );
    _window.addFocusListener(_onWindowFocusForAchievements);
    _window.addListener(_onWindowMode);
    widget.music?.addListener(_onLibrary);
    HardwareKeyboard.instance.addHandler(_onHardwareKey);
    widget.power
      ?..healFocus = _healFocusAfterResume
      ..scanBusy = _scanBusyForPower;
    // Wire Ally nudge on every host so Mac CI can drive the same MethodChannel
    // callback path WH_KEYBOARD_LL uses on Windows (SendKeys never reach
    // HardwareKeyboard after idle-hide).
    WindowsNativeBridge.onNudge = _nudgeFromNative;
    WindowsNativeBridge.onSearchPeer = _searchPeerFromNative;
    WindowsNativeBridge.onSearchChar = _searchCharFromNative;
    WindowsNativeBridge.onCollectionsPeer = _collectionsPeerFromNative;
    WindowsNativeBridge.onCollectionHomePeer = _collectionHomePeerFromNative;
    WindowsNativeBridge.onDockRevealPeer = _dockRevealPeerFromNative;
    WindowsNativeBridge.onStartPagePeer = _startPagePeerFromNative;
    WindowsNativeBridge.onHomeMusicPeer = _homeMusicPeerFromNative;
    WindowsNativeBridge.onCustomMusicPeer = _customMusicPeerFromNative;
    WindowsNativeBridge.onSwapButtonsPeer = _swapButtonsPeerFromNative;
    WindowsNativeBridge.onRightStickPeer = _rightStickPeerFromNative;
    WindowsNativeBridge.onDisplayPeer = _displayPeerFromNative;
    WindowsNativeBridge.onRetroPeer = _retroPeerFromNative;

    WindowsNativeBridge.onAutoArtPeer = _autoArtPeerFromNative;
    WindowsNativeBridge.onRomFolderPeer = _romFolderPeerFromNative;
    WindowsNativeBridge.onMotionPeer = _motionPeerFromNative;
    PageMotion.onPlayed = _pageMotionPlayed;
    WindowsNativeBridge.onConfirmFocused = _confirmFocusedFromNative;
    if (Platform.isWindows) {
      WindowsNativeBridge.ensureInitialized();
      WindowsNativeBridge.onLaunchFocused = _launchFocusedFromNative;
      WindowsNativeBridge.onAddPickedPath = _addPickedPathFromNative;
      WindowsNativeBridge.onScanSteam = _scanSteamFromNative;
      WindowsNativeBridge.onScanStartMenu = _scanStartMenuFromNative;
      WindowsNativeBridge.onScanRoms = _scanRomsFromNative;
      WindowsNativeBridge.onScanEpic = _scanEpicFromNative;
      WindowsNativeBridge.onScanGog = _scanGogFromNative;
      WindowsNativeBridge.onScanUbisoft = _scanUbisoftFromNative;
      WindowsNativeBridge.onScanEa = _scanEaFromNative;
      WindowsNativeBridge.onScanBattlenet = _scanBattlenetFromNative;
      WindowsNativeBridge.onScanXbox = _scanXboxFromNative;
      WindowsNativeBridge.onPinFocusedToHome = _pinFocusedToHomeFromNative;
      WindowsNativeBridge.onRemoveFocused = _removeFocusedFromNative;
      WindowsNativeBridge.onOpenMenu = _openMenuFromNative;
      WindowsNativeBridge.onOpenDetails = _openDetailsFromNative;
      WindowsNativeBridge.onOpenSearch = _openSearchFromNative;
      WindowsNativeBridge.onOpenNotifications = _openNotificationsFromNative;
      WindowsNativeBridge.onOpenFriends = _openFriendsFromNative;
      WindowsNativeBridge.onOpenRecents = _openRecentsFromNative;
      WindowsNativeBridge.onGotoAchievements = _gotoAchievementsFromNative;
      WindowsNativeBridge.onDismissOverlay = _dismissOverlayFromNative;
      WindowsNativeBridge.onGameExited = _gameExitedFromNative;
      WindowsNativeBridge.onEmptyRescan = _emptyRescanFromNative;
      // Ally Enter ShellExecutes natively — mirror Settings prefs so the
      // runner can enter F11 chrome and restore on process exit.
      unawaited(
        WindowsNativeBridge.setFullscreenOnLaunch(
          _library.state.window.fullscreenOnLaunch,
        ),
      );
      unawaited(
        WindowsNativeBridge.setRestoreOnExit(
          _library.state.window.restoreOnExit,
        ),
      );
      WindowsNativeBridge.onOpenSettings = _openSettingsFromNative;
      WindowsNativeBridge.onAutostartChanged = _autostartChangedFromNative;
      WindowsNativeBridge.onLibraryPeer = _libraryPeerFromNative;
      WindowsNativeBridge.onLaunchedFocused = _launchedFocusedFromNative;
      WindowsNativeBridge.onGameSessionEnded = _gameSessionEndedFromNative;
      WindowsNativeBridge.onRecentsPeer = _recentsPeerFromNative;
      WindowsNativeBridge.onJumpBackPeer = _jumpBackPeerFromNative;
      WindowsNativeBridge.onHomeEditPeer = _homeEditPeerFromNative;
      WindowsNativeBridge.onMediaPeer = _mediaPeerFromNative;
      WindowsNativeBridge.onGameDetailPeer = _gameDetailPeerFromNative;
      WindowsNativeBridge.onGameSettingsPeer = _gameSettingsPeerFromNative;
      WindowsNativeBridge.onNotificationsPeer = _notificationsPeerFromNative;
      WindowsNativeBridge.onAppearancePeer = _appearancePeerFromNative;
      final startAtSignIn = _library.state.window.startAtSignIn;
      unawaited(
        WindowsNativeBridge.setSettingsPeers(
          settingsOpen: false,
          autostart: startAtSignIn,
        ),
      );
      // Re-sync the Run value every launch so a redeployed exe path is
      // picked up while the toggle is on (and a stale value is cleared
      // while it is off).
      unawaited(_applyStartAtSignIn(startAtSignIn));
    }
    _gamepad.start(_onGamepad);
    _status.start(_onLibrary);
    if (HomeScreen.tickClock) {
      _clock = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) {
          setState(() => _now = HomeScreen.clock());
        }
      });
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _focusedId != null) {
        return;
      }
      // Settings "Start on: Library": first folder, like LB / RB onto the
      // tab (an empty Library shows its Rescan view with no focus).
      if (_tab == HomeTab.allApps) {
        _focusFirstForTab();
        return;
      }
      if (_tab == HomeTab.home && _homeLayout != 'standard') {
        _healHomeLayoutFocus();
        return;
      }
      // Zero-pin Home has no Now Playing / grid FocusNodes yet.
      if (_tab == HomeTab.home && _homeHasPins) {
        _focusId(nowPlayingId, click: false);
      }
    });
    _scheduleDockIdleHide();
  }

  @override
  void dispose() {
    if (_layoutTiming) {
      WidgetsBinding.instance.removeTimingsCallback(_onLayoutRasterTiming);
    }
    _media?.removeListener(_onMedia);
    _media?.dispose();
    if (identical(WindowsNativeBridge.onMediaPeer, _mediaPeerFromNative)) {
      WindowsNativeBridge.onMediaPeer = null;
      unawaited(
        WindowsNativeBridge.setMediaPeers(openVisible: false, status: ''),
      );
    }
    _menuOpenRetry?.cancel();
    _menuOpenRetry = null;
    _cancelDockIdleTimer();
    HardwareKeyboard.instance.removeHandler(_onHardwareKey);
    final power = widget.power;
    if (power != null && power.healFocus == _healFocusAfterResume) {
      power
        ..healFocus = null
        ..scanBusy = null;
    }
    if (identical(WindowsNativeBridge.onNudge, _nudgeFromNative)) {
      WindowsNativeBridge.onNudge = null;
    }
    if (identical(WindowsNativeBridge.onSearchPeer, _searchPeerFromNative)) {
      WindowsNativeBridge.onSearchPeer = null;
    }
    if (identical(WindowsNativeBridge.onSearchChar, _searchCharFromNative)) {
      WindowsNativeBridge.onSearchChar = null;
    }
    if (identical(
      WindowsNativeBridge.onCollectionsPeer,
      _collectionsPeerFromNative,
    )) {
      WindowsNativeBridge.onCollectionsPeer = null;
    }
    if (Platform.isWindows && _sentCollectionPeers != null) {
      unawaited(WindowsNativeBridge.setCollectionPeers(status: ''));
    }
    if (identical(
      WindowsNativeBridge.onCollectionHomePeer,
      _collectionHomePeerFromNative,
    )) {
      WindowsNativeBridge.onCollectionHomePeer = null;
    }
    if (Platform.isWindows && _sentCollectionHomePeers != null) {
      unawaited(WindowsNativeBridge.setCollectionHomePeers(status: ''));
    }
    if (identical(
      WindowsNativeBridge.onDockRevealPeer,
      _dockRevealPeerFromNative,
    )) {
      WindowsNativeBridge.onDockRevealPeer = null;
    }
    HomeScreen.dockRevealPeerVisible = false;
    if (Platform.isWindows && _sentDockRevealPeer) {
      unawaited(WindowsNativeBridge.setDockRevealPeer(visible: false));
    }
    if (WindowsNativeBridge.onStartPagePeer == _startPagePeerFromNative) {
      WindowsNativeBridge.onStartPagePeer = null;
    }
    HomeScreen.startPagePeerStatus = '';
    HomeScreen.startPageRowPeerName = '';
    if (Platform.isWindows && _sentStartPagePeers.isNotEmpty) {
      unawaited(
        WindowsNativeBridge.setStartPagePeers(
          rowVisible: false,
          rowName: '',
          status: '',
        ),
      );
    }
    if (WindowsNativeBridge.onHomeMusicPeer == _homeMusicPeerFromNative) {
      WindowsNativeBridge.onHomeMusicPeer = null;
    }
    HomeScreen.homeMusicPeerStatus = '';
    HomeScreen.homeMusicRowPeerName = '';
    if (Platform.isWindows && _sentHomeMusicPeers.isNotEmpty) {
      unawaited(
        WindowsNativeBridge.setHomeMusicPeers(
          rowVisible: false,
          rowName: '',
          status: '',
        ),
      );
    }
    if (WindowsNativeBridge.onMotionPeer == _motionPeerFromNative) {
      WindowsNativeBridge.onMotionPeer = null;
    }
    if (PageMotion.onPlayed == _pageMotionPlayed) {
      PageMotion.onPlayed = null;
    }
    HomeScreen.motionPeerStatus = '';
    HomeScreen.motionRowPeerNames = const ['', '', ''];
    if (Platform.isWindows && _sentMotionPeers.isNotEmpty) {
      unawaited(
        WindowsNativeBridge.setMotionPeers(
          rowVisible: false,
          transitionName: '',
          heroesName: '',
          settleName: '',
          status: '',
        ),
      );
    }
    if (WindowsNativeBridge.onRightStickPeer == _rightStickPeerFromNative) {
      WindowsNativeBridge.onRightStickPeer = null;
    }
    if (WindowsNativeBridge.onDisplayPeer == _displayPeerFromNative) {
      WindowsNativeBridge.onDisplayPeer = null;
    }
    if (WindowsNativeBridge.onAutoArtPeer == _autoArtPeerFromNative) {
      WindowsNativeBridge.onAutoArtPeer = null;
    }
    HomeScreen.autoArtPeerStatus = '';
    HomeScreen.autoArtRowPeerNames = const ['', ''];
    if (Platform.isWindows && _sentAutoArtPeers.isNotEmpty) {
      unawaited(
        WindowsNativeBridge.setAutoArtPeers(
          rowVisible: false,
          toggleName: '',
          runName: '',
          status: '',
        ),
      );
    }
    _displayGeometryTimer?.cancel();
    HomeScreen.displayPeerStatus = '';
    HomeScreen.displayRowPeerNames = const ['', ''];
    HomeScreen.displayGeometryStatus = '';
    if (Platform.isWindows && _sentDisplayPeers.isNotEmpty) {
      unawaited(
        WindowsNativeBridge.setDisplayPeers(
          rowVisible: false,
          hintsName: '',
          statusName: '',
          status: '',
          geometry: '',
        ),
      );
    }
    if (WindowsNativeBridge.onRetroPeer == _retroPeerFromNative) {
      WindowsNativeBridge.onRetroPeer = null;
    }
    _retro.removeListener(_onRetro);
    _disposeRetroSheet();
    _retro.dispose();
    _retroFocus.dispose();
    HomeScreen.retroPeerStatus = '';
    HomeScreen.retroRowPeerNames = const ['', ''];
    if (Platform.isWindows && _sentRetroPeers.isNotEmpty) {
      unawaited(
        WindowsNativeBridge.setRetroPeers(
          rowVisible: false,
          signInName: '',
          signOutName: '',
          status: '',
          typing: false,
        ),
      );
    }
    if (WindowsNativeBridge.onRomFolderPeer == _romFolderPeerFromNative) {
      WindowsNativeBridge.onRomFolderPeer = null;
    }
    _romBrowser?.removeListener(_onRomBrowser);
    _romBrowser?.dispose();
    _romBrowser = null;
    _romAddFocus.dispose();
    HomeScreen.romFoldersPeerStatus = '';
    HomeScreen.romRemovePeerName = '';
    if (Platform.isWindows && _sentRomFolderPeers.isNotEmpty) {
      unawaited(
        WindowsNativeBridge.setRomFolderPeers(
          addVisible: false,
          removeName: '',
          status: '',
          browseOpen: false,
        ),
      );
    }
    HomeScreen.rightStickPeerStatus = '';
    HomeScreen.rightStickRowPeerName = '';
    if (Platform.isWindows && _sentRightStickPeers.isNotEmpty) {
      unawaited(
        WindowsNativeBridge.setRightStickPeers(
          rowVisible: false,
          rowName: '',
          status: '',
        ),
      );
    }
    if (WindowsNativeBridge.onSwapButtonsPeer == _swapButtonsPeerFromNative) {
      WindowsNativeBridge.onSwapButtonsPeer = null;
    }
    HomeScreen.faceButtonsPeerStatus = '';
    HomeScreen.faceButtonsRowPeerName = '';
    if (Platform.isWindows && _sentFaceButtonsPeers.isNotEmpty) {
      unawaited(
        WindowsNativeBridge.setSwapButtonsPeers(
          rowVisible: false,
          rowName: '',
          status: '',
        ),
      );
    }
    if (WindowsNativeBridge.onCustomMusicPeer == _customMusicPeerFromNative) {
      WindowsNativeBridge.onCustomMusicPeer = null;
    }
    _musicPicker?.dispose();
    _musicPicker = null;
    HomeScreen.customMusicPeerStatus = '';
    HomeScreen.customMusicRowPeerName = '';
    if (Platform.isWindows && _sentCustomMusicPeers.isNotEmpty) {
      unawaited(
        WindowsNativeBridge.setCustomMusicPeers(
          rowVisible: false,
          rowName: '',
          status: '',
          pickerOpen: false,
        ),
      );
    }
    if (identical(
      WindowsNativeBridge.onConfirmFocused,
      _confirmFocusedFromNative,
    )) {
      WindowsNativeBridge.onConfirmFocused = null;
    }
    _search?.removeListener(_onSearch);
    _search?.dispose();
    _searchCollectionReturn?.session.dispose();
    _searchCollectionReturn = null;
    if (Platform.isWindows && _sentSearchPeers != _noSearchPeers) {
      unawaited(
        WindowsNativeBridge.setSearchPeers(openVisible: false, status: ''),
      );
    }
    if (Platform.isWindows) {
      if (identical(
        WindowsNativeBridge.onLaunchFocused,
        _launchFocusedFromNative,
      )) {
        WindowsNativeBridge.onLaunchFocused = null;
      }
      if (identical(
        WindowsNativeBridge.onAddPickedPath,
        _addPickedPathFromNative,
      )) {
        WindowsNativeBridge.onAddPickedPath = null;
      }
      if (identical(WindowsNativeBridge.onScanSteam, _scanSteamFromNative)) {
        WindowsNativeBridge.onScanSteam = null;
      }
      if (identical(
        WindowsNativeBridge.onScanStartMenu,
        _scanStartMenuFromNative,
      )) {
        WindowsNativeBridge.onScanStartMenu = null;
      }
      if (identical(WindowsNativeBridge.onScanRoms, _scanRomsFromNative)) {
        WindowsNativeBridge.onScanRoms = null;
      }
      if (identical(WindowsNativeBridge.onScanEpic, _scanEpicFromNative)) {
        WindowsNativeBridge.onScanEpic = null;
      }
      if (identical(WindowsNativeBridge.onScanGog, _scanGogFromNative)) {
        WindowsNativeBridge.onScanGog = null;
      }
      if (identical(
        WindowsNativeBridge.onScanUbisoft,
        _scanUbisoftFromNative,
      )) {
        WindowsNativeBridge.onScanUbisoft = null;
      }
      if (identical(WindowsNativeBridge.onScanEa, _scanEaFromNative)) {
        WindowsNativeBridge.onScanEa = null;
      }
      if (identical(
        WindowsNativeBridge.onScanBattlenet,
        _scanBattlenetFromNative,
      )) {
        WindowsNativeBridge.onScanBattlenet = null;
      }
      if (identical(WindowsNativeBridge.onScanXbox, _scanXboxFromNative)) {
        WindowsNativeBridge.onScanXbox = null;
      }
      if (identical(
        WindowsNativeBridge.onPinFocusedToHome,
        _pinFocusedToHomeFromNative,
      )) {
        WindowsNativeBridge.onPinFocusedToHome = null;
      }
      if (identical(
        WindowsNativeBridge.onRemoveFocused,
        _removeFocusedFromNative,
      )) {
        WindowsNativeBridge.onRemoveFocused = null;
      }
      if (identical(WindowsNativeBridge.onOpenMenu, _openMenuFromNative)) {
        WindowsNativeBridge.onOpenMenu = null;
      }
      if (identical(
        WindowsNativeBridge.onOpenDetails,
        _openDetailsFromNative,
      )) {
        WindowsNativeBridge.onOpenDetails = null;
      }
      if (identical(WindowsNativeBridge.onOpenSearch, _openSearchFromNative)) {
        WindowsNativeBridge.onOpenSearch = null;
      }
      if (identical(
        WindowsNativeBridge.onOpenNotifications,
        _openNotificationsFromNative,
      )) {
        WindowsNativeBridge.onOpenNotifications = null;
      }
      if (identical(
        WindowsNativeBridge.onOpenFriends,
        _openFriendsFromNative,
      )) {
        WindowsNativeBridge.onOpenFriends = null;
      }
      if (identical(
        WindowsNativeBridge.onOpenRecents,
        _openRecentsFromNative,
      )) {
        WindowsNativeBridge.onOpenRecents = null;
      }
      if (identical(
        WindowsNativeBridge.onGotoAchievements,
        _gotoAchievementsFromNative,
      )) {
        WindowsNativeBridge.onGotoAchievements = null;
      }
      if (identical(
        WindowsNativeBridge.onDismissOverlay,
        _dismissOverlayFromNative,
      )) {
        WindowsNativeBridge.onDismissOverlay = null;
      }
      if (identical(WindowsNativeBridge.onGameExited, _gameExitedFromNative)) {
        WindowsNativeBridge.onGameExited = null;
      }
      if (identical(
        WindowsNativeBridge.onEmptyRescan,
        _emptyRescanFromNative,
      )) {
        WindowsNativeBridge.onEmptyRescan = null;
      }
      if (identical(
        WindowsNativeBridge.onOpenSettings,
        _openSettingsFromNative,
      )) {
        WindowsNativeBridge.onOpenSettings = null;
      }
      if (identical(
        WindowsNativeBridge.onAutostartChanged,
        _autostartChangedFromNative,
      )) {
        WindowsNativeBridge.onAutostartChanged = null;
      }
      if (identical(
        WindowsNativeBridge.onLibraryPeer,
        _libraryPeerFromNative,
      )) {
        WindowsNativeBridge.onLibraryPeer = null;
      }
      if (identical(
        WindowsNativeBridge.onLaunchedFocused,
        _launchedFocusedFromNative,
      )) {
        WindowsNativeBridge.onLaunchedFocused = null;
      }
      if (identical(
        WindowsNativeBridge.onGameSessionEnded,
        _gameSessionEndedFromNative,
      )) {
        WindowsNativeBridge.onGameSessionEnded = null;
      }
      if (identical(
        WindowsNativeBridge.onRecentsPeer,
        _recentsPeerFromNative,
      )) {
        WindowsNativeBridge.onRecentsPeer = null;
      }
      unawaited(WindowsNativeBridge.setLibraryPeers(const LibraryPeerState()));
      if (_sentGameArtPeer.isNotEmpty) {
        unawaited(WindowsNativeBridge.setGameArtPeer(''));
      }
      if (_sentRecentsPeers != null) {
        unawaited(
          WindowsNativeBridge.setRecentsPeers(openVisible: false, status: ''),
        );
      }
      if (identical(
        WindowsNativeBridge.onJumpBackPeer,
        _jumpBackPeerFromNative,
      )) {
        WindowsNativeBridge.onJumpBackPeer = null;
      }
      if (_sentJumpBackPeers.status.isNotEmpty) {
        unawaited(WindowsNativeBridge.setJumpBackPeers(status: '', count: 0));
      }
      if (identical(
        WindowsNativeBridge.onHomeEditPeer,
        _homeEditPeerFromNative,
      )) {
        WindowsNativeBridge.onHomeEditPeer = null;
      }
      if (_sentHomeEditPeers.status.isNotEmpty) {
        unawaited(
          WindowsNativeBridge.setHomeEditPeers(
            status: '',
            buttonVisible: false,
            editing: false,
          ),
        );
      }
      if (identical(
        WindowsNativeBridge.onGameDetailPeer,
        _gameDetailPeerFromNative,
      )) {
        WindowsNativeBridge.onGameDetailPeer = null;
      }
      if (identical(
        WindowsNativeBridge.onGameSettingsPeer,
        _gameSettingsPeerFromNative,
      )) {
        WindowsNativeBridge.onGameSettingsPeer = null;
      }
      if (_sentGameSettingsPeers.isNotEmpty) {
        unawaited(
          WindowsNativeBridge.setGameSettingsPeers(
            openVisible: false,
            status: '',
            typing: false,
            showHiddenVisible: false,
            showHidden: false,
          ),
        );
      }
      if (_sentGameDetailPeers != _noGameDetailPeers) {
        unawaited(
          WindowsNativeBridge.setGameDetailPeers(
            openVisible: false,
            status: '',
          ),
        );
      }
      if (identical(
        WindowsNativeBridge.onAppearancePeer,
        _appearancePeerFromNative,
      )) {
        WindowsNativeBridge.onAppearancePeer = null;
      }
      if (_sentAppearancePeer.isNotEmpty) {
        unawaited(WindowsNativeBridge.setAppearancePeers(''));
      }
    }
    _clock?.cancel();
    _gamepad.stop();
    _status.stop();
    _library.removeListener(_onLibrary);
    _library.art.removeListener(_onArt);
    _library.autoArt.removeListener(_onAutoArt);
    _library.recents.removeListener(_onRecents);
    _library.collections.removeListener(_onCollections);
    _library.searchHistory.removeListener(_onSearchHistory);
    _library.notifications.removeListener(_onNotifications);
    _borderColors
      ..removeListener(_onBorderColor)
      ..dispose();
    _detailInfo
      ..removeListener(_onDetailInfo)
      ..dispose();
    _lifecycle?.dispose();
    _returnPoll?.cancel();
    _window.removeFocusListener(_onWindowFocusForAchievements);
    _achievements
      ..removeListener(_onAchievements)
      ..dispose();
    if (_sentAchievementsPeers != _noAchievementsPeers) {
      unawaited(WindowsNativeBridge.setAchievementsPeers(tab: '', game: ''));
    }
    if (_sentAchNotifyStatus.isNotEmpty) {
      HomeScreen.achievementNotifyPeerStatus = '';
      unawaited(WindowsNativeBridge.setAchievementNotifyPeer(''));
    }
    _window.removeListener(_onWindowMode);
    widget.music?.removeListener(_onLibrary);
    unawaited(_clicks.dispose());
    for (final node in _focusNodes.values) {
      node.dispose();
    }
    _settingsFocus.dispose();
    _homeEditBarFocus.dispose();
    super.dispose();
  }

  /// Runner WH_KEYBOARD_LL / WM_KEYDOWN Enter when mirrored path was empty.
  Future<void> _launchFocusedFromNative() async {
    if (!mounted) {
      return;
    }
    // Library remove confirm / failure: Enter confirms via `_handleConfirm`
    // even though `_overlayOpen` is true (must not no-op and leave armed).
    final confirms =
        _pendingRemoveId != null ||
        _failure != null ||
        _recentsOpen ||
        _notificationsOpen ||
        _detailGameId != null ||
        _appearancePanel != null ||
        _menuOpen ||
        !_overlayOpen;
    if (!confirms || _isSecondConfirmOfPress(fromNative: true)) {
      return;
    }
    _handleConfirm();
  }

  final _confirmClock = Stopwatch()..start();
  int? _lastConfirmMs;
  bool _lastConfirmNative = false;

  /// When the runner's Enter mirror is empty it asks Dart to launch
  /// (`launchFocused`) and still lets the key reach Flutter, so one press
  /// can confirm twice in either order. The first one may close an overlay
  /// (a Recents launch), and the second would then launch the focused
  /// Library game. Drop a confirm from the other source within 300 ms.
  bool _isSecondConfirmOfPress({required bool fromNative}) {
    final now = _confirmClock.elapsedMilliseconds;
    final last = _lastConfirmMs;
    final duplicate =
        last != null && _lastConfirmNative != fromNative && now - last < 300;
    if (duplicate) {
      _lastConfirmMs = null;
      return true;
    }
    _lastConfirmMs = now;
    _lastConfirmNative = fromNative;
    return false;
  }

  /// Runner bare Enter ShellExecuted the mirrored focused [path] itself.
  void _launchedFocusedFromNative(String path) {
    if (!mounted) {
      return;
    }
    _library.recordLaunchByPath(
      path,
      preferId: _jumpBackRecord?.id ?? _focusedId,
    );
    // Every launch ducks, not only when a blur follows.
    unawaited(widget.music?.duck(launch: true));
    _achievementsLaunched();
  }

  /// Runner: the tracked process of the latest launch exited.
  void _gameSessionEndedFromNative() {
    _library.recents.endSession();
    _achievementsReturned('session_end');
  }

  /// M67 `recents-open` (`open`) or Settings `settings-clear-recents`
  /// (`clear`) UIA peer Invoked.
  void _recentsPeerFromNative(String action) {
    if (!mounted) {
      return;
    }
    if (action == 'clear') {
      _library.recents.clear();
      return;
    }
    if (action != 'open' || _overlayOpen) {
      return;
    }
    _openRecents();
  }

  /// Runner WH_KEYBOARD_LL Enter while remove-armed / WM_HOMEDECK_CONFIRM.
  Future<void> _confirmFocusedFromNative() async {
    if (!mounted) {
      return;
    }
    _handleConfirm(fromRunner: true);
  }

  /// Runner WH_KEYBOARD_LL `A` opened classic Open (or HOMEDECK_ADD_PATH) and
  /// returned a path — persist + pin so Ally Enter can ShellExecute.
  Future<void> _addPickedPathFromNative(String path) async {
    if (!mounted || _overlayOpen) {
      return;
    }
    final picked = WindowsAdapter.pickedLaunchFromPath(path);
    if (picked == null) {
      return;
    }
    final added = await _library.addRecord(
      displayName: picked.displayName,
      target: picked.target,
      kind: picked.kind,
      pinToHome: true,
    );
    if (!mounted) {
      return;
    }
    await _focusAddedApp(added);
  }

  /// Runner WH_KEYBOARD_LL bare `S` / WM_HOMEDECK_SCAN_STEAM — same import as
  /// Settings → Scan Steam, without opening the Settings overlay (Ally UIA).
  Future<void> _scanSteamFromNative() async {
    if (!mounted) {
      return;
    }
    // Allow while Settings is open so a human/hotkey scan still updates the
    // message; skip only while Add/OFN-style overlays own the session.
    if (_addOpen ||
        _menuOpen ||
        _searchOpen ||
        _notificationsOpen ||
        _friendsOpen ||
        _recentsOpen ||
        _widgetsOpen ||
        _appearancePanel != null ||
        _manageMediaOpen ||
        _failure != null) {
      return;
    }
    await _scanSteamLibrary();
  }

  /// Runner WH_KEYBOARD_LL bare `P` / WM_HOMEDECK_SCAN_START_MENU — same
  /// import as Settings → Scan Start Menu (Ally without Settings UIA).
  Future<void> _scanStartMenuFromNative() async {
    if (!mounted) {
      return;
    }
    if (_addOpen ||
        _menuOpen ||
        _searchOpen ||
        _notificationsOpen ||
        _friendsOpen ||
        _recentsOpen ||
        _widgetsOpen ||
        _appearancePanel != null ||
        _manageMediaOpen ||
        _failure != null) {
      return;
    }
    await _scanStartMenu();
  }

  /// Runner WH_KEYBOARD_LL bare `R` / WM_HOMEDECK_SCAN_ROMS — same import as
  /// Settings → Scan ROM folder (Ally without Settings UIA).
  Future<void> _scanRomsFromNative() async {
    if (!mounted) {
      return;
    }
    if (_addOpen ||
        _menuOpen ||
        _searchOpen ||
        _notificationsOpen ||
        _friendsOpen ||
        _recentsOpen ||
        _widgetsOpen ||
        _appearancePanel != null ||
        _manageMediaOpen ||
        _failure != null) {
      return;
    }
    await _scanRomFolder();
  }

  /// Runner WH_KEYBOARD_LL bare `E` / WM_HOMEDECK_SCAN_EPIC — same import as
  /// Settings → Scan Epic Games (Ally without Settings UIA).
  Future<void> _scanEpicFromNative() async {
    if (!mounted) {
      return;
    }
    if (_addOpen ||
        _menuOpen ||
        _searchOpen ||
        _notificationsOpen ||
        _friendsOpen ||
        _recentsOpen ||
        _widgetsOpen ||
        _appearancePanel != null ||
        _manageMediaOpen ||
        _failure != null) {
      return;
    }
    await _scanEpicLibrary();
  }

  /// Runner WH_KEYBOARD_LL bare `G` / WM_HOMEDECK_SCAN_GOG — same import as
  /// Settings → Scan GOG (Ally without Settings UIA).
  Future<void> _scanGogFromNative() async {
    if (!mounted) {
      return;
    }
    if (_addOpen ||
        _menuOpen ||
        _searchOpen ||
        _notificationsOpen ||
        _friendsOpen ||
        _recentsOpen ||
        _widgetsOpen ||
        _appearancePanel != null ||
        _manageMediaOpen ||
        _failure != null) {
      return;
    }
    await _scanGogLibrary();
  }

  /// Runner WH_KEYBOARD_LL bare `U` / WM_HOMEDECK_SCAN_UBISOFT — same import
  /// as Settings → Scan Ubisoft Connect (Ally without Settings UIA).
  Future<void> _scanUbisoftFromNative() async {
    if (!mounted) {
      return;
    }
    if (_addOpen ||
        _menuOpen ||
        _searchOpen ||
        _notificationsOpen ||
        _friendsOpen ||
        _recentsOpen ||
        _widgetsOpen ||
        _appearancePanel != null ||
        _manageMediaOpen ||
        _failure != null) {
      return;
    }
    await _scanUbisoftLibrary();
  }

  /// Runner WH_KEYBOARD_LL bare `O` / WM_HOMEDECK_SCAN_EA — same import as
  /// Settings → Scan EA App (Ally without Settings UIA).
  Future<void> _scanEaFromNative() async {
    if (!mounted) {
      return;
    }
    if (_addOpen ||
        _menuOpen ||
        _searchOpen ||
        _notificationsOpen ||
        _friendsOpen ||
        _recentsOpen ||
        _widgetsOpen ||
        _appearancePanel != null ||
        _manageMediaOpen ||
        _failure != null) {
      return;
    }
    await _scanEaLibrary();
  }

  /// Runner WH_KEYBOARD_LL bare `N` / WM_HOMEDECK_SCAN_BATTLENET — same
  /// import as Settings → Scan Battle.net (Ally without Settings UIA).
  Future<void> _scanBattlenetFromNative() async {
    if (!mounted) {
      return;
    }
    if (_addOpen ||
        _menuOpen ||
        _searchOpen ||
        _notificationsOpen ||
        _friendsOpen ||
        _recentsOpen ||
        _widgetsOpen ||
        _appearancePanel != null ||
        _manageMediaOpen ||
        _failure != null) {
      return;
    }
    await _scanBattlenetLibrary();
  }

  /// Runner WH_KEYBOARD_LL bare `W` / WM_HOMEDECK_SCAN_XBOX — same import
  /// as Settings → Scan Xbox / Microsoft Store (Ally without Settings UIA).
  Future<void> _scanXboxFromNative() async {
    if (!mounted) {
      return;
    }
    if (_addOpen ||
        _menuOpen ||
        _searchOpen ||
        _notificationsOpen ||
        _friendsOpen ||
        _recentsOpen ||
        _widgetsOpen ||
        _appearancePanel != null ||
        _manageMediaOpen ||
        _failure != null) {
      return;
    }
    await _scanXboxLibrary();
  }

  /// Runner WH_KEYBOARD_LL bare `H` / WM_HOMEDECK_PIN_HOME — same as UI
  /// Add to Home on the focused Library record (Ally without menu UIA).
  Future<void> _pinFocusedToHomeFromNative() async {
    if (!mounted) {
      return;
    }
    if (_addOpen ||
        _menuOpen ||
        _searchOpen ||
        _notificationsOpen ||
        _friendsOpen ||
        _recentsOpen ||
        _widgetsOpen ||
        _appearancePanel != null ||
        _manageMediaOpen ||
        _detailGameId != null ||
        _failure != null) {
      return;
    }
    await _pinFocusedToHome();
  }

  /// Runner WH_KEYBOARD_LL bare VK_OEM_PLUS / VK_ADD / WM_HOMEDECK_OPEN_MENU —
  /// same as OpenMenuIntent. Ally idle-hide drops Shortcuts focus so
  /// SendKeys `=` never opened the menu without this. Soft FG reclaim +
  /// short retry keep Customize Home / Manage Library visible when
  /// ToddlerDesk briefly steals FG (elevated AsHotplugCtrl stays owner-side).
  Future<void> _openMenuFromNative() => _openMenu();

  /// The Start / `+` menu for the current tab and focused tile. The D-pad
  /// walks [TileMenu.entries] through [_menuRow].
  TileMenu _tileMenu(double scale, {int selected = -1}) {
    // A focused "Jump back in" card is the menu's game (Add to collection).
    final focused = _jumpBackRecord ?? _focusedRecord;
    return TileMenu(
      scale: scale,
      selected: selected,
      title: _tab == HomeTab.home
          ? 'Customize Home'
          : _tab == HomeTab.allApps
          ? 'Customize Platforms'
          : _selectedTitle,
      app: focused,
      onHome: _tab == HomeTab.home,
      pinned:
              focused != null &&
              _library.isOnHome(focused.id),
      onClose: () => setState(() => _markMenuClosed()),
      onAddGame: () {
        setState(() {
          _markMenuClosed();
          _addOpen = true;
        });
        _syncNativeFocusedLaunch();
      },
      // Library +: iiSU Add Console → same Add sheet as Add game.
      onAddConsole: _tab != HomeTab.allApps
          ? null
          : () {
              setState(() {
                _markMenuClosed();
                _addOpen = true;
              });
              _syncNativeFocusedLaunch();
            },
      onSearch: () {
        setState(() => _markMenuClosed());
        _openSearch();
      },
      onRecents: () {
        setState(_markMenuClosed);
        _openRecents();
      },
      onWidgets: _tab != HomeTab.home
          ? null
          : () {
              setState(() {
                _markMenuClosed();
                _widgetsOpen = true;
              });
            },
      // Library + menu: Steam / Start Menu / ROM + storefront
      // rescans (same import paths as Settings / harness).
          onRescanAll:
              _tab != HomeTab.allApps || _rescanAllBusy
          ? null
          : () {
              setState(() => _markMenuClosed());
              _onRescanAllPressed();
            },
      onScanSteam: _tab != HomeTab.allApps
          ? null
          : () {
              setState(() => _markMenuClosed());
              unawaited(_scanSteamLibrary());
            },
      onScanStartMenu: _tab != HomeTab.allApps
          ? null
          : () {
              setState(() => _markMenuClosed());
              unawaited(_scanStartMenu());
            },
      onScanRoms: _tab != HomeTab.allApps
          ? null
          : () {
              setState(() => _markMenuClosed());
              unawaited(_scanRomFolder());
            },
      onScanEpic: _tab != HomeTab.allApps
          ? null
          : () {
              setState(() => _markMenuClosed());
              unawaited(_scanEpicLibrary());
            },
      onScanGog: _tab != HomeTab.allApps
          ? null
          : () {
              setState(() => _markMenuClosed());
              unawaited(_scanGogLibrary());
            },
      onScanUbisoft: _tab != HomeTab.allApps
          ? null
          : () {
              setState(() => _markMenuClosed());
              unawaited(_scanUbisoftLibrary());
            },
      onScanEa: _tab != HomeTab.allApps
          ? null
          : () {
              setState(() => _markMenuClosed());
              unawaited(_scanEaLibrary());
            },
      onScanBattlenet: _tab != HomeTab.allApps
          ? null
          : () {
              setState(() => _markMenuClosed());
              unawaited(_scanBattlenetLibrary());
            },
      onScanXbox: _tab != HomeTab.allApps
          ? null
          : () {
              setState(() => _markMenuClosed());
              unawaited(_scanXboxLibrary());
            },
      // M79: Reorder home opens Home edit mode (nothing picked up).
      onReorder: !_homeIsStandard
          ? null
          : () {
              setState(_markMenuClosed);
              _enterHomeEdit();
            },
      // Library (root or inside folder): Ally often opens +
      // while a folder is still open — title stays Customize
      // Platforms but root-only wiring hid Reorder consoles.
      onReorderConsoles: _tab != HomeTab.allApps
          ? null
          : () {
              unawaited(_beginReorderConsoles());
            },
      // Library +: iiSU Hide Empty Consoles — toggle preference.
      onHideEmptyPlatforms: _tab != HomeTab.allApps
          ? null
          : () {
              setState(() => _markMenuClosed());
              unawaited(
                _library.setHideEmptyPlatforms(
                  !_library.state.hideEmptyPlatforms,
                ),
              );
            },
          hideEmptyPlatforms:
              _library.state.hideEmptyPlatforms,
      // Library +: iiSU Dynamic Borders — open stub panel.
      onDynamicBorders: _tab != HomeTab.allApps
          ? null
          : () {
                  _openAppearancePanel(
                    AppearancePanelKind.dynamicBorders,
                  );
            },
      // Game tiles open the editor; platform root keeps the entry-point help.
      onManageMedia: _tab != HomeTab.allApps
          ? null
          : () {
              final app = _focusedRecord;
              if (app != null) {
                _openMedia(app);
                return;
              }
              setState(() {
                _markMenuClosed();
                _manageMediaOpen = true;
              });
            },
      // Home + Library +: iiSU Layout selection — open stub panel.
      onLayoutSelection:
              (_tab != HomeTab.home &&
                  _tab != HomeTab.allApps)
          ? null
          : () {
                  _openAppearancePanel(
                    AppearancePanelKind.layout,
                  );
            },
      // Home + Library +: iiSU Glass blur — open stub panel.
      onGlassBlur:
              (_tab != HomeTab.home &&
                  _tab != HomeTab.allApps)
          ? null
          : () {
                  _openAppearancePanel(
                    AppearancePanelKind.glassBlur,
                  );
            },
      // Home + Library +: iiSU Heroes — open stub panel.
      onHeroes:
              (_tab != HomeTab.home &&
                  _tab != HomeTab.allApps)
          ? null
          : () {
                  _openAppearancePanel(
                    AppearancePanelKind.heroes,
                  );
            },
      onRefreshHome: !_homeIsStandard
          ? null
          : () {
              _exitHomeEdit();
              setState(() {
                _markMenuClosed();
                _moveMode = false;
              });
              _goToPage(0);
            },
      onNewCollection:
          !_collections.loaded ||
              (_tab != HomeTab.home &&
                  _tab != HomeTab.allApps)
          ? null
          : _openNaming,
      onAddToCollection:
          focused == null || !_collections.loaded
          ? null
          : () => _openCollectionPicker(focused),
      onRemoveFromCollection:
          focused == null ||
              !(_openCollection?.apps.any(
                    (app) => app.id == focused.id,
                  ) ??
                  false)
          ? null
          : () {
              setState(_markMenuClosed);
              _removeFromOpenCollection();
            },
      onRenameCollection: _focusedCollectionSection == null
          ? null
          : () => _openRename(
              _focusedCollectionSection!.collectionId!,
            ),
      onDeleteCollection: _focusedCollectionSection == null
          ? null
          : () => _askDeleteCollection(
              _focusedCollectionSection!.collectionId!,
            ),
      onPinCollection: _menuCollectionPin(pin: true),
      onUnpinCollection: _menuCollectionPin(pin: false),
      onReorderCollection: _menuCollectionReorder(),
      onNewPage: !_homeIsStandard
          ? null
          : () {
              setState(_markMenuClosed);
              _addHomePage(goTo: false);
            },
      onSettings: () {
        setState(() {
          _markMenuClosed();
          _settingsOpen = true;
        });
      },
      onManageLibrary: _tab != HomeTab.allApps
          ? null
          : () {
              setState(() {
                _markMenuClosed();
                _settingsOpen = true;
              });
            },
      // Home + Library +: iiSU Theme editor — open stub panel.
      onThemeEditor:
              (_tab != HomeTab.home &&
                  _tab != HomeTab.allApps)
          ? null
          : () {
                  _openAppearancePanel(
                    AppearancePanelKind.themeEditor,
                  );
            },
      // Home + Library +: iiSU Font selection — open stub panel.
      onFontSelection:
              (_tab != HomeTab.home &&
                  _tab != HomeTab.allApps)
          ? null
          : () {
                  _openAppearancePanel(
                    AppearancePanelKind.font,
                  );
            },
      // Home + Library +: iiSU Selection gradient — open stub panel.
      onSelectionGradient:
              (_tab != HomeTab.home &&
                  _tab != HomeTab.allApps)
          ? null
          : () {
                  _openAppearancePanel(
                    AppearancePanelKind.selectionGradient,
                  );
            },
      // Home + Library +: iiSU Platform icons — open stub panel.
      onPlatformIcons:
              (_tab != HomeTab.home &&
                  _tab != HomeTab.allApps)
          ? null
          : () {
                  _openAppearancePanel(
                    AppearancePanelKind.platformIcons,
                  );
            },
      // Home + Library +: iiSU Background opacity — open stub panel.
      onBackgroundOpacity:
              (_tab != HomeTab.home &&
                  _tab != HomeTab.allApps)
          ? null
          : () {
                  _openAppearancePanel(
                    AppearancePanelKind.backgroundOpacity,
                  );
            },
      onWifi: () {
        setState(() => _markMenuClosed());
        unawaited(
          HomeScreen.openSystemSettingsUri(
            'ms-settings:network-wifi',
          ),
        );
      },
      onBluetooth: () {
        setState(() => _markMenuClosed());
        unawaited(
          HomeScreen.openSystemSettingsUri(
            'ms-settings:bluetooth',
          ),
        );
      },
      onExit: () => _window.close(),
      onAddToHome: focused == null
          ? null
          : () {
              // M56-core: same land-on-Home path as CTA / bare H.
              setState(() => _markMenuClosed());
              unawaited(_pinFocusedToHome());
            },
      onRemoveFromHome: focused == null
          ? null
          : () {
              _library.unpinFromHome(focused.id);
              setState(() => _markMenuClosed());
            },
      // M79: Move enters Home edit mode with this tile picked up; A drops
      // it and leaves edit mode again (the old move mode), B puts it back.
      onMove: focused == null || !_homeIsStandard
          ? null
          : () {
              setState(_markMenuClosed);
              _enterHomeEdit(pick: true, fromMove: true);
            },
      onDetails: focused == null
          ? null
          : () {
              setState(() => _markMenuClosed());
              _openGameDetail(focused);
            },
      onGameSettings: focused == null || _media != null
          ? null
          : () {
              setState(() => _markMenuClosed());
              _openGameSettings(focused);
            },
      onRemoveFromLibrary: focused == null
          ? null
          : () {
              setState(() {
                _markMenuClosed();
              });
              _showRemoveConfirmation(focused.id);
            },
    );
  }

  /// Up / Down walk the menu rows (from none, Down is the first row and Up
  /// the last); Left / Right do nothing.
  void _moveMenuRow(TraversalDirection direction) {
    final delta = switch (direction) {
      TraversalDirection.up => -1,
      TraversalDirection.down => 1,
      _ => 0,
    };
    final count = _tileMenu(1).entries.length;
    if (delta == 0 || count == 0) {
      return;
    }
    final next = _menuRow < 0
        ? (delta > 0 ? 0 : count - 1)
        : (_menuRow + delta).clamp(0, count - 1);
    if (next == _menuRow) {
      return;
    }
    _click(UiClick.move);
    setState(() => _menuRow = next);
  }

  /// A / Enter on the menu: run the D-pad row, once.
  void _activateMenuRow(DateTime now) {
    final entries = _tileMenu(1).entries;
    if (_menuRow < 0 || _menuRow >= entries.length) {
      return;
    }
    _menuConfirmedAt = now;
    _click(UiClick.select);
    entries[_menuRow].onTap();
  }

  /// `tile-menu-state` Name: `row=<menu-id|none> index=<i> rows=<n>`, empty
  /// while the menu is closed.
  String _tileMenuPeerStatus() {
    if (!_menuOpen) {
      return '';
    }
    final entries = _tileMenu(1).entries;
    final row = _menuRow >= 0 && _menuRow < entries.length
        ? entries[_menuRow].id
        : 'none';
    return 'row=$row index=$_menuRow rows=${entries.length}';
  }

  String? _sentTileMenuPeer;

  void _syncTileMenuPeer() {
    final status = _tileMenuPeerStatus();
    HomeScreen.tileMenuPeerStatus = status;
    if (!Platform.isWindows || status == _sentTileMenuPeer) {
      return;
    }
    if (_sentTileMenuPeer == null && status.isEmpty) {
      return;
    }
    _sentTileMenuPeer = status;
    unawaited(WindowsNativeBridge.setTileMenuPeer(status));
  }

  void _markMenuClosed() {
    _menuOpenEpoch++;
    _menuOpenRetry?.cancel();
    _menuOpenRetry = null;
    _menuOpen = false;
    _menuRow = -1;
  }

  /// Shared open for OEM_PLUS / OpenMenuIntent / gamepad Start / menu-open-hit.
  /// Idempotent when already open (no toggle-close). Reclaims HWND focus and
  /// re-asserts open across one frame + brief delay so Ally UIA does not soft
  /// miss the title under contested FG.
  Future<void> _openMenu() async {
    if (_gameSettings != null) {
      // M82: Start / `=` never opens the tile menu behind the panel.
      return;
    }
    if (_naming != null && _failure == null) {
      // Start on the name keyboard saves.
      _saveCollectionName();
      return;
    }
    if (_detailGameId != null || _collectionOverlayOpen) {
      return;
    }
    if (_homeEditing && _tab == HomeTab.home && !_overlayOpen) {
      // M79: the edit bar replaces the tile menu while editing.
      return;
    }
    if (_collectionReorder != null) {
      // M86: A drops / B cancels first.
      return;
    }
    final epoch = ++_menuOpenEpoch;
    _menuOpenRetry?.cancel();
    _menuOpenRetry = null;
    unawaited(WindowsNativeBridge.bringToForeground());
    if (!mounted || epoch != _menuOpenEpoch) {
      return;
    }
    setState(() => _menuOpen = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || epoch != _menuOpenEpoch) {
        return;
      }
      if (!_menuOpen) {
        setState(() => _menuOpen = true);
      }
    });
    _menuOpenRetry = Timer(const Duration(milliseconds: 48), () {
      if (!mounted || epoch != _menuOpenEpoch) {
        return;
      }
      if (!_menuOpen) {
        setState(() => _menuOpen = true);
      }
    });
  }

  /// Runner WH_KEYBOARD_LL bare VK_OEM_MINUS / WM_HOMEDECK_OPEN_DETAILS —
  /// same as OpenDetailsIntent / `_openDetails`. Ally idle-hide drops
  /// Shortcuts focus so SendKeys `-` never opened Details without this.
  Future<void> _openDetailsFromNative() async {
    if (!mounted) {
      return;
    }
    _openDetails();
  }

  /// Runner WH_KEYBOARD_LL bare `Y` / WM_HOMEDECK_OPEN_SEARCH — same as
  /// OpenSearchIntent / `_openSearch`. Ally idle-hide drops Shortcuts
  /// focus so SendKeys `y` never opened Global Search without this.
  Future<void> _openSearchFromNative() async {
    if (!mounted) {
      return;
    }
    _openSearch();
  }

  /// Runner WH_KEYBOARD_LL bare `T` / WM_HOMEDECK_OPEN_NOTIFICATIONS — same
  /// as OpenNotificationsIntent / `_openNotifications`. Ally idle-hide drops
  /// Shortcuts focus so SendKeys `t` never opened Notifications without this.
  Future<void> _openNotificationsFromNative() async {
    if (!mounted) {
      return;
    }
    _openNotifications();
  }

  /// Runner WH_KEYBOARD_LL bare `F` / WM_HOMEDECK_OPEN_FRIENDS — same as
  /// OpenFriendsIntent / `_openFriends`. Ally idle-hide drops Shortcuts
  /// focus so SendKeys `f` never opened Friends without this.
  Future<void> _openFriendsFromNative() async {
    if (!mounted) {
      return;
    }
    _openFriends();
  }

  /// Runner WH_KEYBOARD_LL bare `D` / WM_HOMEDECK_OPEN_RECENTS — same as
  /// OpenRecentsIntent / `_openRecents`. Ally idle-hide drops Shortcuts
  /// focus so SendKeys `d` never opened Recents without this.
  Future<void> _openRecentsFromNative() async {
    if (!mounted) {
      return;
    }
    _openRecents();
  }

  /// Runner WH_KEYBOARD_LL bare `C` / WM_HOMEDECK_GOTO_ACHIEVEMENTS — same as
  /// GotoAchievementsIntent / `_gotoAchievements`. Ally idle-hide drops
  /// Shortcuts focus so SendKeys `c` never selected Achievements without this.
  Future<void> _gotoAchievementsFromNative() async {
    if (!mounted) {
      return;
    }
    _gotoAchievements();
  }

  /// Runner WH_KEYBOARD_LL bare Esc / WM_HOMEDECK_DISMISS — same as
  /// DismissOverlayIntent / `_dismiss`. Ally idle-hide drops Shortcuts
  /// focus so SendKeys Escape never closed overlays without this.
  Future<void> _dismissOverlayFromNative() async {
    if (!mounted) {
      return;
    }
    _dismiss();
  }

  /// Runner WH_KEYBOARD_LL bare arrows / WM_HOMEDECK_NUDGE — same as
  /// `_onDirection` (move-mode folder / home nudge or focus move). Ally
  /// SendKeys {RIGHT} never reached HardwareKeyboard @1c87412.
  Future<void> _nudgeFromNative(String direction) async {
    if (!mounted) {
      return;
    }
    if (_media != null &&
        (direction == 'previousFolder' || direction == 'nextFolder')) {
      _media!.shiftFolder(direction == 'previousFolder' ? -1 : 1);
      _syncNativeFocusedLaunch();
      return;
    }
    final TraversalDirection? dir = switch (direction) {
      'left' => TraversalDirection.left,
      'right' => TraversalDirection.right,
      'up' => TraversalDirection.up,
      'down' => TraversalDirection.down,
      _ => null,
    };
    if (dir == null) {
      _syncNativeFocusedLaunch();
      return;
    }
    final metrics = HomeDeckMetrics.of(MediaQuery.sizeOf(context));
    // Folder swap flushes library.json synchronously inside `_commit`;
    // still await the Future so the MethodChannel settles after in-memory
    // order update (Ally path).
    if (_moveMode &&
        !_searchOpen &&
        _tab == HomeTab.allApps &&
        !_insideFolder) {
      await _nudgeLibraryFolder(dir, metrics);
      if (mounted) {
        _syncNativeFocusedLaunch();
      }
      return;
    }
    _onDirection(dir, metrics);
    // Even a boundary/no-op must restore the mirror cleared at hook time
    // before the runner receives this navigation's acknowledgement.
    _syncNativeFocusedLaunch();
  }

  /// Library OEM_PLUS → Reorder consoles: seed ≥2 By-app folders when thin,
  /// prefer store mode, clear any open folder, enter move mode, focus first
  /// folder tile so the first Ally VK_RIGHT can swap + persist.
  Future<void> _beginReorderConsoles() async {
    await _library.ensureSwappableStoreFolders();
    if (!mounted) {
      return;
    }
    // Ally often has storefront folders but a single Native console
    // section — swap no-ops. Prefer By-app when console has fewer than 2
    // swappable folders (after seed, store should be ≥ 2).
    final preferStore =
        _library.librarySections(LibraryGroupMode.console).length < 2 &&
        _library.librarySections(LibraryGroupMode.store).length >= 2;
    final mode = preferStore ? LibraryGroupMode.store : _libraryMode;
    setState(() {
      _markMenuClosed();
      _moveMode = true;
      _chipsFocused = false;
      // Exit folder so folder tiles are visible for swap (Ally may open
      // + inside folder).
      _folderTitle = null;
      _dockForced = false;
      _dockIdleHidden = false;
      if (preferStore) {
        _libraryMode = LibraryGroupMode.store;
      }
    });
    // Always land on a folder tile so the first Ally VK_RIGHT can swap
    // (UIA menu leave focus can stick on Add / prior tile).
    final sections = _library.librarySections(mode);
    if (sections.isNotEmpty) {
      _focusId(folderFocusId(sections.first.title));
    }
  }

  /// Runner WH_KEYBOARD_LL bare Delete/Backspace / WM_HOMEDECK_REMOVE — same
  /// as RemoveFocusedIntent / `_requestRemove` (Ally without menu UIA).
  Future<void> _removeFocusedFromNative() async {
    if (!mounted) {
      return;
    }
    if (_addOpen ||
        _menuOpen ||
        _searchOpen ||
        _notificationsOpen ||
        _friendsOpen ||
        _recentsOpen ||
        _widgetsOpen ||
        _appearancePanel != null ||
        _manageMediaOpen ||
        _collectionOverlayOpen ||
        _failure != null ||
        _pendingRemoveId != null) {
      // Native already armed Delete; disarm so Enter can launch again.
      await WindowsNativeBridge.setRemoveArmed(false);
      _syncNativeFocusedLaunch();
      return;
    }
    _requestRemove();
    if (!mounted) {
      return;
    }
    if (_pendingRemoveId == null) {
      // Home unpin — no confirm overlay; restore Enter→launch.
      await WindowsNativeBridge.setRemoveArmed(false);
      _syncNativeFocusedLaunch();
    }
    // Library pending: stay armed; mirror stays cleared until confirm/cancel.
  }

  /// Library root focuses folders, not games — CTA / bare H still need a
  /// pin target (Ally M55: no force-pin). Prefer focused record, else the
  /// focused/open folder's first app, else the first Library record.
  AppRecord? _recordForPinToHome() {
    final focused = _focusedRecord;
    if (focused != null) {
      return focused;
    }
    if (_tab != HomeTab.allApps || _library.apps.isEmpty) {
      return null;
    }
    if (_insideFolder) {
      final section = _sectionByTitle(_folderTitle!);
      if (section != null && section.apps.isNotEmpty) {
        return section.apps.first;
      }
    }
    final folderId = _focusedId;
    if (folderId != null && isFolderFocusId(folderId)) {
      final title = _folderTitleForFocus(folderId);
      final section = title == null ? null : _sectionByTitle(title);
      if (section != null && section.apps.isNotEmpty) {
        return section.apps.first;
      }
    }
    return _library.apps.first;
  }

  Future<void> _pinFocusedToHome() async {
    final focused = _recordForPinToHome();
    if (focused == null) {
      return;
    }
    await _library.pinToHome(focused.id);
    if (!mounted) {
      return;
    }
    // Ally M5 / M56-core: after pin from Library (CTA / Add to Home / bare H),
    // always land on Home with the new tile focused so Empty Home → Library →
    // pin ends with visible success. Also refreshes the Enter/WH_KEYBOARD_LL
    // launch mirror (staying on Library left stale focus; dock→Home then
    // focused Now Playing and wiped setFocusedLaunch).
    await _focusAddedApp(focused);
  }

  Future<void> _focusAddedApp(AppRecord added) async {
    // Landing from Library (or first pin replacing HomeEmptyView) mounts
    // HomePagedView fresh — wait an extra frame so tile FocusNodes attach
    // before requestFocus (Ally H / CTA → Enter launch; M56-core).
    final mountingHomeGrid = _tab != HomeTab.home;
    _dockShowEpoch++;
    setState(() {
      _tab = HomeTab.home;
      _folderTitle = null;
      _dockForced = true;
      _dockIdleHidden = false;
      _focusedId = added.id;
    });
    _scheduleDockIdleHide();
    await _syncNativeFocusedLaunchAwait();
    // A tab switch in the frames before these callbacks run (UIA Invoke right
    // after the pin) wins; never focus a Home tile from another tab.
    void focusPinned() {
      if (!mounted || _tab != HomeTab.home) {
        return;
      }
      _focusId(added.id);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _tab != HomeTab.home) {
          return;
        }
        _nodeFor(added.id).requestFocus();
        unawaited(_syncNativeFocusedLaunchAwait());
      });
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      if (mountingHomeGrid) {
        WidgetsBinding.instance.addPostFrameCallback((_) => focusPinned());
      } else {
        focusPinned();
      }
    });
  }

  Future<void> _scanSteamLibrary() async {
    if (_steamScanBusy) {
      return;
    }
    setState(() {
      _steamScanBusy = true;
      _steamScanMessage = null;
    });
    try {
      final added = await _library.importDiscovered(pinToHome: false);
      if (!mounted) {
        return;
      }
      _refreshAchievementsAfterScan(steamDone: true);
      setState(() {
        _steamScanBusy = false;
        if (added == 0) {
          _steamScanMessage = 'No new Steam games found. Install Steam or add games, then scan again.';
        } else if (added == 1) {
          _steamScanMessage =
              'Added 1 Steam game to Library. Open Library → By app → Steam.';
        } else {
          _steamScanMessage =
              'Added $added Steam games to Library. Open Library → By app → Steam.';
        }
      });
      _maybeFocusFirstPinnableAfterImport(added: added);
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _steamScanBusy = false;
        _steamScanMessage = 'Steam scan failed: $error';
      });
    }
  }

  Future<void> _scanStartMenu() async {
    if (_startMenuScanBusy) {
      return;
    }
    setState(() {
      _startMenuScanBusy = true;
      _startMenuScanMessage = null;
    });
    try {
      final added = await _library.importStartMenu(pinToHome: false);
      if (!mounted) {
        return;
      }
      setState(() {
        _startMenuScanBusy = false;
        if (added == 0) {
          _startMenuScanMessage = 'No new Start Menu apps found. Check Programs shortcuts, then scan again.';
        } else if (added == 1) {
          _startMenuScanMessage =
              'Added 1 Start Menu app to Library. Open Library → By app.';
        } else {
          _startMenuScanMessage =
              'Added $added Start Menu apps to Library. Open Library → By app.';
        }
      });
      _maybeFocusFirstPinnableAfterImport(added: added);
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _startMenuScanBusy = false;
        _startMenuScanMessage = 'Start Menu scan failed: $error';
      });
    }
  }

  // ---- M97 Settings "RetroAchievements" (optional sign-in) ----------------

  /// Credentials, cached progress and the client. Signed out (the default)
  /// it makes no request and changes nothing outside the Settings row.
  final RetroService _retro = RetroService.create();

  /// The sign-in sheet over Settings, or null.
  RetroSignInSession? _retroSheet;

  /// Sign out asks for a second press.
  bool _retroSignOutArmed = false;

  /// The last sign-in / sign-out outcome shown under the row.
  String? _retroMessage;

  /// The Settings RetroAchievements button: keeps focus across sign-in and
  /// sign-out, and while the sheet is open (its Enter is A there).
  final _retroFocus = FocusNode(debugLabel: 'settings-retro');
  String _sentRetroPeers = '';

  bool get _retroSheetOpen =>
      _retroSheet != null && _settingsOpen && _failure == null;

  void _onRetro() {
    if (!mounted) {
      return;
    }
    setState(() {});
    _syncRetroPeers();
    _syncAchievementsPeers();
  }

  void _onRetroSheet() {
    if (mounted) {
      setState(() {});
      _syncRetroPeers();
    }
  }

  /// `retro-state` always; `settings-retro-signin` (signed out; while the
  /// sheet is open its Invoke submits) or `settings-retro-signout` (signed
  /// in) while Settings is open. While the sheet is open the runner hook
  /// types into it.
  void _syncRetroPeers() {
    if (_retroSheet != null && !_settingsOpen) {
      _disposeRetroSheet();
    }
    if (!_settingsOpen && _retroSignOutArmed) {
      _retroSignOutArmed = false;
    }
    final sheet = _retroSheet;
    final status = _retro.status(
      sheet: sheet == null ? 'closed' : 'open',
      extra: [
        'armed=${_retroSignOutArmed ? 'yes' : 'no'}',
        if (sheet != null) sheet.status,
      ].join(' '),
    );
    final settings = _settingsOpen && _failure == null;
    final signedIn = _retro.signedIn;
    final signInName = !settings || signedIn
        ? ''
        : sheet == null
        ? 'Sign in to RetroAchievements'
        : 'Submit RetroAchievements sign-in';
    final signOutName = !settings || !signedIn || sheet != null
        ? ''
        : _retroSignOutArmed
        ? 'Confirm sign out of RetroAchievements'
        : 'Sign out of RetroAchievements';
    final typing = _retroSheetOpen;
    HomeScreen.retroPeerStatus = status;
    HomeScreen.retroRowPeerNames = [signInName, signOutName];
    final signature = '$status|$signInName|$signOutName|$typing';
    if (!Platform.isWindows || signature == _sentRetroPeers) {
      return;
    }
    _sentRetroPeers = signature;
    unawaited(
      WindowsNativeBridge.setRetroPeers(
        rowVisible: settings,
        signInName: signInName,
        signOutName: signOutName,
        status: status,
        typing: typing,
      ),
    );
  }

  /// The Settings button (A / Enter / tap): Sign in opens the sheet (or,
  /// with the sheet open, is A on it); Sign out arms, then signs out.
  void _retroActionPressed() {
    if (_retroSheetOpen) {
      _retroSheetActivate();
      return;
    }
    if (!_settingsOpen || _failure != null || _retro.busy) {
      return;
    }
    if (_retro.signedIn) {
      _retroSignOutPressed();
    } else {
      _openRetroSheet();
    }
  }

  void _openRetroSheet() {
    if (!_settingsOpen ||
        _failure != null ||
        _retroSheet != null ||
        _retro.signedIn) {
      return;
    }
    final session = RetroSignInSession()..addListener(_onRetroSheet);
    _click(UiClick.select);
    ScanTrace.write('retro_sheet open');
    setState(() {
      _retroSheet = session;
      _retroMessage = null;
    });
    _retroFocus.requestFocus();
    _syncRetroPeers();
  }

  void _disposeRetroSheet() {
    final session = _retroSheet;
    if (session == null) {
      return;
    }
    _retroSheet = null;
    session.removeListener(_onRetroSheet);
    session.dispose();
  }

  /// B / Esc on the sheet: cancel (both drafts are dropped).
  void _closeRetroSheet() {
    final session = _retroSheet;
    if (session == null || session.busy) {
      // A running check finishes first (at most the 20 s client timeout),
      // so a cancelled sheet can never still sign in.
      return;
    }
    _click(UiClick.back);
    ScanTrace.write('retro_sheet cancel');
    _disposeRetroSheet();
    if (mounted) {
      setState(() => _romReveal++);
    }
    _retroFocus.requestFocus();
    _syncRetroPeers();
  }

  void _retroSheetMove(TraversalDirection direction) {
    final moved = _retroSheet?.move(
      switch (direction) {
        TraversalDirection.left => -1,
        TraversalDirection.right => 1,
        _ => 0,
      },
      switch (direction) {
        TraversalDirection.up => -1,
        TraversalDirection.down => 1,
        _ => 0,
      },
    );
    if (moved == true) {
      _click(UiClick.move);
    }
  }

  /// A on the sheet's selected key ([row] / [col] for a tap).
  void _retroSheetActivate([int? row, int? col]) {
    final session = _retroSheet;
    if (session == null || session.busy) {
      return;
    }
    _click(UiClick.select);
    if (session.press(row, col) == RetroSignInAction.submit) {
      unawaited(_submitRetroSignIn());
    }
  }

  /// Checks the typed sign-in with RetroAchievements (async; Settings and
  /// launches stay responsive). Success closes the sheet with focus on the
  /// row's button (now Sign out); a failure stays on the sheet.
  Future<void> _submitRetroSignIn() async {
    final session = _retroSheet;
    if (session == null || session.busy || _retro.busy) {
      return;
    }
    session.busy = true;
    session.message = null;
    _onRetroSheet();
    final error = await _retro.signIn(session.user, session.apiKey);
    if (!mounted || !identical(_retroSheet, session)) {
      return;
    }
    if (error != null) {
      session.failed(error);
      return;
    }
    _disposeRetroSheet();
    setState(() {
      _retroMessage = 'Signed in. Progress shows on the Trophies tab and '
          'on ROM games.';
      _romReveal++;
    });
    _retroFocus.requestFocus();
    _syncRetroPeers();
  }

  void _retroSignOutPressed() {
    if (!_retro.signedIn || _retro.busy) {
      return;
    }
    _click(UiClick.select);
    if (!_retroSignOutArmed) {
      setState(() => _retroSignOutArmed = true);
      _syncRetroPeers();
      return;
    }
    setState(() => _retroSignOutArmed = false);
    unawaited(_retroSignOut());
  }

  Future<void> _retroSignOut() async {
    ScanTrace.write('retro_signout_start');
    final ok = await _retro.signOut();
    ScanTrace.write('retro_signout_done ok=$ok last=${_retro.last}');
    if (!mounted) {
      return;
    }
    setState(() {
      _retroMessage = ok
          ? 'Signed out. The saved key and cached progress were deleted.'
          : 'Signed out, but HomeDeck could not delete everything. Try '
                'signing out again.';
      _romReveal++;
    });
    _retroFocus.requestFocus();
    _syncRetroPeers();
  }

  void _retroFocusLost() {
    ScanTrace.write('retro_focus_lost armed=$_retroSignOutArmed');
    if (_retroSignOutArmed && mounted) {
      setState(() => _retroSignOutArmed = false);
      _syncRetroPeers();
    }
  }

  /// Hardware keys while the sheet is open (hosts without the runner hook).
  bool _onRetroSheetKey(KeyEvent event) {
    final session = _retroSheet!;
    if (event.logicalKey == LogicalKeyboardKey.backspace) {
      session.backspace();
      return true;
    }
    if (event.logicalKey == LogicalKeyboardKey.tab) {
      session.switchField();
      return true;
    }
    final character = event.character;
    final keyboard = HardwareKeyboard.instance;
    if (character != null &&
        !keyboard.isControlPressed &&
        !keyboard.isAltPressed &&
        !keyboard.isMetaPressed &&
        RegExp(r'^[A-Za-z0-9]$').hasMatch(character)) {
      session.type(character);
      return true;
    }
    return false;
  }

  /// M97 peers: `signin` (open the sheet; with it open, submit) and
  /// `signout` (press Sign out: arm, then sign out).
  void _retroPeerFromNative(String action) {
    ScanTrace.write(
      'retro_peer action=$action settings=$_settingsOpen '
      'armed=$_retroSignOutArmed focus=${_retroFocus.hasPrimaryFocus} '
      'sheet=${_retroSheet != null}',
    );
    if (!mounted || !_settingsOpen || _failure != null) {
      return;
    }
    switch (action) {
      case 'signin':
        if (_retroSheetOpen) {
          // Like the sheet's Next / Sign in key: from the user name to an
          // empty key field it moves on; with a key typed it signs in.
          final session = _retroSheet!;
          if (session.busy) {
            return;
          }
          if (session.active == RetroSignInField.user) {
            session.switchField();
            if (session.keyLength == 0) {
              return;
            }
          }
          unawaited(_submitRetroSignIn());
        } else if (!_retro.signedIn) {
          _openRetroSheet();
        }
      case 'signout':
        if (_retroSheet == null) {
          _retroSignOutPressed();
        }
    }
  }

  // ---- M94 Settings "ROM folders" (iiSU Library: add game library folder) --

  RomFolderSession? _romBrowser;

  /// Why the last browser pick was not linked (shown in the browser).
  String? _romBrowserMessage;

  /// Folder index whose Remove asks for a second press, and its games.
  int? _romRemoveArmed;
  int _romRemoveGames = 0;

  /// `rom-folders-state` `last=`: none / added / duplicate / inside / full /
  /// removed games=N / busy.
  String _romFolderLast = 'none';

  /// Bumped after an add / remove / browser close: Settings reveals the
  /// focused row in full.
  int _romReveal = 0;

  /// The ROM folder row just added (Settings reveals it, then Add), or null.
  int? _romRevealIndex;

  /// Settings "Add ROM folder" button; focus returns here after a folder
  /// is added or removed (its Remove button is gone).
  final _romAddFocus = FocusNode(debugLabel: 'settings-rom-add');
  String _sentRomFolderPeers = '';

  bool get _romBrowserOpen =>
      _romBrowser != null && _settingsOpen && _failure == null;

  /// `rom-folders-state`, `settings-rom-add` / `settings-rom-remove` while
  /// Settings is open (browser closed), and the browser's `rom-browse-*`
  /// buttons while it is open.
  void _syncRomFolderPeers() {
    if (_romBrowser != null && !_settingsOpen) {
      // Settings closed under the browser (a tap outside, a failure).
      _disposeRomBrowser();
    }
    if (!_settingsOpen && _romRemoveArmed != null) {
      _romRemoveArmed = null;
    }
    final folders = _library.romFolders;
    final browser = _romBrowser;
    final armed = _romRemoveArmed;
    final settings = _settingsOpen && _failure == null;
    final status =
        'folders=${folders.length} armed=${armed ?? 'none'} '
        'scan=${_romScanBusy ? 'busy' : 'idle'} last=$_romFolderLast '
        '${browser == null ? 'browse=closed' : browser.status} '
        'paths=${folders.join('|')}';
    final addVisible = settings && browser == null;
    final target = _romRemoveTarget;
    final removeName = !addVisible || target == null
        ? ''
        : armed == target
        ? 'Confirm remove ROM folder: ${folders[target]} '
              '($_romRemoveGames games)'
        : 'Remove ROM folder: ${folders[target]}';
    final browseOpen = _romBrowserOpen;
    final visibleStatus = settings ? status : '';
    HomeScreen.romFoldersPeerStatus = visibleStatus;
    HomeScreen.romRemovePeerName = removeName;
    final signature = '$visibleStatus|$addVisible|$removeName|$browseOpen';
    if (!Platform.isWindows || signature == _sentRomFolderPeers) {
      return;
    }
    _sentRomFolderPeers = signature;
    unawaited(
      WindowsNativeBridge.setRomFolderPeers(
        addVisible: addVisible,
        removeName: removeName,
        status: visibleStatus,
        browseOpen: browseOpen,
      ),
    );
  }

  /// The folder `settings-rom-remove` presses: the armed one, else the
  /// last linked folder; null when none is linked.
  int? get _romRemoveTarget {
    final count = _library.romFolders.length;
    if (count == 0) {
      return null;
    }
    final armed = _romRemoveArmed;
    return armed != null && armed < count ? armed : count - 1;
  }

  /// Settings "Add ROM folder" (A / Enter / tap) and the `settings-rom-add`
  /// peer. The button keeps focus while the browser is open, so its own
  /// Enter is A in the browser.
  void _romAddPressed() {
    if (_romBrowserOpen) {
      _romBrowserActivate();
      return;
    }
    _openRomBrowser();
  }

  void _openRomBrowser() {
    if (!_settingsOpen || _failure != null || _romBrowser != null) {
      return;
    }
    final session = RomFolderSession(
      roots: HomeScreen.romBrowseRoots,
      list: HomeScreen.romBrowseLister,
    );
    session.addListener(_onRomBrowser);
    _click(UiClick.select);
    ScanTrace.write('rom_folder_browse_open');
    setState(() {
      _romBrowser = session;
      _romBrowserMessage = null;
      _romRemoveArmed = null;
    });
    session.initialize();
    // Enter reaches the browser through this button (it keeps focus while
    // the browser is open), also when the peer opened it.
    _romAddFocus.requestFocus();
    _syncRomFolderPeers();
  }

  void _onRomBrowser() {
    if (mounted) {
      setState(() {});
      _syncRomFolderPeers();
    }
  }

  void _disposeRomBrowser() {
    final session = _romBrowser;
    if (session == null) {
      return;
    }
    _romBrowser = null;
    _romBrowserMessage = null;
    session.removeListener(_onRomBrowser);
    session.dispose();
  }

  void _closeRomBrowser() {
    if (_romBrowser == null) {
      return;
    }
    _disposeRomBrowser();
    if (mounted) {
      setState(() => _romReveal++);
    }
    _syncRomFolderPeers();
  }

  void _romBrowserMove(TraversalDirection direction) {
    final moved = _romBrowser?.move(switch (direction) {
      TraversalDirection.up || TraversalDirection.left => -1,
      TraversalDirection.down || TraversalDirection.right => 1,
    });
    if (moved == true) {
      _click(UiClick.move);
    }
  }

  /// A in the browser: open a folder / go up, or link the folder ("Add this
  /// folder"), close the browser and scan. Never launches anything.
  void _romBrowserActivate() {
    final session = _romBrowser;
    if (session == null || session.busy) {
      return;
    }
    final pick = session.activate();
    _click(UiClick.select);
    if (pick != null) {
      unawaited(_addRomFolder(pick));
    }
  }

  Future<void> _addRomFolder(String path) async {
    final result = await _library.addRomFolder(path);
    if (!mounted) {
      return;
    }
    _romFolderLast = result.name;
    ScanTrace.write('rom_folder_add result=${result.name}');
    if (result != RomFolderAdd.added) {
      setState(() {
        _romBrowserMessage = switch (result) {
          RomFolderAdd.duplicate => 'That folder is already linked.',
          RomFolderAdd.inside =>
            'Already scanned: it is inside '
                '${coveringRomFolder(_library.romFolders, path) ?? 'a linked folder'}.',
          RomFolderAdd.full =>
            'Up to $kMaxRomFolders ROM folders can be linked. Remove one '
                'first.',
          RomFolderAdd.added => null,
        };
      });
      _syncRomFolderPeers();
      return;
    }
    _romRevealIndex = _library.romFolders.length - 1;
    _closeRomBrowser();
    _romAddFocus.requestFocus();
    setState(() => _romScanMessage = 'Linked $path. Scanning…');
    unawaited(_scanRomFolder());
  }

  /// B in the browser: up one folder; from the starting places, close it.
  void _romBrowserBack() {
    final session = _romBrowser;
    if (session == null) {
      return;
    }
    _click(UiClick.back);
    if (session.back()) {
      _closeRomBrowser();
    }
  }

  /// Settings Remove of folder [index]: the first press arms it (naming the
  /// games that leave with it), the second unlinks the folder and removes
  /// those games. Focus moves to "Add ROM folder".
  void _romRemovePressed(int index) {
    final folders = _library.romFolders;
    if (index < 0 || index >= folders.length) {
      return;
    }
    _click(UiClick.select);
    if (_romScanBusy) {
      setState(() {
        _romFolderLast = 'busy';
        _romScanMessage = 'Wait for the ROM scan to finish, then remove.';
      });
      _syncRomFolderPeers();
      return;
    }
    if (_romRemoveArmed != index) {
      setState(() {
        _romRemoveArmed = index;
        _romRemoveGames = _library.romFolderGames(folders[index]).length;
      });
      _syncRomFolderPeers();
      return;
    }
    final folder = folders[index];
    setState(() => _romRemoveArmed = null);
    unawaited(_removeRomFolder(folder));
  }

  Future<void> _removeRomFolder(String folder) async {
    final removed = await _library.removeRomFolder(folder);
    if (!mounted) {
      return;
    }
    _romAddFocus.requestFocus();
    setState(() {
      _romRevealIndex = null;
      _romFolderLast = 'removed games=${removed < 0 ? 0 : removed}';
      _romScanMessage = removed <= 0
          ? 'Removed $folder.'
          : 'Removed $folder and its $removed '
                '${removed == 1 ? 'game' : 'games'} from the Library. The '
                'files were not touched.';
      _romReveal++;
    });
    _syncRomFolderPeers();
  }

  void _romRemoveFocusLost(int index) {
    if (_romRemoveArmed == index && mounted) {
      setState(() => _romRemoveArmed = null);
      _syncRomFolderPeers();
    }
  }

  /// M94 peers: `add` (open the browser), `remove` (press the target
  /// Remove), and in the browser `down` / `open` (A) / `up` (B) / `use`
  /// (add the folder listed now).
  void _romFolderPeerFromNative(String action) {
    if (!mounted || !_settingsOpen || _failure != null) {
      return;
    }
    switch (action) {
      case 'add':
        _openRomBrowser();
      case 'remove':
        final target = _romRemoveTarget;
        if (_romBrowser == null && target != null) {
          _romRemovePressed(target);
        }
      case 'down':
        if (_romBrowser != null) _romBrowserMove(TraversalDirection.down);
      case 'open':
        if (_romBrowser != null) _romBrowserActivate();
      case 'up':
        if (_romBrowser != null) _romBrowserBack();
      case 'use':
        final session = _romBrowser;
        final path = session?.path;
        if (session != null && !session.busy && path != null) {
          _click(UiClick.select);
          unawaited(_addRomFolder(path));
        }
    }
  }

  Future<void> _scanRomFolder() async {
    if (_romScanBusy) {
      return;
    }
    setState(() {
      _romScanBusy = true;
      _romScanMessage = null;
    });
    try {
      final added = await _library.importRoms(pinToHome: false);
      if (!mounted) {
        return;
      }
      setState(() {
        _romScanBusy = false;
        if (added == 0) {
          _romScanMessage = 'No new ROMs found. Set a ROM folder (or HOMEDECK_ROM_ROOT), then scan again.';
        } else if (added == 1) {
          _romScanMessage = 'Added 1 ROM to Library. Open Library → By console / Emulated. If launch fails, set an emulator via HOMEDECK_EMULATOR or Manual Add.';
        } else {
          _romScanMessage =
              'Added $added ROMs to Library. Open Library → By console / Emulated. If launch fails, set an emulator via HOMEDECK_EMULATOR or Manual Add.';
        }
      });
      _maybeFocusFirstPinnableAfterImport(added: added);
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _romScanBusy = false;
        _romScanMessage = 'ROM scan failed: $error';
      });
    }
  }

  Future<void> _scanEpicLibrary() async {
    if (_epicScanBusy) {
      return;
    }
    setState(() {
      _epicScanBusy = true;
      _epicScanMessage = null;
    });
    try {
      final added = await _library.importEpic(pinToHome: false);
      if (!mounted) {
        return;
      }
      setState(() {
        _epicScanBusy = false;
        if (added == 0) {
          _epicScanMessage = 'No new Epic Games titles found. Install Epic Games Launcher games (or set HOMEDECK_EPIC_ROOT), then scan again.';
        } else if (added == 1) {
          _epicScanMessage =
              'Added 1 Epic title to Library. Open Library → By app → Epic.';
        } else {
          _epicScanMessage =
              'Added $added Epic titles to Library. Open Library → By app → Epic.';
        }
      });
      _maybeFocusFirstPinnableAfterImport(added: added);
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _epicScanBusy = false;
        _epicScanMessage = 'Epic scan failed: $error';
      });
    }
  }

  Future<void> _scanGogLibrary() async {
    if (_gogScanBusy) {
      return;
    }
    setState(() {
      _gogScanBusy = true;
      _gogScanMessage = null;
    });
    try {
      final added = await _library.importGog(pinToHome: false);
      if (!mounted) {
        return;
      }
      setState(() {
        _gogScanBusy = false;
        if (added == 0) {
          _gogScanMessage = 'No new GOG titles found. Install GOG Galaxy games (or set HOMEDECK_GOG_ROOT), then scan again.';
        } else if (added == 1) {
          _gogScanMessage =
              'Added 1 GOG title to Library. Open Library → By app → GOG.';
        } else {
          _gogScanMessage =
              'Added $added GOG titles to Library. Open Library → By app → GOG.';
        }
      });
      _maybeFocusFirstPinnableAfterImport(added: added);
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _gogScanBusy = false;
        _gogScanMessage = 'GOG scan failed: $error';
      });
    }
  }

  Future<void> _scanUbisoftLibrary() async {
    if (_ubisoftScanBusy) {
      return;
    }
    setState(() {
      _ubisoftScanBusy = true;
      _ubisoftScanMessage = null;
    });
    try {
      final added = await _library.importUbisoft(pinToHome: false);
      if (!mounted) {
        return;
      }
      setState(() {
        _ubisoftScanBusy = false;
        if (added == 0) {
          _ubisoftScanMessage = 'No new Ubisoft titles found. Install Ubisoft Connect games (or set HOMEDECK_UBISOFT_ROOT), then scan again.';
        } else if (added == 1) {
          _ubisoftScanMessage = 'Added 1 Ubisoft title to Library. Open Library → By app → Ubisoft Connect.';
        } else {
          _ubisoftScanMessage =
              'Added $added Ubisoft titles to Library. Open Library → By app → Ubisoft Connect.';
        }
      });
      _maybeFocusFirstPinnableAfterImport(added: added);
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _ubisoftScanBusy = false;
        _ubisoftScanMessage = 'Ubisoft scan failed: $error';
      });
    }
  }

  Future<void> _scanEaLibrary() async {
    if (_eaScanBusy) {
      return;
    }
    setState(() {
      _eaScanBusy = true;
      _eaScanMessage = null;
    });
    try {
      final added = await _library.importEa(pinToHome: false);
      if (!mounted) {
        return;
      }
      setState(() {
        _eaScanBusy = false;
        if (added == 0) {
          _eaScanMessage = 'No new EA titles found. Install EA App / Origin games (or set HOMEDECK_EA_ROOT), then scan again.';
        } else if (added == 1) {
          _eaScanMessage = 'Added 1 EA title to Library. Open Library → By app → Origin / EA app.';
        } else {
          _eaScanMessage =
              'Added $added EA titles to Library. Open Library → By app → Origin / EA app.';
        }
      });
      _maybeFocusFirstPinnableAfterImport(added: added);
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _eaScanBusy = false;
        _eaScanMessage = 'EA scan failed: $error';
      });
    }
  }

  Future<void> _scanBattlenetLibrary() async {
    if (_battlenetScanBusy) {
      return;
    }
    setState(() {
      _battlenetScanBusy = true;
      _battlenetScanMessage = null;
    });
    try {
      final added = await _library.importBattlenet(pinToHome: false);
      if (!mounted) {
        return;
      }
      setState(() {
        _battlenetScanBusy = false;
        if (added == 0) {
          _battlenetScanMessage = 'No new Battle.net titles found. Install Battle.net games (or set HOMEDECK_BATTLENET_ROOT), then scan again.';
        } else if (added == 1) {
          _battlenetScanMessage = 'Added 1 Battle.net title to Library. Open Library → By app → Battle.net.';
        } else {
          _battlenetScanMessage =
              'Added $added Battle.net titles to Library. Open Library → By app → Battle.net.';
        }
      });
      _maybeFocusFirstPinnableAfterImport(added: added);
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _battlenetScanBusy = false;
        _battlenetScanMessage = 'Battle.net scan failed: $error';
      });
    }
  }

  Future<void> _scanXboxLibrary() async {
    if (_xboxScanBusy) {
      return;
    }
    setState(() {
      _xboxScanBusy = true;
      _xboxScanMessage = null;
    });
    try {
      final added = await _library.importXbox(pinToHome: false);
      if (!mounted) {
        return;
      }
      setState(() {
        _xboxScanBusy = false;
        if (added == 0) {
          _xboxScanMessage = 'No new Xbox / Microsoft Store titles found. Install Xbox / Game Pass PC games (or set HOMEDECK_XBOX_ROOT), then scan again.';
        } else if (added == 1) {
          _xboxScanMessage = 'Added 1 Xbox title to Library. Open Library → By app → Xbox / Microsoft Store.';
        } else {
          _xboxScanMessage =
              'Added $added Xbox titles to Library. Open Library → By app → Xbox / Microsoft Store.';
        }
      });
      _maybeFocusFirstPinnableAfterImport(added: added);
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _xboxScanBusy = false;
        _xboxScanMessage = 'Xbox scan failed: $error';
      });
    }
  }

  /// Library body busy chrome for Rescan all or any in-flight store/ROM scan
  /// (M58-core). Intentionally not part of [_overlayOpen] so Esc / dock work.
  bool get _libraryRescanning =>
      _rescanAllBusy ||
      _steamScanBusy ||
      _startMenuScanBusy ||
      _romScanBusy ||
      _epicScanBusy ||
      _gogScanBusy ||
      _ubisoftScanBusy ||
      _eaScanBusy ||
      _battlenetScanBusy ||
      _xboxScanBusy;

  /// Minimum time Library busy chrome stays up so Ally / fast scans still
  /// observe `library-rescanning` (discovery can finish before a single frame
  /// if work is sync / cached). Ally post-Invoke poll historically spans a
  /// multi-second window; keep Flutter chrome + native busy peer up ≥2.5s
  /// (matches native LibraryRescanningUiaPeer min-hold, M59 FIX6).
  static const Duration _kRescanAllMinBusy = Duration(milliseconds: 2500);

  /// Native UIA peer Invoke (AutomationId `library-empty-rescan`) — same as
  /// Empty Library Rescan CTA / menu Rescan all.
  ///
  /// Ally M59 FIX7 / M60 FIX5: sync handler so `_onRescanAllPressed` runs on
  /// the FlutterTaskRunner ProcessTasks turn during native drain (async
  /// `Future` + unawaited microtask never started under Ally flood @
  /// 600a555 — kick/drain breadcrumbs without `dart_empty_rescan`).
  ///
  /// M66: the runner re-sends request [seq] until `ackEmptyRescan` lands;
  /// only the first delivery starts Rescan all.
  /// Unmounted → no ack, so the runner keeps trying.
  void _emptyRescanFromNative(int seq) {
    if (!mounted) {
      return;
    }
    final fresh = _emptyRescanRequests.accept(seq);
    if (fresh) {
      // Ally-readable proof that MethodChannel emptyRescan reached Dart.
      _writeAllyBreadcrumb('dart_empty_rescan');
    }
    if (seq > 0) {
      unawaited(WindowsNativeBridge.ackEmptyRescan(seq));
    }
    if (!fresh) {
      return;
    }
    // FIX8: sync HOMEDECK_EPIC_ROOT fill on this turn — async Epic await
    // starved under Ally GETOBJECT (~104s path=epic @ e66e193).
    _onRescanAllPressed(deferDiscovery: false, syncEpicFixture: true);
  }

  void _writeAllyBreadcrumb(String event) {
    try {
      final dir =
          Platform.environment['TEMP'] ??
          Platform.environment['TMP'] ??
          Directory.systemTemp.path;
      File('$dir${Platform.pathSeparator}homedeck-m60-ally-breadcrumb.txt')
          .writeAsStringSync(
            '${DateTime.now().millisecondsSinceEpoch} $event\n',
            mode: FileMode.append,
          );
    } catch (_) {}
  }

  void _importEpicFixtureSync() {
    try {
      final added = _library.importEpicFixtureSync(pinToHome: false);
      _writeAllyBreadcrumb('dart_epic_fixture_sync added=$added');
    } catch (_) {
      // Full async discovery still runs.
    }
  }

  /// Empty Library / menu **Rescan all** entry point (sync VoidCallback).
  ///
  /// Sets busy + schedules discovery on later frames so UIA Invoke / button
  /// tap returns while `library-rescanning` is still mounted. Awaiting the
  /// full multi-store batch on the same async chain as the tap made Ally's
  /// post-Invoke poll miss busy chrome (Ally M58 FAIL @ 7a4169c).
  ///
  /// Native peer Invoke passes [deferDiscovery] false (FIX7) — busy HWND is
  /// already published; start store I/O without two frame hops.
  /// [syncEpicFixture] (FIX8 empty-rescan): sync-import Ally's Epic fixture
  /// before any `await` so populate lands inside the kick/GETOBJECT turn.
  void _onRescanAllPressed({
    bool deferDiscovery = true,
    bool syncEpicFixture = false,
  }) {
    if (_rescanAllBusy) {
      // M66: an empty-rescan request that lands while another Rescan all is
      // still running must still populate on this turn.
      if (syncEpicFixture) {
        _importEpicFixtureSync();
      }
      return;
    }
    setState(() => _rescanAllBusy = true);
    if (syncEpicFixture) {
      _importEpicFixtureSync();
    }
    // Hold starts with busy so early exits still clear after min window
    // (fake_async tests advance with tester.pump(Duration)).
    final holdBusy = Future<void>.delayed(_kRescanAllMinBusy);
    if (!deferDiscovery) {
      unawaited(_runRescanAllDiscovery(holdBusy: holdBusy));
      return;
    }
    // Two post-frame hops (pointer / menu path): paint busy chrome, then
    // let Windows UIA publish AutomationId before store I/O — discovery is
    // not on the tap Future.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_rescanAllBusy) {
        return;
      }
      setState(() {});
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_rescanAllBusy) {
          return;
        }
        unawaited(_runRescanAllDiscovery(holdBusy: holdBusy));
      });
    });
  }

  /// Best-effort multi-store Rescan all (same helpers as individual rows).
  ///
  /// Ally M60: Epic first — smoke fixture is `HOMEDECK_EPIC_ROOT` (apps=2).
  /// Steam-before-Epic (FIX7) still missed Ally's ~90s populate wait when
  /// Steam/registry I/O burned the window; epic-only fallback then found
  /// the same manifests. Start Menu / ROM stay last (huge Programs walk).
  Future<void> _runRescanAllDiscovery({required Future<void> holdBusy}) async {
    final trace = ScanTrace.begin('rescan_all');
    // M83: one "N new games added" for the whole Rescan all.
    _library.beginScanBatch();
    try {
      final scans = <Future<void> Function()>[
        _scanEpicLibrary,
        _scanSteamLibrary,
        _scanGogLibrary,
        _scanUbisoftLibrary,
        _scanEaLibrary,
        _scanBattlenetLibrary,
        _scanXboxLibrary,
        _scanRomFolder,
        _scanStartMenu,
      ];
      for (final scan in scans) {
        if (!mounted) {
          return;
        }
        try {
          await scan();
        } catch (_) {
          // One store failing must not abort the rest of the batch.
        }
      }
    } finally {
      _library.endScanBatch();
      trace.phase('scans');
      await holdBusy;
      trace.end(added: _library.apps.length);
      // Runs once the store is active again (scan done, library non-empty).
      _library.recents.requestPrune();
      _library.collections.requestPrune();
      if (mounted) {
        setState(() => _rescanAllBusy = false);
        _refreshAchievementsAfterScan();
      }
    }
  }

  void _onLibrary() {
    if (mounted) {
      setState(() {});
      _syncAchievementsPeers();
      _syncAchievementNotifyPeer();
      _healJumpBack();
      _syncNativeFocusedLaunch();
      final search = _search;
      if (search != null && !identical(_searchIndexedState, _library.state)) {
        _searchIndexedState = _library.state;
        search.reindex();
      }
    }
  }

  void _openMedia(AppRecord app) {
    if (_media != null || _anyScanBusy || _gameSettings != null) return;
    final root = _library.art.customRoot;
    if (root == null) return;
    late final MediaSession session;
    session = MediaSession(
      gameId: app.id,
      title: app.displayName,
      root: root,
      offThread: HomeScreen.mediaRunner,
      onlineService: HomeScreen.coverService?.call(),
      folders: HomeScreen.mediaFolders,
      onChanged: () async {
        for (final slot in ArtSlot.values) {
          ArtFileImage.changed(
            '${session.directory}${Platform.pathSeparator}${slot.name}.png',
          );
        }
        _library.art.invalidate(app.id);
        _library.artFor(app);
      },
    );
    session.addListener(_onMedia);
    setState(() {
      _markMenuClosed();
      _manageMediaOpen = true;
      _media = session;
    });
    session.initialize();
    _syncNativeFocusedLaunch();
    _syncMediaPeers();
    _syncAchievementsPeers();
  }

  void _onMedia() {
    if (mounted) {
      setState(() {});
      _syncMediaPeers();
      _syncAchievementsPeers();
    }
  }

  void _closeMedia() {
    final session = _media;
    if (session != null && !session.back()) return;
    session?.removeListener(_onMedia);
    session?.dispose();
    setState(() {
      _media = null;
      _manageMediaOpen = false;
    });
    _syncNativeFocusedLaunch();
    _syncMediaPeers();
    _syncAchievementsPeers();
  }

  void _mediaPeerFromNative(String action) {
    if (!mounted || _anyScanBusy) return;
    if (action == 'open') {
      final app = _detailGameId == null
          ? _focusedRecord
          : _library.byId(_detailGameId!);
      if (app != null && (_detailGameId != null || !_overlayOpen)) {
        _openMedia(app);
      }
      return;
    }
    final media = _media;
    if (media == null || media.online || _failure != null || _settingsOpen) return;
    final parts = action.split('-');
    if (parts.length != 2) return;
    final slot = ArtSlot.values.where((s) => s.name == parts[1]).firstOrNull;
    if (slot == null) return;
    if (parts[0] == 'choose') media.choose(slot);
    if (parts[0] == 'reset') media.reset(slot);
  }

  String _sentMediaPeers = '';
  void _syncMediaPeers() {
    final media = _media;
    final app = media == null ? null : _library.byId(media.gameId);
    final art = app == null ? null : _library.artFor(app);
    final source = media == null ? null : art?.sourceFor(media.slot);
    final status = media == null
        ? ''
        : 'game=${media.gameId} slot=${media.slot.name} '
              'source=${source == ArtSource.custom ? 'override' : source?.name ?? 'pending'} '
              'ui=${media.online ? 'online' : media.browser ? 'browser' : 'panel'} busy=${media.busy} typing=${media.enteringKey} path=${media.path} '
              'focus=${media.selected?.name ?? 'none'} message=${media.message}';
    HomeScreen.mediaPeerStatus = status;
    final canOpen =
        media == null &&
        !_anyScanBusy &&
        _library.art.customRoot != null &&
        ((_detailGameId != null && !_collectionOverlayOpen) ||
            (!_overlayOpen && _focusedRecord != null));
    final signature = '$canOpen|$status';
    if (_sentMediaPeers == signature) return;
    _sentMediaPeers = signature;
    unawaited(
      WindowsNativeBridge.setMediaPeers(
        openVisible: canOpen,
        status: status,
        typing: media?.enteringKey ?? false,
        online: media?.online ?? false,
      ),
    );
  }

  /// M80: a recent search was recorded, removed or cleared.
  void _onSearchHistory() {
    if (!mounted) {
      return;
    }
    setState(() {});
    _search?.setRecent(_library.searchHistory.entries);
  }

  void _onRecents() {
    if (mounted) {
      setState(() {});
      _healJumpBack();
      _syncRecentsPeers();
      _syncJumpBackPeers();
    }
  }

  /// M98: the downloader's counters changed (Settings summary, peers).
  void _onAutoArt() {
    if (mounted) {
      setState(() {});
      _syncAutoArtPeers();
    }
  }

  String _sentAutoArtPeers = '';

  /// M98 peers: `autoart-state` always, and the two Settings rows while
  /// Settings is open. Counts and fixed words only (never a URL or key).
  void _syncAutoArtPeers() {
    final auto = _library.autoArt;
    final enabled = _library.state.autoArtwork;
    final status = autoArtStatus(
      enabled: enabled,
      counts: auto.counts,
      last: auto.last,
    );
    final rowVisible = _settingsOpen && _failure == null;
    final names = rowVisible
        ? [
            autoArtToggleName(enabled),
            autoArtRunName(enabled: enabled, running: auto.running),
          ]
        : const ['', ''];
    HomeScreen.autoArtPeerStatus = status;
    HomeScreen.autoArtRowPeerNames = names;
    final signature = '$status|${names.join('|')}';
    if (!Platform.isWindows || signature == _sentAutoArtPeers) {
      return;
    }
    _sentAutoArtPeers = signature;
    unawaited(
      WindowsNativeBridge.setAutoArtPeers(
        rowVisible: rowVisible,
        toggleName: names[0],
        runName: names[1],
        status: status,
      ),
    );
  }

  /// M98 Settings "Automatic artwork" switch (A / Enter / tap) and its
  /// peer. Focus, tab and Settings stay; nothing launches.
  void _setAutoArtwork(bool value) {
    if (value == _library.state.autoArtwork) {
      return;
    }
    _click(UiClick.select);
    ScanTrace.write('autoart_set ${value ? 'on' : 'off'}');
    unawaited(_library.setAutoArtwork(value));
  }

  /// M98 "Download missing artwork now" (ignored while off).
  void _runAutoArt() {
    if (!_library.state.autoArtwork) {
      return;
    }
    _click(UiClick.select);
    _library.autoArt.runNow();
  }

  /// Native Invoke on an Artwork row peer: `toggle` or `run`. Only while
  /// Settings is open.
  void _autoArtPeerFromNative(String row) {
    if (!mounted || !_settingsOpen || _failure != null) {
      return;
    }
    switch (row) {
      case 'toggle':
        _setAutoArtwork(!_library.state.autoArtwork);
      case 'run':
        _runAutoArt();
    }
  }

  void _onArt() {
    if (mounted) {
      setState(() {});
      _syncMediaPeers();
      // Refresh the peer now, not on the next frame: under the Ally's UIA
      // poll flood a frame may not come until input arrives.
      _syncGameArtPeer();
    }
  }

  bool get _anyScanBusy =>
      _rescanAllBusy ||
      _steamScanBusy ||
      _startMenuScanBusy ||
      _romScanBusy ||
      _epicScanBusy ||
      _gogScanBusy ||
      _ubisoftScanBusy ||
      _eaScanBusy ||
      _battlenetScanBusy ||
      _xboxScanBusy;

  bool _scanBusyForPower() => _anyScanBusy;

  /// M74: after a resume put the focus ring back on the last focused tile
  /// (Home page or Library folder page follow it, so it is on screen). A
  /// tile that is gone moves focus to the first one. Overlays and the
  /// Library chips keep their own focus. Returns the `heal=` value.
  String _healFocusAfterResume() {
    if (!mounted) {
      return 'none';
    }
    if (_overlayOpen || _moveMode) {
      return 'overlay';
    }
    if (_tab == HomeTab.home &&
        (_homeEditing || _chromeIndex != null || _editBarIndex != null)) {
      // M79: edit mode and the Home chrome keep their own focus.
      _syncNativeFocusedLaunch();
      return 'ok';
    }
    if (_tab != HomeTab.home && _tab != HomeTab.allApps) {
      return 'none';
    }
    if (_tab == HomeTab.allApps && _chipsFocused) {
      return 'ok';
    }
    // M76 "Jump back in" card: it keeps focus (Ally FAIL @ 8285bcb, the
    // heal re-focused the grid tile behind it, which cleared the card).
    final card = _jumpBackRecord;
    if (card != null) {
      _syncNativeFocusedLaunch();
      _syncJumpBackPeers();
      ScanTrace.write('power_focus_heal result=ok id=${card.id} strip=1');
      return 'ok';
    }
    // A card that left the strip while asleep: back to the grid tile.
    _healJumpBack();

    // M75 Carousel / XMB: keep focus if this layout shows it, else the
    // layout's own fallback (never the Standard grid's ids).
    if (_tab == HomeTab.home && _homeLayout != 'standard') {
      if (!_homeLayoutHasContent) {
        return 'none';
      }
      final before = _focusedId;
      final keep = _homeLayoutFocusValid;
      _healHomeLayoutFocus(prefer: before);
      final result = keep ? 'ok' : 'moved';
      ScanTrace.write('power_focus_heal result=$result id=$_focusedId');
      return result;
    }
    final metrics = HomeDeckMetrics.of(MediaQuery.sizeOf(context));
    final ids = _gridFocusableIds(metrics);
    if (ids.isEmpty) {
      return 'none';
    }
    final current = _focusedId;
    final keep = current != null && ids.contains(current);
    final id = keep ? current : ids.first;
    _focusId(id, click: false);
    final result = keep ? 'ok' : 'moved';
    ScanTrace.write('power_focus_heal result=$result id=$id');
    return result;
  }

  void _onWindowMode() {
    if (!mounted) {
      return;
    }
    setState(() {});
    // Native WM_KEYDOWN F11 toggles chrome in the runner and only notifies
    // Dart — persist window prefs so library.json mirrors chrome state.
    unawaited(_library.setWindowPrefs(_chromeWindowPrefs()));
  }

  /// Current chrome flags plus persisted launch / restore preferences.
  WindowPrefs _chromeWindowPrefs({
    bool? fullscreenOnLaunch,
    bool? restoreOnExit,
    bool? startAtSignIn,
  }) {
    return WindowPrefs(
      fullscreen: _window.isFullscreen,
      borderless: _window.isBorderless,
      fullscreenOnLaunch:
          fullscreenOnLaunch ?? _library.state.window.fullscreenOnLaunch,
      restoreOnExit: restoreOnExit ?? _library.state.window.restoreOnExit,
      startAtSignIn: startAtSignIn ?? _library.state.window.startAtSignIn,
    );
  }

  bool get _overlayOpen =>
      _failure != null ||
      _settingsOpen ||
      _detailsOpen ||
      _detailGameId != null ||
      _gameSettings != null ||
      _addOpen ||
      _menuOpen ||
      _searchOpen ||
      _notificationsOpen ||
      _friendsOpen ||
      _recentsOpen ||
      _widgetsOpen ||
      _appearancePanel != null ||
      _manageMediaOpen ||
      _collectionOverlayOpen ||
      _pendingRemoveId != null;

  /// The Start / `+` menu is the only overlay (its Enter runs the row).
  bool get _onlyTileMenuOpen =>
      _menuOpen &&
      _failure == null &&
      !_settingsOpen &&
      _detailGameId == null &&
      _gameSettings == null &&
      !_addOpen &&
      !_searchOpen &&
      !_collectionOverlayOpen &&
      _pendingRemoveId == null;

  bool get _insideFolder => _tab == HomeTab.allApps && _folderTitle != null;

  /// Root tabs: visible until idle-hidden. Inside folders: `_dockForced` only.
  bool get _dockVisible => _insideFolder ? _dockForced : !_dockIdleHidden;

  void _cancelDockIdleTimer() {
    _dockIdleTimer?.cancel();
    _dockIdleTimer = null;
  }

  void _scheduleDockIdleHide() {
    _cancelDockIdleTimer();
    if (_insideFolder) {
      return;
    }
    final delay = HomeScreen.dockIdleHideDelay;
    if (delay <= Duration.zero) {
      return;
    }
    // Capture epoch so a force-show that races the fire cannot be undone.
    final epoch = _dockShowEpoch;
    _dockIdleTimer = Timer(delay, () {
      if (_dockShowEpoch != epoch) {
        return;
      }
      _hideDockForIdle();
    });
  }

  void _hideDockForIdle() {
    if (!mounted || _insideFolder) {
      return;
    }
    // Keep dock up while a modal is open; retry after it closes via bump.
    if (_overlayOpen) {
      _scheduleDockIdleHide();
      return;
    }
    if (!_dockIdleHidden) {
      setState(() => _dockIdleHidden = true);
      // Publish now, not on the next frame (Ally UIA poll floods).
      _syncDockRevealPeer();
      // Dock unmount can drop primary focus; keep Shortcuts + native unpin
      // targeting the same tile Ally had selected.
      final id = _focusedId;
      if (id != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || _focusedId != id) {
            return;
          }
          _nodeFor(id).requestFocus();
        });
      }
    }
  }

  /// Show the dock (LB/RB / PageUp/PageDown / dock tap / bottom reveal hit).
  void _revealDock({bool forceInsideFolder = false}) {
    _dockShowEpoch++;
    _cancelDockIdleTimer();
    if (_insideFolder || forceInsideFolder) {
      if (!_dockForced || _dockIdleHidden) {
        setState(() {
          _dockForced = true;
          _dockIdleHidden = false;
        });
      }
      // Inside a folder the dock stays until dismissed; no idle re-hide.
      if (_insideFolder) {
        return;
      }
    } else if (_dockIdleHidden) {
      setState(() => _dockIdleHidden = false);
    }
    _scheduleDockIdleHide();
  }

  bool _sentDockRevealPeer = false;

  /// `dock-reveal-hit` native peer: shown exactly while the bottom reveal
  /// strip is the only way back to the dock (dock hidden, no overlay).
  void _syncDockRevealPeer() {
    final visible = !_dockVisible && !_overlayOpen && _failure == null;
    HomeScreen.dockRevealPeerVisible = visible;
    if (!Platform.isWindows || visible == _sentDockRevealPeer) {
      return;
    }
    _sentDockRevealPeer = visible;
    ScanTrace.write('dock_reveal_peer visible=$visible');
    unawaited(WindowsNativeBridge.setDockRevealPeer(visible: visible));
  }

  /// `dock-reveal-hit` peer Invoked: same as tapping the bottom strip.
  /// Reveals the dock only; focus stays on the current tile.
  void _dockRevealPeerFromNative() {
    if (!mounted || _dockVisible || _overlayOpen) {
      return;
    }
    ScanTrace.write('dock_reveal_invoke focus=${_focusedId ?? 'none'}');
    _revealDock(forceInsideFolder: true);
    _syncDockRevealPeer();
  }

  String _sentStartPagePeers = '';

  static String _startPageTabName(HomeTab tab) =>
      tab == HomeTab.allApps ? 'library' : tab.name;

  /// Settings "Start on" peers: `start-page-state` (saved page and the
  /// current tab) always, and the `settings-start-page` button while the
  /// Settings panel is open.
  void _syncStartPagePeers() {
    final page = _library.state.startPage;
    final status = 'start=$page tab=${_startPageTabName(_tab)}';
    final rowVisible = _settingsOpen && _failure == null;
    final rowName = rowVisible ? startPageRowName(page) : '';
    HomeScreen.startPagePeerStatus = status;
    HomeScreen.startPageRowPeerName = rowName;
    final signature = '$status|$rowName';
    if (!Platform.isWindows || signature == _sentStartPagePeers) {
      return;
    }
    _sentStartPagePeers = signature;
    unawaited(
      WindowsNativeBridge.setStartPagePeers(
        rowVisible: rowVisible,
        rowName: rowName,
        status: status,
      ),
    );
  }

  /// Settings "Start on" row (A / Enter / tap) and the `settings-start-page`
  /// peer: save the other start page. The current tab and focus stay.
  void _cycleStartPage() {
    final next = nextStartPage(_library.state.startPage);
    _click(UiClick.select);
    ScanTrace.write('start_page_set page=$next');
    unawaited(_library.setStartPage(next));
  }

  String _sentHomeMusicPeers = '';

  int get _homeTrack =>
      widget.music?.homeTrack ?? _library.state.audio.homeTrack;

  /// M92 Settings "Custom music": the user's audio file, or null.
  String? get _customMusic {
    final music = widget.music;
    if (music != null) {
      return music.customMusic;
    }
    final audio = _library.state.audio;
    return audio.hasCustomMusic ? audio.customMusic : null;
  }

  /// Settings "Home music" peers: `home-music-state` (the saved pick and
  /// the track playing now) always, and the `settings-home-music` button
  /// while the Settings panel is open.
  void _syncHomeMusicPeers() {
    final pick = _homeTrack;
    final custom = _customMusic;
    final status = homeMusicStatus(
      pick: pick,
      now: widget.music?.currentIndex ?? 0,
      hasCustom: custom != null,
      nowCustom: widget.music?.playingCustom ?? false,
    );
    final rowVisible = _settingsOpen && _failure == null;
    final rowName = rowVisible
        ? homeMusicRowName(pick, customPath: custom)
        : '';
    HomeScreen.homeMusicPeerStatus = status;
    HomeScreen.homeMusicRowPeerName = rowName;
    final signature = '$status|$rowName';
    if (!Platform.isWindows || signature == _sentHomeMusicPeers) {
      return;
    }
    _sentHomeMusicPeers = signature;
    unawaited(
      WindowsNativeBridge.setHomeMusicPeers(
        rowVisible: rowVisible,
        rowName: rowName,
        status: status,
      ),
    );
  }

  /// Settings "Home music" row (A / Enter / tap) and the
  /// `settings-home-music` peer: Shuffle → track 1 … 10 → Shuffle. Focus
  /// and the tab stay; nothing launches.
  void _cycleHomeMusic() {
    final next = nextHomeTrack(_homeTrack, hasCustom: _customMusic != null);
    _click(UiClick.select);
    ScanTrace.write('home_music_set pick=$next');
    final music = widget.music;
    if (music != null) {
      unawaited(music.setHomeTrack(next));
    } else {
      unawaited(
        _library.setAudioPrefs(
          _library.state.audio.copyWith(homeTrack: next),
        ),
      );
    }
  }

  void _homeMusicPeerFromNative() {
    if (!mounted ||
        !_settingsOpen ||
        _failure != null ||
        _musicPicker != null) {
      return;
    }
    _cycleHomeMusic();
  }

  // ---- M92 Settings "Custom music" (a user audio file as home music) ----

  MusicPickerSession? _musicPicker;
  String _sentCustomMusicPeers = '';

  /// The browser is on screen (over Settings).
  bool get _musicPickerOpen =>
      _musicPicker != null && _settingsOpen && _failure == null;

  /// Settings "Custom music" peers: `custom-music-state` always, the
  /// `settings-custom-music` button while Settings is open (and the browser
  /// closed), and the browser's select / back buttons while it is open.
  void _syncCustomMusicPeers() {
    if (_musicPicker != null && !_settingsOpen) {
      // Settings closed under the browser (a tap outside, a failure).
      final stale = _musicPicker!;
      _musicPicker = null;
      stale.removeListener(_onMusicPicker);
      stale.dispose();
    }
    final custom = _customMusic;
    final picker = _musicPicker;
    final failed = widget.music?.customFailed ?? false;
    final file = custom == null ? 'none' : customMusicName(custom);
    final status =
        'file=$file failed=$failed '
        '${picker == null ? 'picker=closed' : picker.status}';
    final rowVisible = _settingsOpen && _failure == null && picker == null;
    final rowName = rowVisible ? customMusicRowName(custom) : '';
    final pickerOpen = _musicPickerOpen;
    HomeScreen.customMusicPeerStatus = status;
    HomeScreen.customMusicRowPeerName = rowName;
    final signature = '$status|$rowName|$pickerOpen';
    if (!Platform.isWindows || signature == _sentCustomMusicPeers) {
      return;
    }
    _sentCustomMusicPeers = signature;
    unawaited(
      WindowsNativeBridge.setCustomMusicPeers(
        rowVisible: rowVisible,
        rowName: rowName,
        status: status,
        pickerOpen: pickerOpen,
      ),
    );
  }

  /// Settings "Custom music" row (A / Enter / tap) and the
  /// `settings-custom-music` peer: open the browser over Settings.
  void _openMusicPicker() {
    if (!_settingsOpen || _failure != null || _musicPicker != null) {
      return;
    }
    final session = MusicPickerSession(
      current: _customMusic,
      roots: HomeScreen.musicRoots,
      list: HomeScreen.musicLister,
    );
    session.addListener(_onMusicPicker);
    _click(UiClick.select);
    ScanTrace.write('custom_music_open');
    setState(() => _musicPicker = session);
    session.initialize();
    _syncCustomMusicPeers();
  }

  /// The Settings row's own activation (a tap, or Enter handled by the
  /// focused ListTile before HomeScreen's shortcuts see it). The row keeps
  /// focus while the browser is open, so its Enter is A in the browser.
  void _customMusicRowPressed() {
    if (_musicPickerOpen) {
      _musicPickerActivate();
      return;
    }
    _openMusicPicker();
  }

  void _onMusicPicker() {
    if (mounted) {
      setState(() {});
      _syncCustomMusicPeers();
    }
  }

  /// Bumped when the browser closes: Settings then reveals the focused
  /// (or the Custom music) row in full (Ally #124 C2).
  int _musicPickerCloses = 0;

  void _closeMusicPicker() {
    final session = _musicPicker;
    if (session == null) {
      return;
    }
    _musicPickerCloses += 1;
    session.removeListener(_onMusicPicker);
    session.dispose();
    if (mounted) {
      setState(() => _musicPicker = null);
    }
    _syncCustomMusicPeers();
  }

  void _musicPickerMove(TraversalDirection direction) {
    final moved = _musicPicker?.move(switch (direction) {
      TraversalDirection.up || TraversalDirection.left => -1,
      TraversalDirection.down || TraversalDirection.right => 1,
    });
    if (moved == true) {
      _click(UiClick.move);
    }
  }

  /// A in the browser: open a folder, or use / remove the custom file and
  /// close the browser (Settings stays open on the same row). Never
  /// launches anything.
  void _musicPickerActivate() {
    final session = _musicPicker;
    if (session == null) {
      return;
    }
    final result = session.activate();
    switch (result) {
      case null:
        if (!session.busy) {
          return;
        }
        _click(UiClick.select);
      case MusicPicked(:final path):
        _click(UiClick.select);
        ScanTrace.write('custom_music_set');
        final music = widget.music;
        if (music != null) {
          unawaited(music.setCustomMusic(path));
        } else {
          unawaited(
            _library.setAudioPrefs(
              _library.state.audio.copyWith(
                customMusic: path,
                homeTrack: kHomeMusicCustom,
              ),
            ),
          );
        }
        _closeMusicPicker();
      case MusicRemoved():
        _click(UiClick.select);
        ScanTrace.write('custom_music_cleared');
        final music = widget.music;
        if (music != null) {
          unawaited(music.clearCustomMusic());
        } else {
          unawaited(
            _library.setAudioPrefs(
              _library.state.audio.copyWith(clearCustomMusic: true),
            ),
          );
        }
        _closeMusicPicker();
    }
  }

  /// B in the browser: up one folder; from the starting places, close it.
  void _musicPickerBack() {
    final session = _musicPicker;
    if (session == null) {
      return;
    }
    _click(UiClick.back);
    if (session.back()) {
      _closeMusicPicker();
    }
  }

  /// `settings-custom-music` (open), `custom-music-select` (A) and
  /// `custom-music-back` (B) peers.
  void _customMusicPeerFromNative(String action) {
    if (!mounted || !_settingsOpen || _failure != null) {
      return;
    }
    switch (action) {
      case 'open':
        _openMusicPicker();
      case 'select':
        if (_musicPicker != null) _musicPickerActivate();
      case 'back':
        if (_musicPicker != null) _musicPickerBack();
    }
  }

  void _startPagePeerFromNative() {
    if (!mounted || !_settingsOpen || _failure != null) {
      return;
    }
    _cycleStartPage();
  }

  String _sentFaceButtonsPeers = '';

  /// M91 "Swap A/B and X/Y" peers: `face-buttons-state` (which physical
  /// button selects / goes back / searches) always, and the
  /// `settings-swap-buttons` button while the Settings panel is open.
  void _syncFaceButtonsPeers() {
    final swapped = _library.state.swapFaceButtons;
    final status = faceButtonsStatus(swapped);
    final rowVisible = _settingsOpen && _failure == null;
    final rowName = rowVisible ? faceButtonsRowName(swapped) : '';
    HomeScreen.faceButtonsPeerStatus = status;
    HomeScreen.faceButtonsRowPeerName = rowName;
    final signature = '$status|$rowName';
    if (!Platform.isWindows || signature == _sentFaceButtonsPeers) {
      return;
    }
    _sentFaceButtonsPeers = signature;
    unawaited(
      WindowsNativeBridge.setSwapButtonsPeers(
        rowVisible: rowVisible,
        rowName: rowName,
        status: status,
      ),
    );
  }

  /// M91 Settings "Swap A/B and X/Y" row (A / Enter / tap) and the
  /// `settings-swap-buttons` peer. The next controller press already uses
  /// the new layout; focus, tab and Settings stay, nothing launches.
  void _setSwapFaceButtons(bool value) {
    if (value == _library.state.swapFaceButtons) {
      return;
    }
    _click(UiClick.select);
    ScanTrace.write('face_buttons_set swap=${value ? 'on' : 'off'}');
    unawaited(_library.setSwapFaceButtons(value));
  }

  String _sentMotionPeers = '';

  /// M95: page transitions played since start and the last one
  /// (`motion-state` `played=` / `last=`).
  int _motionPlayed = 0;
  String _motionLast = 'none';

  /// M95 Settings "Motion" peers: `motion-state` (the three values and the
  /// last page transition) always, and the three row buttons while the
  /// Settings panel is open.
  void _syncMotionPeers() {
    final state = _library.state;
    final status = motionStatus(
      pageTransition: state.pageTransition,
      animateHeroes: state.animateHeroes,
      artSettle: state.artSettle,
      last: _motionLast,
      played: _motionPlayed,
    );
    final rowVisible = _settingsOpen && _failure == null;
    final names = rowVisible
        ? [
            pageTransitionRowName(state.pageTransition),
            animateHeroesRowName(state.animateHeroes),
            artSettleRowName(state.artSettle),
          ]
        : const ['', '', ''];
    HomeScreen.motionPeerStatus = status;
    HomeScreen.motionRowPeerNames = names;
    final signature = '$status|${names.join('|')}';
    if (!Platform.isWindows || signature == _sentMotionPeers) {
      return;
    }
    _sentMotionPeers = signature;
    unawaited(
      WindowsNativeBridge.setMotionPeers(
        rowVisible: rowVisible,
        transitionName: names[0],
        heroesName: names[1],
        settleName: names[2],
        status: status,
      ),
    );
  }

  /// A page transition started (after its first frame).
  void _pageMotionPlayed(String where, String style) {
    if (!mounted) {
      return;
    }
    ScanTrace.write('page_motion_played $where style=$style');
    setState(() {
      _motionPlayed++;
      _motionLast = '$where style=$style';
    });
  }

  /// M95 Settings "Page transition" row (A / Enter / tap cycles Off →
  /// Slide → Pop) and its peer. Focus, tab and Settings stay; nothing
  /// launches; the next page turn uses the new value.
  void _setPageTransition(String value) {
    final next = normalizePageTransition(value);
    if (next == _library.state.pageTransition) {
      return;
    }
    _click(UiClick.select);
    ScanTrace.write('motion_set transition=$next');
    unawaited(_library.setPageTransition(next));
  }

  /// M95 Settings "Animate heroes" row and its peer.
  void _setAnimateHeroes(bool value) {
    if (value == _library.state.animateHeroes) {
      return;
    }
    _click(UiClick.select);
    ScanTrace.write('motion_set heroes=${value ? 'on' : 'off'}');
    unawaited(_library.setAnimateHeroes(value));
  }

  /// M95 Settings "Art settle" row (Standard → Calm → Slow) and its peer.
  void _setArtSettle(String value) {
    final next = normalizeArtSettle(value);
    if (next == _library.state.artSettle) {
      return;
    }
    _click(UiClick.select);
    ScanTrace.write('motion_set settle=$next');
    unawaited(_library.setArtSettle(next));
  }

  /// Native Invoke on a Motion row peer: `transition`, `heroes` or
  /// `settle`. Only while Settings is open.
  void _motionPeerFromNative(String row) {
    if (!mounted || !_settingsOpen || _failure != null) {
      return;
    }
    final state = _library.state;
    switch (row) {
      case 'transition':
        _setPageTransition(nextPageTransition(state.pageTransition));
      case 'heroes':
        _setAnimateHeroes(!state.animateHeroes);
      case 'settle':
        _setArtSettle(nextArtSettle(state.artSettle));
    }
  }

  String _sentDisplayPeers = '';

  /// M96 Settings "Display" peers: `display-state` (both values) always,
  /// and the two row buttons while the Settings panel is open.
  void _syncDisplayPeers() {
    final state = _library.state;
    final status = displayStatus(
      buttonHints: state.showButtonHints,
      systemStatus: state.showSystemStatus,
    );
    final rowVisible = _settingsOpen && _failure == null;
    final names = rowVisible
        ? [
            buttonHintsRowName(state.showButtonHints),
            systemStatusRowName(state.showSystemStatus),
          ]
        : const ['', ''];
    HomeScreen.displayPeerStatus = status;
    HomeScreen.displayRowPeerNames = names;
    _scheduleDisplayGeometry();
    final geometry = HomeScreen.displayGeometryStatus;
    final signature = '$status|${names.join('|')}|$geometry';
    if (!Platform.isWindows || signature == _sentDisplayPeers) {
      return;
    }
    _sentDisplayPeers = signature;
    unawaited(
      WindowsNativeBridge.setDisplayPeers(
        rowVisible: rowVisible,
        hintsName: names[0],
        statusName: names[1],
        status: status,
        geometry: geometry,
      ),
    );
  }

  Timer? _displayGeometryTimer;

  /// M96 `display-geometry`: measure the chrome rectangles once the frame
  /// after a build has been laid out (at most every 250 ms), so harnesses
  /// can gate "hiding moves nothing" by numbers (Flutter's own semantics
  /// rectangles are not always exposed through UIA).
  void _scheduleDisplayGeometry() {
    if (_displayGeometryTimer?.isActive ?? false) {
      return;
    }
    _displayGeometryTimer = Timer(
      const Duration(milliseconds: 250),
      _measureDisplayGeometry,
    );
  }

  void _measureDisplayGeometry() {
    if (!mounted) {
      return;
    }
    final wanted = {
      for (final e in kDisplayGeometryKeys.entries) e.value: e.key,
    };
    final rects = <String, Rect>{};
    void visit(Element element) {
      final key = element.widget.key;
      if (key is ValueKey<String>) {
        final name = wanted[key.value];
        if (name != null && !rects.containsKey(name)) {
          final box = element.renderObject;
          if (box is RenderBox && box.attached && box.hasSize) {
            rects[name] = box.localToGlobal(Offset.zero) & box.size;
          }
        }
      }
      element.visitChildElements(visit);
    }

    context.visitChildElements(visit);
    final geometry = displayGeometry(rects);
    if (geometry == HomeScreen.displayGeometryStatus) {
      return;
    }
    HomeScreen.displayGeometryStatus = geometry;
    _syncDisplayPeers();
  }

  /// M96 Settings "Button hints" row (A / Enter / tap) and its peer. Focus,
  /// tab and Settings stay; nothing launches.
  void _setShowButtonHints(bool value) {
    if (value == _library.state.showButtonHints) {
      return;
    }
    _click(UiClick.select);
    ScanTrace.write('display_set hints=${value ? 'on' : 'off'}');
    unawaited(_library.setShowButtonHints(value));
  }

  /// M96 Settings "System status" row and its peer.
  void _setShowSystemStatus(bool value) {
    if (value == _library.state.showSystemStatus) {
      return;
    }
    _click(UiClick.select);
    ScanTrace.write('display_set status=${value ? 'on' : 'off'}');
    unawaited(_library.setShowSystemStatus(value));
  }

  /// Native Invoke on a Display row peer: `hints` or `status`. Only while
  /// Settings is open.
  void _displayPeerFromNative(String row) {
    if (!mounted || !_settingsOpen || _failure != null) {
      return;
    }
    final state = _library.state;
    switch (row) {
      case 'hints':
        _setShowButtonHints(!state.showButtonHints);
      case 'status':
        _setShowSystemStatus(!state.showSystemStatus);
    }
  }

  String _sentRightStickPeers = '';

  /// M93: the last right-stick page turn (`right-stick-state` `last=`).
  String _rightStickLast = 'none';

  /// M93 "Right stick pages" peers: `right-stick-state` (the setting and
  /// the last page turn) always, and the `settings-right-stick` button
  /// while the Settings panel is open.
  void _syncRightStickPeers() {
    final on = _library.state.rightStickPaging;
    final status = rightStickStatus(on, last: _rightStickLast);
    final rowVisible = _settingsOpen && _failure == null;
    final rowName = rowVisible ? rightStickRowName(on) : '';
    HomeScreen.rightStickPeerStatus = status;
    HomeScreen.rightStickRowPeerName = rowName;
    final signature = '$status|$rowName';
    if (!Platform.isWindows || signature == _sentRightStickPeers) {
      return;
    }
    _sentRightStickPeers = signature;
    unawaited(
      WindowsNativeBridge.setRightStickPeers(
        rowVisible: rowVisible,
        rowName: rowName,
        status: status,
      ),
    );
  }

  /// M93 Settings "Right stick pages" row (A / Enter / tap) and the
  /// `settings-right-stick` peer. Focus, tab and Settings stay, nothing
  /// launches; the next stick push already follows the new value.
  void _setRightStickPaging(bool value) {
    if (value == _library.state.rightStickPaging) {
      return;
    }
    _click(UiClick.select);
    ScanTrace.write('right_stick_set paging=${value ? 'on' : 'off'}');
    unawaited(_library.setRightStickPaging(value));
  }

  void _rightStickPeerFromNative() {
    if (!mounted || !_settingsOpen || _failure != null) {
      return;
    }
    _setRightStickPaging(!_library.state.rightStickPaging);
  }

  /// M93 right stick (iiSU Input "right stick: Scroll"): turn a page where
  /// HomeDeck pages — the Library root / folder grid, Standard Home and
  /// the Carousel row. Down / Right is the next page, Up / Left the
  /// previous; row and column stay. Never launches, never changes tab and
  /// does nothing at either end, in an overlay, in edit / move / reorder
  /// modes, on XMB or with focus above the grid (chrome, Jump back in).
  void _rightStickPage(GamepadButton button) {
    final delta = rightStickPageDelta(button);
    if (delta == 0) {
      return;
    }
    _bumpDockActivity();
    if (_overlayOpen ||
        _moveMode ||
        _collectionReorder != null ||
        _homeEditing) {
      return;
    }
    final metrics = HomeDeckMetrics.of(MediaQuery.sizeOf(context));
    String? last;
    if (_tab == HomeTab.allApps) {
      if (_pageLibraryGrid(delta)) {
        final ids = _gridFocusableIds(metrics);
        final pager = _libraryPager(metrics, ids.length)!;
        final page = pager.pageOf(ids.indexOf(_focusedId ?? ''));
        last =
            '${_insideFolder ? 'library-folder' : 'library-root'} '
            'page=${page + 1}/${pager.pageCount}';
      }
    } else if (_tab == HomeTab.home &&
        _chromeIndex == null &&
        _jumpBackRecord == null) {
      if (_homeLayout == 'standard') {
        if (_pageHomeStandard(delta, metrics)) {
          last = 'home page=${_page + 1}/${_pageCount(metrics)}';
        }
      } else if (_homeLayout == 'carousel' && _carouselPage(delta)) {
        final apps = _homePins;
        final index = apps.indexWhere((app) => app.id == _focusedId);
        last = 'carousel tile=${index + 1}/${apps.length}';
      }
    }
    if (last == null) {
      return;
    }
    ScanTrace.write('right_stick_page delta=$delta $last focus=$_focusedId');
    setState(() => _rightStickLast = last!);
  }

  /// M93: Standard Home one page back / forward, keeping the row and
  /// column (Now playing counts as row 0, column 0). False at either end.
  bool _pageHomeStandard(int delta, HomeDeckMetrics metrics) {
    final pages = _pageCount(metrics);
    final page = _page.clamp(0, pages - 1);
    final target = page + delta;
    if (target < 0 || target >= pages) {
      return false;
    }
    final ids = _pageFocusIds(page, metrics);
    final targetIds = _pageFocusIds(target, metrics);
    if (targetIds.isEmpty) {
      return false;
    }
    var index = ids.indexOf(_focusedId ?? '');
    if (index < 0) {
      index = 0;
    }
    // Page 0 starts with the Now playing card before its pin grid.
    final local = page == 0 ? (index == 0 ? 0 : index - 1) : index;
    final cols = HomePager.columns(page, metrics);
    final row = (local ~/ cols).clamp(0, metrics.rows - 1);
    final col = local % cols;
    final targetCols = HomePager.columns(target, metrics);
    var next =
        (target == 0 ? 1 : 0) +
        row * targetCols +
        col.clamp(0, targetCols - 1);
    if (next >= targetIds.length) {
      next = targetIds.length - 1;
    }
    _click(UiClick.page);
    setState(() => _page = target);
    _focusId(targetIds[next], click: false);
    return true;
  }

  void _swapButtonsPeerFromNative() {
    if (!mounted || !_settingsOpen || _failure != null) {
      return;
    }
    _setSwapFaceButtons(!_library.state.swapFaceButtons);
  }

  /// Reset the idle timer while the dock is already visible; do not unhide.
  void _bumpDockActivity() {
    if (!_dockVisible) {
      return;
    }
    _scheduleDockIdleHide();
  }

  void _click(UiClick kind) {
    _clicks.enabled = _library.state.audio.uiClicksEnabled;
    unawaited(_clicks.play(kind));
  }

  Map<ShortcutActivator, Intent> get _shortcuts => {
    const SingleActivator(LogicalKeyboardKey.enter):
        const LaunchFocusedIntent(),
    const SingleActivator(LogicalKeyboardKey.numpadEnter):
        const LaunchFocusedIntent(),
    const SingleActivator(LogicalKeyboardKey.gameButtonA):
        const LaunchFocusedIntent(),
    const SingleActivator(LogicalKeyboardKey.escape):
        const DismissOverlayIntent(),
    const SingleActivator(LogicalKeyboardKey.gameButtonB):
        const DismissOverlayIntent(),
    const SingleActivator(LogicalKeyboardKey.f11):
        const ToggleFullscreenIntent(),
    const SingleActivator(LogicalKeyboardKey.keyM):
        const ToggleMoveModeIntent(),
    const SingleActivator(LogicalKeyboardKey.keyA): const AddAppIntent(),
    const SingleActivator(LogicalKeyboardKey.keyS):
        const ScanSteamLibraryIntent(),
    const SingleActivator(LogicalKeyboardKey.keyP): const ScanStartMenuIntent(),
    const SingleActivator(LogicalKeyboardKey.keyR): const ScanRomFolderIntent(),
    const SingleActivator(LogicalKeyboardKey.keyE):
        const ScanEpicLibraryIntent(),
    const SingleActivator(LogicalKeyboardKey.keyG):
        const ScanGogLibraryIntent(),
    const SingleActivator(LogicalKeyboardKey.keyU):
        const ScanUbisoftLibraryIntent(),
    const SingleActivator(LogicalKeyboardKey.keyO): const ScanEaLibraryIntent(),
    const SingleActivator(LogicalKeyboardKey.keyN):
        const ScanBattlenetLibraryIntent(),
    const SingleActivator(LogicalKeyboardKey.keyW):
        const ScanXboxLibraryIntent(),
    const SingleActivator(LogicalKeyboardKey.keyH):
        const PinFocusedToHomeIntent(),
    const SingleActivator(LogicalKeyboardKey.comma, control: true):
        const OpenSettingsIntent(),
    const SingleActivator(LogicalKeyboardKey.equal): const OpenMenuIntent(),
    const SingleActivator(LogicalKeyboardKey.add): const OpenMenuIntent(),
    const SingleActivator(LogicalKeyboardKey.minus): const OpenDetailsIntent(),
    const SingleActivator(LogicalKeyboardKey.gameButtonStart):
        const OpenMenuIntent(),
    const SingleActivator(LogicalKeyboardKey.gameButtonSelect):
        const OpenDetailsIntent(),
    // keyF opens Friends (Ally bare F / ProfileCluster). ToggleFavoriteIntent
    // stays Actions-only — no Shortcuts activator (F was previously favorite).
    const SingleActivator(LogicalKeyboardKey.keyF): const OpenFriendsIntent(),
    // keyD opens Recents / app drawer (Ally bare D). B stays Back only.
    const SingleActivator(LogicalKeyboardKey.keyD): const OpenRecentsIntent(),
    // keyC jumps to Achievements dock tab (Ally bare C / cup).
    const SingleActivator(LogicalKeyboardKey.keyC):
        const GotoAchievementsIntent(),
    const SingleActivator(LogicalKeyboardKey.bracketLeft):
        const PrevTabIntent(),
    const SingleActivator(LogicalKeyboardKey.bracketRight):
        const NextTabIntent(),
    const SingleActivator(LogicalKeyboardKey.gameButtonLeft1):
        const PrevTabIntent(),
    const SingleActivator(LogicalKeyboardKey.gameButtonRight1):
        const NextTabIntent(),
    // PageUp/PageDown/Delete/Backspace: handled in `_onHardwareKey` so they
    // still work after idle-hide drops Shortcuts focus (Ally SendKeys). Kept
    // out of Shortcuts to avoid double-invoke with the hardware handler.
    const SingleActivator(LogicalKeyboardKey.keyX):
        const ToggleLibraryGroupIntent(),
    const SingleActivator(LogicalKeyboardKey.gameButtonX):
        const ToggleLibraryGroupIntent(),
    const SingleActivator(LogicalKeyboardKey.keyY): const OpenSearchIntent(),
    const SingleActivator(LogicalKeyboardKey.gameButtonY):
        const OpenSearchIntent(),
    const SingleActivator(LogicalKeyboardKey.keyT):
        const OpenNotificationsIntent(),
    // Arrows: handled in `_onHardwareKey` (not Shortcuts) so Ally SendKeys /
    // VK_* still nudge after idle-hide drops Shortcuts focus, and so move
    // mode cannot double-invoke via HardwareKeyboard + Shortcuts.
  };

  /// While Search is open letters, digits and Backspace type through
  /// `_onHardwareKey`, so bare-letter shortcuts (X groups, M move mode, …)
  /// must not also fire.
  Map<ShortcutActivator, Intent> get _searchShortcuts => {
    const SingleActivator(LogicalKeyboardKey.enter):
        const LaunchFocusedIntent(),
    const SingleActivator(LogicalKeyboardKey.numpadEnter):
        const LaunchFocusedIntent(),
    const SingleActivator(LogicalKeyboardKey.gameButtonA):
        const LaunchFocusedIntent(),
    const SingleActivator(LogicalKeyboardKey.escape):
        const DismissOverlayIntent(),
    const SingleActivator(LogicalKeyboardKey.gameButtonB):
        const DismissOverlayIntent(),
    const SingleActivator(LogicalKeyboardKey.f11):
        const ToggleFullscreenIntent(),
    const SingleActivator(LogicalKeyboardKey.minus): const OpenDetailsIntent(),
    const SingleActivator(LogicalKeyboardKey.gameButtonSelect):
        const OpenDetailsIntent(),
    const SingleActivator(LogicalKeyboardKey.gameButtonX):
        const ToggleLibraryGroupIntent(),
    const SingleActivator(LogicalKeyboardKey.gameButtonY):
        const OpenSearchIntent(),
    const SingleActivator(LogicalKeyboardKey.gameButtonLeft1):
        const PrevTabIntent(),
    const SingleActivator(LogicalKeyboardKey.gameButtonRight1):
        const NextTabIntent(),
  };

  Map<Type, Action<Intent>> _actions(HomeDeckMetrics metrics) {
    return {
      LaunchFocusedIntent: CallbackAction<LaunchFocusedIntent>(
        onInvoke: (_) {
          if (_isSecondConfirmOfPress(fromNative: false)) {
            return null;
          }
          _handleConfirm();
          return null;
        },
      ),
      ConfirmIntent: CallbackAction<ConfirmIntent>(
        onInvoke: (_) {
          _handleConfirm();
          return null;
        },
      ),
      RemoveFocusedIntent: CallbackAction<RemoveFocusedIntent>(
        onInvoke: (_) {
          _requestRemove();
          return null;
        },
      ),
      AddAppIntent: CallbackAction<AddAppIntent>(
        onInvoke: (_) {
          _addApp();
          return null;
        },
      ),
      ScanSteamLibraryIntent: CallbackAction<ScanSteamLibraryIntent>(
        onInvoke: (_) {
          unawaited(_scanSteamLibrary());
          return null;
        },
      ),
      ScanStartMenuIntent: CallbackAction<ScanStartMenuIntent>(
        onInvoke: (_) {
          unawaited(_scanStartMenu());
          return null;
        },
      ),
      ScanRomFolderIntent: CallbackAction<ScanRomFolderIntent>(
        onInvoke: (_) {
          unawaited(_scanRomFolder());
          return null;
        },
      ),
      ScanEpicLibraryIntent: CallbackAction<ScanEpicLibraryIntent>(
        onInvoke: (_) {
          unawaited(_scanEpicLibrary());
          return null;
        },
      ),
      ScanGogLibraryIntent: CallbackAction<ScanGogLibraryIntent>(
        onInvoke: (_) {
          unawaited(_scanGogLibrary());
          return null;
        },
      ),
      ScanUbisoftLibraryIntent: CallbackAction<ScanUbisoftLibraryIntent>(
        onInvoke: (_) {
          unawaited(_scanUbisoftLibrary());
          return null;
        },
      ),
      ScanEaLibraryIntent: CallbackAction<ScanEaLibraryIntent>(
        onInvoke: (_) {
          unawaited(_scanEaLibrary());
          return null;
        },
      ),
      ScanBattlenetLibraryIntent: CallbackAction<ScanBattlenetLibraryIntent>(
        onInvoke: (_) {
          unawaited(_scanBattlenetLibrary());
          return null;
        },
      ),
      ScanXboxLibraryIntent: CallbackAction<ScanXboxLibraryIntent>(
        onInvoke: (_) {
          unawaited(_scanXboxLibrary());
          return null;
        },
      ),
      PinFocusedToHomeIntent: CallbackAction<PinFocusedToHomeIntent>(
        onInvoke: (_) {
          unawaited(_pinFocusedToHome());
          return null;
        },
      ),
      ToggleMoveModeIntent: CallbackAction<ToggleMoveModeIntent>(
        onInvoke: (_) {
          if (_tab == HomeTab.home && _homeLayout == 'standard') {
            // M79: M toggles edit mode with the focused tile picked up.
            if (_homeEditing) {
              _exitHomeEdit();
            } else {
              _enterHomeEdit(pick: true, fromMove: true);
            }
          }
          return null;
        },
      ),
      ToggleFullscreenIntent: CallbackAction<ToggleFullscreenIntent>(
        onInvoke: (_) {
          _toggleFullscreen();
          return null;
        },
      ),
      ToggleBorderlessIntent: CallbackAction<ToggleBorderlessIntent>(
        onInvoke: (_) {
          _toggleBorderless();
          return null;
        },
      ),
      OpenSettingsIntent: CallbackAction<OpenSettingsIntent>(
        onInvoke: (_) {
          setState(() => _settingsOpen = true);
          return null;
        },
      ),
      OpenMenuIntent: CallbackAction<OpenMenuIntent>(
        onInvoke: (_) {
          unawaited(_openMenu());
          return null;
        },
      ),
      ToggleLibraryGroupIntent: CallbackAction<ToggleLibraryGroupIntent>(
        onInvoke: (_) {
          _toggleLibraryGroup();
          return null;
        },
      ),
      OpenDetailsIntent: CallbackAction<OpenDetailsIntent>(
        onInvoke: (_) {
          _openDetails();
          return null;
        },
      ),
      NextTabIntent: CallbackAction<NextTabIntent>(
        onInvoke: (_) {
          _shiftTab(1);
          return null;
        },
      ),
      PrevTabIntent: CallbackAction<PrevTabIntent>(
        onInvoke: (_) {
          _shiftTab(-1);
          return null;
        },
      ),
      OpenSearchIntent: CallbackAction<OpenSearchIntent>(
        onInvoke: (_) {
          _openSearch();
          return null;
        },
      ),
      OpenNotificationsIntent: CallbackAction<OpenNotificationsIntent>(
        onInvoke: (_) {
          _openNotifications();
          return null;
        },
      ),
      OpenFriendsIntent: CallbackAction<OpenFriendsIntent>(
        onInvoke: (_) {
          _openFriends();
          return null;
        },
      ),
      OpenRecentsIntent: CallbackAction<OpenRecentsIntent>(
        onInvoke: (_) {
          _openRecents();
          return null;
        },
      ),
      GotoAchievementsIntent: CallbackAction<GotoAchievementsIntent>(
        onInvoke: (_) {
          _gotoAchievements();
          return null;
        },
      ),
      DismissOverlayIntent: CallbackAction<DismissOverlayIntent>(
        onInvoke: (_) {
          _dismiss();
          return null;
        },
      ),
      ToggleFavoriteIntent: CallbackAction<ToggleFavoriteIntent>(
        onInvoke: (_) {
          final id = _focusedId;
          if (id != null &&
              id != addTileId &&
              !isEmptySlotId(id) &&
              !isNowPlayingId(id) &&
              !isFolderFocusId(id)) {
            _library.toggleFavorite(id);
          }
          return null;
        },
      ),
      // Arrows are owned by `_onHardwareKey` only. Ignoring WidgetsApp's
      // default DirectionalFocusIntent prevents double-nudge when both the
      // hardware handler and default Shortcuts see the same VK_RIGHT.
      DirectionalFocusIntent: CallbackAction<DirectionalFocusIntent>(
        onInvoke: (_) => null,
      ),
    };
  }

  bool _onHardwareKey(KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return false;
    }
    if (_gamepad.isConnected && _isGamepadKey(event.logicalKey)) {
      return true;
    }
    if (_media?.enteringKey == true) {
      if (event.logicalKey == LogicalKeyboardKey.backspace) {
        _media!.typeKey('Delete');
        return true;
      }
      final character = event.character;
      if (character != null &&
          !HardwareKeyboard.instance.isControlPressed &&
          !HardwareKeyboard.instance.isAltPressed &&
          !HardwareKeyboard.instance.isMetaPressed &&
          RegExp(r'^[a-fA-F0-9]$').hasMatch(character)) {
        _media!.typeKey(character);
        return true;
      }
    }
    if (_retroSheetOpen && _onRetroSheetKey(event)) {
      return true;
    }
    if (_naming != null && _failure == null && _onNamingKey(event)) {
      return true;
    }
    if (_gameSettings?.entry != null &&
        _failure == null &&
        _onGameSettingsKey(event)) {
      return true;
    }
    if (_searchTakesInput && _onSearchKey(event)) {
      return true;
    }
    // Ally Phase2 sends Enter/F11 to the focused HWND. When Shortcuts do not
    // see a focused FocusNode after sheet teardown, still launch or toggle
    // chrome. Remove confirmation also needs this fallback when opening it
    // by pointer leaves no FocusNode under Shortcuts.
    final key = event.logicalKey;
    // The tile menu too (Ally FAIL @ 8285bcb): with no focused FocusNode
    // under the Shortcuts, Enter on its D-pad row went nowhere.
    if ((!_overlayOpen || _onlyTileMenuOpen || _pendingRemoveId != null) &&
        (key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.numpadEnter)) {
      _handleConfirm();
      return true;
    }
    if (key == LogicalKeyboardKey.f11) {
      unawaited(_toggleFullscreen());
      return true;
    }
    // Idle-hide unmounts the dock and can drop Shortcuts focus; PageDown /
    // PageUp / Delete must still force-show / unpin (same as LB/RB gamepad).
    if (!_overlayOpen && key == LogicalKeyboardKey.pageDown) {
      _shiftTab(1);
      return true;
    }
    if (!_overlayOpen && key == LogicalKeyboardKey.pageUp) {
      _shiftTab(-1);
      return true;
    }
    if (!_overlayOpen &&
        (key == LogicalKeyboardKey.delete ||
            key == LogicalKeyboardKey.backspace)) {
      _requestRemove();
      return true;
    }
    // Arrows via HardwareKeyboard (same Ally-safe path as PageUp/Delete):
    // idle-hide can drop Shortcuts focus; move mode must not rely on
    // gamepad-only D-pad. Kept out of Shortcuts to avoid double-invoke.
    if ((!_overlayOpen ||
            _menuOpen ||
            _collectionOverlayOpen ||
            _recentsOpen ||
            _notificationsOpen ||
            _settingsOpen ||
            _detailGameId != null ||
            _gameSettings != null ||
            _searchOpen ||
            _appearancePanel != null) &&
        mounted) {
      final TraversalDirection? direction;
      if (key == LogicalKeyboardKey.arrowLeft) {
        direction = TraversalDirection.left;
      } else if (key == LogicalKeyboardKey.arrowRight) {
        direction = TraversalDirection.right;
      } else if (key == LogicalKeyboardKey.arrowUp) {
        direction = TraversalDirection.up;
      } else if (key == LogicalKeyboardKey.arrowDown) {
        direction = TraversalDirection.down;
      } else {
        direction = null;
      }
      if (direction != null) {
        final metrics = HomeDeckMetrics.of(MediaQuery.sizeOf(context));
        _onDirection(direction, metrics);
        return true;
      }
    }
    return false;
  }

  bool _isGamepadKey(LogicalKeyboardKey key) {
    return key == LogicalKeyboardKey.gameButtonA ||
        key == LogicalKeyboardKey.gameButtonB ||
        key == LogicalKeyboardKey.gameButtonX ||
        key == LogicalKeyboardKey.gameButtonY ||
        key == LogicalKeyboardKey.gameButtonLeft1 ||
        key == LogicalKeyboardKey.gameButtonRight1 ||
        key == LogicalKeyboardKey.gameButtonStart ||
        key == LogicalKeyboardKey.gameButtonSelect;
  }

  void _onGamepad(GamepadButton button) {
    if (!mounted) {
      return;
    }
    final metrics = HomeDeckMetrics.of(MediaQuery.sizeOf(context));
    switch (button) {
      case GamepadButton.a:
        _handleConfirm();
      case GamepadButton.b:
        _dismiss();
      case GamepadButton.lb:
        _shiftTab(-1);
      case GamepadButton.rb:
        _shiftTab(1);
      case GamepadButton.start:
        unawaited(_openMenu());
      case GamepadButton.back:
        _openDetails();
      case GamepadButton.dpadLeft:
        _onDirection(TraversalDirection.left, metrics);
      case GamepadButton.dpadRight:
        _onDirection(TraversalDirection.right, metrics);
      case GamepadButton.dpadUp:
        _onDirection(TraversalDirection.up, metrics);
      case GamepadButton.dpadDown:
        _onDirection(TraversalDirection.down, metrics);
      case GamepadButton.x:
        _toggleLibraryGroup();
      case GamepadButton.y:
        _openSearch(keyboard: true);
      case GamepadButton.lt:
      case GamepadButton.rt:
        break;
      case GamepadButton.rsUp:
      case GamepadButton.rsDown:
      case GamepadButton.rsLeft:
      case GamepadButton.rsRight:
        _rightStickPage(button);
    }
  }

  void _shiftTab(int delta) {
    if (_media != null) {
      _media!.shiftFolder(delta);
      return;
    }
    if (_searchTakesInput) {
      if (_search!.keyboardVisible) {
        // M70: the D-pad is on the keys, so LB / RB move the results.
        _moveSearchResult(delta);
      } else {
        // M87: with the D-pad on the results, LB / RB pick the filter.
        _cycleSearchFilter(delta);
      }
      return;
    }
    if (_overlayOpen) {
      return;
    }
    // M79: in Home edit mode LB / RB move the picked tile (or the view) a
    // page and never change tabs.
    if (_homeEditing && _tab == HomeTab.home) {
      _editShiftPage(delta);
      return;
    }
    // M75 Carousel: LB / RB jump a page of tiles; at the row's end they
    // switch tabs as usual.
    if (_carouselPage(delta)) {
      return;
    }
    // Inside a folder with the dock down: first LB/RB / PageUp/PageDown only
    // force-reveals TabDock (Ally UIA 5 tabs) and stays in the folder. A
    // second press then exits + advances the tab as usual.
    if (_insideFolder && !_dockForced) {
      _revealDock(forceInsideFolder: true);
      return;
    }
    if (_collectionReorder != null) {
      // M86: LB / RB never leave a collection while its games are moved.
      return;
    }
    _collectionHomeReturn = null;
    // Invalidate any pending idle-hide so it cannot race this force-show.
    _dockShowEpoch++;
    _cancelDockIdleTimer();
    final values = HomeTab.values;
    final next = (values.indexOf(_tab) + delta) % values.length;
    _click(UiClick.page);
    _dropSearchCollectionReturn();
    setState(() {
      _tab = values[next < 0 ? values.length - 1 : next];
      _dockForced = true;
      _dockIdleHidden = false;
      _folderTitle = null;
      _chipsFocused = false;
    });
    _scheduleDockIdleHide();
    _focusFirstForTab();
  }

  bool get _homeHasPins => _library.home.lastOccupiedIndex >= 0;

  void _selectTab(HomeTab tab) {
    if (tab == HomeTab.achievements && _homeEditBlocks) {
      return;
    }
    if (_collectionReorder != null) {
      _cancelCollectionReorder();
    }
    _collectionHomeReturn = null;
    _dockShowEpoch++;
    _dropSearchCollectionReturn();
    setState(() {
      _tab = tab;
      _folderTitle = null;
      _dockForced = true;
      _dockIdleHidden = false;
    });
    _scheduleDockIdleHide();
    _focusFirstForTab();
  }

  void _openLibraryFromHomeEmpty() {
    if (_overlayOpen) {
      return;
    }
    _click(UiClick.select);
    _selectTab(HomeTab.allApps);
  }

  void _focusFirstForTab() {
    _syncAchievementsTab();
    if (_tab == HomeTab.home) {
      final searchReturn = _searchFolderHomeReturn;
      _searchFolderHomeReturn = null;
      if (searchReturn != null && _library.isOnHome(searchReturn)) {
        _healHomeLayoutFocus(prefer: searchReturn);
        return;
      }
    }
    if (_tab == HomeTab.home && _homeLayout != 'standard') {
      // Library uses the same selection field; restore Home as it was left.
      _healHomeLayoutFocus(prefer: _homeGameFocus);
      return;
    }
    if (_tab == HomeTab.home) {
      if (!_homeHasPins) {
        return;
      }
      // Prefer an already-focused Home pin (Ally H pin → UIA dock Home) so
      // Now Playing does not clear the mirrored launch path before Enter.
      final id = _focusedId;
      if (id != null &&
          !isNowPlayingId(id) &&
          !isEmptySlotId(id) &&
          !isFolderFocusId(id) &&
          _library.isOnHome(id)) {
        _focusId(id, click: false);
        return;
      }
      _focusId(nowPlayingId, click: false);
      return;
    }
    if (_tab == HomeTab.allApps) {
      // Zero-record Library shows LibraryEmptyView (no folder/Add focusables).
      if (_library.apps.isEmpty) {
        return;
      }
      final metrics = HomeDeckMetrics.of(MediaQuery.sizeOf(context));
      final ids = _gridFocusableIds(metrics);
      if (ids.isNotEmpty) {
        _focusId(ids.first, click: false);
      }
    }
  }

  /// Opens Global Search; with [keyboard] (controller Y, `search-open`) or
  /// a connected controller the on-screen keyboard shows. Y while Search is
  /// open types a space on the keyboard, or brings the keyboard back.
  void _openSearch({bool keyboard = false}) {
    if (_homeEditing && _tab == HomeTab.home && !_overlayOpen) {
      // M79: Search (Y, the dock button, `search-open`) is blocked in edit
      // mode like Start, `-` and Recents. Media has its own bar row.
      ScanTrace.write('home_edit search_blocked');
      return;
    }
    if (_gameSettings?.entry case final entry? when _failure == null) {
      _click(UiClick.select);
      setState(() => entry.type(' '));
      _syncGameSettingsPeers();
      return;
    }
    if (_gameSettings != null) {
      return;
    }
    if (_naming case final naming? when _failure == null) {
      // Y on the name keyboard types a space.
      _click(UiClick.select);
      setState(() => naming.type(' '));
      _syncCollectionPeers();
      return;
    }
    if (_collectionOverlayOpen) {
      return;
    }
    if (_failure != null || _pendingRemoveId != null || _detailGameId != null) {
      return;
    }
    final open = _search;
    if (open != null) {
      _click(UiClick.select);
      if (open.keyboardVisible) {
        open.type(' ');
      } else {
        open.showKeyboard();
      }
      return;
    }
    _dropSearchCollectionReturn();
    _searchIndexedState = _library.state;
    final mode = _libraryMode;
    final session = SearchSession(
      buildIndex: () => buildSearchIndex(
        _library.librarySections(mode),
        collections: _library.collectionSections(),
        hasCover: (app) =>
            _library.artFor(app)?.artCover != null ||
            _library.iconFile(app) != null,
      ),
      keyboardVisible: keyboard || _gamepad.isConnected,
      recent: _library.searchHistory.entries,
      filter: _searchFilter,
    )..addListener(_onSearch);
    setState(() => _search = session);
    _syncNativeFocusedLaunch();
    _syncSearchPeers();
  }

  /// Search owns D-pad / A / B / X / Y / LB / RB / `-` and typing (not
  /// while the detail page, a launch error or a remove confirm is on top).
  bool get _searchTakesInput =>
      _searchOpen &&
      _detailGameId == null &&
      !_collectionOverlayOpen &&
      _failure == null &&
      _pendingRemoveId == null;

  void _onSearch() {
    if (mounted) {
      final search = _search;
      if (search != null) {
        _searchFilter = search.filter;
      }
      _syncSearchPeers();
    }
  }

  /// M87: drops a Search set aside by a collection it opened.
  void _dropSearchCollectionReturn() {
    final held = _searchCollectionReturn;
    if (held == null) {
      return;
    }
    _searchCollectionReturn = null;
    WidgetsBinding.instance.addPostFrameCallback((_) => held.session.dispose());
  }

  /// M87: B on the collection Search opened. Puts back the tab / folder /
  /// tile Search was opened from and shows the same session again (query,
  /// filter, focused result). False when that collection is not on screen.
  bool _returnToSearchFromCollection() {
    final held = _searchCollectionReturn;
    if (held == null) {
      return false;
    }
    if (_search != null ||
        _tab != HomeTab.allApps ||
        (_collections.byId(held.collectionId) != null &&
            _currentFolderCollectionId != held.collectionId)) {
      _dropSearchCollectionReturn();
      return false;
    }
    _searchCollectionReturn = null;
    final session = held.session..addListener(_onSearch);
    final originId = held.originCollectionId;
    final originCollection = originId == null ? null : _collections.byId(originId);
    var restoredFocus = originId != null && originCollection == null
        ? null
        : held.focusedId;
    final rootId = held.rootCollectionId;
    if (rootId != null) {
      final collection = _collections.byId(rootId);
      if (collection != null) {
        // Root pages are derived from focus: follow the current tile even
        // when a renamed collection has moved to another page.
        restoredFocus = folderFocusId(collection.name);
      } else {
        // Never select a replacement that happens to reuse the old title.
        final safeIds = _rootFolderIds()
            .where((id) => id != held.focusedId)
            .toList();
        restoredFocus = safeIds.isEmpty ? null : safeIds.first;
      }
    }
    final missingHomeOrigin = held.tab == HomeTab.home &&
        restoredFocus != null &&
        restoredFocus != nowPlayingId &&
        !isEmptySlotId(restoredFocus) &&
        !(_library.isOnHome(restoredFocus) &&
            (_library.byId(restoredFocus) != null ||
                _library.homeCollection(restoredFocus) != null));
    if (missingHomeOrigin) {
      // A removed/unpinned origin must not leave an invisible launch target.
      restoredFocus = nowPlayingId;
    }
    setState(() {
      _tab = held.tab;
      _folderTitle = originId == null ? held.folderTitle : originCollection?.name;
      _focusedId = restoredFocus;
      if (missingHomeOrigin) {
        _homeGameFocus = null;
      }
      _search = session;
    });
    // Collection edits do not change library.state, and the held session
    // misses _onCollections while Search is set aside. Refresh its count
    // and cover too, preserving the query, filter and focused hit.
    _searchIndexedState = _library.state;
    session.reindex();
    ScanTrace.write('search_collection_back query=${session.query}');
    _syncNativeFocusedLaunch();
    _syncSearchPeers();
    return true;
  }

  /// M87: a filter changed (LB / RB, a chip, B, X or a peer).
  void _traceSearchFilter(SearchSession search) {
    final filter = search.filter;
    ScanTrace.write(
      filter == null
          ? 'search_filter_clear'
          : 'search_filter_set kind=${filter.kind.name} label=${filter.label} '
                'results=${search.results.length}',
    );
  }

  /// M87 LB / RB with the keyboard hidden (and the filter peers).
  void _cycleSearchFilter(int delta) {
    final search = _search!;
    if (search.cycleFilter(delta)) {
      _click(UiClick.page);
      _traceSearchFilter(search);
    }
  }

  /// M87: one press clears the filter (B, X on the chips, the header
  /// pill, `search-filter-clear`).
  bool _clearSearchFilter() {
    final search = _search!;
    if (!search.setFilter(null)) {
      return false;
    }
    _click(UiClick.back);
    _traceSearchFilter(search);
    return true;
  }

  /// M87: A on a chip (or a tap on chip [index]).
  void _pickSearchChip([int? index]) {
    final search = _search!;
    _click(UiClick.select);
    if (search.pickChip(index)) {
      _traceSearchFilter(search);
    }
  }

  /// Closes Search. With [restoreFocus] the tile focused before it opened
  /// gets focus (and the runner's Enter mirror) back.
  void _closeSearch({bool restoreFocus = true}) {
    final session = _search;
    if (session == null) {
      return;
    }
    session.removeListener(_onSearch);
    _deadKeys.reset();
    setState(() {
      // Tile callbacks built under Search cannot take selection when it closes.
      _libraryFocusEpoch++;
      _search = null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => session.dispose());
    final focused = _focusedId;
    if (restoreFocus && focused != null) {
      _focusId(focused, click: false);
    } else {
      _syncNativeFocusedLaunch();
    }
    _syncSearchPeers();
  }

  /// Physical keys while Search is open (hosts where the runner hook did
  /// not take them). Arrows, Esc and `-` use the shared paths.
  bool _onSearchKey(KeyEvent event) {
    final search = _search!;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.backspace) {
      search.backspace();
      return true;
    }
    if (key == LogicalKeyboardKey.pageDown) {
      _moveSearchResult(1);
      return true;
    }
    if (key == LogicalKeyboardKey.pageUp) {
      _moveSearchResult(-1);
      return true;
    }
    final keyboard = HardwareKeyboard.instance;
    // M80: AltGr (Ctrl + Alt on Windows) types letters on many layouts.
    final altGr = keyboard.isControlPressed && keyboard.isAltPressed;
    if ((altGr || (!keyboard.isControlPressed && !keyboard.isAltPressed)) &&
        !keyboard.isMetaPressed &&
        isSearchTypeable(event.character)) {
      search.type(event.character!);
      return true;
    }
    return false;
  }

  /// M80: runner dead keys (`dead:^`) waiting for their letter.
  final _deadKeys = DeadKeyComposer();

  /// Runner hook letter / digit / space / Backspace while Search is open.
  void _searchCharFromNative(String raw) {
    if (mounted && _media?.enteringKey == true) {
      _media!.typeKey(raw == 'back' ? 'Delete' : raw);
      return;
    }
    if (mounted && _retroSheetOpen) {
      // M97: letters / digits (case kept) / Backspace into the sheet.
      if (raw == 'back') {
        _retroSheet!.backspace();
      } else {
        _retroSheet!.type(raw);
      }
      return;
    }
    final key = _deadKeys.feed(raw);
    if (key == null) {
      return;
    }
    if (mounted && _gameSettings?.entry != null && _failure == null) {
      _gameSettingsCharFromNative(key);
      return;
    }
    if (mounted && _naming != null && _failure == null) {
      _namingCharFromNative(key);
      return;
    }
    if (!mounted || !_searchTakesInput) {
      return;
    }
    if (key == 'back') {
      _search!.backspace();
    } else if (isSearchTypeable(key)) {
      _search!.type(key);
    }
  }

  void _moveSearchResult(int delta) {
    if (_search!.moveResult(delta)) {
      _click(UiClick.move);
    }
  }

  void _searchDirection(TraversalDirection direction) {
    final search = _search!;
    if (search.keyboardVisible) {
      if (search.moveKey(direction)) {
        _click(UiClick.move);
      }
      return;
    }
    if (search.chipsFocused) {
      // M87 chip row.
      switch (direction) {
        case TraversalDirection.left:
          if (search.moveChip(-1)) {
            _click(UiClick.move);
          }
        case TraversalDirection.right:
          if (search.moveChip(1)) {
            _click(UiClick.move);
          }
        case TraversalDirection.down:
          if (search.leaveChips()) {
            _click(UiClick.move);
          }
        case TraversalDirection.up:
          break;
      }
      return;
    }
    switch (direction) {
      case TraversalDirection.up:
        if (search.moveResult(-1)) {
          _click(UiClick.move);
        } else if (search.focusChips()) {
          // M87: Up from the first row reaches the filter chips.
          _click(UiClick.move);
        }
      case TraversalDirection.down:
        _moveSearchResult(1);
      case TraversalDirection.left:
      case TraversalDirection.right:
        break;
    }
  }

  /// A / Enter: press the focused key, or open the focused result.
  void _searchConfirm() {
    final search = _search!;
    if (search.keyboardVisible) {
      _click(UiClick.select);
      search.pressKey();
      return;
    }
    _searchActivateFocused();
  }

  /// A with the keyboard hidden (or `search-result-activate`): re-run the
  /// focused recent query, or open the focused result.
  void _searchActivateFocused() {
    final search = _search!;
    if (search.chipsFocused) {
      _pickSearchChip();
      return;
    }
    if (search.recentMode) {
      _runRecentSearch();
      return;
    }
    search.flush();
    final hit = search.focusedHit;
    if (hit != null) {
      _activateSearchHit(hit);
    }
  }

  /// M80: A on a recent row types that query; the results show at once.
  void _runRecentSearch() {
    final search = _search!;
    if (search.runRecent() != null) {
      // A late copy of this A must not also launch the first result.
      _searchConfirmedAt = HomeScreen.confirmationClock();
      _click(UiClick.select);
      ScanTrace.write('search_recent_run');
    }
  }

  /// M80: X (or the row's remove button) on a recent row.
  void _removeRecentSearch([int? index]) {
    final search = _search!;
    if (!search.recentMode) {
      return;
    }
    if (index != null) {
      search.focusRecent(index);
    }
    final query = search.focusedRecent;
    if (query == null) {
      return;
    }
    _click(UiClick.back);
    ScanTrace.write('search_recent_remove');
    _library.searchHistory.remove(query);
  }

  /// M80: the query that led to a launch, folder or detail page.
  void _recordSearch() {
    final query = _search?.query ?? '';
    if (query.trim().isNotEmpty) {
      _library.searchHistory.record(query);
    }
  }

  /// B: hide the keyboard first, then leave the chip row, then clear the
  /// filter (M87), then close Search.
  void _searchBack() {
    final search = _search!;
    if (search.keyboardVisible) {
      _click(UiClick.back);
      search.hideKeyboard();
      return;
    }
    if (search.leaveChips()) {
      _click(UiClick.back);
      return;
    }
    if (_clearSearchFilter()) {
      return;
    }
    _click(UiClick.back);
    _closeSearch();
  }

  /// `-` / View: the M68 detail page for the focused game, over Search.
  void _searchDetail() {
    final search = _search!..flush();
    final id = search.focusedHit?.app?.id;
    final app = id == null ? null : _library.byId(id);
    if (app != null) {
      _recordSearch();
      _openGameDetail(app);
    }
  }

  /// Launches a game (focus goes back to the tile it was on) or opens a
  /// folder in the Library.
  void _activateSearchHit(SearchHit hit) {
    _searchConfirmedAt = HomeScreen.confirmationClock();
    if (hit.isCollection) {
      _openSearchCollection(hit);
      return;
    }
    if (hit.isFolder) {
      _recordSearch();
      _click(UiClick.select);
      // Library folder selection replaces _focusedId. Retain this Search
      // origin until Home is explicitly revisited, without changing ordinary
      // Library -> Standard tab-selection behavior.
      if (_homeIsStandard && _focusedId != null &&
          _library.isOnHome(_focusedId!)) {
        _searchFolderHomeReturn = _focusedId;
      }
      _closeSearch(restoreFocus: false);
      setState(() => _tab = HomeTab.allApps);
      _openFolder(hit.title);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final id = _focusedId;
        if (mounted && id != null && _insideFolder) {
          _focusId(id, click: false);
        }
      });
      return;
    }
    final app = _library.byId(hit.id);
    if (app == null) {
      return;
    }
    _recordSearch();
    _click(UiClick.select);
    _closeSearch();
    unawaited(_launch(app));
  }

  /// M87: A on a collection result opens its folder in the Library. Search
  /// is set aside, not closed: B on the collection brings it back with the
  /// query, filter and focused row as they were.
  void _openSearchCollection(SearchHit hit) {
    final session = _search!;
    final collection = _collections.byId(hit.collectionId!);
    if (collection == null) {
      session.reindex();
      return;
    }
    _recordSearch();
    _click(UiClick.select);
    final held = (
      session: session,
      collectionId: collection.id,
      originCollectionId: _openCollection?.collectionId,
      rootCollectionId: _insideFolder
          ? null
          : _focusedCollectionSection?.collectionId,
      tab: _tab,
      folderTitle: _folderTitle,
      focusedId: _focusedId,
    );
    session.removeListener(_onSearch);
    _deadKeys.reset();
    setState(() {
      _search = null;
      _tab = HomeTab.allApps;
      // The origin is retained in held. An empty collection has no game
      // to replace it, so never leave the old Home launch target active.
      _focusedId = null;
      _jumpBackId = null;
    });
    _openFolder(collection.name);
    _searchCollectionReturn = held;
    _syncNativeFocusedLaunch();
    ScanTrace.write(
      'search_collection_open id=${hit.collectionId} '
      'games=${_sectionByTitle(hit.title)?.apps.length ?? 0}',
    );
    _syncSearchPeers();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final id = _focusedId;
      if (mounted && id != null && _insideFolder) {
        _focusId(id, click: false);
      }
    });
  }

  /// M70 Search UIA peer Invoked.
  void _searchPeerFromNative(String action) {
    if (!mounted) {
      return;
    }
    if (action == 'open') {
      if (!_overlayOpen) {
        _openSearch(keyboard: true);
      }
      return;
    }
    if (!_searchTakesInput) {
      return;
    }
    final search = _search!;
    switch (action) {
      case 'activate':
        _searchActivateFocused();
      case 'recent-run':
        if (search.recentMode) {
          _runRecentSearch();
        }
      case 'recent-remove':
        _removeRecentSearch();
      case 'recent-next':
        if (search.recentMode) {
          _moveSearchResult(1);
        }
      case 'recent-previous':
        if (search.recentMode) {
          _moveSearchResult(-1);
        }
      case 'next':
        _moveSearchResult(1);
      case 'previous':
        _moveSearchResult(-1);
      case 'detail':
        _searchDetail();
      case 'back':
        _searchBack();
      case 'filter-next':
        _cycleSearchFilter(1);
      case 'filter-previous':
        _cycleSearchFilter(-1);
      case 'filter-clear':
        _clearSearchFilter();
    }
  }

  static const _noSearchPeers = (
    open: false,
    status: '',
    recent: false,
    filters: false,
    filtered: false,
  );

  /// Starts hidden; the first build shows `search-open`.
  ({bool open, String status, bool recent, bool filters, bool filtered})
  _sentSearchPeers = _noSearchPeers;

  /// `search-open` while nothing is open; `search-state` (+ activate /
  /// next / previous / detail / back) while Search is open and on top.
  void _syncSearchPeers() {
    final search = _search;
    final status = search == null || _detailGameId != null ? '' : search.status;
    final next = (
      open: search == null && !_overlayOpen,
      status: status,
      recent: status.isNotEmpty && search!.recentMode,
      filters: status.isNotEmpty && search!.filters.isNotEmpty,
      filtered: status.isNotEmpty && search!.filter != null,
    );
    HomeScreen.searchPeerStatus = status;
    if (!Platform.isWindows || next == _sentSearchPeers) {
      return;
    }
    _sentSearchPeers = next;
    unawaited(
      WindowsNativeBridge.setSearchPeers(
        openVisible: next.open,
        status: next.status,
        recentVisible: next.recent,
        filtersVisible: next.filters,
        filterClearVisible: next.filtered,
      ),
    );
  }

  void _openNotifications() {
    if (_failure != null || _pendingRemoveId != null || _detailGameId != null) {
      return;
    }
    if (_notificationsOpen) {
      return;
    }
    final store = _library.notifications;
    setState(() {
      _notificationsOpen = true;
      _notificationsFocus = 0;
      _notificationsFresh = {
        for (final entry in store.entries)
          if (!entry.read) entry.id,
      };
    });
    // Opening reads everything (the badge clears); rows that were unread
    // keep their "new" styling until the panel closes.
    store.markAllRead();
    ScanTrace.write('notifications_open count=${store.entries.length}');
    // Enter belongs to the panel, never to the focused tile.
    _syncNativeFocusedLaunch();
    _syncNotificationsPeers();
  }

  void _closeNotifications() {
    if (!_notificationsOpen) {
      return;
    }
    setState(() {
      _notificationsOpen = false;
      _notificationsFresh = const {};
    });
    _syncNativeFocusedLaunch();
    _syncNotificationsPeers();
  }

  /// A notification arrived, was dismissed or the list was read from disk.
  /// Only the badge / list repaint: nothing opens and focus never moves (a
  /// game may be in front).
  void _onNotifications() {
    if (!mounted) {
      return;
    }
    setState(() {
      final count = _library.notifications.entries.length;
      if (_notificationsFocus > count) {
        _notificationsFocus = count;
      }
    });
    _syncNotificationsPeers();
  }

  void _moveNotificationsFocus(TraversalDirection direction) {
    final count = _library.notifications.entries.length;
    if (count == 0) {
      return;
    }
    final delta = switch (direction) {
      TraversalDirection.up => -1,
      TraversalDirection.down => 1,
      _ => 0,
    };
    final next = (_notificationsFocus + delta).clamp(0, count);
    if (next == _notificationsFocus) {
      return;
    }
    _click(UiClick.move);
    setState(() => _notificationsFocus = next);
    _syncNotificationsPeers();
  }

  /// A on a row: go to the place it is about. A on Clear all clears.
  void _activateNotification(int index) {
    final store = _library.notifications;
    final entries = store.entries;
    if (index == entries.length && entries.isNotEmpty) {
      _clearNotifications();
      return;
    }
    if (index < 0 || index >= entries.length) {
      return;
    }
    final entry = entries[index];
    _click(UiClick.select);
    ScanTrace.write(
      'notification_activate kind=${entry.kind.wire} id=${entry.id}',
    );
    _closeNotifications();
    switch (entry.kind) {
      case NotificationKind.gamesAdded:
        _revealGamesInLibrary(entry.gameIds);
      case NotificationKind.gameRemoved:
        _showLibraryRoot();
      case NotificationKind.launchFailed:
      case NotificationKind.achievementUnlocked:
        final app = entry.gameIds.isEmpty
            ? null
            : _library.byId(entry.gameIds.first);
        if (app != null) {
          // M85: an achievement opens the game's Trophies section; B
          // closes it onto the page, B again returns to where you were.
          final trophies = entry.kind == NotificationKind.achievementUnlocked;
          _openGameDetail(
            app,
            achievements: trophies,
            sectionBackToPage: trophies,
          );
        } else if (entry.kind == NotificationKind.achievementUnlocked) {
          _gotoAchievements();
        }
      case NotificationKind.scanError:
      case NotificationKind.setupError:
        unawaited(_openSettingsFromNative());
    }
  }

  /// "N new games added": the Library folder holding most of them, focused
  /// on the first one in it. Games that left the library are skipped.
  void _revealGamesInLibrary(List<String> ids) {
    final wanted = ids.toSet();
    LibrarySection? best;
    var bestCount = 0;
    for (final section in _library.librarySections(_libraryMode)) {
      final count = section.apps.where((app) => wanted.contains(app.id)).length;
      if (count > bestCount) {
        best = section;
        bestCount = count;
      }
    }
    if (best == null) {
      _showLibraryRoot();
      return;
    }
    final first = ids.firstWhere((id) => best!.apps.any((app) => app.id == id));
    _dockShowEpoch++;
    setState(() {
      _tab = HomeTab.allApps;
      _chromeIndex = null;
      _jumpBackId = null;
    });
    ScanTrace.write('notification_reveal folder=${best.title} id=$first');
    _focusLibraryRecord(first);
  }

  void _showLibraryRoot() {
    _dockShowEpoch++;
    setState(() {
      _tab = HomeTab.allApps;
      _folderTitle = null;
      _chromeIndex = null;
      _jumpBackId = null;
      _focusedId = null;
    });
    _focusFirstForTab();
  }

  /// X on a row.
  void _dismissNotification(int index) {
    final entries = _library.notifications.entries;
    if (index < 0 || index >= entries.length) {
      return;
    }
    _click(UiClick.back);
    ScanTrace.write('notification_dismiss id=${entries[index].id}');
    _library.notifications.dismiss(entries[index].id);
  }

  void _clearNotifications() {
    _click(UiClick.select);
    ScanTrace.write('notifications_clear');
    _library.notifications.clear();
    setState(() => _notificationsFocus = 0);
    _syncNotificationsPeers();
  }

  /// `notifications-*` UIA peer Invoked (M83).
  void _notificationsPeerFromNative(String action) {
    if (!mounted) {
      return;
    }
    switch (action) {
      case 'open':
        if (!_overlayOpen) {
          _openNotifications();
        }
      case 'activate' when _notificationsOpen && _failure == null:
        _activateNotification(_notificationsFocus);
      case 'dismiss' when _notificationsOpen && _failure == null:
        _dismissNotification(_notificationsFocus);
      case 'clear' when _notificationsOpen && _failure == null:
        _clearNotifications();
      case 'close':
        _closeNotifications();
    }
  }

  String _notificationsPeerStatusNow() {
    // Hidden on an empty library (M60 empty-rescan gates stay as quiet as
    // before M83) and until the file has been read.
    final store = _library.notifications;
    if (_library.apps.isEmpty || !store.loaded) {
      return '';
    }
    return notificationsStatus(
      open: _notificationsOpen,
      entries: store.entries,
      unread: store.unreadCount,
      focus: _notificationsFocus,
    );
  }

  String _sentNotificationsPeers = '';

  void _syncNotificationsPeers() {
    final status = _notificationsPeerStatusNow();
    HomeScreen.notificationsPeerStatus = status;
    final openVisible = status.isNotEmpty && !_overlayOpen;
    final panel = status.isNotEmpty && _notificationsOpen;
    final hasRow =
        panel && _notificationsFocus < _library.notifications.entries.length;
    final signature = '$status|$openVisible|$panel|$hasRow';
    if (!Platform.isWindows || signature == _sentNotificationsPeers) {
      return;
    }
    if (_sentNotificationsPeers.isEmpty && status.isEmpty) {
      // Never shown and nothing to show: do not call the runner.
      return;
    }
    _sentNotificationsPeers = signature;
    ScanTrace.write('notifications_peer status=$status');
    unawaited(
      WindowsNativeBridge.setNotificationsPeers(
        status: status,
        openVisible: openVisible,
        panelOpen: panel,
        rowFocused: hasRow,
      ),
    );
  }

  /// Cover art of the first game a notification is about that has art.
  File? _notificationArt(HomeDeckNotification entry) {
    for (final id in entry.gameIds) {
      final app = _library.byId(id);
      if (app == null) {
        continue;
      }
      final cover = _library.artFor(app)?.artCover;
      if (cover != null) {
        return cover;
      }
    }
    return null;
  }

  void _openFriends() {
    if (_failure != null || _pendingRemoveId != null || _detailGameId != null) {
      return;
    }
    setState(() => _friendsOpen = true);
  }

  void _openRecents() {
    if (_failure != null || _pendingRemoveId != null || _detailGameId != null) {
      return;
    }
    if (_homeEditing && _tab == HomeTab.home) {
      return;
    }
    setState(() {
      _recentsOpen = true;
      _recentsIndex = 0;
    });
    // Clear the runner Enter mirror so bare Enter launches the selected row
    // (via Dart) instead of ShellExecuting the focused Library game.
    _syncNativeFocusedLaunch();
    _syncRecentsPeers();
  }

  bool _mirrorOverlay = false;

  /// Clear the runner's Enter mirror when any overlay opens (Settings via
  /// its UIA peer, menu, Recents, ...) and restore it when the last one
  /// closes, so bare Enter reaches the overlay instead of ShellExecuting the
  /// focused game.
  void _syncMirrorForOverlay() {
    if (_overlayOpen == _mirrorOverlay) {
      return;
    }
    _mirrorOverlay = _overlayOpen;
    _syncNativeFocusedLaunch();
  }

  void _recentsDiagnostic(RecentsDiagnosticEvent event) {
    if (!mounted) return;
    if (event == RecentsDiagnosticEvent.returnEntry || event == RecentsDiagnosticEvent.returnDone) {
      RecentsFixtureDiagnostic.instance.noteReturn(event == RecentsDiagnosticEvent.returnDone);
    }
    if (!_settingsOpen || !RecentsFixtureDiagnostic.instance.enabled) return;
    RecentsFixtureDiagnostic.instance.record(event, focused: _settingsHasFocus,
      ready: _settingsRowsReady, queued: _settingsKeyQueue.length);
  }

  bool get _settingsHasFocus {
    final node = FocusManager.instance.primaryFocus;
    return node != null &&
        node != _settingsFocus &&
        node.ancestors.contains(_settingsFocus);
  }

  final _settingsKeyQueue = <VoidCallback>[];
  bool _settingsKeyQueueScheduled = false;

  bool get _settingsRowsReady => _settingsFocus.traversalDescendants.isNotEmpty;

  /// Ally FAIL @ a6ab566: D-pad / Enter sent right after Settings opened
  /// (before its first frame) found no Settings rows. Keys that arrive
  /// before the rows exist are queued and replayed in order once they do.
  void _whenSettingsReady(VoidCallback action) {
    if (_settingsKeyQueue.isEmpty && _settingsRowsReady) {
      action();
      return;
    }
    _settingsKeyQueue.add(action);
    _recentsDiagnostic(RecentsDiagnosticEvent.queued);
    _scheduleSettingsKeyQueue(0);
  }

  void _scheduleSettingsKeyQueue(int frames) {
    if (_settingsKeyQueueScheduled && frames == 0) {
      return;
    }
    _settingsKeyQueueScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_settingsOpen) {
        _settingsKeyQueueScheduled = false;
        _settingsKeyQueue.clear();
        return;
      }
      if (!_settingsRowsReady && frames < 30) {
        _scheduleSettingsKeyQueue(frames + 1);
        return;
      }
      _settingsKeyQueueScheduled = false;
      _drainSettingsKeyQueue();
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  /// One action per microtask so a focus move from a queued Down is applied
  /// before a queued Enter activates the focused row.
  void _drainSettingsKeyQueue() {
    if (!mounted || _settingsKeyQueue.isEmpty) {
      return;
    }
    final action = _settingsKeyQueue.removeAt(0);
    if (_settingsOpen) {
      action();
    } else {
      _settingsKeyQueue.clear();
      return;
    }
    if (_settingsKeyQueue.isNotEmpty) {
      scheduleMicrotask(_drainSettingsKeyQueue);
    }
  }

  /// Up/down (and left/right) step through the Settings rows in reading
  /// order; the first press focuses the first row.
  void _moveSettingsFocus(TraversalDirection direction) {
    _recentsDiagnostic(RecentsDiagnosticEvent.move);
    final forward =
        direction == TraversalDirection.down ||
        direction == TraversalDirection.right;
    final from = _settingsHasFocus
        ? FocusManager.instance.primaryFocus!
        : _settingsFocus;
    final moved = forward ? from.nextFocus() : from.previousFocus();
    _recentsDiagnostic(RecentsDiagnosticEvent.moved);
    if (moved) {
      _click(UiClick.move);
    }
  }

  /// A on Settings: activate the focused row (button, switch). False when
  /// no row is focused.
  bool _activateSettingsRow() {
    _recentsDiagnostic(RecentsDiagnosticEvent.confirm);
    if (!_settingsHasFocus) {
      return false;
    }
    final context = FocusManager.instance.primaryFocus!.context;
    if (context == null) {
      return false;
    }
    final action = Actions.maybeFind<ActivateIntent>(context);
    if (action == null || !action.isEnabled(const ActivateIntent())) {
      return false;
    }
    _click(UiClick.select);
    _recentsDiagnostic(RecentsDiagnosticEvent.activate);
    Actions.invoke(context, const ActivateIntent());
    return true;
  }

  void _closeRecents() {
    setState(() => _recentsOpen = false);
    _syncNativeFocusedLaunch();
    _syncRecentsPeers();
  }

  /// Launch a Recents row through the normal launch path and close the
  /// drawer (Home pins are untouched).
  void _launchRecent(AppRecord app) {
    _click(UiClick.select);
    _closeRecents();
    _launch(app);
  }

  void _moveRecentsSelection(TraversalDirection direction) {
    final count = _library.recentApps.length;
    if (count == 0) {
      return;
    }
    final next = switch (direction) {
      TraversalDirection.up || TraversalDirection.left => _recentsIndex - 1,
      TraversalDirection.down || TraversalDirection.right => _recentsIndex + 1,
    }.clamp(0, count - 1);
    if (next != _recentsIndex) {
      _click(UiClick.move);
      setState(() => _recentsIndex = next);
    }
  }

  // ---- M76 Home "Jump back in" strip ----

  /// The strip's games (most recent first), or empty when it is hidden:
  /// setting off, Recents not read yet, or nothing played.
  List<AppRecord> get _jumpBackApps {
    if (!_library.state.showJumpBack || !_library.recents.loaded) {
      return const [];
    }
    return jumpBackApps(_library.recentApps);
  }

  /// The strip is on screen: Home tab with pins, on Standard page 0 or
  /// above the Carousel row (M75). XMB has no strip: its Recents column
  /// lists the same games.
  bool get _jumpBackVisible =>
      _tab == HomeTab.home &&
      _homeHasPins &&
      !_homeEditing &&
      switch (_homeLayout) {
        'carousel' => true,
        'xmb' => false,
        _ => _page == 0,
      };

  /// The focused strip game, or null when the grid has focus (also when
  /// the focused game has left the strip or the strip is hidden).
  AppRecord? get _jumpBackRecord {
    final id = _jumpBackId;
    if (id == null || !_jumpBackVisible) {
      return null;
    }
    for (final app in _jumpBackApps) {
      if (app.id == id) {
        return app;
      }
    }
    return null;
  }

  Widget? _jumpBackStrip(HomeDeckMetrics metrics) {
    final apps = _jumpBackApps;
    // M79: hidden while editing (Standard and Carousel), matching
    // `jump-back-state`, so no card can be seen, focused or tapped.
    if (apps.isEmpty || _homeEditing) {
      return null;
    }
    final focused = _jumpBackRecord;
    return JumpBackStrip(
      apps: apps,
      scale: metrics.scale,
      now: _now,
      entries: _library.recents.entries,
      focusedIndex: focused == null ? null : apps.indexOf(focused),
      coverFor: (app) => _library.artFor(app)?.artCover,
      iconFor: _library.iconFile,
      onActivate: _activateJumpBack,
    );
  }

  /// Up from page 0's top row: focus the most recent game in the strip.
  bool _enterJumpBack() {
    final apps = _jumpBackApps;
    if (apps.isEmpty || !_jumpBackVisible || _moveMode || _homeEditing) {
      return false;
    }
    _click(UiClick.move);
    setState(() => _jumpBackId = apps.first.id);
    _syncNativeFocusedLaunch();
    _syncJumpBackPeers();
    return true;
  }

  /// B / Down: back to the grid tile the strip was entered from.
  void _exitJumpBack() {
    if (_jumpBackId == null) {
      return;
    }
    setState(() => _jumpBackId = null);
    final id = _focusedId;
    final metrics = HomeDeckMetrics.of(MediaQuery.sizeOf(context));
    if (_tab == HomeTab.home &&
        id != null &&
        _pageFocusIds(0, metrics).contains(id)) {
      _focusId(id, click: false);
    } else {
      _focusFirstForTab();
    }
    _syncNativeFocusedLaunch();
    _syncJumpBackPeers();
  }

  /// Leave the strip when its focused game drops out (Clear Recents, game
  /// removed, setting off) so focus is never on nothing.
  void _healJumpBack() {
    if (_jumpBackId == null || _jumpBackRecord != null) {
      return;
    }
    if (!_jumpBackVisible) {
      // Another tab / page took focus already; just forget the card.
      _jumpBackId = null;
      return;
    }
    _exitJumpBack();
  }

  void _moveJumpBack(TraversalDirection direction) {
    final apps = _jumpBackApps;
    final focused = _jumpBackRecord;
    if (focused == null) {
      return;
    }
    if (direction == TraversalDirection.down) {
      _click(UiClick.move);
      _exitJumpBack();
      return;
    }
    if (direction == TraversalDirection.up) {
      // M79: Up from the strip moves onto the Home chrome (pencil).
      _enterChrome();
      return;
    }
    final from = apps.indexOf(focused);
    final next = (direction == TraversalDirection.left ? from - 1 : from + 1)
        .clamp(0, apps.length - 1);
    if (next == from) {
      return;
    }
    _click(UiClick.move);
    setState(() => _jumpBackId = apps[next].id);
    _syncNativeFocusedLaunch();
    _syncJumpBackPeers();
  }

  /// Tap on a card, or its `jump-back-item-<i>` UIA peer.
  void _activateJumpBack(AppRecord app) {
    if (_overlayOpen) {
      return;
    }
    _click(UiClick.select);
    _launch(app);
  }

  /// `jump-back-item-<i>` Invoked (`item:<i>`).
  void _jumpBackPeerFromNative(String action) {
    if (!mounted || !action.startsWith('item:')) {
      return;
    }
    final index = int.tryParse(action.substring('item:'.length));
    final apps = _jumpBackVisible ? _jumpBackApps : const <AppRecord>[];
    if (index == null || index < 0 || index >= apps.length) {
      return;
    }
    _activateJumpBack(apps[index]);
  }

  /// `jump-back-state` Name, or empty (peers hidden) while the strip's
  /// place is not on screen (another tab or page, an overlay) or Recents
  /// has not been read yet. Shown with `count=0` while the strip is hidden
  /// for being empty or switched off.
  String _jumpBackPeerStatus() {
    if (!_jumpBackVisible || _overlayOpen || !_library.recents.loaded) {
      return '';
    }
    return jumpBackStatus(_jumpBackApps, _jumpBackRecord?.id);
  }

  ({String status, int count}) _sentJumpBackPeers = (status: '', count: 0);

  void _syncJumpBackPeers() {
    final status = _jumpBackPeerStatus();
    final next = (
      status: status,
      count: status.isEmpty ? 0 : _jumpBackApps.length,
    );
    HomeScreen.jumpBackPeerStatus = status;
    if (!Platform.isWindows || next == _sentJumpBackPeers) {
      return;
    }
    _sentJumpBackPeers = next;
    ScanTrace.write('jump_back_peer status=${next.status}');
    unawaited(
      WindowsNativeBridge.setJumpBackPeers(
        status: next.status,
        count: next.count,
      ),
    );
  }

  // ---- M78 Achievements (Steam, offline) ----

  /// M79 Home edit mode (or its chrome) owns input: the Trophies tab and
  /// the detail page (with its Achievements action) are not reachable.
  bool get _homeEditBlocks =>
      _tab == HomeTab.home &&
      (_homeEditing || _chromeIndex != null || _editBarIndex != null);

  bool get _hasSteamGames =>
      _library.apps.any((app) => steamAppIdOf(app) != null);

  /// Nothing read yet (or a read is running) while there are Steam games.
  bool get _achievementsLoading =>
      _hasSteamGames && (_achievements.busy || !_achievements.loadedAll);

  AchievementsOverview _achievementsOverview() => buildAchievementsOverview(
    _library.apps,
    _achievements.forAppId,
    lastPlayed: (app) => _lastPlayed(app, null),
    // M97: empty while signed out.
    extraGames: _retro.trophyRows(_library.apps),
  );

  /// Focused game row's app id, defaulting to the first row.
  String? _achFocusAppId([AchievementsOverview? overview]) {
    final games = (overview ?? _achievementsOverview()).games;
    if (games.isEmpty) {
      return null;
    }
    final id = _achFocus;
    return games.any((g) => g.appId == id) ? id : games.first.appId;
  }

  /// Tab became (or stayed) the selected one: read Steam once, clear the
  /// Enter mirror, publish the peers.
  void _syncAchievementsTab() {
    if (_tab == HomeTab.achievements) {
      if (!_achievements.loadedAll && !_achievements.busy) {
        _refreshAchievements('tab');
      }
      // M97: no-op while signed out; cached for 10 minutes otherwise.
      if (!_anyScanBusy) {
        _retro.refresh(_library.apps);
      }
      _syncNativeFocusedLaunch();
    }
    _syncAchievementsPeers();
  }

  /// [launchReturn]: a confirmed return from a launched game (M85: reads
  /// even before the tab was opened this session, so unlocks made in the
  /// game are compared with the persisted snapshot).
  void _refreshAchievements(String why, {bool launchReturn = false}) {
    if (!mounted || _anyScanBusy || !_hasSteamGames) {
      return;
    }
    // Re-read only once something has asked for achievements.
    if (why != 'tab' &&
        !launchReturn &&
        !_achievements.loadedAll &&
        _tab != HomeTab.achievements) {
      return;
    }
    ScanTrace.write('achievements_refresh why=$why');
    _achievementsReadAt = DateTime.now();
    _achievements.refresh(_library.apps, why: why);
  }

  /// M85: one batch read finished. Seeds are silent; games with unlocks
  /// since the snapshot get one notification each (only for a rescan or a
  /// return from a game: the tab's own first read is the user looking at
  /// the unlocks already). Posting only repaints the bell's badge.
  void _onAchievementsBatch(AchievementsBatch batch, String why) {
    if (!batch.compared) {
      return;
    }
    for (final id in batch.seeded) {
      ScanTrace.write('achievement_notify_seed app=$id');
    }
    _achNotifySeeded += batch.seeded.length;
    if (!batch.saved) {
      ScanTrace.write('achievement_notify_save_failed why=$why');
    }
    final notify = why != 'tab';
    for (final news in batch.news) {
      final app = _library.apps
          .where((app) => steamAppIdOf(app) == news.appId)
          .firstOrNull;
      if (!notify || app == null) {
        ScanTrace.write(
          'achievement_notify_absorbed app=${news.appId} new=${news.count} '
          'why=$why',
        );
        continue;
      }
      ScanTrace.write('achievement_notify app=${news.appId} new=${news.count}');
      _library.notifications.achievementUnlocked(
        app.id,
        app.displayName,
        count: news.count,
        newest: news.newest.name,
      );
      _achNotifyPosted++;
      _achNotifyLast = '${news.appId}:${news.count}';
    }
    _achNotifyStatus = achievementNotifyStatus(
      snapshotGames: batch.snapshotGames,
      seeded: _achNotifySeeded,
      posted: _achNotifyPosted,
      last: _achNotifyLast,
      why: why,
      saved: batch.saved,
    );
    _syncAchievementNotifyPeer();
  }

  /// `achievement-notify-state` (x 180): after the first compared batch
  /// of the session, while the library has games.
  void _syncAchievementNotifyPeer() {
    final status = _library.apps.isEmpty ? '' : _achNotifyStatus;
    HomeScreen.achievementNotifyPeerStatus = status;
    if (status == _sentAchNotifyStatus) {
      return;
    }
    _sentAchNotifyStatus = status;
    unawaited(WindowsNativeBridge.setAchievementNotifyPeer(status));
  }

  /// [steamDone]: the Steam scan alone finished (Rescan all reports once,
  /// at its end).
  void _refreshAchievementsAfterScan({bool steamDone = false}) {
    if (steamDone && _rescanAllBusy) {
      return;
    }
    // The scan's busy flag clears right after this call.
    scheduleMicrotask(() => _refreshAchievements('rescan'));
  }

  /// A game launched: its real return re-reads achievements once, however
  /// short the run (Ally @ 3c0766c). Only foreground samples decide the
  /// return, never a lone focus / resume event (Ally FAIL @ fa3b896: a
  /// Steam start-up flap consumed it).
  void _achievementsLaunched() {
    _launchReturn.arm();
    _returnReady = null;
    ScanTrace.write('achievements_await_return');
    _returnPoll?.cancel();
    _returnPoll = Timer.periodic(
      HomeScreen.returnPoll,
      (_) => unawaited(_sampleLaunchReturn()),
    );
  }

  void _stopLaunchReturn() {
    _launchReturn.disarm();
    _returnReady = null;
    _returnPoll?.cancel();
    _returnPoll = null;
  }

  Future<void> _sampleLaunchReturn() async {
    if (!mounted || !_launchReturn.armed || _returnSampling) {
      return;
    }
    _returnSampling = true;
    try {
      if (_returnReady case final src?) {
        _confirmLaunchReturn(src);
        return;
      }
      final ForegroundKind kind;
      String? exe;
      final process = await HomeScreen.foregroundProcess();
      if (process != null) {
        exe = process.exe;
        kind = classifyForeground(
          self: process.self,
          shell: process.shell,
          exe: exe,
        );
      } else {
        // Off the runner: HomeDeck in front or not, nothing finer.
        final front = await HomeScreen.isForeground() ?? _lastKnownFront;
        kind = front ? ForegroundKind.homeDeck : ForegroundKind.game;
      }
      if (!mounted || !_launchReturn.armed) {
        return;
      }
      final seenBefore = _launchReturn.gameSeen;
      if (_launchReturn.sample(kind, exe: exe)) {
        _confirmLaunchReturn('foreground');
      } else if (!seenBefore && _launchReturn.gameSeen) {
        ScanTrace.write(
          'achievements_game_front exe=${_launchReturn.gameExe ?? 'unknown'}',
        );
      }
    } finally {
      _returnSampling = false;
    }
  }

  /// The return is real: log it and refresh once. During a scan it waits
  /// (armed) and is retried on the next sample, so it never reads mid-scan.
  void _confirmLaunchReturn(String src) {
    if (_anyScanBusy) {
      _returnReady = src;
      return;
    }
    _stopLaunchReturn();
    if (!_hasSteamGames) {
      ScanTrace.write('achievements_return src=$src skipped=no_steam');
      return;
    }
    ScanTrace.write('achievements_return src=$src');
    _refreshAchievements('resume', launchReturn: true);
  }

  /// Focus / lifecycle change. With a launch armed it only feeds
  /// [_lastKnownFront]; the poll decides. Otherwise a resume refreshes at
  /// most every 20 s.
  void _achievementsFrontEvent(bool front, String src) {
    _lastKnownFront = front;
    if (!front || _launchReturn.armed) {
      return;
    }
    if (DateTime.now().difference(_achievementsReadAt) >
        const Duration(seconds: 20)) {
      _refreshAchievements('resume');
    }
  }

  void _onWindowFocusForAchievements(bool focused) =>
      _achievementsFrontEvent(focused, 'focus');

  /// A tracked game process exited ([src]: `game_exit`, `session_end`).
  void _achievementsReturned(String src) {
    if (_launchReturn.exited()) {
      _confirmLaunchReturn(src);
      return;
    }
    _refreshAchievements(src);
  }

  void _onAchievements() {
    if (mounted) {
      setState(() {});
      _syncAchievementsPeers();
    }
  }

  void _moveAchievements(TraversalDirection direction) {
    final overview = _achievementsOverview();
    final games = overview.games;
    final recent = overview.recent;
    if (games.isEmpty) {
      return;
    }
    final focusId = _achFocusAppId(overview)!;
    switch (direction) {
      case TraversalDirection.left:
        if (_achRecentColumn || recent.isEmpty) {
          return;
        }
        _click(UiClick.move);
        setState(() {
          _achRecentColumn = true;
          _achRecentIndex = _achRecentIndex.clamp(0, recent.length - 1);
        });
      case TraversalDirection.right:
        if (!_achRecentColumn) {
          return;
        }
        _click(UiClick.move);
        setState(() => _achRecentColumn = false);
      case TraversalDirection.up || TraversalDirection.down:
        final delta = direction == TraversalDirection.up ? -1 : 1;
        if (_achRecentColumn) {
          final next = (_achRecentIndex + delta).clamp(0, recent.length - 1);
          if (next == _achRecentIndex) {
            return;
          }
          _click(UiClick.move);
          setState(() => _achRecentIndex = next);
        } else {
          final from = games.indexWhere((g) => g.appId == focusId);
          final next = (from + delta).clamp(0, games.length - 1);
          if (next == from) {
            return;
          }
          _click(UiClick.move);
          setState(() => _achFocus = games[next].appId);
        }
    }
    _syncAchievementsPeers();
  }

  /// A on the tab: open the focused row's game at its achievements section.
  void _openFocusedAchievements() {
    final overview = _achievementsOverview();
    AppRecord? app;
    if (_achRecentColumn && overview.recent.isNotEmpty) {
      final index = _achRecentIndex.clamp(0, overview.recent.length - 1);
      app = overview.recent[index].app;
    } else {
      final id = _achFocusAppId(overview);
      app = overview.games.where((g) => g.appId == id).firstOrNull?.app;
      _achFocus = id;
    }
    if (app != null) {
      _openGameDetail(app, achievements: true);
    }
  }

  static const _noAchievementsPeers = (tab: '', game: '');
  ({String tab, String game}) _sentAchievementsPeers = _noAchievementsPeers;

  /// `achievements-state` while the tab shows (nothing over it);
  /// `game-achievements-state` while a Steam game's detail page is open.
  void _syncAchievementsPeers() {
    var tab = '';
    if (_tab == HomeTab.achievements && !_overlayOpen) {
      final overview = _achievementsOverview();
      final recentColumn = _achRecentColumn && overview.recent.isNotEmpty;
      tab = achievementsStatus(
        overview,
        focusAppId: recentColumn
            ? overview
                  .recent[_achRecentIndex.clamp(0, overview.recent.length - 1)]
                  .appId
            : _achFocusAppId(overview),
        recentColumn: recentColumn,
        loading: _achievementsLoading,
      );
    }
    var game = '';
    final id = _detailGameId;
    final detail = id == null ? null : _library.byId(id);
    final appId = detail == null ? null : steamAppIdOf(detail);
    // Hidden under anything opened over the page (Manage Media, collection
    // sheets, remove confirm, launch error), like the other page peers.
    final covered =
        _media != null ||
        _manageMediaOpen ||
        _collectionOverlayOpen ||
        _pendingRemoveId != null ||
        _failure != null ||
        _settingsOpen ||
        _menuOpen;
    if (detail != null && appId != null && !covered) {
      game = gameAchievementsStatus(
        appId,
        _achievements.forApp(detail),
        sectionOpen: _detailAchievementsOpen,
      );
    }
    HomeScreen.achievementsPeerStatus = tab;
    HomeScreen.gameAchievementsPeerStatus = game;
    final next = (tab: tab, game: game);
    if (!Platform.isWindows || next == _sentAchievementsPeers) {
      return;
    }
    _sentAchievementsPeers = next;
    ScanTrace.write('achievements_peer tab=$tab game=$game');
    unawaited(WindowsNativeBridge.setAchievementsPeers(tab: tab, game: game));
  }


  /// Select the Achievements dock tab (GotoAchievementsIntent / Ally bare `C`).
  void _gotoAchievements() {
    if (_overlayOpen || _homeEditBlocks) {
      return;
    }
    _dockShowEpoch++;
    _cancelDockIdleTimer();
    _click(UiClick.page);
    setState(() {
      _tab = HomeTab.achievements;
      _folderTitle = null;
      _chipsFocused = false;
      _dockForced = true;
      _dockIdleHidden = false;
    });
    _scheduleDockIdleHide();
    _focusFirstForTab();
  }

  Future<void> _toggleFullscreen() async {
    await _window.toggleFullscreen();
    await _library.setWindowPrefs(_chromeWindowPrefs());
  }

  Future<void> _toggleBorderless() async {
    await _window.toggleBorderless();
    await _library.setWindowPrefs(_chromeWindowPrefs());
  }

  Future<void> _setFullscreenOnLaunch(bool enabled) async {
    await _library.setWindowPrefs(
      _chromeWindowPrefs(fullscreenOnLaunch: enabled),
    );
    if (Platform.isWindows) {
      await WindowsNativeBridge.setFullscreenOnLaunch(enabled);
    }
  }

  Future<void> _setRestoreOnExit(bool enabled) async {
    await _library.setWindowPrefs(_chromeWindowPrefs(restoreOnExit: enabled));
    if (Platform.isWindows) {
      await WindowsNativeBridge.setRestoreOnExit(enabled);
    }
  }

  Future<void> _setStartAtSignIn(bool enabled) async {
    await _library.setWindowPrefs(_chromeWindowPrefs(startAtSignIn: enabled));
    if (Platform.isWindows) {
      await _applyStartAtSignIn(enabled);
    }
  }

  Future<bool> _applyStartAtSignIn(bool enabled) {
    return WindowsNativeBridge.setAutostart(
      enabled: enabled,
      command: autostartCommand(Platform.resolvedExecutable),
    );
  }

  /// Native `settings-open` UIA peer Invoked (harness Settings reachability).
  Future<void> _openSettingsFromNative() async {
    if (!mounted) {
      return;
    }
    // Finish or cancel the media operation before opening another overlay.
    // A save keeps its session until the worker has durably replaced the file.
    if (_media != null) return;
    setState(() {
      _markMenuClosed();
      _settingsOpen = true;
    });
    RecentsFixtureDiagnostic.instance.open();
    _recentsDiagnostic(RecentsDiagnosticEvent.open);
  }

  /// Native `settings-autostart` peer Toggled; the runner already updated
  /// the Run value, so only persist the pref here.
  Future<void> _autostartChangedFromNative(bool enabled) async {
    if (!mounted) {
      return;
    }
    await _library.setWindowPrefs(_chromeWindowPrefs(startAtSignIn: enabled));
    if (mounted) {
      setState(() {});
    }
  }

  /// M64 Library UIA peer Invoked (see [LibraryPeerState]).
  void _libraryPeerFromNative(String action) {
    if (!mounted || _overlayOpen) {
      return;
    }
    switch (action) {
      case 'library':
        if (_tab != HomeTab.allApps) {
          _click(UiClick.select);
          _selectTab(HomeTab.allApps);
        }
      case 'open':
        final id = _focusedId;
        final title = id == null || _insideFolder
            ? null
            : _folderTitleForFocus(id);
        if (_tab == HomeTab.allApps && title != null) {
          _click(UiClick.select);
          _openFolder(title);
        }
      case 'previous':
        _pageLibraryGrid(-1);
      case 'next':
        _pageLibraryGrid(1);
      case 'back':
        if (_insideFolder) {
          _click(UiClick.back);
          if (!_returnToSearchFromCollection()) {
            _closeFolder();
          }
        }
    }
  }

  GridPager? _libraryPager(HomeDeckMetrics metrics, int total) {
    if (_tab != HomeTab.allApps) {
      return null;
    }
    return GridPager(
      total: total,
      columns: _insideFolder
          ? metrics.insideFolderColumns
          : metrics.libraryFolderColumns,
      rows: metrics.rows,
    );
  }

  /// Move focus one Library grid page back (-1) or forward (+1), keeping
  /// the row/column (page indicator chevrons and the UIA page peers).
  /// False when nothing moved (first / last page, overlay, move mode).
  bool _pageLibraryGrid(int delta) {
    if (_overlayOpen || _moveMode) {
      return false;
    }
    final metrics = HomeDeckMetrics.of(MediaQuery.sizeOf(context));
    final ids = _gridFocusableIds(metrics);
    final pager = _libraryPager(metrics, ids.length);
    if (pager == null || ids.isEmpty) {
      return false;
    }
    final from = ids.indexOf(_focusedId ?? '');
    final next = pager.pageJump(from, delta);
    if (next < 0 || next == from) {
      return false;
    }
    _click(UiClick.page);
    setState(() => _chipsFocused = false);
    _focusId(ids[next], click: false);
    return true;
  }

  LibraryPeerState _libraryPeerState(HomeDeckMetrics metrics) {
    if (_overlayOpen) {
      return const LibraryPeerState();
    }
    if (_tab != HomeTab.allApps) {
      return const LibraryPeerState(libraryTab: true);
    }
    final id = _focusedId;
    if (!_insideFolder) {
      final title = id == null ? null : _folderTitleForFocus(id);
      return LibraryPeerState(openFolder: title);
    }
    final title = _folderTitle!;
    final apps = _sectionByTitle(title)?.apps ?? const <AppRecord>[];
    final pager = _libraryPager(metrics, apps.length)!;
    final index = apps.indexWhere((app) => app.id == id);
    return LibraryPeerState(
      folderStatus: folderPageStatus(
        title: title,
        pager: pager,
        page: pager.pageOf(index),
        focusedName: index < 0 ? null : apps[index].displayName,
      ),
    );
  }

  LibraryPeerState? _sentLibraryPeers;

  void _syncLibraryPeers(HomeDeckMetrics metrics) {
    if (!Platform.isWindows) {
      return;
    }
    final state = _libraryPeerState(metrics);
    if (state == _sentLibraryPeers) {
      return;
    }
    _sentLibraryPeers = state;
    unawaited(WindowsNativeBridge.setLibraryPeers(state));
  }

  /// `game-art-state` UIA Name for the focused game on Home or inside a
  /// Library folder (`art=<source> hero=<yes|no> game=<name>`); empty hides
  /// the peer.
  String _gameArtPeerStatus() {
    if (_overlayOpen || !(_tab == HomeTab.home || _insideFolder)) {
      return '';
    }
    final focused = _focusedRecord;
    if (focused == null) {
      return '';
    }
    return gameArtStatus(focused.displayName, _library.artFor(focused));
  }

  /// Starts as hidden so an empty library never calls the runner for art.
  String _sentGameArtPeer = '';

  void _syncGameArtPeer() {
    final status = _gameArtPeerStatus();
    HomeScreen.gameArtPeerStatus = status;
    if (!Platform.isWindows || status == _sentGameArtPeer) {
      return;
    }
    _sentGameArtPeer = status;
    unawaited(WindowsNativeBridge.setGameArtPeer(status));
  }

  /// `recents-state` Name (`count=<n> first=<name>`), or empty (peers
  /// hidden) while Recents is inactive or not yet read from disk.
  String _recentsPeerStatus() {
    final recents = _library.recents;
    if (!recents.active || !recents.loaded) {
      return '';
    }
    return recentsStatus(_library.recentApps);
  }

  ({bool open, String status, bool drawer})? _sentRecentsPeers;

  void _syncRecentsPeers() {
    final status = _recentsPeerStatus();
    final next = (
      open: status.isNotEmpty && !_overlayOpen,
      status: status,
      drawer: _recentsOpen,
    );
    HomeScreen.recentsPeerStatus = status;
    final sent = _sentRecentsPeers ?? (open: false, status: '', drawer: false);
    if (!Platform.isWindows || next == sent) {
      return;
    }
    _sentRecentsPeers = next;
    ScanTrace.write(
      'recents_peer open=${next.open} status=${next.status} '
      'drawer=${next.drawer}',
    );
    unawaited(
      WindowsNativeBridge.setRecentsPeers(
        openVisible: next.open,
        status: next.status,
        drawerOpen: next.drawer,
      ),
    );
  }

  /// Same chrome path as F11 after a successful Home / Library launch.
  Future<void> _enterFullscreenOnLaunchIfEnabled() async {
    if (!_library.state.window.fullscreenOnLaunch) {
      return;
    }
    if (_window.isFullscreen) {
      return;
    }
    await _window.apply(true, _window.isBorderless);
    await _library.setWindowPrefs(_chromeWindowPrefs());
  }

  /// Runner waited on a tracked local process and restored chrome/foreground.
  Future<void> _gameExitedFromNative() async {
    _recentsDiagnostic(RecentsDiagnosticEvent.returnEntry);
    if (!mounted) {
      return;
    }
    await widget.music?.unduck();
    await _library.setWindowPrefs(_chromeWindowPrefs());
    if (mounted) {
      setState(() {});
      _achievementsReturned('game_exit');
      _recentsDiagnostic(RecentsDiagnosticEvent.returnDone);
    }
  }

  /// [fromRunner]: the runner's consumed Enter (WM_HOMEDECK_CONFIRM), which
  /// arrives exactly once per press.
  void _handleConfirm({bool fromRunner = false}) {
    final now = HomeScreen.confirmationClock();
    if (_musicPickerOpen) {
      // The runner / Shortcuts copies of one press are already folded by
      // [_isSecondConfirmOfPress], as for the Settings rows underneath.
      _musicPickerActivate();
      return;
    }
    if (_romBrowserOpen) {
      // M94: A in the ROM folder browser over Settings.
      _romBrowserActivate();
      return;
    }
    if (_retroSheetOpen) {
      // M97: A on the RetroAchievements sign-in sheet over Settings.
      _retroSheetActivate();
      return;
    }
    if (_media case final media?) {
      if (!fromRunner &&
          now.difference(_lastConfirm) < const Duration(milliseconds: 220)) {
        return;
      }
      _lastConfirm = now;
      if (media.closeSelected) {
        _closeMedia();
      } else {
        media.confirm();
      }
      return;
    }
    final bothFromRunner = fromRunner && _lastConfirmFromRunner;
    if (_gameSettings case final settings?
        when _failure == null && _pendingRemoveId == null) {
      // No copy of the press that opened the panel / keyboard may act. The
      // runner's Enter is consumed (one confirm per press), so after it a
      // short guard is enough and a quick next press acts (M82 Ally: an
      // Enter ~350ms after opening was dropped by the old 450ms guard).
      // Flutter key copies (no runner) keep the long echo guard.
      final guard = fromRunner
          ? const Duration(milliseconds: 150)
          : const Duration(milliseconds: 450);
      if (now.difference(_gameSettingsConfirmedAt) < guard) {
        return;
      }
      if (settings.entry != null) {
        // Keyboard: quick repeats are real presses, echoes are not.
        if (!bothFromRunner &&
            now.difference(_lastConfirm) < const Duration(milliseconds: 80)) {
          return;
        }
      } else if (!fromRunner &&
          now.difference(_lastConfirm) < const Duration(milliseconds: 220)) {
        return;
      }
      _lastConfirm = now;
      _lastConfirmFromRunner = fromRunner;
      _gameSettingsConfirm();
      return;
    }
    if (_naming != null && _failure == null) {
      // Same echo rule as the Search keyboard, and no copy of the press
      // that opened the keyboard may type on it.
      if (now.difference(_collectionConfirmedAt) <
          const Duration(milliseconds: 450)) {
        return;
      }
      if (!bothFromRunner &&
          now.difference(_lastConfirm) < const Duration(milliseconds: 80)) {
        return;
      }
      _lastConfirm = now;
      _lastConfirmFromRunner = fromRunner;
      _collectionConfirm();
      return;
    }
    if (_searchTakesInput && _search!.keyboardVisible) {
      // On-screen keyboard: quick repeats are real presses ("oo"); only an
      // echo of the same press is dropped. Stamping `_lastConfirm` keeps an
      // echo of Done from opening the first result. Two runner confirms are
      // two presses however close (native clicks no longer slow them down).
      if (!bothFromRunner &&
          now.difference(_lastConfirm) < const Duration(milliseconds: 80)) {
        return;
      }
      _lastConfirm = now;
      _lastConfirmFromRunner = fromRunner;
      _searchConfirm();
      return;
    }
    if (now.difference(_lastConfirm) < const Duration(milliseconds: 220)) {
      return;
    }
    _lastConfirm = now;
    _lastConfirmFromRunner = fromRunner;
    // Runner Enter reaches Dart twice on the detail page (launchFocused and
    // the unconsumed key); a late second copy must not re-run the action.
    if (now.difference(_detailConfirmedAt) <
        const Duration(milliseconds: 450)) {
      return;
    }
    // Same for a Search result: a late copy must not launch the tile that
    // got focus back when Search closed.
    if (now.difference(_searchConfirmedAt) <
        const Duration(milliseconds: 450)) {
      return;
    }
    // Same for Appearance rows: one Enter must cycle a value once.
    if (_appearancePanel != null &&
        now.difference(_appearanceConfirmedAt) <
        const Duration(milliseconds: 450)) {
      return;
    }
    // And for a collection sheet or a menu row: one Enter can reach Dart
    // up to three times, and a late copy must not act on the next sheet or
    // tile.
    if (now.difference(_collectionConfirmedAt) <
            const Duration(milliseconds: 450) ||
        now.difference(_menuConfirmedAt) <
            const Duration(milliseconds: 450)) {
      return;
    }
    if (_failure != null) {
      setState(() {
        _failure = null;
        _failureApp = null;
      });
      return;
    }
    if (_pendingRemoveId != null) {
      unawaited(_confirmRemove());
      return;
    }
    if (_collectionOverlayOpen) {
      _collectionConfirm();
      return;
    }
    if (_detailGameId != null) {
      _detailConfirmedAt = now;
      _runGameDetailAction(_detailAction);
      return;
    }
    if (_searchOpen) {
      _searchConfirm();
      return;
    }
    if (_notificationsOpen) {
      if (_failure == null && _pendingRemoveId == null) {
        _activateNotification(_notificationsFocus);
      }
      return;
    }
    if (_friendsOpen) {
      return;
    }
    if (_recentsOpen) {
      final recents = _library.recentApps;
      if (recents.isNotEmpty) {
        _launchRecent(recents[_recentsIndex.clamp(0, recents.length - 1)]);
      }
      return;
    }
    if (_widgetsOpen) {
      return;
    }
    if (_appearancePanel != null) {
      _appearanceConfirmedAt = now;
      _applyAppearanceRow(_appearanceRow, 0);
      return;
    }
    if (_manageMediaOpen) {
      return;
    }
    if (_menuOpen) {
      _activateMenuRow(now);
      return;
    }
    if (_settingsOpen) {
      // With no row focused (a fresh open) A does nothing: closing here
      // handed the next Down + Enter to the Library behind Settings.
      _whenSettingsReady(_activateSettingsRow);
      return;
    }
    if (_addOpen) {
      return;
    }
    if (_detailsOpen) {
      setState(() => _detailsOpen = false);
      return;
    }
    if (_moveMode) {
      setState(() => _moveMode = false);
      return;
    }
    if (_collectionReorder != null) {
      _dropCollectionReorder();
      return;
    }
    if (_tab == HomeTab.home && _chromeIndex != null) {
      _activateChrome();
      return;
    }
    if (_homeEditing) {
      _editConfirm();
      return;
    }
    final jumpBack = _jumpBackRecord;
    if (jumpBack != null) {
      // M76: A on a "Jump back in" card relaunches it (one launch, M72).
      _click(UiClick.select);
      _launch(jumpBack);
      return;
    }
    if (_tab == HomeTab.achievements) {
      _openFocusedAchievements();
      return;
    }
    if (_tab != HomeTab.home && _tab != HomeTab.allApps) {
      return;
    }
    final actionId = _focusedId;
    if (_tab == HomeTab.home &&
        actionId != null &&
        isXmbActionId(actionId)) {
      _click(UiClick.select);
      _runXmbAction(xmbActionName(actionId));
      return;
    }
    if (_focusedId == addTileId || isEmptySlotId(_focusedId ?? '')) {
      _click(UiClick.select);
      _addApp();
      return;
    }
    if (isNowPlayingId(_focusedId ?? '')) {
      _click(UiClick.select);
      unawaited(widget.music?.togglePause());
      return;
    }
    if (_tab == HomeTab.home && isCollectionSlotId(_focusedId)) {
      _openCollectionFromHome(_focusedId!);
      return;
    }
    if (isFolderFocusId(_focusedId ?? '')) {
      final title = _folderTitleForFocus(_focusedId!);
      if (title != null) {
        _click(UiClick.select);
        _openFolder(title);
      }
      return;
    }
    final focused = _focusedRecord;
    if (focused != null) {
      _click(UiClick.select);
      _launch(focused);
    }
  }

  bool _removeInFlight = false;

  Future<void> _confirmRemove() async {
    final id = _pendingRemoveId;
    if (id == null || _removeInFlight) return;
    _removeInFlight = true;
    final folder = _insideFolder ? _folderTitle : null;
    final before = folder == null ? null : _sectionByTitle(folder)?.apps;
    final index = before?.indexWhere((app) => app.id == id) ?? -1;
    try {
      // Keep Enter routed to confirmation until persistence finishes. A
      // second confirm cannot launch the tile exposed below the dialog.
      await _library.remove(id);
      if (!mounted) return;
      if (_pendingRemoveId == id) {
        setState(() => _pendingRemoveId = null);
      }
      if (index >= 0 &&
          _insideFolder &&
          _folderTitle == folder &&
          _focusedId == id) {
        final remaining = _sectionByTitle(folder!)?.apps ?? const <AppRecord>[];
        if (remaining.isNotEmpty) {
          // The next game takes the removed cell; at the end use the prior
          // game. Folder paging follows that real, surviving focus id.
          _focusId(
            remaining[index.clamp(0, remaining.length - 1)].id,
            click: false,
          );
        } else {
          setState(() => _focusedId = null);
        }
      }
      await _clearRemoveArmedAndSyncLaunch();
    } finally {
      _removeInFlight = false;
    }
  }

  Future<void> _clearRemoveArmedAndSyncLaunch() async {
    await WindowsNativeBridge.setRemoveArmed(false);
    if (!mounted) {
      return;
    }
    _syncNativeFocusedLaunch();
  }

  void _dismiss() {
    if (_musicPickerOpen) {
      _musicPickerBack();
      return;
    }
    if (_romBrowserOpen) {
      _romBrowserBack();
      return;
    }
    if (_retroSheetOpen) {
      _closeRetroSheet();
      return;
    }
    if (_media != null) {
      _closeMedia();
      return;
    }
    if (_failure != null) {
      setState(() {
        _failure = null;
        _failureApp = null;
      });
      return;
    }
    if (_pendingRemoveId != null) {
      setState(() => _pendingRemoveId = null);
      unawaited(_clearRemoveArmedAndSyncLaunch());
      return;
    }
    if (_gameSettings != null) {
      _click(UiClick.back);
      _gameSettingsBack();
      return;
    }
    if (_collectionOverlayOpen) {
      _collectionBack();
      return;
    }
    if (_detailGameId != null) {
      _click(UiClick.back);
      if (_detailAchievementsOpen && !_detailFromAchievements) {
        // Section opened from the page: B returns to the page.
        setState(() => _detailAchievementsOpen = false);
        _syncAchievementsPeers();
        return;
      }
      _closeGameDetail();
      return;
    }
    if (_searchOpen) {
      _searchBack();
      return;
    }
    if (_notificationsOpen) {
      _click(UiClick.back);
      _closeNotifications();
      return;
    }
    if (_friendsOpen) {
      _click(UiClick.back);
      setState(() => _friendsOpen = false);
      return;
    }
    if (_recentsOpen) {
      _click(UiClick.back);
      _closeRecents();
      return;
    }
    if (_widgetsOpen) {
      _click(UiClick.back);
      setState(() => _widgetsOpen = false);
      return;
    }
    if (_appearancePanel != null) {
      _click(UiClick.back);
      _closeAppearancePanel();
      return;
    }
    if (_manageMediaOpen) {
      _click(UiClick.back);
      setState(() => _manageMediaOpen = false);
      return;
    }
    if (_menuOpen) {
      _click(UiClick.back);
      setState(() => _markMenuClosed());
      return;
    }
    if (_settingsOpen) {
      _click(UiClick.back);
      setState(() => _settingsOpen = false);
      return;
    }
    if (_addOpen) {
      _click(UiClick.back);
      setState(() => _addOpen = false);
      return;
    }
    if (_detailsOpen) {
      _click(UiClick.back);
      setState(() => _detailsOpen = false);
      return;
    }
    if (_moveMode) {
      _click(UiClick.back);
      setState(() => _moveMode = false);
      return;
    }
    if (_homeEditing && _tab == HomeTab.home) {
      _click(UiClick.back);
      if (_editPickedId != null) {
        _cancelPicked();
      } else {
        _exitHomeEdit();
      }
      return;
    }
    if (_chromeIndex != null && _tab == HomeTab.home) {
      _click(UiClick.back);
      _leaveChrome();
      return;
    }
    if (_jumpBackRecord != null) {
      _click(UiClick.back);
      _exitJumpBack();
      return;
    }
    if (_collectionReorder != null) {
      _click(UiClick.back);
      _cancelCollectionReorder();
      return;
    }
    if (_insideFolder) {
      _click(UiClick.back);
      if (_returnToSearchFromCollection()) {
        return;
      }
      _closeFolder();
      return;
    }
    if (_tab == HomeTab.home && _homeLayout == 'xmb') {
      _xmbBack();
    }
  }

  void _openDetails() {
    if (_collectionOverlayOpen ||
        _gameSettings != null ||
        _collectionReorder != null) {
      return;
    }
    if (_tab == HomeTab.home &&
        !_overlayOpen &&
        (_homeEditing || _chromeIndex != null)) {
      // M79: the detail page has Play; edit mode and the chrome skip it.
      return;
    }
    if (_searchTakesInput) {
      _searchDetail();
      return;
    }
    if (_recentsOpen && _failure == null && _pendingRemoveId == null) {
      // Details on a Recents row: the drawer gives way to its detail page.
      final recents = _library.recentApps;
      if (recents.isNotEmpty) {
        final app = recents[_recentsIndex.clamp(0, recents.length - 1)];
        _closeRecents();
        _openGameDetail(app);
      }
      return;
    }
    if (_overlayOpen) {
      return;
    }
    final game = _jumpBackRecord ?? _focusedRecord;
    if (game != null) {
      _openGameDetail(game);
      return;
    }
    if (_openHomeCollectionOptions()) {
      return;
    }
    if (_focusedRecord == null &&
        !isNowPlayingId(_focusedId ?? '') &&
        !isFolderFocusId(_focusedId ?? '') &&
        !isEmptySlotId(_focusedId ?? '')) {
      return;
    }
    final collection = _insideFolder ? null : _focusedCollectionSection;
    if (collection != null) {
      _openCollectionOptions(collection.collectionId!);
      return;
    }
    setState(() => _detailsOpen = true);
  }

  /// M86: `-` / View on a Home collection tile opens its options.
  bool _openHomeCollectionOptions() {
    final id = _tab == HomeTab.home ? collectionIdOfSlot(_focusedId) : null;
    if (id == null || _library.homeCollection(_focusedId!) == null) {
      return false;
    }
    _openCollectionOptions(id);
    return true;
  }

  /// M68: full-screen detail page for [app] over the current tab. Tab,
  /// Home page, open folder and focused tile are left as they are, so B
  /// returns to the exact tile and page.
  ///
  /// [achievements] opens the page in its achievements section. From the
  /// Trophies tab ([sectionBackToPage] false) B goes straight back to the
  /// tab; from a notification (M85, true) the first B closes the section
  /// onto the page (Achievements action focused) and the second B returns
  /// to where the bell was opened.
  void _openGameDetail(
    AppRecord app, {
    bool achievements = false,
    bool sectionBackToPage = false,
  }) {
    if (_homeEditBlocks) {
      // M79: no detail page (Play, Achievements) while Home is in edit mode.
      ScanTrace.write('home_edit detail_blocked id=${app.id}');
      return;
    }
    _click(UiClick.select);
    final section = achievements && steamAppIdOf(app) != null;
    _snapshotGameFolder();
    setState(() {
      _detailGameId = app.id;
      _detailAction = section
          ? GameDetailAction.achievements
          : GameDetailAction.play;
      _detailAchievementsOpen = section;
      _detailFromAchievements = section && !sectionBackToPage;
      _detailAchIndex = 0;
    });
    // Store facts are read off-thread, and never while a scan is running.
    if (!_anyScanBusy) {
      _detailInfo.request(app);
      _achievements.request(app);
      // M97: no-op while signed out or for non-ROM games.
      _retro.refresh([app]);
    }
    _syncNativeFocusedLaunch();
    _syncGameDetailPeers();
    _syncAchievementsPeers();
  }

  void _closeGameDetail() {
    final id = _detailGameId;
    if (id == null) {
      return;
    }
    setState(() {
      _detailGameId = null;
      _detailAchievementsOpen = false;
      _detailFromAchievements = false;
    });
    if (_healFocusAfterGameSettings(id)) {
      _syncGameDetailPeers();
      _syncAchievementsPeers();
      return;
    }
    final focused = _focusedId;
    if (_tab == HomeTab.achievements) {
      // Opened from the Achievements tab: back to the same row.
      _syncNativeFocusedLaunch();
    } else if (_jumpBackRecord != null) {
      // Opened from the "Jump back in" strip: B returns to its card.
      _syncNativeFocusedLaunch();
    } else if (_tab == HomeTab.home && !_library.isOnHome(id)) {
      // Unpinned from the page: the Home tile is gone.
      _focusFirstForTab();
    } else if (focused != null) {
      _focusId(focused, click: false);
    } else {
      _syncNativeFocusedLaunch();
    }
    _syncGameDetailPeers();
    _syncAchievementsPeers();
  }

  void _moveGameDetail(TraversalDirection direction) {
    final app = _library.byId(_detailGameId ?? '');
    if (_detailAchievementsOpen && app != null) {
      final count = _achievements.forApp(app)?.total ?? 0;
      final delta = switch (direction) {
        TraversalDirection.up => -1,
        TraversalDirection.down => 1,
        _ => 0,
      };
      final next = (_detailAchIndex + delta).clamp(
        0,
        count == 0 ? 0 : count - 1,
      );
      if (next != _detailAchIndex) {
        _click(UiClick.move);
        setState(() => _detailAchIndex = next);
      }
      return;
    }
    final actions = app == null
        ? GameDetailAction.values
        : gameDetailActions(app);
    final from = actions.indexOf(_detailAction);
    final next = switch (direction) {
      TraversalDirection.left || TraversalDirection.up => from - 1,
      TraversalDirection.right || TraversalDirection.down => from + 1,
    }.clamp(0, actions.length - 1);
    if (next != from) {
      _click(UiClick.move);
      setState(() => _detailAction = actions[next]);
    }
  }

  void _runGameDetailAction(GameDetailAction action) {
    final id = _detailGameId;
    final app = id == null ? null : _library.byId(id);
    if (app == null) {
      _closeGameDetail();
      return;
    }
    if (_detailAction != action) {
      setState(() => _detailAction = action);
    }
    switch (action) {
      case GameDetailAction.play:
        // Same launch path as A on the tile (Recents, music duck, chrome).
        // The page stays up until the launch has reached the runner.
        if (_detailLaunching) {
          ScanTrace.write('detail_play_dropped busy');
          return;
        }
        _click(UiClick.select);
        unawaited(_playFromDetail(app));
      case GameDetailAction.pin:
        _click(UiClick.select);
        unawaited(_toggleGameDetailPin(app.id));
      case GameDetailAction.collection:
        _openCollectionPicker(app);
      case GameDetailAction.media:
        _openMedia(app);
      case GameDetailAction.settings:
        _openGameSettings(app, fromDetail: true);
      case GameDetailAction.remove:
        _click(UiClick.select);
        // Keep confirmation active while detail teardown restores tile focus.
        // Arm the runner before clearing its launch mirror.
        _showRemoveConfirmation(app.id);
        _closeGameDetail();
      case GameDetailAction.achievements:
        if (_detailAchievementsOpen) {
          return;
        }
        _click(UiClick.select);
        setState(() {
          _detailAchievementsOpen = true;
          _detailAchIndex = 0;
        });
        _syncAchievementsPeers();
      case GameDetailAction.back:
        _click(UiClick.back);
        _closeGameDetail();
    }
  }

  bool _detailLaunching = false;

  Future<void> _playFromDetail(AppRecord app) async {
    _detailLaunching = true;
    ScanTrace.write('detail_play_begin');
    // Busy only until the launch reaches the runner: the music duck and
    // fullscreen after it must not leave the next Play ignored. Runs once,
    // so a slow duck cannot close a page reopened in the meantime.
    var closed = false;
    void close() {
      if (closed) {
        return;
      }
      closed = true;
      _detailLaunching = false;
      ScanTrace.write('detail_play_launched');
      if (mounted && _detailGameId == app.id) {
        _closeGameDetail();
        // Opened from a Search result: the launch ends Search too.
        _closeSearch();
      }
    }

    try {
      await _launch(app, onLaunched: close);
    } finally {
      _detailLaunching = false;
    }
    close();
    ScanTrace.write('detail_play_end');
  }

  bool _detailPinBusy = false;

  Future<void> _toggleGameDetailPin(String id) async {
    if (_detailPinBusy) {
      return;
    }
    _detailPinBusy = true;
    try {
      if (_library.isOnHome(id)) {
        await _library.unpinFromHome(id);
      } else {
        await _library.pinToHome(id);
      }
    } finally {
      _detailPinBusy = false;
    }
    if (mounted) {
      _syncGameDetailPeers();
    }
  }

  /// M68 game detail UIA peer Invoked (`open` / `play` / `pin` / `back`).
  void _gameDetailPeerFromNative(String action) {
    if (!mounted || _media != null || _gameSettings != null) {
      return;
    }
    if (action == 'open') {
      final game = _focusedRecord;
      if (game != null && !_overlayOpen) {
        _openGameDetail(game);
      }
      return;
    }
    if (_detailGameId == null || _failure != null || _pendingRemoveId != null) {
      return;
    }
    switch (action) {
      case 'play':
        _runGameDetailAction(GameDetailAction.play);
      case 'pin':
        _runGameDetailAction(GameDetailAction.pin);
      case 'back':
        _runGameDetailAction(GameDetailAction.back);
    }
  }

  // -------------------------------------------------------------------
  // M82 Game settings.

  /// Opens the Game settings panel for [app] ([fromDetail]: over its
  /// detail page, B returns there; else over the tile, B returns to it).
  void _openGameSettings(AppRecord app, {bool fromDetail = false}) {
    if (_gameSettings != null || _media != null || _library.byId(app.id) == null) {
      return;
    }
    _gameSettingsConfirmedAt = HomeScreen.confirmationClock();
    _click(UiClick.select);
    if (_detailGameId == null) {
      _snapshotGameFolder();
    }
    setState(() {
      _markMenuClosed();
      _gameSettings = GameSettingsSession(
        gameId: app.id,
        fromDetail: fromDetail && _detailGameId == app.id,
      );
    });
    ScanTrace.write('game_settings_open id=${app.id}');
    _afterGameSettings();
  }

  void _afterGameSettings() {
    _syncNativeFocusedLaunch();
    _syncGameSettingsPeers();
    _syncGameDetailPeers();
    _syncMediaPeers();
  }

  /// B: closes the keyboard (nothing saved), else the panel.
  void _gameSettingsBack() {
    final settings = _gameSettings;
    if (settings == null) {
      return;
    }
    if (settings.entry != null) {
      setState(() => settings.entry = null);
      _syncGameSettingsPeers();
      return;
    }
    _closeGameSettings();
  }

  void _closeGameSettings() {
    final settings = _gameSettings;
    if (settings == null) {
      return;
    }
    setState(() => _gameSettings = null);
    ScanTrace.write('game_settings_close id=${settings.gameId}');
    if (_detailGameId == null || !settings.fromDetail) {
      if (!_healFocusAfterGameSettings(settings.gameId)) {
        final id = _focusedId;
        if (id != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _focusedId == id && !_overlayOpen) {
              _nodeFor(id).requestFocus();
            }
          });
        }
      }
    }
    _afterGameSettings();
  }

  /// After a game's settings changed under the focus (hidden, or moved to
  /// another folder): move focus to what is now on screen. True when focus
  /// moved.
  bool _healFocusAfterGameSettings(String id) {
    if (_jumpBackRecord != null) {
      return false;
    }
    final hidden = _library.isHidden(id) && !_library.state.showHiddenGames;
    if (_tab == HomeTab.home) {
      if (!hidden || _focusedId != id) {
        return false;
      }
      setState(() => _focusedId = null);
      _focusFirstForTab();
      return true;
    }
    final before = _gameFolderSnapshot;
    if (_tab != HomeTab.allApps ||
        !_insideFolder ||
        before == null ||
        !before.contains(id)) {
      return false;
    }
    final section = _sectionByTitle(_folderTitle!);
    if (section != null && section.apps.any((app) => app.id == id)) {
      return false;
    }
    if (section == null || section.apps.isEmpty) {
      _closeFolder();
      _focusFirstForTab();
      return true;
    }
    // The game that now holds its cell (the one before it at the end).
    final index = before.indexOf(id).clamp(0, section.apps.length - 1);
    final next = section.apps[index].id;
    // As Remove from collection: the cell's tile is rebuilt this frame, so
    // focus it once it is laid out.
    setState(() => _focusedId = next);
    _syncNativeFocusedLaunch();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _focusedId == next) {
        _focusId(next, click: false);
      }
    });
    return true;
  }

  /// Game ids of the open Library folder, taken when a detail page or the
  /// Game settings panel opens.
  List<String>? _gameFolderSnapshot;

  void _snapshotGameFolder() {
    final folder = _insideFolder ? _folderTitle : null;
    final section = folder == null ? null : _sectionByTitle(folder);
    _gameFolderSnapshot = section == null
        ? null
        : [for (final app in section.apps) app.id];
  }

  void _gameSettingsDirection(TraversalDirection direction) {
    final settings = _gameSettings!;
    final entry = settings.entry;
    if (entry != null) {
      if (entry.moveKey(direction)) {
        _click(UiClick.move);
        setState(() {});
        _syncGameSettingsPeers();
      }
      return;
    }
    final raw = _library.rawById(settings.gameId);
    if (raw == null) {
      _closeGameSettings();
      return;
    }
    final rows = gameSettingsRows(raw);
    final from = rows.indexOf(settings.row).clamp(0, rows.length - 1);
    switch (direction) {
      case TraversalDirection.up:
      case TraversalDirection.down:
        final next = (from + (direction == TraversalDirection.up ? -1 : 1))
            .clamp(0, rows.length - 1);
        if (next != from) {
          _click(UiClick.move);
          setState(() {
            settings.row = rows[next];
            settings.message = '';
          });
          _syncGameSettingsPeers();
        }
      case TraversalDirection.left:
      case TraversalDirection.right:
        _changeGameSettingsRow(
          settings.row,
          direction == TraversalDirection.left ? -1 : 1,
        );
    }
  }

  /// Left / Right on a row: folder steps, hide / maximized toggle, the
  /// working folder steps Default ↔ the game's own folder.
  void _changeGameSettingsRow(GameSettingsRow row, int delta) {
    final settings = _gameSettings;
    final app = settings == null ? null : _library.byId(settings.gameId);
    if (settings == null || app == null) {
      return;
    }
    final id = settings.gameId;
    switch (row) {
      case GameSettingsRow.folder:
        _click(UiClick.select);
        unawaited(
          _library.setGameFolder(
            id,
            nextGameFolder(app, gameFolderWire(app), delta),
          ),
        );
      case GameSettingsRow.hidden:
        _click(UiClick.select);
        unawaited(_library.setGameHidden(id, !_library.isHidden(id)));
      case GameSettingsRow.maximized:
        _click(UiClick.select);
        unawaited(
          _library.setGameMaximized(id, !_library.overridesFor(id).maximized),
        );
      case GameSettingsRow.workingDirectory:
        final own = _gameOwnFolder(id);
        if (own == null) {
          return;
        }
        _click(UiClick.select);
        final current = _library.overridesFor(id).workingDirectory;
        unawaited(
          _library.setGameWorkingDirectory(id, current == null ? own : null),
        );
      case GameSettingsRow.name:
      case GameSettingsRow.args:
      case GameSettingsRow.reset:
      case GameSettingsRow.back:
        return;
    }
    setState(() => settings.message = '');
    _syncGameSettingsPeers();
  }

  /// Folder of the game's exe / shortcut / ROM (the Right-on-row preset).
  String? _gameOwnFolder(String id) {
    final raw = _library.rawById(id);
    final target = raw?.targets[AppPlatform.windows];
    if (target == null) {
      return null;
    }
    final path = target.isEmulated
        ? (target.romPath ?? '')
        : target.value;
    final slash = path.lastIndexOf(RegExp(r'[\\/]'));
    return slash <= 0 ? null : path.substring(0, slash);
  }

  /// A on the panel: runs the row, or presses the keyboard key.
  void _gameSettingsConfirm() {
    final settings = _gameSettings;
    if (settings == null) {
      return;
    }
    final entry = settings.entry;
    if (entry != null) {
      _click(UiClick.select);
      if (entry.pressKey()) {
        _saveGameSettingsEntry();
      } else {
        setState(() {});
        _syncGameSettingsPeers();
      }
      return;
    }
    _runGameSettingsRow(settings.row);
  }

  void _runGameSettingsRow(GameSettingsRow row) {
    final settings = _gameSettings;
    final raw = settings == null ? null : _library.rawById(settings.gameId);
    if (settings == null || raw == null) {
      _closeGameSettings();
      return;
    }
    if (settings.row != row) {
      setState(() => settings.row = row);
    }
    final id = settings.gameId;
    final overrides = _library.overridesFor(id);
    switch (row) {
      case GameSettingsRow.name:
        _openGameSettingsEntry(
          GameTextField.name,
          _library.byId(id)?.displayName ?? raw.displayName,
        );
      case GameSettingsRow.args:
        if (gameLaunchKind(raw) == GameLaunchKind.store) {
          _click(UiClick.back);
          setState(() => settings.message = storeLaunchOptionsHint(raw));
          _syncGameSettingsPeers();
          return;
        }
        _openGameSettingsEntry(GameTextField.args, overrides.args ?? '');
      case GameSettingsRow.workingDirectory:
        _openGameSettingsEntry(
          GameTextField.workingDirectory,
          overrides.workingDirectory ?? '',
        );
      case GameSettingsRow.hidden:
      case GameSettingsRow.folder:
      case GameSettingsRow.maximized:
        _changeGameSettingsRow(row, 1);
      case GameSettingsRow.reset:
        _click(UiClick.select);
        unawaited(_library.resetGameSettings(id));
        setState(() => settings.message = 'Game settings reset');
        _syncGameSettingsPeers();
      case GameSettingsRow.back:
        _click(UiClick.back);
        _closeGameSettings();
    }
  }

  void _openGameSettingsEntry(GameTextField field, String text) {
    final settings = _gameSettings;
    if (settings == null) {
      return;
    }
    _gameSettingsConfirmedAt = HomeScreen.confirmationClock();
    _click(UiClick.select);
    setState(() {
      settings.entry = GameTextEntry(field: field, text: text);
      settings.message = '';
    });
    _syncGameSettingsPeers();
  }

  /// Done: saves the keyboard text into its setting (empty resets it).
  void _saveGameSettingsEntry() {
    final settings = _gameSettings;
    final entry = settings?.entry;
    if (settings == null || entry == null) {
      return;
    }
    _gameSettingsConfirmedAt = HomeScreen.confirmationClock();
    final id = settings.gameId;
    final text = entry.text.trim();
    switch (entry.field) {
      case GameTextField.name:
        unawaited(_library.setGameName(id, text));
      case GameTextField.args:
        unawaited(_library.setGameArgs(id, text));
      case GameTextField.workingDirectory:
        unawaited(_library.setGameWorkingDirectory(id, text));
    }
    ScanTrace.write('game_settings_saved field=${entry.field.name}');
    setState(() => settings.entry = null);
    _syncGameSettingsPeers();
    // The search index holds names / folders.
    _search?.reindex();
  }

  /// Physical keys while the panel keyboard is open.
  bool _onGameSettingsKey(KeyEvent event) {
    final entry = _gameSettings!.entry!;
    if (event.logicalKey == LogicalKeyboardKey.backspace) {
      setState(entry.backspace);
      _syncGameSettingsPeers();
      return true;
    }
    final keyboard = HardwareKeyboard.instance;
    final altGr = keyboard.isControlPressed && keyboard.isAltPressed;
    final character = event.character;
    if ((altGr || (!keyboard.isControlPressed && !keyboard.isAltPressed)) &&
        !keyboard.isMetaPressed &&
        character != null &&
        entry.accepts(character)) {
      setState(() => entry.type(character));
      _syncGameSettingsPeers();
      return true;
    }
    return false;
  }

  /// Runner hook letter / digit / symbol / Backspace while the panel
  /// keyboard is open.
  void _gameSettingsCharFromNative(String key) {
    final entry = _gameSettings!.entry!;
    if (key == 'back') {
      entry.backspace();
    } else if (entry.accepts(key)) {
      entry.type(key);
    } else {
      return;
    }
    setState(() {});
    _syncGameSettingsPeers();
  }

  void _gameSettingsKeyTap(int row, int col) {
    final entry = _gameSettings?.entry;
    if (entry == null) {
      return;
    }
    _click(UiClick.select);
    if (entry.pressAt(row, col)) {
      _saveGameSettingsEntry();
    } else {
      setState(() {});
      _syncGameSettingsPeers();
    }
  }

  /// M82 `game-settings-*` UIA peer Invoked.
  void _gameSettingsPeerFromNative(String action) {
    if (!mounted || _media != null) {
      return;
    }
    if (action == 'show-hidden') {
      unawaited(
        _library.setShowHiddenGames(!_library.state.showHiddenGames),
      );
      return;
    }
    if (action == 'open') {
      if (_gameSettings != null || _failure != null || _pendingRemoveId != null) {
        return;
      }
      final detail = _detailGameId == null ? null : _library.byId(_detailGameId!);
      if (detail != null && !_collectionOverlayOpen) {
        _openGameSettings(detail, fromDetail: true);
        return;
      }
      final game = _focusedRecord;
      if (game != null && !_overlayOpen) {
        _openGameSettings(game);
      }
      return;
    }
    final settings = _gameSettings;
    if (settings == null || _failure != null || _pendingRemoveId != null) {
      return;
    }
    if (action == 'done') {
      if (settings.entry != null) {
        _click(UiClick.select);
        _saveGameSettingsEntry();
      } else {
        _click(UiClick.back);
        _closeGameSettings();
      }
      return;
    }
    if (settings.entry != null) {
      return;
    }
    final row = switch (action) {
      'rename' => GameSettingsRow.name,
      'hide' => GameSettingsRow.hidden,
      'folder' => GameSettingsRow.folder,
      'args' => GameSettingsRow.args,
      'cwd' => GameSettingsRow.workingDirectory,
      'reset' => GameSettingsRow.reset,
      _ => null,
    };
    if (row == null) {
      return;
    }
    final raw = _library.rawById(settings.gameId);
    if (raw == null || !gameSettingsRows(raw).contains(row)) {
      return;
    }
    _runGameSettingsRow(row);
  }

  String _sentGameSettingsPeers = '';

  void _syncGameSettingsPeers() {
    final settings = _gameSettings;
    final raw = settings == null ? null : _library.rawById(settings.gameId);
    if (settings != null && raw == null) {
      // Removed while the panel was open.
      _closeGameSettings();
      return;
    }
    final effective = settings == null ? null : _library.byId(settings.gameId);
    final status = settings == null || raw == null || effective == null
        ? ''
        : gameSettingsStatus(
            session: settings,
            raw: raw,
            effective: effective,
            overrides: _library.overridesFor(settings.gameId),
          );
    HomeScreen.gameSettingsPeerStatus = status;
    final openVisible =
        settings == null &&
        _media == null &&
        _failure == null &&
        _pendingRemoveId == null &&
        ((_detailGameId != null && !_collectionOverlayOpen) ||
            (!_overlayOpen && _focusedRecord != null));
    final typing = settings?.entry != null;
    final showHiddenVisible = _settingsOpen && settings == null;
    final showHidden = _library.state.showHiddenGames;
    final signature =
        '$status|$openVisible|$typing|$showHiddenVisible|$showHidden';
    if (!Platform.isWindows || signature == _sentGameSettingsPeers) {
      return;
    }
    if (_sentGameSettingsPeers.isEmpty &&
        status.isEmpty &&
        !openVisible &&
        !showHiddenVisible) {
      // Nothing shown yet and nothing to show: never call the runner (an
      // empty library stays as quiet as before M82).
      return;
    }
    _sentGameSettingsPeers = signature;
    unawaited(
      WindowsNativeBridge.setGameSettingsPeers(
        openVisible: openVisible,
        status: status,
        typing: typing,
        showHiddenVisible: showHiddenVisible,
        showHidden: showHidden,
      ),
    );
  }

  Widget? _gameSettingsPanel(HomeDeckMetrics metrics) {
    final settings = _gameSettings;
    if (settings == null) {
      return null;
    }
    final raw = _library.rawById(settings.gameId);
    final effective = _library.byId(settings.gameId);
    if (raw == null || effective == null) {
      return null;
    }
    return GameSettingsPanel(
      session: settings,
      raw: raw,
      effective: effective,
      overrides: _library.overridesFor(settings.gameId),
      scale: metrics.scale,
      onRow: (row) {
        if (settings.row == row ||
            row == GameSettingsRow.reset ||
            row == GameSettingsRow.back) {
          _runGameSettingsRow(row);
        } else {
          _click(UiClick.move);
          setState(() => settings.row = row);
          _runGameSettingsRow(row);
        }
      },
      onKey: _gameSettingsKeyTap,
    );
  }

  void _onDetailInfo() {
    if (mounted) {
      setState(() {});
    }
  }

  void _openAppearancePanel(AppearancePanelKind kind) {
    setState(() {
      _markMenuClosed();
      _appearancePanel = kind;
      _appearanceRow = 0;
    });
    // Enter on a row must not ShellExecute the tile behind the panel.
    _syncNativeFocusedLaunch();
  }

  void _closeAppearancePanel() {
    if (_appearancePanel == null) {
      return;
    }
    setState(() => _appearancePanel = null);
    final id = _focusedId;
    if (id != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _focusedId == id && !_overlayOpen) {
          _nodeFor(id).requestFocus();
        }
      });
    }
    _syncNativeFocusedLaunch();
  }

  /// D-pad inside an Appearance panel: up / down choose a row, left /
  /// right change it.
  void _moveAppearance(TraversalDirection direction) {
    final kind = _appearancePanel!;
    final count = appearanceRows(kind, _library.state).length;
    switch (direction) {
      case TraversalDirection.up:
      case TraversalDirection.down:
        final next =
            (_appearanceRow + (direction == TraversalDirection.up ? -1 : 1))
                .clamp(0, count - 1);
        if (next != _appearanceRow) {
          _click(UiClick.move);
          setState(() => _appearanceRow = next);
        }
      case TraversalDirection.left:
        _applyAppearanceRow(_appearanceRow, -1);
      case TraversalDirection.right:
        _applyAppearanceRow(_appearanceRow, 1);
    }
  }

  void _applyAppearanceRow(int index, int delta) {
    final kind = _appearancePanel;
    if (kind == null) {
      return;
    }
    final rows = appearanceRows(kind, _library.state);
    if (index < 0 || index >= rows.length) {
      return;
    }
    final next = applyAppearanceRow(
      _library.state,
      kind,
      rows[index].id,
      delta,
    );
    if (next == null) {
      return;
    }
    _click(UiClick.select);
    unawaited(_library.updateAppearance((_) => next));
  }

  /// M71 `appearance-*` UIA peer Invoked (accent / blur / bgopacity /
  /// gradient / font / borders / icons / reset).
  void _appearancePeerFromNative(String action) {
    if (!mounted) {
      return;
    }
    final next = applyAppearancePeer(_library.state, action);
    if (next != null) {
      unawaited(_library.updateAppearance((_) => next));
    }
  }

  late final BorderColorCache _borderColors = BorderColorCache(
    reader: HomeScreen.borderColorReader,
  )..addListener(_onBorderColor);

  void _onBorderColor() {
    if (mounted) {
      setState(() {});
    }
  }

  /// Dynamic borders: the focused game's art colour once sampled. Sampling
  /// waits for art IO to be allowed (no scan running, M60).
  Color? _dynamicBorderColor(GameArt? art) {
    if (!_library.state.dynamicBorders || _focusedRecord == null) {
      return null;
    }
    final file = art?.artCover ?? art?.heroFile;
    if (file == null) {
      return null;
    }
    return _borderColors.colorFor(file.path, schedule: _library.art.active);
  }

  String _sentAppearancePeer = '';

  void _syncAppearancePeer(GameArt? focusedArt) {
    final appearance = HomeDeckAppearance.fromState(_library.state);
    final status = appearance.status(
      dynamicBorder: _dynamicBorderColor(focusedArt),
    );
    HomeScreen.appearancePeerStatus = status;
    if (!Platform.isWindows || status == _sentAppearancePeer) {
      return;
    }
    _sentAppearancePeer = status;
    unawaited(WindowsNativeBridge.setAppearancePeers(status));
  }

  static const _noGameDetailPeers = (open: false, status: '');

  /// Starts hidden so an empty library never calls the runner.
  ({bool open, String status}) _sentGameDetailPeers = _noGameDetailPeers;

  /// `game-detail-open` while a game tile is focused and nothing is open;
  /// `game-detail-state` (+ play / pin / back) while the page is open.
  void _syncGameDetailPeers() {
    final id = _detailGameId;
    final app = id == null ? null : _library.byId(id);
    if (id != null && app == null) {
      // Removed while the page was open (e.g. Delete → confirm).
      _closeGameDetail();
      return;
    }
    final status = app == null || _media != null || _gameSettings != null
        ? ''
        : gameDetailStatus(app, pinned: _library.isOnHome(app.id));
    final next = (
      open: app == null && !_overlayOpen && _focusedRecord != null,
      status: status,
    );
    HomeScreen.gameDetailPeerStatus = status;
    if (!Platform.isWindows || next == _sentGameDetailPeers) {
      return;
    }
    _sentGameDetailPeers = next;
    unawaited(
      WindowsNativeBridge.setGameDetailPeers(
        openVisible: next.open,
        status: next.status,
      ),
    );
  }

  Widget? _gameDetailPage(HomeDeckMetrics metrics) {
    final id = _detailGameId;
    final app = id == null ? null : _library.byId(id);
    if (app == null) {
      return null;
    }
    final info = _detailInfo.infoFor(app.id);
    return GameDetailPage(
      app: app,
      pinned: _library.isOnHome(app.id),
      selected: _detailAction,
      scale: metrics.scale,
      now: _now,
      art: _library.artFor(app),
      icon: _library.iconFile(app),
      info: info,
      lastPlayed: _lastPlayed(app, info),
      playTime: info?.playTime,
      heroStrong: _library.state.heroesEnabled,
      onAction: _runGameDetailAction,
      achievements: _achievements.forApp(app),
      achievementsOpen: _detailAchievementsOpen,
      achievementIndex: _detailAchIndex,
      retroLine: retroDetailLine(_retro.progressFor(app)),
    );
  }

  /// The newer of the store's last played and HomeDeck's own Recents entry
  /// (session end when tracked, else the launch).
  DateTime? _lastPlayed(AppRecord app, GameDetailInfo? info) {
    DateTime? recent;
    for (final entry in _library.recents.entries) {
      if (entry.id == app.id) {
        recent = entry.endedAt ?? entry.launchedAt;
        break;
      }
    }
    final store = info?.lastPlayed;
    if (recent == null) {
      return store;
    }
    if (store == null) {
      return recent;
    }
    return recent.isAfter(store) ? recent : store;
  }

  AppRecord? get _focusedRecord {
    final id = _focusedId;
    if (id == null ||
        id == addTileId ||
        isEmptySlotId(id) ||
        isNowPlayingId(id) ||
        isFolderFocusId(id)) {
      return null;
    }
    return _library.byId(id);
  }

  String get _selectedTitle {
    if (_friendsOpen) {
      return 'Friends';
    }
    if (_recentsOpen) {
      return 'Recents';
    }
    if (_widgetsOpen) {
      return 'Widgets';
    }
    final appearancePanel = _appearancePanel;
    if (appearancePanel != null) {
      return appearancePanel.title;
    }
    if (_manageMediaOpen) {
      return 'Manage Media';
    }
    if (_notificationsOpen) {
      return 'Notifications';
    }
    if (_searchOpen) {
      return 'Search';
    }
    final jumpBack = _jumpBackRecord;
    if (jumpBack != null) {
      return jumpBack.displayName;
    }
    if (_focusedId == addTileId) {
      return 'Add app';
    }
    if (isEmptySlotId(_focusedId ?? '')) {
      return 'Empty slot';
    }
    if (isNowPlayingId(_focusedId ?? '')) {
      return widget.music?.currentTitle ?? 'Now playing';
    }
    if (isFolderFocusId(_focusedId ?? '')) {
      return _folderTitleForFocus(_focusedId!) ?? 'Folder';
    }
    if (_insideFolder && _focusedRecord == null) {
      return _folderTitle ?? 'Library';
    }
    return _focusedRecord?.displayName ??
        _folderTitle ??
        (_tab == HomeTab.home
            ? 'Home'
            : _tab == HomeTab.allApps
            ? 'Library'
            : 'HomeDeck');
  }

  Future<void> _launch(AppRecord app, {VoidCallback? onLaunched}) async {
    if (_homeEditing) {
      // M79: nothing in edit mode can launch a game.
      ScanTrace.write('home_edit launch_blocked id=${app.id}');
      return;
    }
    if (_moveMode) {
      setState(() => _moveMode = false);
      return;
    }
    final outcome = await _library.launch(app.id);
    if (!mounted || outcome is LaunchInFlight) {
      return;
    }
    onLaunched?.call();
    if (outcome is LaunchSuccess) {
      _achievementsLaunched();
      await widget.music?.duck(launch: true);
      if (!mounted) {
        return;
      }
      // A short-lived local process can end during the audio fade. Native
      // exit handling already restored chrome; do not enter fullscreen
      // afterwards. Restore-off and pre-existing F11 keep their behavior.
      if (_library.state.window.restoreOnExit &&
          _library.recents.currentSessionEnded) {
        ScanTrace.write('launch_fullscreen_skipped_session_ended id=${app.id}');
        return;
      }
      await _enterFullscreenOnLaunchIfEnabled();
      return;
    }
    if (outcome is LaunchFailure) {
      // M82: the Game settings smoke asserts a bad working folder lands
      // here (an error toast), never a crash or hang.
      ScanTrace.write('launch_failure kind=${outcome.kind.name} id=${app.id}');
      setState(() {
        _failure = outcome;
        _failureApp = app.displayName;
      });
    }
  }

  Future<void> _addApp() async {
    if (_overlayOpen) {
      return;
    }
    if (Platform.isWindows) {
      // Ally Phase2: SendKeys 'a' is handled by WH_KEYBOARD_LL → WM_HOMEDECK_ADD
      // → runner GetOpenFileName → addPickedPath (see _addPickedPathFromNative).
      // Empty Add slots / Menu paths still one-shot pick here so tiles land
      // without Confirm on an in-app sheet. @82a5a20 failed because Shortcuts
      // never saw `a`, so this path never ran under the harness.
      final added = await _library.addFromPicker();
      if (!mounted || added == null) {
        return;
      }
      await _focusAddedApp(added);
      return;
    }
    setState(() => _addOpen = true);
    // Clear runner Enter target while the Add sheet owns Enter / Confirm.
    _syncNativeFocusedLaunch();
  }

  void _requestRemove() {
    if (_tab == HomeTab.home &&
        (_chromeIndex != null || _editBarIndex != null)) {
      // The grid tile is not the one with focus; never remove it unseen.
      return;
    }
    if (_homeEditing && _tab == HomeTab.home) {
      _editRemoveFocused();
      return;
    }
    if (_jumpBackRecord != null) {
      // The grid tile is not the one on screen; never remove it unseen.
      return;
    }
    final id = _focusedId;
    if (id == null ||
        id == addTileId ||
        isEmptySlotId(id) ||
        isNowPlayingId(id) ||
        isFolderFocusId(id)) {
      return;
    }
    if (_tab == HomeTab.home) {
      _library.unpinFromHome(id);
      return;
    }
    if (_removeFromOpenCollection()) {
      return;
    }
    _showRemoveConfirmation(id);
  }

  void _showRemoveConfirmation(String id) {
    setState(() => _pendingRemoveId = id);
    // A pointer/controller-opened dialog needs the same runner routing as
    // bare Delete: consume Enter as confirmation, never as a tile launch.
    unawaited(WindowsNativeBridge.setRemoveArmed(true));
    _syncNativeFocusedLaunch();
  }

  void _openFolder(String title) {
    // An explicit folder selection starts a new visit, even if the same
    // collection is opened again. Search installs its new return after opening.
    _dropSearchCollectionReturn();
    final section = _sectionByTitle(title);
    _cancelDockIdleTimer();
    _collectionHomeReturn = null;
    setState(() {
      _folderTitle = title;
      _dockForced = false;
      _chipsFocused = false;
      _moveMode = false;
      if (section != null && section.apps.isNotEmpty) {
        _focusedId = section.apps.first.id;
      }
    });
    final id = _focusedId;
    if (id != null) {
      _nodeFor(id).requestFocus();
    }
    _syncNativeFocusedLaunch();
  }

  /// After Rescan / import adds Library records, open the record's folder and
  /// focus the game tile so `_focusedRecord` / pin CTA / bare H resolve a real
  /// pinnable (M57-core) — not Library-root folder-only FocusNode soft.
  void _focusLibraryRecord(String id) {
    if (!mounted || _tab != HomeTab.allApps) {
      return;
    }
    if (_library.byId(id) == null) {
      return;
    }
    String? title;
    for (final section in _library.librarySections(_libraryMode)) {
      if (section.apps.any((app) => app.id == id)) {
        title = section.title;
        break;
      }
    }
    _cancelDockIdleTimer();
    setState(() {
      if (title != null) {
        _folderTitle = title;
      }
      _dockForced = false;
      _chipsFocused = false;
      _moveMode = false;
      _focusedId = id;
    });
    void request() {
      if (!mounted || _focusedId != id) {
        return;
      }
      _nodeFor(id).requestFocus();
      _syncNativeFocusedLaunch();
    }

    // Empty Library → folder interior (or root → interior) needs a frame for
    // AppTile FocusNodes before requestFocus sticks.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      request();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) {
          return;
        }
        request();
      });
    });
  }

  /// Prefer the first section's first app when import lands with no game
  /// focused (empty chrome or folder-only selection).
  void _focusFirstPinnableLibraryRecord() {
    if (!mounted || _tab != HomeTab.allApps || _library.apps.isEmpty) {
      return;
    }
    if (_focusedRecord != null) {
      return;
    }
    for (final section in _library.librarySections(_libraryMode)) {
      if (section.apps.isNotEmpty) {
        _focusLibraryRecord(section.apps.first.id);
        return;
      }
    }
    _focusLibraryRecord(_library.apps.first.id);
  }

  void _maybeFocusFirstPinnableAfterImport({required int added}) {
    if (added <= 0) {
      return;
    }
    _focusFirstPinnableLibraryRecord();
  }

  void _closeFolder() {
    _dropSearchCollectionReturn();
    final back = _collectionHomeReturn;
    if (back != null &&
        _openCollection?.collectionId == collectionIdOfSlot(back.slotId)) {
      _returnHomeFromCollection(back);
      return;
    }
    _collectionHomeReturn = null;
    final title = _folderTitle;
    setState(() {
      _folderTitle = null;
      _dockForced = false;
      _dockIdleHidden = false;
      if (title != null) {
        _focusedId = folderFocusId(title);
      }
    });
    _scheduleDockIdleHide();
    final id = _focusedId;
    if (id != null) {
      _nodeFor(id).requestFocus();
    }
    _syncNativeFocusedLaunch();
  }

  LibrarySection? _sectionByTitle(String title) {
    for (final section in _library.libraryFolders(_libraryMode)) {
      if (section.title == title) {
        return section;
      }
    }
    return null;
  }

  String? _folderTitleForFocus(String id) {
    for (final section in _library.libraryFolders(_libraryMode)) {
      if (folderFocusId(section.title) == id) {
        return section.title;
      }
    }
    return null;
  }

  void _onReorderDrop(String draggedId, String ontoId) {
    final from = _library.home.indexOf(draggedId);
    final to = isEmptySlotId(ontoId)
        ? emptySlotIndex(ontoId)
        : _library.home.indexOf(ontoId);
    if (from != null && to != null) {
      _library.swapHomeSlots(from, to);
    }
  }

  // M73 named collections.

  CollectionsStore get _collections => _library.collections;

  void _onCollections() {
    if (mounted) {
      setState(() {
        final held = _searchCollectionReturn;
        final visited = held != null &&
                _currentFolderCollectionId == held.collectionId
            ? _collections.byId(held.collectionId)
            : null;
        // Store events can rename the visited collection without going through
        // the naming sheet. Follow its identity before title-based rendering
        // and Back validation only while the current visit has that identity.
        if (_insideFolder && visited != null && _folderTitle != visited.name) {
          _folderTitle = visited.name;
        }
      });
      _syncCollectionPeers();
      // M87: collections are Search results.
      _search?.reindex();
    }
  }

  /// The collection folder that is open, or focused on the Library root.
  LibrarySection? get _focusedCollectionSection {
    if (_tab != HomeTab.allApps) {
      return null;
    }
    if (_insideFolder) {
      return _openCollection;
    }
    final id = _focusedId;
    final title = id == null || !isFolderFocusId(id)
        ? null
        : _folderTitleForFocus(id);
    final section = title == null ? null : _sectionByTitle(title);
    return section != null && section.isCollection ? section : null;
  }

  LibrarySection? get _openCollection {
    if (!_insideFolder) {
      return null;
    }
    final section = _sectionByTitle(_folderTitle!);
    return section != null && section.isCollection ? section : null;
  }

  /// Add to collection for [app]: the detail page's game or the focused
  /// tile. Row 0 is New collection.
  void _openCollectionPicker([AppRecord? app]) {
    if (_gameSettings != null) {
      return;
    }
    final id = _detailGameId;
    final game =
        app ??
        (id == null ? _jumpBackRecord ?? _focusedRecord : _library.byId(id));
    if (game == null || !_collections.loaded) {
      return;
    }
    _collectionConfirmedAt = HomeScreen.confirmationClock();
    _click(UiClick.select);
    setState(() {
      _markMenuClosed();
      _collectionPicker = (gameId: game.id, row: 0);
    });
    _afterCollectionOverlay();
  }

  /// New (empty) collection, named on the keyboard.
  void _openNaming({String? gameId}) {
    if (!_collections.loaded) {
      return;
    }
    _collectionConfirmedAt = HomeScreen.confirmationClock();
    _click(UiClick.select);
    setState(() {
      _markMenuClosed();
      _collectionPicker = null;
      _collectionOptions = null;
      _naming = CollectionNameEntry(
        placeholder: _collections.defaultName(),
        gameId: gameId,
      );
    });
    _afterCollectionOverlay();
  }

  void _openRename(String id) {
    final collection = _collections.byId(id);
    if (collection == null) {
      return;
    }
    _collectionConfirmedAt = HomeScreen.confirmationClock();
    _click(UiClick.select);
    setState(() {
      _markMenuClosed();
      _collectionOptions = null;
      _naming = CollectionNameEntry(
        placeholder: collection.name,
        renameId: id,
        text: collection.name,
      );
    });
    _afterCollectionOverlay();
  }

  void _askDeleteCollection(String id) {
    if (_collections.byId(id) == null) {
      return;
    }
    _collectionConfirmedAt = HomeScreen.confirmationClock();
    _click(UiClick.select);
    setState(() {
      _markMenuClosed();
      _collectionOptions = null;
      _collectionDeleteId = id;
    });
    _afterCollectionOverlay();
  }

  /// `-` / View on a collection folder: Rename / Delete.
  void _openCollectionOptions(String id) {
    _collectionConfirmedAt = HomeScreen.confirmationClock();
    _click(UiClick.select);
    setState(() => _collectionOptions = (id: id, row: 0));
    _afterCollectionOverlay();
  }

  void _closeCollectionOverlay() {
    setState(() {
      _collectionPicker = null;
      _collectionOptions = null;
      _naming = null;
      _collectionDeleteId = null;
      _collectionRemove = null;
    });
    _afterCollectionOverlay();
  }

  /// Enter mirror and peers follow every open / close.
  void _afterCollectionOverlay() {
    _syncNativeFocusedLaunch();
    _syncCollectionPeers();
    _syncGameDetailPeers();
    _syncSearchPeers();
  }

  /// A / Enter on the open collection sheet ([save]: the name peer saves
  /// whatever key is under the cursor).
  void _collectionConfirm({bool save = false}) {
    if (_collectionPicker != null) {
      _pickCollection();
    } else if (_collectionOptions case final options?) {
      final rows = _collectionOptionRows(options.id);
      switch (rows[options.row.clamp(0, rows.length - 1)]) {
        case 'rename':
          _openRename(options.id);
        case 'pin':
          _pinCollectionToHome(options.id);
        case 'unpin':
          _unpinCollectionFromHome(options.id);
        case 'reorder':
          _startCollectionReorder(options.id);
        default:
          _askDeleteCollection(options.id);
      }
    } else if (_naming case final naming?) {
      if (save) {
        _saveCollectionName();
        return;
      }
      _click(UiClick.select);
      final done = naming.pressKey();
      if (done) {
        _saveCollectionName();
      } else {
        setState(() {});
        _syncCollectionPeers();
      }
    } else if (_collectionDeleteId != null) {
      _confirmDeleteCollection();
    } else if (_collectionRemove != null) {
      _confirmRemoveFromCollection();
    }
  }

  /// B: close the sheet (the detail page or tile under it stays).
  void _collectionBack() {
    _click(UiClick.back);
    _closeCollectionOverlay();
  }

  void _collectionDirection(TraversalDirection direction) {
    if (_naming case final naming?) {
      if (naming.moveKey(direction)) {
        _click(UiClick.move);
        setState(() {});
        _syncCollectionPeers();
      }
      return;
    }
    final delta = switch (direction) {
      TraversalDirection.up || TraversalDirection.left => -1,
      TraversalDirection.down || TraversalDirection.right => 1,
    };
    if (_collectionPicker case final picker?) {
      final next = (picker.row + delta).clamp(
        0,
        _collections.collections.length,
      );
      if (next != picker.row) {
        _click(UiClick.move);
        setState(() => _collectionPicker = (gameId: picker.gameId, row: next));
        _syncCollectionPeers();
      }
    } else if (_collectionOptions case final options?) {
      final next = (options.row + delta).clamp(
        0,
        _collectionOptionRows(options.id).length - 1,
      );
      if (next != options.row) {
        _click(UiClick.move);
        setState(() => _collectionOptions = (id: options.id, row: next));
        _syncCollectionPeers();
      }
    }
  }

  /// Picker row [index] (default: the selected one). New collection opens
  /// the keyboard; a collection takes the game in, or out when it is
  /// already there.
  void _pickCollection([int? index]) {
    final picker = _collectionPicker;
    if (picker == null) {
      return;
    }
    final row = index ?? picker.row;
    if (row <= 0) {
      _openNaming(gameId: picker.gameId);
      return;
    }
    final all = _collections.collections;
    if (row > all.length) {
      return;
    }
    final collection = all[row - 1];
    _collectionConfirmedAt = HomeScreen.confirmationClock();
    _click(UiClick.select);
    if (collection.gameIds.contains(picker.gameId)) {
      setState(() {
        _collectionPicker = null;
        _collectionRemove = (
          collectionId: collection.id,
          gameId: picker.gameId,
        );
      });
      _afterCollectionOverlay();
      return;
    }
    _collections.add(collection.id, picker.gameId);
    _closeCollectionOverlay();
  }

  void _saveCollectionName() {
    final entry = _naming;
    if (entry == null) {
      return;
    }
    _collectionConfirmedAt = HomeScreen.confirmationClock();
    _click(UiClick.select);
    final renameId = entry.renameId;
    String? focusTitle;
    if (renameId != null) {
      final old = _collections.byId(renameId)?.name;
      final name = _collections.rename(renameId, entry.result);
      if (name != null && old != null) {
        if (_folderTitle == old) {
          _folderTitle = name;
        }
        if (_focusedId == folderFocusId(old)) {
          focusTitle = name;
        }
      }
    } else {
      final created = _collections.create(entry.result, gameId: entry.gameId);
      if (created != null &&
          entry.gameId == null &&
          _tab == HomeTab.allApps &&
          !_insideFolder) {
        focusTitle = created.name;
      }
    }
    _closeCollectionOverlay();
    if (focusTitle != null) {
      final id = folderFocusId(focusTitle);
      setState(() => _focusedId = id);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _focusedId == id) {
          _focusId(id, click: false);
        }
      });
    }
  }

  void _confirmDeleteCollection() {
    final id = _collectionDeleteId;
    final collection = id == null ? null : _collections.byId(id);
    if (collection == null) {
      _closeCollectionOverlay();
      return;
    }
    _collectionConfirmedAt = HomeScreen.confirmationClock();
    _click(UiClick.select);
    final folderId = folderFocusId(collection.name);
    final wasFocused =
        _focusedId == folderId || _folderTitle == collection.name;
    final index = _tab == HomeTab.allApps && wasFocused
        ? _rootFolderIds().indexOf(folderId)
        : -1;
    // M86: its Home slot goes with it (LibraryController drops it).
    final slotId = collectionSlotId(collection.id);
    final slot = _library.home.indexOf(slotId);
    _collections.delete(collection.id);
    if (_folderTitle == collection.name) {
      _folderTitle = null;
    }
    if (collectionIdOfSlot(_collectionHomeReturn?.slotId) == collection.id) {
      _collectionHomeReturn = null;
    }
    _closeCollectionOverlay();
    // Deletion returns to Search with the stale collection result removed.
    if (_searchCollectionReturn?.collectionId == collection.id &&
        _returnToSearchFromCollection()) {
      return;
    }
    if (slot != null) {
      _collectionHomeTrace('unpin', 'id=${collection.id} from=delete slot=$slot');
      _afterHomeCollectionGone(slotId, slot);
    }
    if (index >= 0) {
      final ids = _rootFolderIds();
      if (ids.isNotEmpty) {
        final next = ids[index.clamp(0, ids.length - 1)];
        setState(() => _focusedId = next);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _focusedId == next) {
            _focusId(next, click: false);
          }
        });
      }
    }
  }

  // ---- M86: collections on Home, and reorder inside a collection ----

  /// The Library folder of collection [id] (its shown games), or null.
  LibrarySection? _collectionSection(String id) {
    for (final section in _library.collectionSections()) {
      if (section.collectionId == id) {
        return section;
      }
    }
    return null;
  }

  /// Options sheet rows for collection [id]: Rename, Pin / Unpin, Reorder
  /// (two or more games), Delete.
  List<String> _collectionOptionRows(String id) => [
    'rename',
    _library.isCollectionOnHome(id) ? 'unpin' : 'pin',
    if ((_collectionSection(id)?.apps.length ?? 0) > 1) 'reorder',
    'delete',
  ];

  /// The collection Home focus or Library focus is on: a Home collection
  /// tile, or a collection folder focused on the Library root / open.
  String? get _focusedCollectionId {
    if (_tab == HomeTab.home) {
      final id = _focusedId;
      if (_jumpBackRecord != null ||
          _chromeIndex != null ||
          _editBarIndex != null ||
          id == null ||
          _library.homeCollection(id) == null) {
        return null;
      }
      return collectionIdOfSlot(id);
    }
    return _focusedCollectionSection?.collectionId;
  }

  /// Tile menu Pin / Unpin for the focused collection, or null.
  VoidCallback? _menuCollectionPin({required bool pin}) {
    final id = _focusedCollectionId;
    if (id == null || !_collections.loaded) {
      return null;
    }
    final on = _library.isCollectionOnHome(id);
    if (pin && !on) {
      return () => _pinCollectionToHome(id);
    }
    if (!pin && on) {
      return () => _unpinCollectionFromHome(id);
    }
    return null;
  }

  /// Tile menu Reorder games (Library, two or more games), or null.
  VoidCallback? _menuCollectionReorder() {
    final section = _focusedCollectionSection;
    if (section == null || section.apps.length < 2) {
      return null;
    }
    return () => _startCollectionReorder(section.collectionId!);
  }

  void _collectionHomeTrace(String action, String detail) {
    _collectionHomeLast = action;
    final event = action.startsWith('reorder')
        ? 'collection_$action'
        : 'collection_home_$action';
    ScanTrace.write('$event $detail');
  }

  /// Closes the tile menu / options sheet a collection action ran from.
  void _closeForCollectionAction() {
    _collectionConfirmedAt = HomeScreen.confirmationClock();
    _click(UiClick.select);
    setState(() {
      _markMenuClosed();
      _collectionOptions = null;
    });
    _afterCollectionOverlay();
  }

  /// Pin collection [id] to Home (first empty slot). Focus stays where it
  /// was (the folder in the Library).
  void _pinCollectionToHome(String id) {
    if (_collections.byId(id) == null || _library.isCollectionOnHome(id)) {
      return;
    }
    _closeForCollectionAction();
    unawaited(_library.pinCollectionToHome(id));
    final slot = _library.home.indexOf(collectionSlotId(id));
    _collectionHomeTrace('pin', 'id=$id slot=${slot ?? -1}');
    _syncCollectionHomePeers();
  }

  /// Unpin collection [id] from Home (the collection stays in the
  /// Library).
  void _unpinCollectionFromHome(String id) {
    final slotId = collectionSlotId(id);
    final slot = _library.home.indexOf(slotId);
    if (slot == null) {
      return;
    }
    _closeForCollectionAction();
    unawaited(_library.unpinCollectionFromHome(id));
    _collectionHomeTrace(
      'unpin',
      'id=$id from=${_tab == HomeTab.home ? 'home' : 'library'} slot=$slot',
    );
    _afterHomeCollectionGone(slotId, slot);
    _syncCollectionHomePeers();
  }

  /// A collection tile left Home (unpin, delete): Home focus moves to the
  /// emptied cell (Standard) or a neighbour (Carousel / XMB).
  void _afterHomeCollectionGone(String slotId, int? slot) {
    if (_homeGameFocus == slotId) {
      _homeGameFocus = null;
    }
    if (_tab != HomeTab.home || _focusedId != slotId) {
      return;
    }
    if (!_homeLayoutHasContent) {
      setState(() => _focusedId = null);
      _syncNativeFocusedLaunch();
      return;
    }
    if (_homeLayout == 'standard') {
      if (slot != null) {
        _focusId(emptySlotId(slot), click: false);
      }
    } else {
      _healHomeLayoutFocus(click: false);
    }
  }

  /// A on a Home collection tile: open its folder in the Library. B (or
  /// the breadcrumb) from that folder comes back to this tile.
  void _openCollectionFromHome(String slotId) {
    final section = _library.homeCollection(slotId);
    if (section == null || _overlayOpen || _tab != HomeTab.home) {
      return;
    }
    // A late copy of this Enter must not launch the folder's first game.
    _collectionConfirmedAt = HomeScreen.confirmationClock();
    _click(UiClick.select);
    _homeGameFocus = slotId;
    final back = (slotId: slotId, xmbCategory: _xmbCategoryId);
    setState(() {
      _tab = HomeTab.allApps;
      _chipsFocused = false;
      _focusedId = null;
      _jumpBackId = null;
    });
    _openFolder(section.title);
    _collectionHomeReturn = back;
    _collectionHomeTrace(
      'open',
      'id=${section.collectionId} games=${section.apps.length} '
          'layout=$_homeLayout',
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final id = _focusedId;
      if (mounted && id != null && _insideFolder) {
        _focusId(id, click: false);
      }
    });
    _syncNativeFocusedLaunch();
    _syncCollectionHomePeers();
  }

  /// B from a collection opened on Home: back to the same Home tile.
  void _returnHomeFromCollection(({String slotId, String xmbCategory}) back) {
    _collectionHomeReturn = null;
    final onHome = _library.home.contains(back.slotId);
    _collectionHomeTrace(
      'back',
      'id=${collectionIdOfSlot(back.slotId)} on_home=${onHome ? 'yes' : 'no'}',
    );
    _dockShowEpoch++;
    setState(() {
      _tab = HomeTab.home;
      _folderTitle = null;
      _dockForced = false;
      _dockIdleHidden = false;
      _chipsFocused = false;
      _focusedId = onHome ? back.slotId : null;
      if (_homeLayout == 'xmb' && _xmbCategoryId != back.xmbCategory) {
        _xmbCategoryId = back.xmbCategory;
        _xmbFocusEpoch++;
      }
    });
    _scheduleDockIdleHide();
    if (onHome) {
      _homeGameFocus = back.slotId;
    }
    void land() {
      if (!mounted || _tab != HomeTab.home) {
        return;
      }
      if (!onHome) {
        _focusFirstForTab();
      } else if (_homeLayout == 'standard') {
        _focusId(back.slotId, click: false);
      } else {
        _healHomeLayoutFocus(prefer: back.slotId);
      }
    }

    land();
    // Home's grid mounts in the next frame; focus its node once it has.
    WidgetsBinding.instance.addPostFrameCallback((_) => land());
    _syncNativeFocusedLaunch();
    _syncCollectionHomePeers();
  }

  /// Reorder collection [id]: opens its folder (when not open) and carries
  /// the focused game (else the first). D-pad moves it, A drops, B puts
  /// the old order back.
  void _startCollectionReorder(String id) {
    final section = _collectionSection(id);
    final collection = _collections.byId(id);
    if (section == null || collection == null || section.apps.length < 2) {
      return;
    }
    final inside = _openCollection?.collectionId == id;
    final game = inside && section.apps.any((app) => app.id == _focusedId)
        ? _focusedId!
        : section.apps.first.id;
    final fromHome = _tab == HomeTab.home && _focusedId == collectionSlotId(id)
        ? (slotId: collectionSlotId(id), xmbCategory: _xmbCategoryId)
        : null;
    _closeForCollectionAction();
    if (!inside) {
      setState(() {
        _tab = HomeTab.allApps;
        _chipsFocused = false;
      });
      _openFolder(section.title);
      _collectionHomeReturn = fromHome;
    }
    setState(() {
      _focusedId = game;
      _collectionReorder = (
        collectionId: id,
        gameId: game,
        before: List<String>.of(collection.gameIds),
      );
    });
    final at = section.apps.indexWhere((app) => app.id == game);
    _collectionHomeTrace(
      'reorder_start',
      'id=$id at=${at + 1}/${section.apps.length}',
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _collectionReorder != null && _focusedId == game) {
        _nodeFor(game).requestFocus();
      }
    });
    _syncNativeFocusedLaunch();
    _syncCollectionHomePeers();
  }

  /// D-pad while reordering: the carried game moves one place (a row with
  /// Up / Down) and the folder shows the new order.
  void _moveCollectionReorder(
    TraversalDirection direction,
    HomeDeckMetrics metrics,
  ) {
    final reorder = _collectionReorder!;
    final open = _openCollection;
    final collection = _collections.byId(reorder.collectionId);
    if (open == null ||
        open.collectionId != reorder.collectionId ||
        collection == null) {
      _cancelCollectionReorder();
      return;
    }
    final shown = [for (final app in open.apps) app.id];
    final from = shown.indexOf(reorder.gameId);
    if (from < 0) {
      _cancelCollectionReorder();
      return;
    }
    final columns = metrics.insideFolderColumns;
    final to = switch (direction) {
      TraversalDirection.left => from - 1,
      TraversalDirection.right => from + 1,
      TraversalDirection.up => from - columns,
      TraversalDirection.down => from + columns,
    };
    if (to < 0 || to >= shown.length) {
      return;
    }
    _collections.reorder(
      reorder.collectionId,
      movedInCollection(collection.gameIds, shown, reorder.gameId, to),
    );
    _click(UiClick.move);
    _collectionHomeTrace(
      'reorder_move',
      'id=${reorder.collectionId} from=${from + 1} to=${to + 1}',
    );
    setState(() => _focusedId = reorder.gameId);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _focusedId == reorder.gameId) {
        _nodeFor(reorder.gameId).requestFocus();
      }
    });
    _syncCollectionHomePeers();
  }

  /// A / Enter while reordering: keep the new order.
  void _dropCollectionReorder() {
    final reorder = _collectionReorder;
    if (reorder == null) {
      return;
    }
    // A late copy of this Enter must not launch the game under focus.
    _collectionConfirmedAt = HomeScreen.confirmationClock();
    _click(UiClick.select);
    setState(() => _collectionReorder = null);
    final order = _collections.byId(reorder.collectionId)?.gameIds;
    final shown = [for (final app in _openCollection?.apps ?? const []) app.id];
    final changed =
        order != null && order.join('\n') != reorder.before.join('\n');
    _collectionHomeTrace(
      'reorder_drop',
      'id=${reorder.collectionId} '
          'at=${shown.indexOf(reorder.gameId) + 1}/${shown.length} '
          'changed=${changed ? 'yes' : 'no'}',
    );
    _syncNativeFocusedLaunch();
    _syncCollectionHomePeers();
  }

  /// B while reordering (or leaving the collection): the order from
  /// before the Reorder comes back.
  void _cancelCollectionReorder() {
    final reorder = _collectionReorder;
    if (reorder == null) {
      return;
    }
    setState(() => _collectionReorder = null);
    final current = _collections.byId(reorder.collectionId)?.gameIds;
    if (current != null) {
      _collections.reorder(reorder.collectionId, [
        for (final id in reorder.before)
          if (current.contains(id)) id,
        for (final id in current)
          if (!reorder.before.contains(id)) id,
      ]);
    }
    _collectionHomeTrace('reorder_cancel', 'id=${reorder.collectionId}');
    _syncNativeFocusedLaunch();
    _syncCollectionHomePeers();
  }

  /// `collection-home-*` UIA peer Invoked.
  void _collectionHomePeerFromNative(String action) {
    if (!mounted || !_collections.loaded || _media != null) {
      return;
    }
    final blocked = _failure != null || _pendingRemoveId != null;
    switch (action) {
      case 'drop':
        if (_collectionReorder != null && !_overlayOpen) {
          _dropCollectionReorder();
        }
        return;
      case 'cancel':
        if (_collectionReorder != null && !_overlayOpen) {
          _cancelCollectionReorder();
        }
        return;
    }
    if (blocked ||
        _collectionReorder != null ||
        (_overlayOpen && _collectionOptions == null && !_menuOpen)) {
      return;
    }
    final id = _collectionOptions?.id ?? _focusedCollectionId;
    if (id == null) {
      return;
    }
    switch (action) {
      case 'pin':
        _pinCollectionToHome(id);
      case 'unpin':
        _unpinCollectionFromHome(id);
      case 'open':
        if (!_overlayOpen && !_homeEditing && _tab == HomeTab.home) {
          _openCollectionFromHome(collectionSlotId(id));
        }
      case 'reorder':
        _startCollectionReorder(id);
    }
  }

  /// `collection-home-state` Name, or empty while the collections file is
  /// not read (cold empty library, scans) or a full-screen page hides
  /// collection peers.
  String _collectionHomeStatusNow() {
    if (!_collections.active || !_collections.loaded || _collectionPeersHidden) {
      return '';
    }
    final id = _focusedCollectionId;
    final reorder = _collectionReorder;
    final open = _openCollection;
    final section = reorder != null
        ? open
        : id == null
        ? null
        : _collectionSection(id);
    final shown = [for (final app in section?.apps ?? const []) app.id];
    return collectionHomeStatus(
      slots: _library.home.slots,
      focusId: reorder?.collectionId ?? id,
      where: _tab == HomeTab.home
          ? 'home'
          : _insideFolder
          ? 'folder'
          : _tab == HomeTab.allApps
          ? 'library'
          : 'none',
      pinned: (reorder?.collectionId ?? id) == null
          ? null
          : _library.isCollectionOnHome(reorder?.collectionId ?? id!),
      movingIndex: reorder == null ? null : shown.indexOf(reorder.gameId) + 1,
      order: [for (final app in section?.apps ?? const []) app.displayName],
      last: _collectionHomeLast,
    );
  }

  ({
    String status,
    bool pin,
    bool unpin,
    bool open,
    bool reorder,
    bool reordering,
  })?
  _sentCollectionHomePeers;

  void _syncCollectionHomePeers() {
    if (!mounted) {
      return;
    }
    final status = _collectionHomeStatusNow();
    HomeScreen.collectionHomePeerStatus = status;
    final on = status.isNotEmpty;
    final reordering = on && _collectionReorder != null;
    final free = on && !reordering && !_overlayOpen;
    final id = _focusedCollectionId;
    final pinned = id != null && _library.isCollectionOnHome(id);
    final next = (
      status: status,
      pin: free && id != null && !pinned,
      unpin: free && id != null && pinned,
      open: free && !_homeEditing && _tab == HomeTab.home && id != null,
      reorder:
          free &&
          _tab == HomeTab.allApps &&
          (_focusedCollectionSection?.apps.length ?? 0) > 1,
      reordering: reordering,
    );
    if (!Platform.isWindows || next == _sentCollectionHomePeers) {
      return;
    }
    if (_sentCollectionHomePeers == null && status.isEmpty) {
      return;
    }
    _sentCollectionHomePeers = next;
    unawaited(
      WindowsNativeBridge.setCollectionHomePeers(
        status: next.status,
        pin: next.pin,
        unpin: next.unpin,
        open: next.open,
        reorder: next.reorder,
        reordering: next.reordering,
      ),
    );
  }

  List<String> _rootFolderIds() => [
    for (final section in _library.libraryFolders(_libraryMode))
      folderFocusId(section.title),
    if (_library.apps.isNotEmpty) addTileId,
  ];

  /// Takes [gameId] out of collection [id]; inside that folder focus moves
  /// to the game that takes its place.
  void _leaveCollection(String id, String gameId) {
    final open = _openCollection;
    final before = open?.collectionId == id
        ? [for (final app in open!.apps) app.id]
        : const <String>[];
    _collections.remove(id, gameId);
    if (_focusedId != gameId || !before.contains(gameId)) {
      return;
    }
    final index = before.indexOf(gameId);
    final rest = [
      for (final other in before)
        if (other != gameId) other,
    ];
    if (rest.isEmpty) {
      setState(() => _focusedId = null);
      _syncNativeFocusedLaunch();
      return;
    }
    final next = rest[index.clamp(0, rest.length - 1)];
    setState(() => _focusedId = next);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _focusedId == next) {
        _focusId(next, click: false);
      }
    });
  }

  /// Delete / `collection-remove` inside a collection: asks to take the
  /// focused game out of it (it stays in the Library). False outside one.
  bool _removeFromOpenCollection() {
    final open = _openCollection;
    final app = _focusedRecord;
    if (open == null ||
        app == null ||
        !open.apps.any((other) => other.id == app.id)) {
      return false;
    }
    _collectionConfirmedAt = HomeScreen.confirmationClock();
    _click(UiClick.select);
    setState(() {
      _markMenuClosed();
      _collectionRemove = (collectionId: open.collectionId!, gameId: app.id);
    });
    _afterCollectionOverlay();
    return true;
  }

  void _confirmRemoveFromCollection() {
    final remove = _collectionRemove;
    if (remove == null) {
      return;
    }
    _collectionConfirmedAt = HomeScreen.confirmationClock();
    _click(UiClick.back);
    _closeCollectionOverlay();
    if (_collections.byId(remove.collectionId) != null) {
      _leaveCollection(remove.collectionId, remove.gameId);
    }
    _syncCollectionPeers();
  }

  /// Physical keys while the name keyboard is open.
  bool _onNamingKey(KeyEvent event) {
    final naming = _naming!;
    if (event.logicalKey == LogicalKeyboardKey.backspace) {
      setState(naming.backspace);
      _syncCollectionPeers();
      return true;
    }
    final keyboard = HardwareKeyboard.instance;
    if (!keyboard.isControlPressed &&
        !keyboard.isAltPressed &&
        !keyboard.isMetaPressed &&
        isSearchTypeable(event.character)) {
      setState(() => naming.type(event.character!));
      _syncCollectionPeers();
      return true;
    }
    return false;
  }

  /// Runner hook letter / digit / space / Backspace while naming.
  void _namingCharFromNative(String key) {
    final naming = _naming!;
    if (key == 'back') {
      naming.backspace();
    } else if (isSearchTypeable(key)) {
      naming.type(key);
    } else {
      return;
    }
    setState(() {});
    _syncCollectionPeers();
  }

  /// M73 collection UIA peer Invoked.
  void _collectionsPeerFromNative(String action) {
    if (!mounted || !_collections.loaded || _media != null) {
      return;
    }
    final blocked = _failure != null || _pendingRemoveId != null;
    switch (action) {
      case 'add':
        if (!_collectionOverlayOpen &&
            !blocked &&
            (_detailGameId != null || !_overlayOpen)) {
          _openCollectionPicker();
        }
      case 'new':
        if (_collectionPicker != null) {
          _pickCollection(0);
        } else if (!_overlayOpen) {
          _openNaming();
        }
      case 'confirm':
        if (_collectionOverlayOpen && !blocked) {
          _collectionConfirm(save: true);
        }
      case 'cancel':
        if (_collectionOverlayOpen) {
          _collectionBack();
        }
      case 'rename':
        final section = _overlayOpen ? null : _focusedCollectionSection;
        if (section != null) {
          _openRename(section.collectionId!);
        }
      case 'delete':
        final section = _overlayOpen ? null : _focusedCollectionSection;
        if (section != null) {
          _askDeleteCollection(section.collectionId!);
        }
      case 'remove':
        if (!_overlayOpen) {
          _removeFromOpenCollection();
        }
    }
  }

  /// `collections-state` Name, or empty (all collection peers hidden)
  /// until the collections file has been read.
  String _collectionsPeerStatus() {
    if (!_collections.active || !_collections.loaded) {
      return '';
    }
    final all = _collections.collections;
    final section = _focusedCollectionSection;
    var ui = 'none';
    var detail = '';
    if (_collectionPicker case final picker?) {
      ui = 'picker';
      detail = picker.row == 0 || picker.row > all.length
          ? 'row=new'
          : 'row=${quoteCollectionName(all[picker.row - 1].name)}';
    } else if (_collectionOptions case final options?) {
      ui = 'options';
      final rows = _collectionOptionRows(options.id);
      detail = 'row=${rows[options.row.clamp(0, rows.length - 1)]}';
    } else if (_naming case final naming?) {
      ui = 'name';
      detail = naming.status;
    } else if (_collectionDeleteId case final id?) {
      ui = 'delete';
      detail = 'name=${quoteCollectionName(_collections.byId(id)?.name ?? '')}';
    } else if (_collectionRemove case final remove?) {
      ui = 'remove';
      final from = _collections.byId(remove.collectionId)?.name ?? '';
      final game = _library.byId(remove.gameId)?.displayName ?? '';
      // The game last: unlike a collection name it may hold a quote.
      detail = 'from=${quoteCollectionName(from)} game="$game"';
    }
    return collectionsStatus(
      all,
      focused: section == null
          ? null
          : _collections.byId(section.collectionId!),
      focusedItems: section?.apps.length ?? 0,
      ui: ui,
      detail: detail,
    );
  }

  ({
    String status,
    bool add,
    bool create,
    bool overlay,
    bool manage,
    bool remove,
    bool typing,
  })?
  _sentCollectionPeers;

  /// Settings, the tile menu, Search and the other overlays hide every
  /// collection peer (they cannot act there, and the UIA tree stays as
  /// small as without collections). The detail page and the collection
  /// sheets keep them: Add to collection works from there.
  bool get _collectionPeersHidden =>
      _media != null || (_overlayOpen && !_collectionOverlayOpen && _detailGameId == null);

  void _syncCollectionPeers() {
    _syncAchievementsPeers();
    final status = _collectionPeersHidden ? '' : _collectionsPeerStatus();
    HomeScreen.collectionsPeerStatus = status;
    final on = status.isNotEmpty;
    final blocked = _failure != null || _pendingRemoveId != null;
    final overlay = on && _collectionOverlayOpen;
    final next = (
      status: status,
      add:
          on &&
          !_collectionOverlayOpen &&
          !blocked &&
          (_detailGameId != null ||
              (!_overlayOpen &&
                  (_jumpBackRecord ?? _focusedRecord) != null)),
      create: on && (_collectionPicker != null || !_overlayOpen),
      overlay: overlay,
      manage: on && !_overlayOpen && _focusedCollectionSection != null,
      remove:
          on &&
          !_overlayOpen &&
          _openCollection != null &&
          _focusedRecord != null,
      typing: on && _naming != null && !blocked,
    );
    if (!Platform.isWindows || next == _sentCollectionPeers) {
      return;
    }
    if (_sentCollectionPeers == null && status.isEmpty) {
      return;
    }
    _sentCollectionPeers = next;
    unawaited(
      WindowsNativeBridge.setCollectionPeers(
        status: next.status,
        add: next.add,
        create: next.create,
        overlay: next.overlay,
        manage: next.manage,
        remove: next.remove,
        typing: next.typing,
      ),
    );
  }

  Widget? _collectionSheet(HomeDeckMetrics metrics) {
    final scale = metrics.scale;
    if (_collectionPicker case final picker?) {
      final game = _library.byId(picker.gameId);
      return CollectionPickerSheet(
        gameName: game?.displayName ?? '',
        rows: [
          const CollectionPickRow(
            label: 'New collection',
            icon: Icons.add_rounded,
          ),
          for (final c in _collections.collections)
            CollectionPickRow(
              label: c.name,
              checked: c.gameIds.contains(picker.gameId),
            ),
        ],
        selected: picker.row,
        scale: scale,
        onPick: _pickCollection,
        onClose: _collectionBack,
      );
    }
    if (_collectionOptions case final options?) {
      final collection = _collections.byId(options.id);
      return CollectionPickerSheet(
        sheetKey: const Key('collection-options'),
        title: 'Collection',
        rowKeyPrefix: 'collection-option',
        gameName: collection?.name ?? '',
        rows: [
          for (final row in _collectionOptionRows(options.id))
            switch (row) {
              'rename' => const CollectionPickRow(
                label: 'Rename',
                icon: Icons.edit_rounded,
              ),
              'pin' => const CollectionPickRow(
                label: 'Pin to Home',
                icon: Icons.push_pin_outlined,
              ),
              'unpin' => const CollectionPickRow(
                label: 'Unpin from Home',
                icon: Icons.push_pin_rounded,
              ),
              'reorder' => const CollectionPickRow(
                label: 'Reorder games',
                icon: Icons.swap_vert_rounded,
              ),
              _ => const CollectionPickRow(
                label: 'Delete collection',
                icon: Icons.delete_outline_rounded,
                danger: true,
              ),
            },
        ],
        selected: options.row,
        scale: scale,
        onPick: (row) {
          setState(() => _collectionOptions = (id: options.id, row: row));
          _collectionConfirm();
        },
        onClose: _collectionBack,
      );
    }
    if (_naming case final naming?) {
      return CollectionNameSheet(
        entry: naming,
        scale: scale,
        onKey: (row, col) {
          _click(UiClick.select);
          if (naming.pressAt(row, col)) {
            _saveCollectionName();
          } else {
            setState(() {});
            _syncCollectionPeers();
          }
        },
        onClose: _collectionBack,
      );
    }
    if (_collectionDeleteId case final id?) {
      return CollectionDeleteConfirm(
        name: _collections.byId(id)?.name ?? '',
        scale: scale,
        onConfirm: _confirmDeleteCollection,
        onCancel: _collectionBack,
      );
    }
    if (_collectionRemove case final remove?) {
      final from = _collections.byId(remove.collectionId)?.name ?? '';
      return CollectionDeleteConfirm(
        keyPrefix: 'collection-remove',
        title: 'Remove from collection?',
        name: _library.byId(remove.gameId)?.displayName ?? '',
        hint: 'Takes it out of $from. It stays in your Library.',
        confirmLabel: 'Remove',
        scale: scale,
        onConfirm: _confirmRemoveFromCollection,
        onCancel: _collectionBack,
      );
    }
    return null;
  }

  void _toggleLibraryGroup() {
    if (_homeEditing && _tab == HomeTab.home && !_overlayOpen) {
      // M79: X removes the focused tile from Home in edit mode.
      _editRemoveFocused();
      return;
    }
    if (_gameSettings?.entry case final entry? when _failure == null) {
      // X on the Game settings keyboard deletes a character.
      _click(UiClick.back);
      setState(entry.backspace);
      _syncGameSettingsPeers();
      return;
    }
    if (_naming case final naming? when _failure == null) {
      // X on the name keyboard deletes a character.
      _click(UiClick.back);
      setState(naming.backspace);
      _syncCollectionPeers();
      return;
    }
    if (_notificationsOpen && _failure == null && _pendingRemoveId == null) {
      // M83: X dismisses the focused notification.
      _dismissNotification(_notificationsFocus);
      return;
    }
    if (_searchTakesInput) {
      final search = _search!;
      if (search.chipsFocused) {
        // M87: X on the chip row clears the filter.
        _clearSearchFilter();
        return;
      }
      if (search.recentMode && !search.keyboardVisible) {
        // M80: X on a recent row removes it.
        _removeRecentSearch();
        return;
      }
      // X in Search deletes a character.
      _click(UiClick.back);
      search.backspace();
      return;
    }
    if (_overlayOpen || _tab != HomeTab.allApps || _insideFolder) {
      return;
    }
    setState(() {
      _libraryMode = _libraryMode == LibraryGroupMode.console
          ? LibraryGroupMode.store
          : LibraryGroupMode.console;
      _focusedId = null;
    });
    _focusFirstForTab();
  }

  void _onDirection(TraversalDirection direction, HomeDeckMetrics metrics) {
    _bumpDockActivity();
    if (_collectionReorder != null && !_overlayOpen) {
      _moveCollectionReorder(direction, metrics);
      return;
    }
    if (_gameSettings != null &&
        _media == null &&
        _failure == null &&
        _pendingRemoveId == null) {
      _gameSettingsDirection(direction);
      return;
    }
    if (_media case final media?) {
      media.move(
        direction == TraversalDirection.left
            ? -1
            : direction == TraversalDirection.right
            ? 1
            : 0,
        direction == TraversalDirection.up
            ? -1
            : direction == TraversalDirection.down
            ? 1
            : 0,
      );
      return;
    }
    if (_collectionOverlayOpen &&
        _failure == null &&
        _pendingRemoveId == null) {
      _collectionDirection(direction);
      return;
    }
    if (_detailGameId != null && _pendingRemoveId == null) {
      _moveGameDetail(direction);
      return;
    }
    if (_searchTakesInput) {
      _searchDirection(direction);
      return;
    }
    if (_appearancePanel != null) {
      _moveAppearance(direction);
      return;
    }
    if (_recentsOpen && _failure == null && _pendingRemoveId == null) {
      _moveRecentsSelection(direction);
      return;
    }
    if (_notificationsOpen && _failure == null && _pendingRemoveId == null) {
      _moveNotificationsFocus(direction);
      return;
    }
    if (_musicPickerOpen) {
      _musicPickerMove(direction);
      return;
    }
    if (_romBrowserOpen) {
      _romBrowserMove(direction);
      return;
    }
    if (_retroSheetOpen) {
      _retroSheetMove(direction);
      return;
    }
    if (_settingsOpen && _failure == null) {
      _whenSettingsReady(() => _moveSettingsFocus(direction));
      return;
    }
    if (_menuOpen && _failure == null && _pendingRemoveId == null) {
      _moveMenuRow(direction);
      return;
    }
    if (_overlayOpen) {
      return;
    }
    if (_tab == HomeTab.home && _chromeIndex != null) {
      _moveChrome(direction);
      return;
    }
    if (_tab == HomeTab.home && _homeEditing && _editBarIndex != null) {
      _moveEditBar(direction);
      return;
    }
    if (_tab == HomeTab.home && _homeEditing && _editPickedId != null) {
      _movePicked(direction, metrics);
      return;
    }
    if (_tab == HomeTab.achievements) {
      _moveAchievements(direction);
      return;
    }
    if (_jumpBackRecord != null) {
      _moveJumpBack(direction);
      return;
    }
    if (_moveMode && _tab == HomeTab.home && _homeLayout == 'standard') {
      _nudgeHomeTile(direction, metrics);
      return;
    }
    if (_moveMode && _tab == HomeTab.allApps && !_insideFolder) {
      unawaited(_nudgeLibraryFolder(direction, metrics));
      return;
    }
    _moveSelection(direction, metrics);
  }

  Future<void> _nudgeLibraryFolder(
    TraversalDirection direction,
    HomeDeckMetrics metrics,
  ) async {
    final sections = _library.librarySections(_libraryMode);
    final titles = [for (final section in sections) section.title];
    if (titles.length < 2) {
      return;
    }
    // Ally UIA menu invoke can leave focus on Add / chips; heal so the
    // first VK_RIGHT still swaps and persists storeFolderOrder.
    var focused = _focusedId;
    if (focused == null || !isFolderFocusId(focused)) {
      focused = folderFocusId(titles.first);
      _focusId(focused);
    }
    final from = titles.indexWhere((title) => folderFocusId(title) == focused);
    if (from < 0) {
      return;
    }
    final cols = metrics.libraryFolderColumns;
    final to = switch (direction) {
      TraversalDirection.left => from - 1,
      TraversalDirection.right => from + 1,
      TraversalDirection.up => from - cols,
      TraversalDirection.down => from + cols,
    };
    if (to < 0 || to >= titles.length) {
      return;
    }
    final movingTitle = titles[from];
    await _library.swapLibraryFolders(_libraryMode, from, to);
    if (!mounted) {
      return;
    }
    _focusId(folderFocusId(movingTitle));
  }

  void _nudgeHomeTile(TraversalDirection direction, HomeDeckMetrics metrics) {
    final from = _homeIndexOfFocused();
    if (from == null) {
      return;
    }
    final cols = HomePager.columns(_page, metrics);
    final to = switch (direction) {
      TraversalDirection.left => from - 1,
      TraversalDirection.right => from + 1,
      TraversalDirection.up => from - cols,
      TraversalDirection.down => from + cols,
    };
    if (to < 0) {
      return;
    }
    _library.moveHomeSlot(from, direction, cols);
    final id = _library.home[to] ?? emptySlotId(to);
    _focusId(id);
  }

  int? _homeIndexOfFocused() {
    final id = _focusedId;
    if (id == null) {
      return null;
    }
    if (isEmptySlotId(id)) {
      return emptySlotIndex(id);
    }
    return _library.home.indexOf(id);
  }

  List<String> _gridFocusableIds(HomeDeckMetrics metrics) {
    if (_tab == HomeTab.allApps) {
      if (_insideFolder) {
        final section = _sectionByTitle(_folderTitle!);
        return [for (final app in section?.apps ?? const <AppRecord>[]) app.id];
      }
      // Empty Library has no folder grid / Add tile (M54 empty chrome).
      if (_library.apps.isEmpty) {
        return const [];
      }
      return [
        for (final section in _library.libraryFolders(_libraryMode))
          folderFocusId(section.title),
        addTileId,
      ];
    }
    final pages = _pageCount(metrics);
    final slots = _library.homeSlots(
      minLength: HomePager.slotCount(pages, metrics),
    );
    return [
      for (var page = 0; page < pages; page++)
        ...HomePager.focusIdsForPage(
          page: page,
          slots: slots,
          metrics: metrics,
        ),
    ];
  }

  List<String> _pageFocusIds(int page, HomeDeckMetrics metrics) {
    final pages = _pageCount(metrics);
    final slots = _library.homeSlots(
      minLength: HomePager.slotCount(pages, metrics),
    );
    return HomePager.focusIdsForPage(
      page: page,
      slots: slots,
      metrics: metrics,
    );
  }

  FocusNode _nodeFor(String id) {
    // A game can occur in Home, Recents and several Library columns. Its
    // focus attachment belongs to that view, not to the shared game id.
    final key = _tab == HomeTab.home && _homeLayout != 'standard'
        ? '$_homeLayout:${_homeLayout == 'xmb' ? _xmbCategoryId : 'row'}:$id'
        : id;
    return _focusNodes.putIfAbsent(key, FocusNode.new);
  }

  int _pageCount(HomeDeckMetrics metrics) {
    if (_tab == HomeTab.allApps) {
      return 1;
    }
    return HomePager.pageCount(
      lastOccupiedIndex: _library.home.lastOccupiedIndex,
      metrics: metrics,
      extraPages: _library.home.extraPages,
    );
  }

  void _focusId(String id, {bool click = true}) {
    if (_layoutTiming && _tab == HomeTab.home && _homeLayout != 'standard') {
      _layoutTimedId = id;
      _layoutFocusClock = Stopwatch()..start();
      ScanTrace.write('layout_focus layout=$_homeLayout '
          'category=$_xmbCategoryId id=$id');
    }
    final metrics = HomeDeckMetrics.of(MediaQuery.sizeOf(context));
    if (_tab == HomeTab.allApps) {
      final ids = _gridFocusableIds(metrics);
      final pager = _libraryPager(metrics, ids.length)!;
      if (pager.pageOf(ids.indexOf(id)) !=
          pager.pageOf(ids.indexOf(_focusedId ?? ''))) {
        _libraryFocusEpoch++;
      }
    }
    if (click && id != _focusedId) {
      _click(UiClick.move);
    }
    if (_tab == HomeTab.home &&
        (_library.byId(id) != null || _library.homeCollection(id) != null)) {
      _homeGameFocus = id;
    }
    setState(() {
      _focusedId = id;
      _jumpBackId = null;
      _chromeIndex = null;
      _editBarIndex = null;
      if (_tab == HomeTab.home) {
        if (isNowPlayingId(id)) {
          _page = 0;
        } else {
          final slot = isEmptySlotId(id)
              ? emptySlotIndex(id)
              : _library.home.indexOf(id);
          if (slot != null) {
            _page = HomePager.pageOfSlot(slot, metrics);
          }
        }
      }
    });
    _nodeFor(id).requestFocus();
    _syncNativeFocusedLaunch();
  }

  /// Mirror the focused exe/lnk/URI into the runner so Ally SendKeys Enter
  /// can ShellExecute without a Flutter KeyEvent (WH_KEYBOARD_LL path).
  void _syncNativeFocusedLaunch() {
    if (_overlayOpen || _homeFocusOffLaunch) {
      // Clear so Add-sheet Enter confirms instead of re-launching a prior tile.
      // M79: edit mode and the Home chrome never hand Enter a launch target.
      unawaited(WindowsNativeBridge.setFocusedLaunch(null));
      return;
    }
    // M78: the Achievements tab has no tile to launch; Enter opens the
    // focused row in Dart (the tile focused on Home must not launch).
    if (_tab == HomeTab.achievements) {
      unawaited(WindowsNativeBridge.setFocusedLaunch(null));
      return;
    }
    // M76: a focused "Jump back in" card is the Enter target, like a tile.
    final app = _jumpBackRecord ?? _focusedRecord;
    if (app == null) {
      unawaited(WindowsNativeBridge.setFocusedLaunch(null));
      return;
    }
    final target =
        app.targetFor(AppPlatform.windows) ?? app.targets[AppPlatform.windows];
    if (target == null) {
      unawaited(WindowsNativeBridge.setFocusedLaunch(null));
      return;
    }
    unawaited(
      WindowsNativeBridge.setFocusedLaunch(
        target.value,
        arguments: target.resolvedArguments,
        workingDirectory: target.workingDirectory,
        maximized: target.maximized,
        startIn: target.startIn,
      ),
    );
  }

  Future<void> _syncNativeFocusedLaunchAwait() async {
    if (_homeFocusOffLaunch || _tab == HomeTab.achievements) {
      await WindowsNativeBridge.setFocusedLaunch(null);
      return;
    }
    final app = _jumpBackRecord ?? _focusedRecord;
    if (app == null) {
      await WindowsNativeBridge.setFocusedLaunch(null);
      return;
    }
    final target =
        app.targetFor(AppPlatform.windows) ?? app.targets[AppPlatform.windows];
    if (target == null) {
      await WindowsNativeBridge.setFocusedLaunch(null);
      return;
    }
    await WindowsNativeBridge.setFocusedLaunch(
      target.value,
      arguments: target.resolvedArguments,
      workingDirectory: target.workingDirectory,
      maximized: target.maximized,
      startIn: target.startIn,
    );
  }

  void _goToPage(int page, {int? row, bool fromRight = false}) {
    final metrics = HomeDeckMetrics.of(MediaQuery.sizeOf(context));
    final pages = _pageCount(metrics);
    final next = page.clamp(0, pages - 1);
    final slots = _library.homeSlots(
      minLength: HomePager.slotCount(pages, metrics),
    );
    final id = HomePager.focusedIdAfterPageChange(
      page: next,
      slots: slots,
      metrics: metrics,
      row: row,
      fromRight: fromRight,
    );
    _click(UiClick.page);
    setState(() => _page = next);
    _focusId(id, click: false);
  }

  void _moveSelection(TraversalDirection direction, HomeDeckMetrics metrics) {
    if (_tab == HomeTab.home && _homeLayout == 'carousel') {
      _moveCarousel(direction);
      return;
    }
    if (_tab == HomeTab.home && _homeLayout == 'xmb') {
      _moveXmb(direction);
      return;
    }
    if (_tab == HomeTab.home) {
      _moveHome(direction, metrics);
      return;
    }
    if (_tab == HomeTab.allApps && _chipsFocused) {
      if (direction == TraversalDirection.left ||
          direction == TraversalDirection.right) {
        _toggleLibraryGroup();
      } else if (direction == TraversalDirection.down) {
        setState(() => _chipsFocused = false);
        final ids = _gridFocusableIds(metrics);
        if (ids.isNotEmpty) {
          _focusId(ids.first);
        }
      }
      return;
    }
    final ids = _gridFocusableIds(metrics);
    if (ids.isEmpty) {
      return;
    }
    if (!ids.contains(_focusedId)) {
      // Nothing focused, or the focused game was removed: the first press
      // focuses the grid instead of stepping off an edge.
      _focusId(ids.first);
      return;
    }
    final index = ids.indexOf(_focusedId!);
    final columns = _insideFolder
        ? metrics.insideFolderColumns
        : metrics.libraryFolderColumns;
    final next = switch (direction) {
      TraversalDirection.left => index - 1,
      TraversalDirection.right => index + 1,
      TraversalDirection.up => index - columns,
      TraversalDirection.down => index + columns,
    };
    if (next < 0) {
      if (_tab == HomeTab.allApps &&
          !_insideFolder &&
          direction == TraversalDirection.up) {
        setState(() => _chipsFocused = true);
        return;
      }
      return;
    }
    if (next >= ids.length) {
      if (_insideFolder && direction == TraversalDirection.down) {
        _revealDock(forceInsideFolder: true);
      }
      return;
    }
    if (_insideFolder &&
        direction == TraversalDirection.down &&
        next ~/ columns >= (ids.length / columns).ceil() - 1) {
      _revealDock(forceInsideFolder: true);
    }
    _focusId(ids[next]);
  }

  void _moveHome(TraversalDirection direction, HomeDeckMetrics metrics) {
    final pages = _pageCount(metrics);
    final page = _page.clamp(0, pages - 1);
    final ids = _pageFocusIds(page, metrics);
    if (ids.isEmpty) {
      return;
    }
    var index = ids.indexOf(_focusedId ?? ids.first);
    if (index < 0) {
      index = 0;
    }
    final cols = HomePager.columns(page, metrics);
    if (page == 0) {
      if (index == 0) {
        if (direction == TraversalDirection.right) {
          _focusId(ids[1]);
        } else if (direction == TraversalDirection.up) {
          _enterAbove();
        }
        return;
      }
      final pin = index - 1;
      final row = pin ~/ cols;
      final col = pin % cols;
      if (direction == TraversalDirection.left && col == 0) {
        _focusId(nowPlayingId);
        return;
      }
      if (direction == TraversalDirection.right && col == cols - 1) {
        if (page < pages - 1) {
          _goToPage(page + 1, row: row);
        }
        return;
      }
      final nextPin = switch (direction) {
        TraversalDirection.left => pin - 1,
        TraversalDirection.right => pin + 1,
        TraversalDirection.up => pin - cols,
        TraversalDirection.down => pin + cols,
      };
      if (nextPin < 0 && direction == TraversalDirection.up) {
        // M76: Up from the top row (or Now Playing) enters "Jump back in";
        // M79: with no strip (or in edit mode) it moves above the grid.
        _enterAbove();
        return;
      }
      if (nextPin < 0 || nextPin >= cols * metrics.rows) {
        return;
      }
      _focusId(ids[nextPin + 1]);
      return;
    }
    final row = index ~/ cols;
    final col = index % cols;
    if (direction == TraversalDirection.left && col == 0) {
      _goToPage(page - 1, row: row, fromRight: true);
      return;
    }
    if (direction == TraversalDirection.right && col == cols - 1) {
      if (page < pages - 1) {
        _goToPage(page + 1, row: row);
      }
      return;
    }
    final next = switch (direction) {
      TraversalDirection.left => index - 1,
      TraversalDirection.right => index + 1,
      TraversalDirection.up => index - cols,
      TraversalDirection.down => index + cols,
    };
    if (next < 0 && direction == TraversalDirection.up) {
      _enterAbove();
      return;
    }
    if (next < 0 || next >= ids.length) {
      return;
    }
    _focusId(ids[next]);
  }

  // ---- M79 Home edit mode (pencil icon) ----

  /// Enter must not launch: edit mode, or focus on the Home chrome / edit
  /// bar (the grid tile is only remembered there).
  bool get _homeFocusOffLaunch =>
      _collectionReorder != null ||
      (_tab == HomeTab.home &&
          (_homeEditing ||
              _chromeIndex != null ||
              _editBarIndex != null ||
              isCollectionSlotId(_focusedId)));

  /// The pencil shows on Home with content (not over the empty-Home call
  /// to action, which has nothing to edit).
  bool get _homeChromeAvailable =>
      _tab == HomeTab.home && _homeLayoutHasContent;

  /// Edit bar rows. Move and pages are Standard-only (Carousel / XMB have
  /// no slots), so those layouts offer Remove / Media / Layout.
  List<String> get _editBarItems => _homeLayout == 'standard'
      ? const ['done', 'remove', 'media', 'add-page', 'remove-page', 'layout']
      : const ['done', 'remove', 'media', 'layout'];

  bool _homeEditEcho() =>
      DateTime.now().difference(_homeEditToggledAt) <
      const Duration(milliseconds: 450);

  /// Up past the top row: the strip when it is there, else (edit mode) the
  /// edit bar, else the Home chrome.
  void _enterAbove() {
    if (_homeEditing) {
      _enterEditBar();
      return;
    }
    if (!_enterJumpBack()) {
      _enterChrome();
    }
  }

  bool _enterChrome() {
    if (!_homeChromeAvailable || _overlayOpen) {
      return false;
    }
    _click(UiClick.move);
    setState(() {
      _chromeIndex = 0;
      _editBarIndex = null;
      _jumpBackId = null;
    });
    _syncNativeFocusedLaunch();
    _syncJumpBackPeers();
    _syncHomeEditPeers();
    return true;
  }

  /// Back from the chrome to the remembered grid tile (edit mode: the bar).
  void _leaveChrome() {
    if (_homeEditing) {
      setState(() {
        _chromeIndex = null;
        _editBarIndex = 0;
      });
      _homeEditBarFocus.requestFocus();
      _syncHomeEditPeers();
      return;
    }
    setState(() => _chromeIndex = null);
    _restoreHomeTileFocus();
  }

  void _restoreHomeTileFocus() {
    final id = _focusedId;
    if (_homeLayout != 'standard') {
      _healHomeLayoutFocus(prefer: id, click: false);
    } else {
      final metrics = HomeDeckMetrics.of(MediaQuery.sizeOf(context));
      if (id != null && _gridFocusableIds(metrics).contains(id)) {
        _focusId(id, click: false);
      } else {
        _focusFirstForTab();
      }
    }
    _syncNativeFocusedLaunch();
    _syncHomeEditPeers();
  }

  void _moveChrome(TraversalDirection direction) {
    final index = _chromeIndex ?? 0;
    switch (direction) {
      case TraversalDirection.left:
      case TraversalDirection.right:
        final next = (index + (direction == TraversalDirection.left ? -1 : 1))
            .clamp(0, 1);
        if (next != index) {
          _click(UiClick.move);
          setState(() => _chromeIndex = next);
          _syncHomeEditPeers();
        }
      case TraversalDirection.down:
        _click(UiClick.move);
        _leaveChrome();
      case TraversalDirection.up:
        break;
    }
  }

  void _activateChrome() {
    if (_homeEditEcho()) {
      return;
    }
    _click(UiClick.select);
    if (_chromeIndex == 1) {
      _openNotifications();
      return;
    }
    _toggleHomeEdit();
  }

  void _toggleHomeEdit() {
    if (_homeEditing) {
      _exitHomeEdit();
    } else {
      _enterHomeEdit(returnToTiles: true);
    }
  }

  /// [pick]: carry the focused tile right away (tile menu Move / M).
  /// [returnToTiles]: entered from the pencil; focus goes back to the
  /// remembered tile so A picks it up.
  void _enterHomeEdit({
    bool pick = false,
    bool fromMove = false,
    bool returnToTiles = false,
  }) {
    if (!_homeChromeAvailable || _overlayOpen) {
      return;
    }
    final focused = _focusedRecord;
    final canPick =
        pick &&
        _homeLayout == 'standard' &&
        focused != null &&
        _library.isOnHome(focused.id);
    if (pick && !canPick) {
      return;
    }
    setState(() {
      _homeEditing = true;
      _editFromMove = fromMove;
      _editMessage = null;
      _jumpBackId = null;
      _editBarIndex = null;
      // Only the pencil's own Enter can echo (hook + Flutter copies); the
      // tile menu has its own row guard.
      if (returnToTiles) {
        _homeEditToggledAt = DateTime.now();
      }
      if (canPick) {
        _editPickedId = focused.id;
        _editPickedFrom = List<String?>.of(_library.home.slots);
      }
      if (returnToTiles) {
        _chromeIndex = null;
      }
    });
    ScanTrace.write(
      'home_edit enter layout=$_homeLayout picked=${_editPickedId ?? 'none'}',
    );
    if (returnToTiles) {
      _restoreHomeTileFocus();
    }
    _syncNativeFocusedLaunch();
    _syncHomeEditPeers();
  }

  void _exitHomeEdit() {
    if (!_homeEditing) {
      return;
    }
    setState(() {
      _homeEditing = false;
      _editPickedId = null;
      _editPickedFrom = null;
      _editFromMove = false;
      _editMessage = null;
      _editBarIndex = null;
      _homeEditToggledAt = DateTime.now();
    });
    ScanTrace.write('home_edit exit');
    if (_chromeIndex == null && _tab == HomeTab.home) {
      _restoreHomeTileFocus();
    }
    _syncNativeFocusedLaunch();
    _syncHomeEditPeers();
  }

  void _enterEditBar() {
    _click(UiClick.move);
    setState(() {
      _editBarIndex = 0;
      _chromeIndex = null;
    });
    _homeEditBarFocus.requestFocus();
    _syncHomeEditPeers();
  }

  void _moveEditBar(TraversalDirection direction) {
    final items = _editBarItems;
    final index = (_editBarIndex ?? 0).clamp(0, items.length - 1);
    switch (direction) {
      case TraversalDirection.left:
      case TraversalDirection.right:
        final next = (index + (direction == TraversalDirection.left ? -1 : 1))
            .clamp(0, items.length - 1);
        if (next != index) {
          _click(UiClick.move);
          setState(() => _editBarIndex = next);
          _syncHomeEditPeers();
        }
      case TraversalDirection.up:
        _enterChrome();
      case TraversalDirection.down:
        _click(UiClick.move);
        setState(() => _editBarIndex = null);
        _restoreHomeTileFocus();
    }
  }

  void _runEditBar(String item) {
    switch (item) {
      case 'done':
        _exitHomeEdit();
      case 'remove':
        _editRemoveFocused();
      case 'media':
        _editOpenMedia();
      case 'add-page':
        if (_homeLayout == 'standard') {
          _addHomePage(goTo: true);
        }
      case 'remove-page':
        if (_homeLayout == 'standard') {
          _editRemovePage();
        }
      case 'layout':
        _openAppearancePanel(AppearancePanelKind.layout);
    }
  }

  /// A in edit mode: run the bar row, or pick up / drop the focused tile.
  void _editConfirm() {
    if (_homeEditEcho()) {
      return;
    }
    final bar = _editBarIndex;
    if (bar != null) {
      final items = _editBarItems;
      _click(UiClick.select);
      _runEditBar(items[bar.clamp(0, items.length - 1)]);
      return;
    }
    if (_homeLayout != 'standard') {
      return;
    }
    if (_editPickedId != null) {
      _dropPicked();
      return;
    }
    final focused = _focusedHomeItemId;
    if (focused != null) {
      _click(UiClick.select);
      setState(() {
        _editPickedId = focused;
        _editPickedFrom = List<String?>.of(_library.home.slots);
        _editMessage = null;
      });
      ScanTrace.write('home_edit pick id=$focused');
      _syncHomeEditPeers();
    }
  }

  /// The focused Home tile edit mode can carry or remove: a pinned game,
  /// or (M86) a pinned collection.
  String? get _focusedHomeItemId {
    final id = _focusedId;
    if (id == null) {
      return null;
    }
    if (isCollectionSlotId(id)) {
      return _library.home.contains(id) && _library.homeCollection(id) != null
          ? id
          : null;
    }
    return _library.byId(id) != null && _library.isOnHome(id) ? id : null;
  }

  void _dropPicked() {
    final id = _editPickedId;
    if (id == null) {
      return;
    }
    _click(UiClick.select);
    setState(() {
      _editPickedId = null;
      _editPickedFrom = null;
    });
    ScanTrace.write('home_edit drop id=$id slot=${_library.home.indexOf(id)}');
    if (_editFromMove) {
      _exitHomeEdit();
      return;
    }
    _syncHomeEditPeers();
  }

  /// B while carrying a tile: put every slot back as it was at pick-up.
  void _cancelPicked() {
    final id = _editPickedId;
    final from = _editPickedFrom;
    setState(() {
      _editPickedId = null;
      _editPickedFrom = null;
    });
    if (from != null) {
      unawaited(_library.restoreHomeSlots(from));
      if (id != null && _library.isOnHome(id)) {
        _focusId(id, click: false);
      }
    }
    ScanTrace.write('home_edit cancel id=${id ?? 'none'}');
    if (_editFromMove) {
      _exitHomeEdit();
      return;
    }
    _syncHomeEditPeers();
  }

  /// The slot the picked tile moves to with [direction], crossing pages at
  /// the left / right edges (page 0's left edge is Now Playing).
  int? _pickedTarget(int from, TraversalDirection direction, int pages) {
    final metrics = HomeDeckMetrics.of(MediaQuery.sizeOf(context));
    final page = HomePager.pageOfSlot(from, metrics);
    final local = from - metrics.homePageStart(page);
    final cols = metrics.homeColumns(page);
    final row = local ~/ cols;
    final col = local % cols;
    switch (direction) {
      case TraversalDirection.left:
        if (col > 0) {
          return from - 1;
        }
        if (page == 0) {
          return null;
        }
        return metrics.homePageStart(page - 1) +
            row * metrics.homeColumns(page - 1) +
            metrics.homeColumns(page - 1) -
            1;
      case TraversalDirection.right:
        if (col < cols - 1) {
          return from + 1;
        }
        if (page >= pages - 1) {
          return null;
        }
        return metrics.homePageStart(page + 1) +
            row * metrics.homeColumns(page + 1);
      case TraversalDirection.up:
        return row > 0 ? from - cols : null;
      case TraversalDirection.down:
        return row < metrics.rows - 1 ? from + cols : null;
    }
  }

  void _movePickedTo(String id, int to) {
    final from = _library.home.indexOf(id);
    if (from == null || to < 0 || to == from) {
      return;
    }
    unawaited(_library.swapHomeSlots(from, to));
    ScanTrace.write('home_edit move id=$id from=$from to=$to');
    _focusId(id);
    _syncHomeEditPeers();
  }

  void _movePicked(TraversalDirection direction, HomeDeckMetrics metrics) {
    final id = _editPickedId;
    final from = id == null ? null : _library.home.indexOf(id);
    if (id == null || from == null) {
      setState(() => _editPickedId = null);
      return;
    }
    final to = _pickedTarget(from, direction, _pageCount(metrics));
    if (to == null) {
      return;
    }
    _movePickedTo(id, to);
  }

  /// LB / RB in edit mode: carry the picked tile to the same place on the
  /// next / previous page, or (nothing picked) change page.
  void _editShiftPage(int delta) {
    if (_homeLayout != 'standard') {
      return;
    }
    final metrics = HomeDeckMetrics.of(MediaQuery.sizeOf(context));
    final pages = _pageCount(metrics);
    final id = _editPickedId;
    final from = id == null ? null : _library.home.indexOf(id);
    if (id == null || from == null) {
      final next = _page + delta;
      if (next >= 0 && next < pages) {
        _goToPage(next);
      }
      return;
    }
    final page = HomePager.pageOfSlot(from, metrics);
    final target = page + delta;
    if (target < 0 || target >= pages) {
      return;
    }
    final local = from - metrics.homePageStart(page);
    final cols = metrics.homeColumns(page);
    final row = local ~/ cols;
    final col = (local % cols).clamp(0, metrics.homeColumns(target) - 1);
    _click(UiClick.page);
    _movePickedTo(
      id,
      metrics.homePageStart(target) + row * metrics.homeColumns(target) + col,
    );
  }

  /// The game edit actions apply to: the focused (or picked) tile.
  AppRecord? get _editTarget {
    final picked = _editPickedId;
    if (picked != null) {
      return _library.byId(picked);
    }
    return _focusedRecord;
  }

  /// X / Delete / the bar's Remove: take the tile off Home (the game stays
  /// in the Library).
  void _editRemoveFocused() {
    final slotId = _editPickedId ?? _focusedId;
    if (isCollectionSlotId(slotId) && _library.home.contains(slotId!)) {
      _editRemoveCollection(slotId);
      return;
    }
    final app = _editTarget;
    if (app == null || !_library.isOnHome(app.id)) {
      setState(() => _editMessage = 'Pick a game tile to remove.');
      _syncHomeEditPeers();
      return;
    }
    final slot = _library.home.indexOf(app.id);
    _click(UiClick.select);
    setState(() {
      if (_editPickedId == app.id) {
        _editPickedId = null;
        _editPickedFrom = null;
      }
      _editMessage = null;
    });
    unawaited(_library.unpinFromHome(app.id));
    ScanTrace.write('home_edit remove id=${app.id} slot=${slot ?? -1}');
    if (!_homeLayoutHasContent) {
      _exitHomeEdit();
      return;
    }
    if (_homeLayout == 'standard') {
      if (slot != null) {
        if (_editBarIndex != null || _chromeIndex != null) {
          // Remember the edited cell without moving focus off the bar.
          setState(() => _focusedId = emptySlotId(slot));
        } else {
          _focusId(emptySlotId(slot), click: false);
        }
      }
    } else if (_editBarIndex == null && _chromeIndex == null) {
      _healHomeLayoutFocus(prefer: null, click: false);
    }
    _syncHomeEditPeers();
  }

  /// M86: X / Remove on a collection tile takes it off Home (the
  /// collection stays in the Library).
  void _editRemoveCollection(String slotId) {
    final slot = _library.home.indexOf(slotId);
    _click(UiClick.select);
    setState(() {
      if (_editPickedId == slotId) {
        _editPickedId = null;
        _editPickedFrom = null;
      }
      _editMessage = null;
    });
    unawaited(
      _library.unpinCollectionFromHome(collectionIdOfSlot(slotId) ?? ''),
    );
    _collectionHomeTrace('unpin', 'id=${collectionIdOfSlot(slotId)} '
        'from=home_edit slot=${slot ?? -1}');
    ScanTrace.write('home_edit remove id=$slotId slot=${slot ?? -1}');
    if (!_homeLayoutHasContent) {
      _exitHomeEdit();
      return;
    }
    if (_homeLayout == 'standard') {
      if (slot != null) {
        if (_editBarIndex != null || _chromeIndex != null) {
          // Remember the edited cell without moving focus off the bar.
          setState(() => _focusedId = emptySlotId(slot));
        } else {
          _focusId(emptySlotId(slot), click: false);
        }
      }
    } else if (_editBarIndex == null && _chromeIndex == null) {
      _healHomeLayoutFocus(prefer: null, click: false);
    }
    _syncHomeEditPeers();
  }

  void _editOpenMedia() {
    final app = _editTarget;
    if (app == null) {
      setState(() => _editMessage = 'Pick a game tile to change its art.');
      _syncHomeEditPeers();
      return;
    }
    ScanTrace.write('home_edit media id=${app.id}');
    _openMedia(app);
  }

  /// Adds an empty page at the end ([goTo]: and shows it). Persisted as
  /// `home.extraPages`, so it survives relaunch.
  void _addHomePage({required bool goTo}) {
    final metrics = HomeDeckMetrics.of(MediaQuery.sizeOf(context));
    final pages = _pageCount(metrics);
    unawaited(_library.setHomeExtraPages(pages + 1 - HomePager.minPages));
    ScanTrace.write('home_edit add_page pages=${pages + 1}');
    if (goTo) {
      setState(() => _editMessage = null);
      _goToPage(pages);
    }
    _syncHomeEditPeers();
  }

  /// Removes the page on screen when it is empty (never page 1, never
  /// below the two-page minimum). Later pages move back one.
  void _editRemovePage() {
    final metrics = HomeDeckMetrics.of(MediaQuery.sizeOf(context));
    final pages = _pageCount(metrics);
    final page = _page.clamp(0, pages - 1);
    final start = metrics.homePageStart(page);
    final size = metrics.homePageSize(page);
    final slots = _library.home.slots;
    final empty = [
      for (var i = start; i < start + size; i++)
        if (i < slots.length && slots[i] != null) i,
    ].isEmpty;
    if (page == 0 || pages <= HomePager.minPages || !empty) {
      setState(
        () => _editMessage = page == 0
            ? 'The first page cannot be removed.'
            : !empty
            ? 'Only an empty page can be removed.'
            : 'Home keeps at least ${HomePager.minPages} pages.',
      );
      _syncHomeEditPeers();
      return;
    }
    final extra = pages - 1 - HomePager.minPages;
    unawaited(
      _library.removeEmptyHomePage(
        start,
        size,
        extraPages: extra < 0 ? 0 : extra,
      ),
    );
    ScanTrace.write('home_edit remove_page page=$page pages=${pages - 1}');
    setState(() => _editMessage = null);
    _goToPage(page.clamp(0, pages - 2));
    _syncHomeEditPeers();
  }

  /// Mouse / touch on a tile in edit mode: pick it up, drop it, or drop the
  /// carried tile onto it (they swap).
  void _editTapApp(AppRecord app) => _editTapId(app.id);

  void _editTapId(String id) {
    if (_homeLayout != 'standard') {
      return;
    }
    final picked = _editPickedId;
    if (picked == null) {
      _homeEditToggledAt = DateTime.fromMillisecondsSinceEpoch(0);
      _focusId(id, click: false);
      _editConfirm();
      return;
    }
    if (picked != id) {
      final to = _library.home.indexOf(id);
      if (to != null) {
        _movePickedTo(picked, to);
      }
    }
    _dropPicked();
  }

  void _editTapSlot(int slot) {
    final picked = _editPickedId;
    if (picked == null) {
      return;
    }
    _movePickedTo(picked, slot);
    _dropPicked();
  }

  /// Leave edit mode / the chrome when Home is no longer on screen.
  void _healHomeEdit() {
    if (_tab == HomeTab.home && _homeLayoutHasContent) {
      if (_homeEditing &&
          _editPickedId != null &&
          (_homeLayout != 'standard' || !_library.isOnHome(_editPickedId!))) {
        setState(() {
          _editPickedId = null;
          _editPickedFrom = null;
        });
      }
      final bar = _editBarIndex;
      if (bar != null && bar >= _editBarItems.length) {
        setState(() => _editBarIndex = _editBarItems.length - 1);
      }
      return;
    }
    if (!_homeEditing && _chromeIndex == null && _editBarIndex == null) {
      return;
    }
    setState(() {
      _homeEditing = false;
      _editPickedId = null;
      _editPickedFrom = null;
      _editFromMove = false;
      _editMessage = null;
      _chromeIndex = null;
      _editBarIndex = null;
    });
    ScanTrace.write('home_edit exit reason=left_home');
    _syncNativeFocusedLaunch();
  }

  String _homeEditFocusName() {
    final chrome = _chromeIndex;
    if (chrome != null) {
      return chrome == 1 ? 'bell' : 'pencil';
    }
    final bar = _editBarIndex;
    if (bar != null && _homeEditing) {
      final items = _editBarItems;
      return 'bar:${items[bar.clamp(0, items.length - 1)]}';
    }
    final card = _jumpBackRecord;
    if (card != null) {
      return 'strip:${card.id}';
    }
    return _focusedId ?? 'none';
  }

  /// `home-edit-state` Name, or empty while Home (with content) is not on
  /// screen or a full-screen page covers it.
  String _homeEditPeerStatusNow() {
    if (!_homeChromeAvailable || _detailGameId != null || _settingsOpen) {
      return '';
    }
    final metrics = HomeDeckMetrics.of(MediaQuery.sizeOf(context));
    final slots = _library.home.slots;
    final pins = [
      for (var i = 0; i < slots.length; i++)
        if (slots[i] != null) '$i:${slots[i]}',
    ];
    return 'edit=${_homeEditing ? 'on' : 'off'} '
        'picked=${_editPickedId ?? 'none'} '
        'focus=${_homeEditFocusName()} '
        'page=${_displayPage(metrics)} pages=${_pageCount(metrics)} '
        'layout=$_homeLayout home=${pins.join('|')}';
  }

  ({String status, bool button, bool editing, bool pages})
  _sentHomeEditPeers = (
    status: '',
    button: false,
    editing: false,
    pages: false,
  );

  void _syncHomeEditPeers() {
    if (!mounted) {
      return;
    }
    final status = _homeEditPeerStatusNow();
    final next = (
      status: status,
      button: status.isNotEmpty && !_overlayOpen,
      editing: _homeEditing && status.isNotEmpty,
      // Add / remove page peers only where the bar offers them (Standard).
      pages: _homeEditing && status.isNotEmpty && _homeLayout == 'standard',
    );
    HomeScreen.homeEditPagePeersVisible = next.pages;
    HomeScreen.homeEditPeerStatus = status;
    if (!Platform.isWindows || next == _sentHomeEditPeers) {
      return;
    }
    _sentHomeEditPeers = next;
    ScanTrace.write('home_edit_peer status=$status');
    unawaited(
      WindowsNativeBridge.setHomeEditPeers(
        status: next.status,
        buttonVisible: next.button,
        editing: next.editing,
        pages: next.pages,
      ),
    );
  }

  /// `home-edit-*` UIA peer Invoked.
  void _homeEditPeerFromNative(String action) {
    if (!mounted || !_homeChromeAvailable) {
      return;
    }
    if (action == 'toggle') {
      if (_overlayOpen) {
        return;
      }
      _homeEditToggledAt = DateTime.fromMillisecondsSinceEpoch(0);
      _toggleHomeEdit();
      return;
    }
    if (!_homeEditing || _overlayOpen) {
      return;
    }
    _runEditBar(action);
  }

  /// Always a Column so the layout below keeps its state when the bar
  /// comes and goes.
  Widget _withHomeEditBar(HomeDeckMetrics metrics, Widget body) {
    return Column(
      children: [
        if (_homeEditing) _homeEditBar(metrics),
        Expanded(child: body),
      ],
    );
  }

  Widget _homeEditBar(HomeDeckMetrics metrics) {
    final items = _editBarItems;
    return Focus(
      key: const Key('home-edit-bar-focus'),
      focusNode: _homeEditBarFocus,
      skipTraversal: true,
      child: HomeEditBar(
        metrics: metrics,
        items: items,
        focusedIndex: _editBarIndex,
        picked: _editPickedId != null,
        standard: _homeLayout == 'standard',
        message: _editMessage,
        onTap: (item) {
          _click(UiClick.select);
          _runEditBar(item);
        },
      ),
    );
  }

  // ---- M75 Home layouts (Carousel / XMB) ----

  bool get _homeIsStandard =>
      _tab == HomeTab.home && _homeLayout == 'standard';

  /// Home shows the Standard paged grid (page dots in the top bar).
  bool get _homePaged => _homeIsStandard && _homeHasPins;

  /// `standard`, `carousel` or `xmb` (Home only; Library never changes).
  String get _homeLayout => _library.state.layoutSelection;

  /// Home pins in slot order (Carousel row, XMB Home column): games and
  /// (M86) collections. Jump back in and Recents never read this.
  List<HomePin> get _homePins => [
    for (final id in _library.home.slots)
      if (id != null)
        if (_library.homeCollection(id) case final section?)
          HomePin.collection(section)
        else if (_library.byId(id) case final app?)
          HomePin.game(app),
  ];

  Object? _xmbCacheState;
  Object? _xmbCacheCollections;
  LibraryGroupMode? _xmbCacheMode;
  String _xmbCacheRecents = '';
  List<XmbCategory> _xmbCache = const [];

  /// XMB categories for the current library, recents and Library grouping.
  /// Rebuilt only when one of them changed (every D-pad press reads it).
  List<XmbCategory> _xmbCategories() {
    final recents = _library.recentApps;
    final recentsKey = [for (final app in recents) app.id].join('|');
    final collections = _library.collections.collections;
    if (identical(_xmbCacheState, _library.state) &&
        identical(_xmbCacheCollections, collections) &&
        _xmbCacheMode == _libraryMode &&
        _xmbCacheRecents == recentsKey &&
        _xmbCache.isNotEmpty) {
      return _xmbCache;
    }
    _xmbCacheState = _library.state;
    _xmbCacheCollections = collections;
    _xmbCacheMode = _libraryMode;
    _xmbCacheRecents = recentsKey;
    return _xmbCache = buildXmbCategories(
      pins: const [],
      homePins: _homePins,
      recents: recents,
      // Store / console folders, then M73 collections (as Library shows).
      sections: [
        for (final section in _library.libraryFolders(_libraryMode))
          (section.title, section.apps),
      ],
    );
  }

  int _xmbCategoryIndexIn(List<XmbCategory> categories) {
    final index = categories.indexWhere((c) => c.id == _xmbCategoryId);
    return index < 0 ? 0 : index;
  }

  /// Home shows the layout's own view (not the empty-Home call to action).
  bool get _homeLayoutHasContent => switch (_homeLayout) {
    'xmb' => _library.apps.isNotEmpty || _homeHasPins,
    _ => _homeHasPins,
  };

  /// Whether the focused id is one the current layout shows.
  bool get _homeLayoutFocusValid {
    final id = _focusedId;
    if (id == null) {
      return false;
    }
    switch (_homeLayout) {
      case 'carousel':
        return _homePins.any((pin) => pin.id == id);
      case 'xmb':
        final categories = _xmbCategories();
        return categories[_xmbCategoryIndexIn(categories)].indexOfId(id) >= 0;
      default:
        return true;
    }
  }

  /// Puts Home focus on something the current layout shows, keeping
  /// [prefer] (the game focused before a layout switch, a detail page or
  /// an unpin) when the layout has it.
  void _healHomeLayoutFocus({String? prefer, bool click = false}) {
    if (!mounted || _tab != HomeTab.home) {
      return;
    }
    switch (_homeLayout) {
      case 'carousel':
        final apps = _homePins;
        if (apps.isEmpty) {
          return;
        }
        final keep = prefer != null && apps.any((app) => app.id == prefer);
        _focusId(
          keep ? prefer : apps[_carouselIndex.clamp(0, apps.length - 1)].id,
          click: click,
        );
      case 'xmb':
        if (!_homeLayoutHasContent) {
          return;
        }
        final categories = _xmbCategories();
        final current = _xmbCategoryIndexIn(categories);
        if (prefer != null && categories[current].indexOfId(prefer) >= 0) {
          if (_xmbCategoryId != categories[current].id) {
            _setXmbCategory(categories[current].id);
          }
          _focusId(prefer, click: click);
          return;
        }
        final found = xmbLocate(categories, prefer);
        if (found != null) {
          _setXmbCategory(categories[found.category].id);
          _focusId(prefer!, click: click);
          return;
        }
        final category = categories[current];
        final item = (_xmbItemIndex[category.id] ?? 0).clamp(
          0,
          category.items.length - 1,
        );
        _setXmbCategory(category.id);
        _focusId(category.items[item].id, click: click);
      default:
        if (prefer != null && _library.isOnHome(prefer)) {
          _focusId(prefer, click: click);
        } else if (_homeHasPins) {
          _focusId(nowPlayingId, click: click);
        }
    }
  }

  void _moveCarousel(TraversalDirection direction) {
    final apps = _homePins;
    if (apps.isEmpty) {
      return;
    }
    final index = apps.indexWhere((app) => app.id == _focusedId);
    if (index < 0) {
      _healHomeLayoutFocus(prefer: _focusedId, click: true);
      return;
    }
    if (direction == TraversalDirection.up) {
      // M76: Up from the row enters "Jump back in" above it (M79: or the
      // edit bar / Home chrome when there is no strip).
      _enterAbove();
      return;
    }
    final delta = switch (direction) {
      TraversalDirection.left => -1,
      TraversalDirection.right => 1,
      _ => 0,
    };
    final next = carouselStep(index, apps.length, delta);
    if (next != null) {
      _focusId(apps[next].id);
    }
  }

  /// LB / RB on Carousel Home: jump [kCarouselPageStep] tiles. False when
  /// not on Carousel Home or already at that end (the tab switch runs).
  bool _carouselPage(int delta) {
    if (_tab != HomeTab.home || _homeLayout != 'carousel') {
      return false;
    }
    final apps = _homePins;
    final index = apps.indexWhere((app) => app.id == _focusedId);
    if (index < 0) {
      return false;
    }
    final next = carouselStep(index, apps.length, delta * kCarouselPageStep);
    if (next == null) {
      return false;
    }
    _bumpDockActivity();
    _click(UiClick.page);
    _focusId(apps[next].id, click: false);
    return true;
  }

  void _moveXmb(TraversalDirection direction) {
    if (!_homeLayoutHasContent) {
      return;
    }
    final categories = _xmbCategories();
    final current = _xmbCategoryIndexIn(categories);
    final category = categories[current];
    final index = category.indexOfId(_focusedId);
    if (index < 0) {
      _healHomeLayoutFocus(prefer: _focusedId, click: true);
      return;
    }
    switch (direction) {
      case TraversalDirection.left:
      case TraversalDirection.right:
        final next = current + (direction == TraversalDirection.left ? -1 : 1);
        if (next < 0 || next >= categories.length) {
          return;
        }
        _xmbSelectCategory(categories, next, from: index);
      case TraversalDirection.up:
      case TraversalDirection.down:
        final next = index + (direction == TraversalDirection.up ? -1 : 1);
        if (next < 0 && direction == TraversalDirection.up) {
          // M79: Up from the top of the list moves onto the Home chrome.
          _enterAbove();
          return;
        }
        if (next < 0 || next >= category.items.length) {
          return;
        }
        _xmbItemIndex[category.id] = next;
        _focusId(category.items[next].id);
    }
  }

  /// Retire accessibility callbacks owned by the departing column.
  void _setXmbCategory(String id) {
    setState(() {
      if (_xmbCategoryId != id) {
        _xmbCategoryId = id;
        _xmbFocusEpoch++;
      }
    });
  }

  /// Focuses category [index], on the item it showed last.
  void _xmbSelectCategory(
    List<XmbCategory> categories,
    int index, {
    int? from,
    int? item,
  }) {
    final current = categories[_xmbCategoryIndexIn(categories)];
    if (from != null) {
      _xmbItemIndex[current.id] = from;
    }
    final next = categories[index];
    final row = (item ?? _xmbItemIndex[next.id] ?? 0).clamp(
      0,
      next.items.length - 1,
    );
    _xmbItemIndex[next.id] = row;
    _setXmbCategory(next.id);
    _focusId(next.items[row].id);
  }

  /// B on XMB Home: to the top of the list, then to the first category.
  void _xmbBack() {
    if (!_homeLayoutHasContent) {
      return;
    }
    final categories = _xmbCategories();
    final current = _xmbCategoryIndexIn(categories);
    final index = categories[current].indexOfId(_focusedId);
    if (index > 0) {
      _click(UiClick.back);
      _xmbSelectCategory(categories, current, item: 0);
      return;
    }
    if (current > 0) {
      _click(UiClick.back);
      _xmbSelectCategory(categories, 0, from: index < 0 ? null : index);
    }
  }

  /// A on an XMB Settings item.
  void _runXmbAction(String name) {
    switch (name) {
      case 'settings':
        setState(() => _settingsOpen = true);
        _syncNativeFocusedLaunch();
      case 'layout':
        _openAppearancePanel(AppearancePanelKind.layout);
      case 'theme':
        _openAppearancePanel(AppearancePanelKind.themeEditor);
      case 'search':
        _openSearch();
      case 'recents':
        _openRecents();
    }
  }

  void _onXmbActivate(XmbItem item) {
    if (item.id != _focusedId) {
      _focusId(item.id, click: false);
    }
    if (_homeEditing) {
      // M79: edit mode never launches or runs an XMB action.
      return;
    }
    if (item.kind == XmbItemKind.collection) {
      _openCollectionFromHome(item.id);
      return;
    }
    final app = item.app;
    _click(UiClick.select);
    if (app != null) {
      _launch(app);
    } else {
      _runXmbAction(xmbActionName(item.id));
    }
  }

  /// `home-layout-state` Name, empty while Home is not the tab on screen.
  String _homeLayoutPeerStatusNow() {
    if (_tab != HomeTab.home) {
      return '';
    }
    final layout = _homeLayout;
    final id = _focusedId;
    if (layout == 'xmb' && _homeLayoutHasContent) {
      final categories = _xmbCategories();
      final category = categories[_xmbCategoryIndexIn(categories)];
      final index = category.indexOfId(id);
      return homeLayoutStatus(
        layout: layout,
        category: category.id,
        focusId: index < 0 ? null : id,
        index: index + 1,
        total: category.items.length,
        title: index < 0 ? null : category.items[index].title,
      );
    }
    final apps = _homePins;
    final index = apps.indexWhere((app) => app.id == id);
    if (layout == 'carousel' && index >= 0) {
      _carouselIndex = index;
    }
    return homeLayoutStatus(
      layout: layout,
      focusId: id != null && isNowPlayingId(id) ? 'now-playing' : id,
      index: index + 1,
      total: apps.length,
      title: index < 0 ? null : apps[index].title,
    );
  }

  String _sentHomeLayoutPeer = '';

  /// Layout Home was last drawn with; a change re-homes focus once no
  /// overlay (the Layout panel) is up.
  late String _shownHomeLayout = _homeLayout;
  bool _homeLayoutChanged = false;

  void _syncHomeLayoutPeer() {
    if (_homeLayout != _shownHomeLayout) {
      _shownHomeLayout = _homeLayout;
      _homeLayoutChanged = true;
    }
    // Keep Home focus on something this layout shows (layout switch, unpin,
    // a stale Now Playing id) before reporting it. A switch keeps the
    // focused game when the new layout has it.
    if (_tab == HomeTab.home && !_overlayOpen) {
      if (_homeLayoutChanged) {
        _homeLayoutChanged = false;
        // Settings is reached through other XMB columns. Restore the Home
        // row instead of a game passed on the way to the Layout action.
        final id = _focusedId;
        final homeRow = _xmbItemIndex['home'];
        final pins = _homePins;
        final homeGame = homeRow != null && homeRow < pins.length
            ? pins[homeRow].id
            : _homeGameFocus;
        _healHomeLayoutFocus(
          prefer:
              id != null &&
                  (_library.byId(id) != null ||
                      _library.homeCollection(id) != null)
              ? id
              : homeGame,
        );
      } else if (_homeLayout != 'standard' &&
          _homeLayoutHasContent &&
          !_homeLayoutFocusValid) {
        _healHomeLayoutFocus(prefer: _focusedId);
      }
    }
    // A column rebuild can reattach a previously focused node. Keep Flutter
    // focus on the model selection, without selecting that stale row.
    final selected = _focusedId;
    if (_tab == HomeTab.home &&
        _homeLayout != 'standard' &&
        !_overlayOpen &&
        _jumpBackRecord == null &&
        selected != null &&
        !_nodeFor(selected).hasFocus &&
        _nodeFor(selected).context != null) {
      _nodeFor(selected).requestFocus();
    }
    final status = _homeLayoutPeerStatusNow();
    if (_layoutTiming && _layoutTimedId == _focusedId &&
        _layoutFocusClock != null) {
      final frame = WidgetsBinding.instance.platformDispatcher.frameData.frameNumber;
      if (frame >= 0 && _focusedId != null) {
        _layoutRasterFrames[frame] = _focusedId!;
        if (_layoutRasterFrames.length > 64) {
          _layoutRasterFrames.remove(_layoutRasterFrames.keys.first);
        }
      }
      ScanTrace.write('layout_frame id=$_focusedId '
          'focus_to_frame_ms=${_layoutFocusClock!.elapsedMilliseconds} frame=$frame');
      _layoutFocusClock = null;
    }
    HomeScreen.homeLayoutPeerStatus = status;
    if (!Platform.isWindows || status == _sentHomeLayoutPeer) {
      return;
    }
    _sentHomeLayoutPeer = status;
    unawaited(WindowsNativeBridge.setHomeLayoutPeer(status));
  }

  void _onLayoutRasterTiming(List<ui.FrameTiming> timings) {
    for (final timing in timings) {
      final id = _layoutRasterFrames.remove(timing.frameNumber);
      if (id != null) {
        // Join by the engine's frame number, not DateTime or an animation
        // timestamp. Raster completion is not proof of physical scanout.
        ScanTrace.write('layout_raster id=$id frame=${timing.frameNumber} '
            'build_us=${timing.buildDuration.inMicroseconds} '
            'raster_us=${timing.rasterDuration.inMicroseconds} '
            'span_us=${timing.totalSpan.inMicroseconds}');
      }
    }
  }

  int _displayPage(HomeDeckMetrics metrics) {
    return _page.clamp(0, _pageCount(metrics) - 1);
  }

  @override
  Widget build(BuildContext context) {
    // Invalidate before building the new callbacks, not in post-frame peer
    // publication: fresh accessibility focus after closing must work at once.
    if (_carouselOverlayOpen != _overlayOpen) {
      _carouselOverlayOpen = _overlayOpen;
      _carouselOverlayEpoch++;
    }
    final size = MediaQuery.sizeOf(context);
    final metrics = HomeDeckMetrics.of(size);
    final pages = _pageCount(metrics);
    final page = _displayPage(metrics);
    // Art IO only after scans have committed and finished (M60 populate).
    final artActive = !_anyScanBusy && _library.apps.isNotEmpty;
    if (artActive != _library.art.active) {
      ScanTrace.write(
        'art_gate busy=$_anyScanBusy apps=${_library.apps.length}',
      );
    }
    _library.art.active = artActive;
    // M98 downloads use the same gate: never during a scan (M60 rescan
    // included) or on an empty library.
    _library.autoArt.gate = artActive;
    // Recents IO uses the same gate: never during a scan or on empty.
    _library.recents.active = artActive;
    _library.collections.active = artActive;
    _library.searchHistory.active = artActive;
    // Keep a previously loaded store writable after the final game leaves.
    // A cold empty library still does no notification IO unless an event occurs.
    final notifications = _library.notifications;
    notifications.active =
        !_anyScanBusy &&
        (_library.apps.isNotEmpty ||
            notifications.loaded ||
            notifications.entries.isNotEmpty);
    final focused = _focusedRecord;
    final focusedArt = focused == null ? null : _library.artFor(focused);
    final File? artFile = focused == null
        ? null
        : (focusedArt?.artCover ?? _library.iconFile(focused));
    final File? heroFile = _tab == HomeTab.home || _insideFolder
        ? focusedArt?.heroFile
        : null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        // Publish the committed Home focus before secondary artwork/status
        // peer traffic during navigation. Overlay transitions retain their
        // guard/mirror ordering. Never publish ahead of the committed frame.
        final prioritizeLayout = _tab == HomeTab.home &&
            _homeLayout != 'standard' && !_overlayOpen && !_mirrorOverlay;
        if (prioritizeLayout) {
          _syncHomeLayoutPeer();
        }
        _syncLibraryPeers(metrics);
        _syncGameArtPeer();
        _syncRecentsPeers();
        _syncJumpBackPeers();
        _healHomeEdit();
        _syncHomeEditPeers();
        _syncGameDetailPeers();
        _syncGameSettingsPeers();
        _syncNotificationsPeers();
        _syncMediaPeers();
        _syncSearchPeers();
        _syncCollectionPeers();
        _syncCollectionHomePeers();
        _syncDockRevealPeer();
        _syncStartPagePeers();
        _syncHomeMusicPeers();
        _syncCustomMusicPeers();
        _syncFaceButtonsPeers();
        _syncRightStickPeers();
        _syncDisplayPeers();
        _syncRetroPeers();

        _syncAutoArtPeers();
        _syncRomFolderPeers();
        _syncMotionPeers();
        _syncTileMenuPeer();
        _syncMirrorForOverlay();
        _syncAppearancePeer(focusedArt);
        if (!prioritizeLayout) {
          _syncHomeLayoutPeer();
        }
      }
    });

    return Shortcuts(
      shortcuts: _searchOpen || _naming != null || _gameSettings?.entry != null
          ? _searchShortcuts
          : _shortcuts,
      child: Actions(
        actions: _actions(metrics),
        child: FocusTraversalGroup(
          policy: ReadingOrderTraversalPolicy(),
          child: Focus(
            autofocus: true,
            child: Scaffold(
              body: Listener(
                behavior: HitTestBehavior.translucent,
                onPointerDown: (_) => _bumpDockActivity(),
                child: DynamicBorderScope(
                  color: _dynamicBorderColor(focusedArt),
                  child: BackdropGroup(
                child: Stack(
                  children: [
                    // M84: the backdrop follows focus only once it has
                    // settled (artSettleDelay), and at most one outgoing
                    // layer fades under the new one.
                    SettledArt<
                        ({
                          Color color,
                          File? imageFile,
                          File? heroFile,
                          bool heroStrong,
                        })>(
                      settleKey: _tab == HomeTab.allApps && heroFile == null
                          ? 'library-home'
                          : '${_focusedId ?? 'none'}|${heroFile?.path}',
                      data: (
                        color: _tab == HomeTab.allApps
                            ? backdropColorFor(nowPlayingId)
                            : backdropColorFor(_focusedId ?? 'home'),
                        imageFile: _tab == HomeTab.allApps ? null : artFile,
                        heroFile: heroFile,
                        heroStrong: _library.state.heroesEnabled,
                      ),
                      // M95 "Art settle" (Standard = M84's 120 ms).
                      delay: backdropSettleFor(_library.state.artSettle),
                      builder: (context, key, backdrop) => AnimatedSwitcher(
                        // M95 "Animate heroes" off: switch at once.
                        duration: _library.state.animateHeroes
                            ? const Duration(milliseconds: 280)
                            : Duration.zero,
                        layoutBuilder: newestOutgoingLayout,
                        // A fast return to the same game can overlap an
                        // outgoing backdrop. Let the switcher key each
                        // transition instance.
                        transitionBuilder: (child, animation) =>
                            FadeTransition(
                              opacity: animation,
                              child: RepaintBoundary(child: child),
                            ),
                        child: ArtBackdrop(
                          key: ValueKey(key),
                          color: backdrop.color,
                          imageFile: backdrop.imageFile,
                          heroFile: backdrop.heroFile,
                          heroStrong: backdrop.heroStrong,
                        ),
                      ),
                    ),
                    Column(
                      children: [
                        HomeTopBar(
                          homeLayout: _tab == HomeTab.home,
                          metrics: metrics,
                          title: _selectedTitle,
                          now: _now,
                          batteryPercent: _status.batteryPercent,
                          fullscreen: _window.isFullscreen,
                          // Home: page dots in the centered pill (iiSU WiiSU).
                          // Library / folders / other tabs keep the text title.
                          // Zero-pin empty chrome has no pages to select.
                          // Carousel / XMB have no pages (M75).
                          pageCount: _homePaged ? pages : null,
                          page: _homePaged ? page : null,
                          onSelectPage: _homePaged ? _goToPage : null,
                          onNotifications: _openNotifications,
                          unreadNotifications:
                              _library.notifications.unreadCount,
                          onFriends: _openFriends,
                          // M79: pencil (edit Home) next to the bell.
                          onEdit: _homeChromeAvailable
                              ? () {
                                  if (_overlayOpen) {
                                    return;
                                  }
                                  _click(UiClick.select);
                                  _homeEditToggledAt =
                                      DateTime.fromMillisecondsSinceEpoch(0);
                                  _toggleHomeEdit();
                                }
                              : null,
                          editActive: _homeEditing,
                          editFocused:
                              _homeChromeAvailable && _chromeIndex == 0,
                          bellFocused:
                              _homeChromeAvailable && _chromeIndex == 1,
                          // M96 Settings "System status".
                          showStatus: _library.state.showSystemStatus,
                        ),
                        Expanded(
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal:
                                  _tab == HomeTab.home ||
                                      _tab == HomeTab.allApps
                                  ? (_insideFolder ? 0 : 12 * metrics.scale)
                                  : 36 * metrics.scale,
                              vertical: 4 * metrics.scale,
                            ),
                            child:
                                    _tab == HomeTab.home ||
                                        _tab == HomeTab.allApps
                                ? _tabBody(metrics, page, pages)
                                : GlassPanel(
                                    child: _tabBody(metrics, page, pages),
                                  ),
                          ),
                        ),
                        AnimatedSize(
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOutCubic,
                          child: _dockVisible
                              ? Padding(
                                  padding: EdgeInsets.only(
                                    top: 8 * metrics.scale,
                                    bottom: _tab == HomeTab.home
                                        ? CornerHints.reservedHeight(
                                            context,
                                            metrics,
                                          )
                                        : 52 * metrics.scale,
                                  ),
                                  child: DockEntrance(
                                    key: const ValueKey('dock-entrance'),
                                    child: TabDock(
                                      metrics: metrics,
                                      active: _tab,
                                      onSelect: _selectTab,
                                      onSearch: _openSearch,
                                          blur: !_overlayOpen,
                                    ),
                                  ),
                                )
                              : Semantics(
                                  key: const Key('dock-reveal-hit'),
                                  button: true,
                                  label: 'Show tabs',
                                  // One leaf node: without this the
                                  // GestureDetector adds a nameless tap
                                  // child over the whole strip. The Ally's
                                  // AutomationId handle is the native
                                  // `dock-reveal-hit` peer.
                                  excludeSemantics: true,
                                  onTap: () =>
                                      _revealDock(forceInsideFolder: true),
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                        onTap: () => _revealDock(
                                          forceInsideFolder: true,
                                        ),
                                    child: SizedBox(
                                      height: _tab == HomeTab.home
                                          ? CornerHints.reservedHeight(
                                              context,
                                              metrics,
                                            )
                                          : 52 * metrics.scale,
                                      width: double.infinity,
                                    ),
                                  ),
                                ),
                        ),
                      ],
                    ),
                    // M96 Settings "Button hints": off removes the hint
                    // pills only. They float over the bottom band, whose
                    // height (CornerHints.reservedHeight) stays, so the
                    // dock and grid never move.
                    if (_library.state.showButtonHints)
                      CornerHints(
                        metrics: metrics,
                        onBack: _dismiss,
                        onDetails: _openDetails,
                        onSelect: _handleConfirm,
                        onMenu: () => unawaited(_openMenu()),
                      ),
                        // One shared glass layer under every overlay (the
                        // full-screen detail page is opaque and needs none).
                        if (_overlayOpen && _detailGameId == null)
                          const Positioned.fill(
                            key: Key('overlay-glass'),
                            child: IgnorePointer(
                              child: GlassBlur(child: SizedBox.expand()),
                            ),
                          ),
                    if (_failure != null)
                      LaunchErrorView(
                        key: const Key('launch-error-dialog'),
                        failure: _failure!,
                        appName: _failureApp ?? 'This app',
                        scale: metrics.scale,
                        onDismiss: _dismiss,
                      ),
                    if (_menuOpen)
                      _tileMenu(metrics.scale, selected: _menuRow),
                    if (_addOpen)
                      AddTileSheet(
                        controller: _library,
                        scale: metrics.scale,
                        onClose: () => setState(() => _addOpen = false),
                        onAdded: (id) {
                          // Close sheet first so Library / Home tiles remount.
                          setState(() => _addOpen = false);
                          // Library Add (incl. Empty Library CTA): open the
                          // game's folder and focus the record so pin CTA / H
                          // see `_focusedRecord` (M57-core).
                          if (_tab == HomeTab.allApps) {
                            _focusLibraryRecord(id);
                            return;
                          }
                          // Set focused id synchronously so Enter via
                          // HardwareKeyboard / runner hook launches even if
                          // FocusNode is not attached yet. Await the mirror so
                          // Ally SendKeys Enter cannot race an empty path.
                          setState(() => _focusedId = id);
                          unawaited(_syncNativeFocusedLaunchAwait());
                          // Focus after the sheet leaves the tree and the new
                          // Home pin is built; requestFocus on a detached node
                          // was leaving keyboard focus on Now Playing.
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            if (!mounted) {
                              return;
                            }
                            _focusId(id);
                                WidgetsBinding.instance.addPostFrameCallback((
                                  _,
                                ) {
                              if (!mounted) {
                                return;
                              }
                              _nodeFor(id).requestFocus();
                              unawaited(_syncNativeFocusedLaunchAwait());
                            });
                          });
                        },
                      ),
                    if (_search case final search?)
                      GlobalSearchSheet(
                        session: search,
                        controller: _library,
                        scale: metrics.scale,
                        onClose: () {
                          _click(UiClick.back);
                          _closeSearch();
                        },
                        onActivate: _activateSearchHit,
                        onRunRecent: (index) {
                          search.focusRecent(index);
                          _runRecentSearch();
                        },
                        onRemoveRecent: _removeRecentSearch,
                        onPickChip: _pickSearchChip,
                        onClearFilter: _clearSearchFilter,
                      ),
                    if (_notificationsOpen)
                      NotificationsPanel(
                        scale: metrics.scale,
                        entries: _library.notifications.entries,
                        focus: _notificationsFocus,
                        fresh: _notificationsFresh,
                        now: _now,
                        artFor: _notificationArt,
                        onActivate: (index) {
                          setState(() => _notificationsFocus = index);
                          _activateNotification(index);
                        },
                        onDismiss: _dismissNotification,
                        onClear: _clearNotifications,
                        onClose: _closeNotifications,
                      ),
                    if (_friendsOpen)
                      FriendsPanel(
                        scale: metrics.scale,
                        onClose: () => setState(() => _friendsOpen = false),
                      ),
                    if (_recentsOpen)
                      RecentsPanel(
                        scale: metrics.scale,
                        apps: _library.recentApps,
                        selected: _recentsIndex,
                        coverFor: (app) =>
                            _library.artFor(app)?.artCover ??
                            _library.iconFile(app),
                        onLaunch: _launchRecent,
                        onClose: _closeRecents,
                      ),
                    if (_widgetsOpen)
                      WidgetsPanel(
                        scale: metrics.scale,
                        onClose: () => setState(() => _widgetsOpen = false),
                        onNowPlaying: () {
                          setState(() => _widgetsOpen = false);
                          _goToPage(0);
                          _focusId(nowPlayingId);
                        },
                      ),
                    if (_manageMediaOpen && _media == null)
                      ManageMediaPanel(
                        scale: metrics.scale,
                            onClose: () =>
                                setState(() => _manageMediaOpen = false),
                        hintsEnabled: _library.state.manageMediaHints,
                        onToggleHints: () {
                          unawaited(
                            _library.setManageMediaHints(
                              !_library.state.manageMediaHints,
                            ),
                          );
                        },
                      ),
                        if (_appearancePanel != null)
                          AppearancePanel(
                            kind: _appearancePanel!,
                            state: _library.state,
                            selected: _appearanceRow,
                        scale: metrics.scale,
                            onClose: _closeAppearancePanel,
                            onActivate: (row) {
                              setState(() => _appearanceRow = row);
                              _applyAppearanceRow(row, 0);
                        },
                      ),
                    if (_settingsOpen)
                      SettingsStub(
                        focusScope: _settingsFocus,
                        windowMode: _window,
                        scale: metrics.scale,
                        recentsCount: _library.recentApps.length,
                        onClearRecents: _library.recents.clear,
                        showJumpBack: _library.state.showJumpBack,
                        onShowJumpBack: (enabled) {
                          unawaited(_library.setShowJumpBack(enabled));
                        },
                        showHiddenGames: _library.state.showHiddenGames,
                        hiddenGamesCount: _library.state.gameOverrides.values
                            .where((o) => o.hidden)
                            .length,
                        onShowHiddenGames: (enabled) {
                          unawaited(_library.setShowHiddenGames(enabled));
                        },
                        searchHistoryCount:
                            _library.searchHistory.entries.length,
                        onClearSearchHistory: _library.searchHistory.clear,
                        fullscreenOnLaunch:
                            _library.state.window.fullscreenOnLaunch,
                        onFullscreenOnLaunch: (enabled) {
                          unawaited(_setFullscreenOnLaunch(enabled));
                        },
                        restoreOnExit: _library.state.window.restoreOnExit,
                        onRestoreOnExit: (enabled) {
                          unawaited(_setRestoreOnExit(enabled));
                        },
                        startAtSignIn: _library.state.window.startAtSignIn,
                        onStartAtSignIn: (enabled) {
                          unawaited(_setStartAtSignIn(enabled));
                        },
                        onRunSetup: widget.onRunSetup,
                        startPage: _library.state.startPage,
                        onStartPage: (_) => _cycleStartPage(),
                        musicEnabled:
                            widget.music?.musicEnabled ??
                            _library.state.audio.musicEnabled,
                        homeTrack: _homeTrack,
                        onHomeTrack: (_) => _cycleHomeMusic(),
                        customMusic: _customMusic,
                        onCustomMusic: _customMusicRowPressed,
                        revealRequest: Object.hash(
                          _musicPickerCloses,
                          _customMusic,
                        ),
                        musicVolume:
                            widget.music?.musicVolume ??
                            _library.state.audio.musicVolume,
                            uiClicksEnabled:
                                _library.state.audio.uiClicksEnabled,
                        swapFaceButtons: _library.state.swapFaceButtons,
                        onSwapFaceButtons: _setSwapFaceButtons,
                        rightStickPaging: _library.state.rightStickPaging,
                        onRightStickPaging: _setRightStickPaging,
                        showButtonHints: _library.state.showButtonHints,
                        onShowButtonHints: _setShowButtonHints,
                        showSystemStatus: _library.state.showSystemStatus,
                        onShowSystemStatus: _setShowSystemStatus,
                        onRetroAction: _retroActionPressed,
                        retroSignedIn: _retro.signedIn,
                        retroUserName: _retro.userName,
                        retroBusy: _retro.busy,
                        retroSignOutArmed: _retroSignOutArmed,
                        retroMessage: _retroMessage,
                        onRetroFocusLost: _retroFocusLost,
                        retroFocusNode: _retroFocus,

                        autoArtwork: _library.state.autoArtwork,
                        onAutoArtwork: _setAutoArtwork,
                        onRunAutoArt: _runAutoArt,
                        autoArtSummary: autoArtSummary(
                          enabled: _library.state.autoArtwork,
                          counts: _library.autoArt.counts,
                          last: _library.autoArt.last,
                        ),
                        pageTransition: _library.state.pageTransition,
                        onPageTransition: _setPageTransition,
                        animateHeroes: _library.state.animateHeroes,
                        onAnimateHeroes: _setAnimateHeroes,
                        artSettle: _library.state.artSettle,
                        onArtSettle: _setArtSettle,
                        steamScanBusy: _steamScanBusy,
                        steamScanMessage: _steamScanMessage,
                        onScanSteam: _scanSteamLibrary,
                        startMenuScanBusy: _startMenuScanBusy,
                        startMenuScanMessage: _startMenuScanMessage,
                        onScanStartMenu: _scanStartMenu,
                        romFolders: _library.romFolders,
                        onPickRomRoot: _romAddPressed,
                        onRemoveRomFolder: _romRemovePressed,
                        romRemoveArmed: _romRemoveArmed,
                        romRemoveGames: _romRemoveGames,
                        onRomRemoveFocusLost: _romRemoveFocusLost,
                        romAddFocusNode: _romAddFocus,
                        romRevealRequest: Object.hash(
                          _romReveal,
                          _library.romFolders.length,
                        ),
                        romRevealIndex: _romRevealIndex,
                        onScanRoms: _scanRomFolder,
                        romScanBusy: _romScanBusy,
                        romScanMessage: _romScanMessage,
                        epicScanBusy: _epicScanBusy,
                        epicScanMessage: _epicScanMessage,
                        onScanEpic: _scanEpicLibrary,
                        gogScanBusy: _gogScanBusy,
                        gogScanMessage: _gogScanMessage,
                        onScanGog: _scanGogLibrary,
                        ubisoftScanBusy: _ubisoftScanBusy,
                        ubisoftScanMessage: _ubisoftScanMessage,
                        onScanUbisoft: _scanUbisoftLibrary,
                        eaScanBusy: _eaScanBusy,
                        eaScanMessage: _eaScanMessage,
                        onScanEa: _scanEaLibrary,
                        battlenetScanBusy: _battlenetScanBusy,
                        battlenetScanMessage: _battlenetScanMessage,
                        onScanBattlenet: _scanBattlenetLibrary,
                        xboxScanBusy: _xboxScanBusy,
                        xboxScanMessage: _xboxScanMessage,
                        onScanXbox: _scanXboxLibrary,
                        onClose: () {
                          if (_romBrowserOpen) {
                            // M94: Esc in the ROM folder browser goes up,
                            // like B (the Settings Dismiss action sees it
                            // first).
                            _romBrowserBack();
                            return;
                          }
                          if (_retroSheetOpen) {
                            // M97: Esc cancels the sign-in sheet.
                            _closeRetroSheet();
                            return;
                          }
                          setState(() {
                            _settingsOpen = false;
                            _disposeRomBrowser();
                            _disposeRetroSheet();
                            _retroSignOutArmed = false;
                            _retroMessage = null;
                            _musicPicker?.removeListener(_onMusicPicker);
                            _musicPicker?.dispose();
                            _musicPicker = null;
                            _romRemoveArmed = null;
                            _steamScanMessage = null;
                            _startMenuScanMessage = null;
                            _romScanMessage = null;
                            _epicScanMessage = null;
                            _gogScanMessage = null;
                            _ubisoftScanMessage = null;
                            _eaScanMessage = null;
                            _battlenetScanMessage = null;
                            _xboxScanMessage = null;
                          });
                        },
                        onToggleFullscreen: _toggleFullscreen,
                        onToggleBorderless: _toggleBorderless,
                        onUiClicksEnabled: (enabled) {
                          _library.setAudioPrefs(
                            _library.state.audio.copyWith(
                              uiClicksEnabled: enabled,
                            ),
                          );
                        },
                        onMusicEnabled: (enabled) {
                          final music = widget.music;
                          if (music != null) {
                            music.setEnabled(enabled);
                          } else {
                            _library.setAudioPrefs(
                              _library.state.audio.copyWith(
                                musicEnabled: enabled,
                              ),
                            );
                          }
                        },
                        onMusicVolume: (volume) {
                          final music = widget.music;
                          if (music != null) {
                            music.setVolume(volume);
                          } else {
                            _library.setAudioPrefs(
                              _library.state.audio.copyWith(
                                musicVolume: volume,
                              ),
                            );
                          }
                        },
                        onExit: () async {
                          await widget.music?.fadeOutAndStop();
                          await _window.close();
                        },
                      ),
                    if (_musicPickerOpen)
                      CustomMusicPicker(
                        session: _musicPicker!,
                        scale: metrics.scale,
                        onActivateRow: _musicPickerActivate,
                        onBack: _musicPickerBack,
                      ),
                    if (_retroSheetOpen)
                      RetroSignInSheet(
                        session: _retroSheet!,
                        scale: metrics.scale,
                        onPressKey: _retroSheetActivate,
                      ),
                    if (_romBrowserOpen)
                      RomFolderBrowser(
                        session: _romBrowser!,
                        scale: metrics.scale,
                        message: _romBrowserMessage,
                        onActivateRow: _romBrowserActivate,
                        onBack: _romBrowserBack,
                      ),
                    if (_detailsOpen)
                      _DetailsSheet(
                        name: _selectedTitle,
                        kindLabel: focused?.kind.wireName,
                        path: focused == null || focused.targets.isEmpty
                            ? null
                            : focused.targets.values.first.value,
                        romPath: focused == null || focused.targets.isEmpty
                            ? null
                            : focused.targets.values.first.romPath,
                        scale: metrics.scale,
                        onClose: () => setState(() => _detailsOpen = false),
                        onAddToHome:
                            focused == null || _library.isOnHome(focused.id)
                            ? null
                            : () {
                                // M56-core: same land-on-Home path as CTA / bare H.
                                setState(() => _detailsOpen = false);
                                unawaited(_pinFocusedToHome());
                              },
                        onRemoveFromHome:
                                focused == null ||
                                    !_library.isOnHome(focused.id)
                            ? null
                            : () {
                                _library.unpinFromHome(focused.id);
                                setState(() => _detailsOpen = false);
                              },
                        onRemove: focused == null
                            ? null
                            : () {
                                setState(() {
                                  _detailsOpen = false;
                                });
                                _showRemoveConfirmation(focused.id);
                              },
                      ),
                    ?_gameDetailPage(metrics),
                    ?_gameSettingsPanel(metrics),
                    if (_media case final media?)
                      GameMediaPanel(
                        session: media,
                        art: _library.byId(media.gameId) == null
                            ? null : _library.artFor(_library.byId(media.gameId)!),
                        icon: _library.byId(media.gameId) == null
                            ? null : _library.iconFile(_library.byId(media.gameId)!),
                        onClose: _closeMedia,
                      ),
                    ?_collectionSheet(metrics),
                    if (_pendingRemoveId != null)
                      _RemoveConfirm(
                        name:
                            _library.byId(_pendingRemoveId!)?.displayName ??
                            'this app',
                        scale: metrics.scale,
                        onConfirm: () {
                          unawaited(_confirmRemove());
                        },
                        onCancel: () {
                          setState(() => _pendingRemoveId = null);
                          unawaited(_clearRemoveArmedAndSyncLaunch());
                        },
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
        ),
      ),
    );
  }

  Widget _tabBody(HomeDeckMetrics metrics, int page, int pages) {
    switch (_tab) {
      case HomeTab.games:
        return GamesView(metrics: metrics);
      case HomeTab.achievements:
        return AchievementsView(
          metrics: metrics,
          overview: _achievementsOverview(),
          loading: _achievementsLoading,
          focusAppId: _achFocusAppId(),
          recentColumn: _achRecentColumn,
          recentIndex: _achRecentIndex,
          now: _now,
          iconFor: (app) =>
              _library.artFor(app)?.artCover ?? _library.iconFile(app),
          onOpenGame: (app) {
            if (!_overlayOpen) {
              _openGameDetail(app, achievements: true);
            }
          },
        );
      case HomeTab.friends:
        return FriendsView(metrics: metrics);
      case HomeTab.allApps:
        final focusFolder = _folderTitle;
        final focusMode = _libraryMode;
        final focusEpoch = _libraryFocusEpoch;
        return LibraryView(
          controller: _library,
          metrics: metrics,
          mode: _libraryMode,
          focusedId: _focusedId,
          hoveredId: _hoveredId,
          chipsFocused: _chipsFocused,
          moveMode: _moveMode && !_insideFolder,
          openFolderTitle: _folderTitle,
          onOpenFolder: _openFolder,
          onCloseFolder: _closeFolder,
          onPage: _pageLibraryGrid,
          onFocus: (id) {
            // A queued focus notification still belongs to the surface
            // that produced it. After Back it must not select an unseen
            // game under the root folders (A would launch that game).
            if (!mounted ||
                _tab != HomeTab.allApps ||
                _folderTitle != focusFolder ||
                _libraryMode != focusMode ||
                _libraryFocusEpoch != focusEpoch ||
                _overlayOpen) {
              return;
            }
            final currentMetrics = HomeDeckMetrics.of(MediaQuery.sizeOf(context));
            final ids = _gridFocusableIds(currentMetrics);
            final pager = _libraryPager(currentMetrics, ids.length)!;
            final index = ids.indexOf(id);
            final page = pager.pageOf(ids.indexOf(_focusedId ?? ''));
            if (index < pager.firstOn(page) || index >= pager.endOf(page)) {
              return;
            }
            if (_focusedId != id) {
              _click(UiClick.move);
              setState(() {
                _focusedId = id;
                _chipsFocused = false;
              });
            }
            _syncNativeFocusedLaunch();
          },
          onHover: (id) => setState(() => _hoveredId = id),
          onLaunch: (app) {
            // M86: a tap while reordering never launches.
            if (_collectionReorder == null) {
              _launch(app);
            }
          },
          onAdd: _addApp,
          // Empty CTA → same Add sheet as menu Add game (not Windows OFN).
          onEmptyAddGame: () {
            setState(() => _addOpen = true);
            _syncNativeFocusedLaunch();
          },
          onRescanAll: _rescanAllBusy ? null : _onRescanAllPressed,
          // M55 first-pin CTA → same path as menu Add to Home / bare H.
          onPinToHome: () => unawaited(_pinFocusedToHome()),
          onMode: (mode) => setState(() => _libraryMode = mode),
          focusNodeFor: _nodeFor,
          rescanning: _libraryRescanning,
          reorderPickedId: _collectionReorder?.gameId,
        );
      case HomeTab.home:
        if (!_homeLayoutHasContent) {
          return HomeEmptyView(
            metrics: metrics,
            onOpenLibrary: _openLibraryFromHomeEmpty,
          );
        }
        if (_homeLayout == 'carousel') {
          final focusEpoch = _libraryFocusEpoch;
          final overlayEpoch = _carouselOverlayEpoch;
          final editEpoch = _homeEditEpoch;
          final focusState = _library.state;
          final focusSurface =
              (_homeEditing, _chromeIndex, _editBarIndex, _jumpBackId);
          return _withHomeEditBar(metrics, CarouselHome(
            controller: _library,
            metrics: metrics,
            header: _jumpBackStrip(metrics),
            ringOnRow:
                _jumpBackRecord == null &&
                _chromeIndex == null &&
                _editBarIndex == null,
            pins: _homePins,
            focusedId: _focusedId,
            hoveredId: _hoveredId,
            focusNodeFor: _nodeFor,
            onFocus: (id) {
              // Retained accessibility focus belongs to the Home visit and
              // pins that produced it. It must not select an unseen game in
              // Library or revive after a tab/layout/overlay/pin round trip.
              if (!mounted ||
                  _tab != HomeTab.home ||
                  _homeLayout != 'carousel' ||
                  _overlayOpen ||
                  focusEpoch != _libraryFocusEpoch ||
                  overlayEpoch != _carouselOverlayEpoch ||
                  editEpoch != _homeEditEpoch ||
                  !identical(focusState, _library.state) ||
                  focusSurface !=
                      (_homeEditing, _chromeIndex, _editBarIndex, _jumpBackId) ||
                  !_homePins.any((pin) => pin.id == id)) {
                return;
              }
              if (_focusedId != id ||
                  _chromeIndex != null ||
                  _editBarIndex != null ||
                  _jumpBackId != null) {
                _focusId(id);
              }
            },
            onHover: (id) => setState(() => _hoveredId = id),
            onLaunch: _launch,
            onOpenCollection: (id) {
              if (_focusedId != id) {
                _focusId(id, click: false);
              }
              if (!_homeEditing) {
                _openCollectionFromHome(id);
              }
            },
          ));
        }
        if (_homeLayout == 'xmb') {
          final categories = _xmbCategories();
          final focusEpoch = _xmbFocusEpoch;
          return _withHomeEditBar(metrics, XmbHome(
            controller: _library,
            metrics: metrics,
            categories: categories,
            categoryIndex: _xmbCategoryIndexIn(categories),
            focusedId: _focusedId,
            hoveredId: _hoveredId,
            focusNodeFor: _nodeFor,
            onFocus: (id) {
              // Windows accessibility focus can arrive after the old column
              // was detached, including after returning to the same category.
              if (_tab != HomeTab.home || _homeLayout != 'xmb' ||
                  focusEpoch != _xmbFocusEpoch) {
                if (_layoutTiming) {
                  ScanTrace.write('layout_focus_ignored id=$id '
                      'owner_epoch=$focusEpoch current_epoch=$_xmbFocusEpoch');
                }
                return;
              }
              if (_focusedId != id) {
                _focusId(id);
              }
            },
            onHover: (id) => setState(() => _hoveredId = id),
            onActivate: _onXmbActivate,
            onSelectCategory: (index) {
              _click(UiClick.move);
              final current = categories[_xmbCategoryIndexIn(categories)];
              final at = current.indexOfId(_focusedId);
              _xmbSelectCategory(
                categories,
                index,
                from: at < 0 ? null : at,
              );
            },
          ));
        }
        final slots = _library.homeSlots(
          minLength: HomePager.slotCount(pages, metrics),
        );
        final homeFocusEpoch = _libraryFocusEpoch;
        final focusState = _library.state;
        final focusSurface = (
          _tab,
          _homeLayout,
          _homeEditing,
          page,
          _chromeIndex,
          _editBarIndex,
        );
        return Column(
          children: [
            if (_homeEditing) _homeEditBar(metrics),
            Expanded(
              child: HomePagedView(
                controller: _library,
                metrics: metrics,
                slots: slots,
                page: page,
                pages: pages,
                // The strip owns the focus ring while one of its cards is
                // focused; the grid tile is remembered, not ringed.
                focusedId:
                    _jumpBackRecord != null ||
                        _chromeIndex != null ||
                        _editBarIndex != null
                    ? null
                    : _focusedId,
                hoveredId: _hoveredId,
                moveMode: _homeEditing,
                pickedId: _editPickedId,
                music: widget.music,
                header: _jumpBackStrip(metrics),
                onFocus: (id) {
                  // Home and Library reuse game FocusNodes. A callback from
                  // before the Search/collection round trip is no longer input
                  // from this Home surface, even after its overlay is gone.
                  // Accessibility can also retain a tile callback after
                  // unpinning or paging. Only the current surface may change
                  // selection; fresh tile focus still intentionally leaves the
                  // edit bar.
                  if (!mounted ||
                      _tab != HomeTab.home ||
                      _overlayOpen ||
                      _libraryFocusEpoch != homeFocusEpoch ||
                      !identical(_library.state, focusState) ||
                      focusSurface != (
                        _tab,
                        _homeLayout,
                        _homeEditing,
                        _displayPage(metrics),
                        _chromeIndex,
                        _editBarIndex,
                      ) ||
                      !_pageFocusIds(page, metrics).contains(id)) {
                    return;
                  }
                  // Fresh focus may return to the same tile remembered under
                  // the bar; it still needs to leave chrome/bar navigation.
                  if (_focusedId != id ||
                      _chromeIndex != null ||
                      _editBarIndex != null) {
                    _focusId(id);
                  }
                },
                onHover: (id) => setState(() => _hoveredId = id),
                onLaunch: (app) =>
                    _homeEditing ? _editTapApp(app) : _launch(app),
                onEmptyActivate: (slot) =>
                    _homeEditing ? _editTapSlot(slot) : _addApp(),
                onReorderDrop: _onReorderDrop,
                onPage: _goToPage,
                focusNodeFor: _nodeFor,
                onOpenCollection: (id) => _homeEditing
                    ? _editTapId(id)
                    : _openCollectionFromHome(id),
              ),
            ),
            // Page dots live in the centered TitlePill on Home (not a second row).
          ],
        );
    }
  }
}

class _DetailsSheet extends StatelessWidget {
  const _DetailsSheet({
    required this.name,
    required this.scale,
    required this.onClose,
    this.kindLabel,
    this.path,
    this.romPath,
    this.onAddToHome,
    this.onRemoveFromHome,
    this.onRemove,
  });

  final String name;
  final String? kindLabel;
  final String? path;
  final String? romPath;
  final double scale;
  final VoidCallback onClose;
  final VoidCallback? onAddToHome;
  final VoidCallback? onRemoveFromHome;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final subtitle = [
      if (kindLabel != null && kindLabel!.isNotEmpty) kindLabel!,
      if (path != null && path!.isNotEmpty) path!,
      if (romPath != null && romPath!.isNotEmpty) romPath!,
    ].join('  ·  ');
    return Actions(
      actions: {
        DismissOverlayIntent: CallbackAction<DismissOverlayIntent>(
          onInvoke: (_) {
            onClose();
            return null;
          },
        ),
      },
      child: Focus(
        autofocus: true,
        child: Material(
          color: Colors.black.withValues(alpha: 0.45),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Material(
                key: const Key('details-menu'),
                color: const Color(0xFF1B2433),
                elevation: 8,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(24),
                  side: const BorderSide(color: HomeDeckColors.cyan, width: 2),
                ),
                child: Padding(
                  padding: EdgeInsets.all(22 * scale),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        name,
                        key: const Key('details-title'),
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 22 * scale,
                        ),
                      ),
                      if (subtitle.isNotEmpty) ...[
                        SizedBox(height: 6 * scale),
                        Text(
                          subtitle,
                          key: const Key('details-kind'),
                          style: TextStyle(
                            color: HomeDeckColors.muted,
                            fontWeight: FontWeight.w600,
                            fontSize: 13 * scale,
                          ),
                        ),
                      ],
                      SizedBox(height: 12 * scale),
                      if (onAddToHome != null)
                        _detailsRow(
                          key: const Key('details-add-to-home'),
                          label: 'Add to Home',
                          onTap: onAddToHome!,
                        ),
                      if (onRemoveFromHome != null)
                        _detailsRow(
                          key: const Key('details-remove-from-home'),
                          label: 'Remove from Home',
                          onTap: onRemoveFromHome!,
                        ),
                      if (onRemove != null)
                        _detailsRow(
                          key: const Key('details-remove'),
                          label: 'Remove from Library',
                          onTap: onRemove!,
                          danger: true,
                        ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          key: const Key('details-close'),
                          onPressed: onClose,
                          child: const Text('Close  ·  B'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _detailsRow({
    required Key key,
    required String label,
    required VoidCallback onTap,
    bool danger = false,
  }) {
    return ListTile(
      key: key,
      title: Text(
        label,
        style: TextStyle(
          color: danger ? HomeDeckColors.danger : Colors.white,
          fontWeight: FontWeight.w700,
        ),
      ),
      onTap: onTap,
    );
  }
}

class _RemoveConfirm extends StatelessWidget {
  const _RemoveConfirm({
    required this.name,
    required this.scale,
    required this.onConfirm,
    required this.onCancel,
  });

  final String name;
  final double scale;
  final VoidCallback onConfirm;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    return Material(
      key: const Key('remove-confirm'),
      color: Colors.black.withValues(alpha: 0.45),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: const Color(0xFF1B2433),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: HomeDeckColors.cyan, width: 3),
            ),
            child: Padding(
              padding: EdgeInsets.all(28 * scale),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Remove from library?',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 24 * scale,
                    ),
                  ),
                  SizedBox(height: 10 * scale),
                  Text(
                    name,
                    style: TextStyle(
                      color: HomeDeckColors.cyan,
                      fontWeight: FontWeight.w700,
                      fontSize: 20 * scale,
                    ),
                  ),
                  SizedBox(height: 22 * scale),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      TextButton(
                        key: const Key('remove-confirm-cancel'),
                        onPressed: onCancel,
                        child: const Text(
                          'Cancel  ·  B',
                          style: TextStyle(
                            color: HomeDeckColors.muted,
                            fontSize: 16,
                          ),
                        ),
                      ),
                      const SizedBox(width: 16),
                      FilledButton(
                        key: const Key('remove-confirm-ok'),
                        onPressed: onConfirm,
                        style: FilledButton.styleFrom(
                          backgroundColor: HomeDeckColors.danger,
                          foregroundColor: Colors.white,
                        ),
                        child: const Text('Remove  ·  A'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
