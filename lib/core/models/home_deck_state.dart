import 'package:homedeck/core/home_layouts.dart';
import 'package:homedeck/core/models/app_record.dart';
import 'package:homedeck/core/models/appearance_prefs.dart';
import 'package:homedeck/core/models/audio_prefs.dart';
import 'package:homedeck/core/models/game_overrides.dart';
import 'package:homedeck/core/models/home_layout.dart';
import 'package:homedeck/core/models/tile_layout.dart';
import 'package:homedeck/core/rom_folders.dart';
import 'package:homedeck/core/motion.dart';
import 'package:homedeck/core/start_page.dart';

/// Window chrome persisted with the library.
class WindowPrefs {
  const WindowPrefs({
    this.fullscreen = false,
    this.borderless = false,
    this.fullscreenOnLaunch = true,
    this.restoreOnExit = true,
    this.startAtSignIn = false,
  });

  final bool fullscreen;
  final bool borderless;

  /// When true (default), successful Enter / launchFocused enters the same
  /// fullscreen chrome path as F11 so the game covers a handheld display.
  final bool fullscreenOnLaunch;

  /// When true (default), a tracked local .exe/.lnk exit leaves launch
  /// fullscreen (if we entered it) and brings HomeDeck to the foreground.
  /// Store URIs (steam://) are best-effort launch only — no process wait.
  final bool restoreOnExit;

  /// When true, HomeDeck is registered in the per-user Run key and starts
  /// (with `--autostart`) at Windows sign-in. Default off.
  final bool startAtSignIn;

  WindowPrefs copyWith({
    bool? fullscreen,
    bool? borderless,
    bool? fullscreenOnLaunch,
    bool? restoreOnExit,
    bool? startAtSignIn,
  }) {
    return WindowPrefs(
      fullscreen: fullscreen ?? this.fullscreen,
      borderless: borderless ?? this.borderless,
      fullscreenOnLaunch: fullscreenOnLaunch ?? this.fullscreenOnLaunch,
      restoreOnExit: restoreOnExit ?? this.restoreOnExit,
      startAtSignIn: startAtSignIn ?? this.startAtSignIn,
    );
  }

  Map<String, Object?> toJson() => {
    'fullscreen': fullscreen,
    'borderless': borderless,
    'fullscreenOnLaunch': fullscreenOnLaunch,
    'restoreOnExit': restoreOnExit,
    'startAtSignIn': startAtSignIn,
  };

  factory WindowPrefs.fromJson(Map<String, Object?> json) {
    return WindowPrefs(
      fullscreen: json['fullscreen'] as bool? ?? false,
      borderless: json['borderless'] as bool? ?? false,
      // Missing key → console-feel default ON.
      fullscreenOnLaunch: json['fullscreenOnLaunch'] as bool? ?? true,
      restoreOnExit: json['restoreOnExit'] as bool? ?? true,
      startAtSignIn: json['startAtSignIn'] as bool? ?? false,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is WindowPrefs &&
        other.fullscreen == fullscreen &&
        other.borderless == borderless &&
        other.fullscreenOnLaunch == fullscreenOnLaunch &&
        other.restoreOnExit == restoreOnExit &&
        other.startAtSignIn == startAtSignIn;
  }

  @override
  int get hashCode => Object.hash(
    fullscreen,
    borderless,
    fullscreenOnLaunch,
    restoreOnExit,
    startAtSignIn,
  );
}

/// Entire persisted HomeDeck library.
class HomeDeckState {
  const HomeDeckState({
    this.version = 1,
    this.apps = const [],
    this.layout = const TileLayout(),
    this.home = const HomeLayout(),
    this.window = const WindowPrefs(),
    this.audio = const AudioPrefs(),
    this.romRoot,
    this.extraRomFolders = const [],
    this.consoleFolderOrder = const [],
    this.storeFolderOrder = const [],
    this.hideEmptyPlatforms = true,
    this.dynamicBorders = false,
    this.manageMediaHints = false,
    this.layoutSelection = 'standard',
    this.fontSelection = 'system',
    this.glassBlur = true,
    this.heroesEnabled = false,
    this.darkModePlatformIcons = true,
    this.backgroundOpacity = 25,
    this.appearance = const AppearancePrefs(),
    this.showJumpBack = true,
    this.gameOverrides = const {},
    this.showHiddenGames = false,
    this.startPage = kStartPageHome,
    this.swapFaceButtons = false,
    this.rightStickPaging = true,
    this.pageTransition = kPageTransitionOff,
    this.animateHeroes = true,
    this.artSettle = kArtSettleStandard,
    this.showButtonHints = true,
    this.showSystemStatus = true,
    this.autoArtwork = false,
  });

  static const currentVersion = 1;

  final int version;
  final List<AppRecord> apps;
  final TileLayout layout;
  final HomeLayout home;
  final WindowPrefs window;
  final AudioPrefs audio;

  /// Absolute Windows folder scanned by ROM discovery (Settings picker).
  /// Overridden at scan time by `HOMEDECK_ROM_ROOT` when that env is set.
  final String? romRoot;

  /// M94 Settings "ROM folders": linked ROM folders after [romRoot] (iiSU
  /// Library "Add game library folder"). One ROM scan walks [romRoot] and
  /// these; `HOMEDECK_ROM_ROOT` still overrides all of them.
  final List<String> extraRomFolders;

  /// Every linked ROM folder, [romRoot] first (duplicates dropped).
  List<String> get romFolders => romFolderList(romRoot, extraRomFolders);

  /// Custom Library folder order when grouping by console (titles).
  /// Empty → default console/Native order from [groupLibrary].
  final List<String> consoleFolderOrder;

  /// Custom Library folder order when grouping by storefront (titles).
  /// Empty → default store/Emulated order from [groupLibrary].
  final List<String> storeFolderOrder;

  /// When true (default), Library root omits store/console folders with zero
  /// games. When false, empty folders that appear in [consoleFolderOrder] /
  /// [storeFolderOrder] remain visible.
  final bool hideEmptyPlatforms;

  /// Appearance → Dynamic borders (default off): the focused tile's ring
  /// takes the colour of its art.
  final bool dynamicBorders;

  /// Stub preference for Library Manage Media hints (default off).
  /// Panel toggle only — no scrapers, network calls, or artwork replace.
  final bool manageMediaHints;

  /// Home layout (M75): `standard` (paged grid), `carousel` or `xmb`.
  /// The Library tab is the same in every layout.
  final String layoutSelection;

  /// Bundled app font: `system` / `cal-sans` / `rounded`.
  final String fontSelection;

  /// Glass blur on overlays and the dock (default on); strength lives in
  /// [appearance].
  final bool glassBlur;

  /// Appearance → Heroes (default off): off is a soft, dimmed hero, on is
  /// sharp and bright.
  final bool heroesEnabled;

  /// Appearance → Platform icons (default on): store / console badge on
  /// game tiles. Key name predates the feature.
  final bool darkModePlatformIcons;

  /// Hero backdrop dim, 0–100 (default 25).
  final int backgroundOpacity;

  /// Theme colours, blur strength and selection ring (M71).
  final AppearancePrefs appearance;

  /// Settings → "Show Jump back in" (M76, default on): the Home page 0
  /// strip of the last played games.
  final bool showJumpBack;

  /// M82 per-game settings by game id (rename, hide, folder, launch
  /// options). Never touched by a scan.
  final Map<String, GameOverrides> gameOverrides;

  /// Settings → "Show hidden games" (M82, default off): hidden games show
  /// in Library and Search again so they can be found and unhidden.
  final bool showHiddenGames;

  /// Settings → "Start on": `home` (default) or `library`, the dock tab a
  /// fresh start opens on (see `lib/core/start_page.dart`).
  final String startPage;

  /// M91 Settings "Swap A/B and X/Y" (iiSU Input): controller B selects,
  /// A goes back, X / Y trade places (see `lib/core/face_buttons.dart`).
  final bool swapFaceButtons;

  /// M93 Settings "Right stick pages" (iiSU Input: right stick Scroll): the
  /// right stick turns Library / Home pages (see `lib/core/right_stick.dart`).
  final bool rightStickPaging;

  /// M95 Settings "Page transition" (iiSU Motion: page transition):
  /// [kPageTransitionOff] / [kPageTransitionSlide] / [kPageTransitionPop].
  final String pageTransition;

  /// M95 Settings "Animate heroes" (iiSU Motion: animate heroes): hero and
  /// backdrop art crossfade; off switches them at once.
  final bool animateHeroes;

  /// M95 Settings "Art settle" (iiSU Motion: asset settle delay):
  /// [kArtSettleStandard] / [kArtSettleCalm] / [kArtSettleSlow].
  final String artSettle;

  /// M96 Settings "Button hints" (iiSU Appearance: Button Hints): the
  /// controller hint pills in the bottom corners of Home and Library.
  final bool showButtonHints;

  /// M96 Settings "System status" (iiSU Appearance: Show System Status):
  /// the top bar's clock, date and battery.
  final bool showSystemStatus;

  /// M98 Settings "Automatic artwork" (opt-in, off by default): download
  /// missing covers, heroes and logos for exact matches only.
  final bool autoArtwork;

  List<AppRecord> get orderedApps {
    final byId = {for (final app in apps) app.id: app};
    final ordered = <AppRecord>[];
    for (final id in layout.orderedIds) {
      final app = byId.remove(id);
      if (app != null) {
        ordered.add(app);
      }
    }
    ordered.addAll(byId.values);
    return [
      for (var i = 0; i < ordered.length; i++) ordered[i].copyWith(position: i),
    ];
  }

  HomeDeckState copyWith({
    int? version,
    List<AppRecord>? apps,
    TileLayout? layout,
    HomeLayout? home,
    WindowPrefs? window,
    AudioPrefs? audio,
    String? romRoot,
    bool clearRomRoot = false,
    List<String>? extraRomFolders,
    List<String>? consoleFolderOrder,
    List<String>? storeFolderOrder,
    bool? hideEmptyPlatforms,
    bool? dynamicBorders,
    bool? manageMediaHints,
    String? layoutSelection,
    String? fontSelection,
    bool? glassBlur,
    bool? heroesEnabled,
    bool? darkModePlatformIcons,
    int? backgroundOpacity,
    AppearancePrefs? appearance,
    bool? showJumpBack,
    Map<String, GameOverrides>? gameOverrides,
    bool? showHiddenGames,
    String? startPage,
    bool? swapFaceButtons,
    bool? rightStickPaging,
    String? pageTransition,
    bool? animateHeroes,
    String? artSettle,
    bool? showButtonHints,
    bool? showSystemStatus,
    bool? autoArtwork,
  }) {
    return HomeDeckState(
      version: version ?? this.version,
      apps: apps ?? this.apps,
      layout: layout ?? this.layout,
      home: home ?? this.home,
      window: window ?? this.window,
      audio: audio ?? this.audio,
      romRoot: clearRomRoot ? null : (romRoot ?? this.romRoot),
      extraRomFolders: extraRomFolders ?? this.extraRomFolders,
      consoleFolderOrder: consoleFolderOrder ?? this.consoleFolderOrder,
      storeFolderOrder: storeFolderOrder ?? this.storeFolderOrder,
      hideEmptyPlatforms: hideEmptyPlatforms ?? this.hideEmptyPlatforms,
      dynamicBorders: dynamicBorders ?? this.dynamicBorders,
      manageMediaHints: manageMediaHints ?? this.manageMediaHints,
      layoutSelection: layoutSelection ?? this.layoutSelection,
      fontSelection: fontSelection ?? this.fontSelection,
      glassBlur: glassBlur ?? this.glassBlur,
      heroesEnabled: heroesEnabled ?? this.heroesEnabled,
      darkModePlatformIcons:
          darkModePlatformIcons ?? this.darkModePlatformIcons,
      backgroundOpacity: backgroundOpacity ?? this.backgroundOpacity,
      appearance: appearance ?? this.appearance,
      showJumpBack: showJumpBack ?? this.showJumpBack,
      gameOverrides: gameOverrides ?? this.gameOverrides,
      showHiddenGames: showHiddenGames ?? this.showHiddenGames,
      startPage: startPage == null
          ? this.startPage
          : normalizeStartPage(startPage),
      swapFaceButtons: swapFaceButtons ?? this.swapFaceButtons,
      rightStickPaging: rightStickPaging ?? this.rightStickPaging,
      pageTransition: pageTransition == null
          ? this.pageTransition
          : normalizePageTransition(pageTransition),
      animateHeroes: animateHeroes ?? this.animateHeroes,
      artSettle: artSettle == null
          ? this.artSettle
          : normalizeArtSettle(artSettle),
      showButtonHints: showButtonHints ?? this.showButtonHints,
      showSystemStatus: showSystemStatus ?? this.showSystemStatus,
      autoArtwork: autoArtwork ?? this.autoArtwork,
    );
  }

  Map<String, Object?> toJson() => {
    'version': version,
    'apps': apps.map((app) => app.toJson()).toList(growable: false),
    'layout': layout.toJson(),
    'home': home.toJson(),
    'window': window.toJson(),
    'audio': audio.toJson(),
    if (romRoot != null) 'romRoot': romRoot,
    // M94: only written when a second folder is linked.
    if (extraRomFolders.isNotEmpty) 'extraRomFolders': extraRomFolders,
    if (consoleFolderOrder.isNotEmpty)
      'consoleFolderOrder': consoleFolderOrder,
    if (storeFolderOrder.isNotEmpty) 'storeFolderOrder': storeFolderOrder,
    // Persist even when true so Ally / reload can assert the default key.
    'hideEmptyPlatforms': hideEmptyPlatforms,
    'dynamicBorders': dynamicBorders,
    'manageMediaHints': manageMediaHints,
    'layoutSelection': layoutSelection,
    'fontSelection': fontSelection,
    // Persist even when true so Ally / reload can assert the default key.
    'glassBlur': glassBlur,
    // Persist even when false so Ally / reload can assert the default key.
    'heroesEnabled': heroesEnabled,
    // Persist even when true so Ally / reload can assert the default key.
    'darkModePlatformIcons': darkModePlatformIcons,
    // Persist even at default so Ally / reload can assert the key.
    'backgroundOpacity': backgroundOpacity,
    'appearance': appearance.toJson(),
    // Persist even when true so Ally / reload can assert the default key.
    'showJumpBack': showJumpBack,
    if (gameOverrides.isNotEmpty)
      'gameOverrides': {
        for (final entry in gameOverrides.entries)
          if (!entry.value.isEmpty) entry.key: entry.value.toJson(),
      },
    if (showHiddenGames) 'showHiddenGames': true,
    // Home is the default; only a non-default start page is written.
    if (startPage != kStartPageHome) 'startPage': startPage,
    // Off is the default; only an enabled swap is written.
    if (swapFaceButtons) 'swapFaceButtons': true,
    // On is the default; only a disabled right stick is written.
    if (!rightStickPaging) 'rightStickPaging': false,
    // M95: only non-default motion values are written.
    if (pageTransition != kPageTransitionOff) 'pageTransition': pageTransition,
    if (!animateHeroes) 'animateHeroes': false,
    if (artSettle != kArtSettleStandard) 'artSettle': artSettle,
    // M96: both on by default; only a hidden one is written.
    if (!showButtonHints) 'showButtonHints': false,
    if (!showSystemStatus) 'showSystemStatus': false,
    // M98: off by default; only "on" is written.
    if (autoArtwork) 'autoArtwork': true,
  };

  factory HomeDeckState.fromJson(Map<String, Object?> json) {
    final rawApps = json['apps'];
    final apps = <AppRecord>[];
    if (rawApps is List) {
      for (final entry in rawApps) {
        if (entry is Map) {
          apps.add(
            AppRecord.fromJson(
              entry.map((key, value) => MapEntry('$key', value)),
            ),
          );
        }
      }
    }
    final rawLayout = json['layout'];
    var layout = rawLayout is Map
        ? TileLayout.fromJson(
            rawLayout.map((key, value) => MapEntry('$key', value)),
          )
        : TileLayout(
            orderedIds: List<String>.unmodifiable(
              apps.map((app) => app.id).toList()..sort((a, b) {
                final left = apps.firstWhere((app) => app.id == a).position;
                final right = apps.firstWhere((app) => app.id == b).position;
                return left.compareTo(right);
              }),
            ),
          );
    if (layout.orderedIds.isEmpty && apps.isNotEmpty) {
      final sorted = [...apps]
        ..sort((a, b) => a.position.compareTo(b.position));
      layout = TileLayout(
        orderedIds: List<String>.unmodifiable(sorted.map((app) => app.id)),
      );
    }
    final rawHome = json['home'];
    var home = const HomeLayout();
    if (rawHome is Map) {
      home = HomeLayout.fromJson(
        rawHome.map((key, value) => MapEntry('$key', value)),
      );
    } else if (layout.orderedIds.isNotEmpty) {
      // Legacy library.json had a single packed layout that was Home.
      home = HomeLayout(slots: List<String?>.unmodifiable(layout.orderedIds));
    }
    final rawWindow = json['window'];
    final rawAudio = json['audio'];
    final rawRomRoot = json['romRoot'];
    final rawAppearance = json['appearance'];
    return HomeDeckState(
      version: json['version'] as int? ?? currentVersion,
      apps: List<AppRecord>.unmodifiable(apps),
      layout: layout,
      home: home,
      window: rawWindow is Map
          ? WindowPrefs.fromJson(
              rawWindow.map((key, value) => MapEntry('$key', value)),
            )
          : const WindowPrefs(),
      audio: rawAudio is Map
          ? AudioPrefs.fromJson(
              rawAudio.map((key, value) => MapEntry('$key', value)),
            )
          : const AudioPrefs(),
      romRoot: rawRomRoot is String && rawRomRoot.trim().isNotEmpty
          ? rawRomRoot.trim()
          : null,
      extraRomFolders: List<String>.unmodifiable(
        _stringList(json['extraRomFolders'])
            .map((path) => path.trim())
            .where((path) => path.isNotEmpty),
      ),
      consoleFolderOrder: _stringList(json['consoleFolderOrder']),
      storeFolderOrder: _stringList(json['storeFolderOrder']),
      // Missing key → keep today's non-empty-only Library root.
      hideEmptyPlatforms: json['hideEmptyPlatforms'] as bool? ?? true,
      // Missing key → Dynamic Borders off.
      dynamicBorders: json['dynamicBorders'] as bool? ?? false,
      // Missing key → Manage Media hints stub off.
      manageMediaHints: json['manageMediaHints'] as bool? ?? false,
      // Carousel / XMB are not built; every value loads as standard.
      layoutSelection: _layoutSelection(json['layoutSelection']),
      // Missing key → System font.
      fontSelection: _fontSelection(json['fontSelection']),
      // Missing key → Glass blur on (iiSU Appearance default).
      glassBlur: json['glassBlur'] as bool? ?? true,
      // Missing key → Heroes off (matches iiSU Home heroes off).
      heroesEnabled: json['heroesEnabled'] as bool? ?? false,
      // Missing key → Platform icons on (iiSU Appearance default).
      darkModePlatformIcons: json['darkModePlatformIcons'] as bool? ?? true,
      // Missing key → Background opacity 25 (iiSU Appearance).
      backgroundOpacity: _backgroundOpacity(json['backgroundOpacity']),
      appearance: rawAppearance is Map
          ? AppearancePrefs.fromJson(
              rawAppearance.map((key, value) => MapEntry('$key', value)),
            )
          : const AppearancePrefs(),
      // Missing key → Jump back in shown (M76 default).
      showJumpBack: json['showJumpBack'] as bool? ?? true,
      gameOverrides: _gameOverrides(json['gameOverrides']),
      showHiddenGames: json['showHiddenGames'] as bool? ?? false,
      // Missing / unknown key → Home.
      startPage: normalizeStartPage(json['startPage']),
      swapFaceButtons: json['swapFaceButtons'] == true,
      // Missing / non-bool → on.
      rightStickPaging: json['rightStickPaging'] != false,
      // Missing / unknown → Off, On, Standard (the pre-M95 behaviour).
      pageTransition: normalizePageTransition(json['pageTransition']),
      animateHeroes: json['animateHeroes'] != false,
      artSettle: normalizeArtSettle(json['artSettle']),
      // Missing / non-bool → shown (the pre-M96 look).
      showButtonHints: json['showButtonHints'] != false,
      showSystemStatus: json['showSystemStatus'] != false,
      // Missing / non-bool → off.
      autoArtwork: json['autoArtwork'] == true,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is HomeDeckState &&
        other.version == version &&
        other.layout == layout &&
        other.home == home &&
        other.window == window &&
        other.audio == audio &&
        other.romRoot == romRoot &&
        _stringListEqual(other.extraRomFolders, extraRomFolders) &&
        _stringListEqual(other.consoleFolderOrder, consoleFolderOrder) &&
        _stringListEqual(other.storeFolderOrder, storeFolderOrder) &&
        other.hideEmptyPlatforms == hideEmptyPlatforms &&
        other.dynamicBorders == dynamicBorders &&
        other.manageMediaHints == manageMediaHints &&
        other.layoutSelection == layoutSelection &&
        other.fontSelection == fontSelection &&
        other.glassBlur == glassBlur &&
        other.heroesEnabled == heroesEnabled &&
        other.darkModePlatformIcons == darkModePlatformIcons &&
        other.backgroundOpacity == backgroundOpacity &&
        other.appearance == appearance &&
        other.showJumpBack == showJumpBack &&
        other.showHiddenGames == showHiddenGames &&
        other.startPage == startPage &&
        other.swapFaceButtons == swapFaceButtons &&
        other.rightStickPaging == rightStickPaging &&
        other.pageTransition == pageTransition &&
        other.animateHeroes == animateHeroes &&
        other.artSettle == artSettle &&
        other.showButtonHints == showButtonHints &&
        other.showSystemStatus == showSystemStatus &&
        other.autoArtwork == autoArtwork &&
        _overridesEqual(other.gameOverrides, gameOverrides) &&
        _appsEqual(other.apps, apps);
  }

  @override
  int get hashCode => Object.hash(
    version,
    layout,
    home,
    window,
    audio,
    romRoot,
    Object.hashAll(consoleFolderOrder),
    Object.hashAll(storeFolderOrder),
    hideEmptyPlatforms,
    dynamicBorders,
    manageMediaHints,
    layoutSelection,
    fontSelection,
    glassBlur,
    heroesEnabled,
    darkModePlatformIcons,
    backgroundOpacity,
    appearance,
    Object.hash(
      showJumpBack,
      showHiddenGames,
      startPage,
      swapFaceButtons,
      rightStickPaging,
      Object.hashAll(extraRomFolders),
      pageTransition,
      animateHeroes,
      artSettle,
      showButtonHints,
      showSystemStatus,
      autoArtwork,
      Object.hashAll(
        gameOverrides.entries.map((e) => Object.hash(e.key, e.value)),
      ),
    ),
    Object.hashAll(apps),
  );
}

List<String> _stringList(Object? raw) {
  if (raw is! List) {
    return const [];
  }
  return List<String>.unmodifiable([
    for (final entry in raw) '$entry',
  ]);
}

/// `standard` / `carousel` / `xmb`; anything else loads as `standard`.
String _layoutSelection(Object? raw) => normalizeHomeLayout(raw);

/// Bundled font ids; anything else → `system`.
String _fontSelection(Object? raw) {
  final value = raw is String ? raw.trim().toLowerCase() : '';
  switch (value) {
    case 'cal-sans':
    case 'rounded':
      return value;
    case 'system':
    default:
      return 'system';
  }
}

/// Clamp Background opacity to 0–100; missing/invalid → 25.
int _backgroundOpacity(Object? raw) {
  final value = switch (raw) {
    int i => i,
    num n => n.round(),
    String s => int.tryParse(s.trim()),
    _ => null,
  };
  if (value == null) {
    return 25;
  }
  if (value < 0) {
    return 0;
  }
  if (value > 100) {
    return 100;
  }
  return value;
}

bool _stringListEqual(List<String> a, List<String> b) {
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

bool _appsEqual(List<AppRecord> a, List<AppRecord> b) {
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

Map<String, GameOverrides> _gameOverrides(Object? raw) {
  if (raw is! Map) {
    return const {};
  }
  final out = <String, GameOverrides>{};
  raw.forEach((key, value) {
    if (value is Map) {
      final overrides = GameOverrides.fromJson(
        value.map((k, v) => MapEntry('$k', v)),
      );
      if (!overrides.isEmpty) {
        out['$key'] = overrides;
      }
    }
  });
  return Map<String, GameOverrides>.unmodifiable(out);
}

bool _overridesEqual(
  Map<String, GameOverrides> a,
  Map<String, GameOverrides> b,
) {
  if (a.length != b.length) {
    return false;
  }
  for (final entry in a.entries) {
    if (b[entry.key] != entry.value) {
      return false;
    }
  }
  return true;
}
