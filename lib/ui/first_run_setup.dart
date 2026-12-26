import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:homedeck/core/appearance.dart';
import 'package:homedeck/core/first_run.dart';
import 'package:homedeck/core/gamepad.dart';
import 'package:homedeck/core/home_layouts.dart';
import 'package:homedeck/core/library_controller.dart';
import 'package:homedeck/core/models/app_record.dart';
import 'package:homedeck/core/models/appearance_prefs.dart';
import 'package:homedeck/core/off_thread.dart';
import 'package:homedeck/core/windows_paths.dart';
import 'package:homedeck/platform/modal_folder_picker.dart';
import 'package:homedeck/platform/windows_native_bridge.dart';
import 'package:homedeck/ui/branding.dart';
import 'package:homedeck/ui/face_button_scope.dart';
import 'package:homedeck/ui/settings_stub.dart';
import 'package:material_ui/material_ui.dart';

/// Steps of the first-run flow, in order. The name is the `step=` value of
/// the `setup-state` UIA peer.
enum SetupStep { welcome, look, stores, rom, scan, pins, autostart }

/// Most games the pins step adds (Home page 1 holds 5×3).
const int kSetupMaxPins = 15;

Map<String, bool> Function() _detectJob(String? romRoot) =>
    () => detectSetupStoresSync(romRoot: romRoot);

List<String> Function() _listJob(String path) =>
    () => listSetupSubfoldersSync(path);

int Function() _countJob(String path) =>
    () => countRomFilesSync(path);

/// Rows of the ROM step before a folder browser is open.
enum _RomRow { no, yes, dialog }

/// M69 first-run setup: welcome → look & layout (M81) → stores → ROM folder
/// (M81) → scan → pins → start at sign-in, then Home. Fully controller-driven: D-pad moves, A selects, B goes back a
/// step, Start is Next. Skip finishes with defaults (no new pins, sign-in
/// setting unchanged).
///
/// Shown instead of Home, so none of Home's scan / empty-library / art
/// wiring runs while it is up. The scan reuses the Library import pipeline
/// (discovery and icon writes off the UI isolate).
class FirstRunSetup extends StatefulWidget {
  const FirstRunSetup({
    super.key,
    required this.controller,
    required this.store,
    required this.onDone,
    this.gamepad,
    this.offThread = runInline,
    this.detectStores,
    this.folderRoots,
    this.listFolders,
    this.countRoms,
    this.pickFolder,
  });

  final LibraryController controller;
  final FirstRunStore store;

  /// Setup finished or was skipped; `setup.json` is already marked done.
  final VoidCallback onDone;
  final GamepadSource? gamepad;
  final OffThreadRunner offThread;

  /// Test seam for store detection (store name → detected).
  final Future<Map<String, bool>> Function()? detectStores;

  /// Test seams for the ROM folder browser: its starting places, one
  /// folder's subfolders, the ROM count under a folder, and the Windows
  /// folder dialog. Null uses the real (off-thread) file system.
  final Future<List<String>> Function()? folderRoots;
  final Future<List<String>> Function(String path)? listFolders;
  final Future<int> Function(String path)? countRoms;
  final Future<String?> Function()? pickFolder;

  /// Last `setup-state` Name computed (empty = hidden); read by tests.
  static String peerStatus = '';

  /// Last `setup-rom-browse` Name (empty = browser closed); read by tests.
  static String browseStatus = '';

  @override
  State<FirstRunSetup> createState() => _FirstRunSetupState();
}

enum _FooterAction { back, skip, next }

class _FirstRunSetupState extends State<FirstRunSetup> {
  SetupStep _step = SetupStep.welcome;
  Map<String, bool>? _detected;
  bool _storesTouched = false;
  final Set<SetupStore> _selected = {};
  final List<String> _pins = [];
  late bool _autostart = widget.controller.state.window.startAtSignIn;

  // Look & layout: pending until Next on that step commits them.
  late String _theme = widget.controller.state.appearance.preset;
  late String _layout = widget.controller.state.layoutSelection;

  // ROM folder: the chosen root (pending until Next on that step) and its
  // ROM count. The browser lists the starting places when [_browsePath] is
  // null.
  late String? _romChoice = _initialRomRoot();
  late bool _romWanted = _romChoice != null;
  int? _romCount;
  bool _romCounting = false;
  int _romCountSeq = 0;
  bool _browsing = false;
  String? _browsePath;
  List<String> _browseItems = const [];
  List<String> _browseRoots = const [];
  bool _browseBusy = false;
  int _browseSeq = 0;
  bool _advancing = false;

  bool _scanning = false;
  SetupStore? _scanStore;
  int _scanDone = 0;
  int _scanTotal = 0;
  int _scanAdded = 0;
  bool _finishing = false;

  int _content = 0;
  bool _inFooter = true;
  _FooterAction _footer = _FooterAction.next;
  final GlobalKey _focusedItemKey = GlobalKey();

  DateTime _lastKeyEnter = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastNativeEnter = DateTime.fromMillisecondsSinceEpoch(0);

  _PeerState? _sentPeers;
  GamepadSource? _startedGamepad;

  LibraryController get _library => widget.controller;

  String? _initialRomRoot() {
    final root = widget.controller.state.romRoot?.trim();
    return root == null || root.isEmpty ? null : root;
  }

  @override
  void initState() {
    super.initState();
    _library.addListener(_onLibrary);
    _library.art.addListener(_onLibrary);
    HardwareKeyboard.instance.addHandler(_onKey);
    WindowsNativeBridge.onNudge = _nudgeFromNative;
    WindowsNativeBridge.onSetupPeer = _peerFromNative;
    if (Platform.isWindows) {
      WindowsNativeBridge.ensureInitialized();
      WindowsNativeBridge.onDismissOverlay = _backFromNative;
      WindowsNativeBridge.onLaunchFocused = _enterFromNative;
      WindowsNativeBridge.onConfirmFocused = _enterFromNative;
    }
    unawaited(_detect());
    // After the frame: a screen swapped out in this frame disposes (and
    // stops its gamepad / publishes its peers) before this runs.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      _startedGamepad = widget.gamepad;
      _startedGamepad?.start(_onGamepad);
      if (Platform.isWindows) {
        // Enter must never ShellExecute a game Home left mirrored.
        unawaited(WindowsNativeBridge.setFocusedLaunch(''));
        unawaited(WindowsNativeBridge.setRemoveArmed(false));
      }
      _syncPeers();
      // Run setup again with a saved ROM folder: count it for the ROM step.
      final romChoice = _romChoice;
      if (romChoice != null) {
        unawaited(_countRoms(romChoice));
      }
    });
  }

  @override
  void dispose() {
    _library.removeListener(_onLibrary);
    _library.art.removeListener(_onLibrary);
    HardwareKeyboard.instance.removeHandler(_onKey);
    if (identical(WindowsNativeBridge.onNudge, _nudgeFromNative)) {
      WindowsNativeBridge.onNudge = null;
    }
    if (identical(WindowsNativeBridge.onSetupPeer, _peerFromNative)) {
      WindowsNativeBridge.onSetupPeer = null;
    }
    if (identical(WindowsNativeBridge.onDismissOverlay, _backFromNative)) {
      WindowsNativeBridge.onDismissOverlay = null;
    }
    if (identical(WindowsNativeBridge.onLaunchFocused, _enterFromNative)) {
      WindowsNativeBridge.onLaunchFocused = null;
    }
    if (identical(WindowsNativeBridge.onConfirmFocused, _enterFromNative)) {
      WindowsNativeBridge.onConfirmFocused = null;
    }
    _startedGamepad?.stop();
    FirstRunSetup.peerStatus = '';
    FirstRunSetup.browseStatus = '';
    if (Platform.isWindows && _sentPeers != null) {
      unawaited(WindowsNativeBridge.setSetupPeers(status: ''));
    }
    super.dispose();
  }

  void _onLibrary() {
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _detect() async {
    Map<String, bool> detected;
    try {
      final custom = widget.detectStores;
      detected = custom != null
          ? await custom()
          : await widget.offThread(_detectJob(_library.state.romRoot));
    } catch (_) {
      detected = const {};
    }
    if (!mounted) {
      return;
    }
    _update(() {
      _detected = detected;
      if (!_storesTouched) {
        _selected
          ..clear()
          ..addAll(SetupStore.values.where((s) => detected[s.name] == true));
      }
    });
  }

  // ---- state helpers -------------------------------------------------------

  void _update(VoidCallback fn) {
    setState(fn);
    _syncPeers();
  }

  List<AppRecord> get _games => _library.apps;

  int get _contentCount => switch (_step) {
    SetupStep.welcome || SetupStep.scan => 0,
    SetupStep.look => 2,
    SetupStep.stores => SetupStore.values.length,
    SetupStep.rom => _browsing ? _browseRows.length : _romRows.length,
    SetupStep.pins => _games.length,
    SetupStep.autostart => 1,
  };

  /// The ROM step's question rows; the Windows folder dialog is an extra
  /// row on Windows (or when a test supplies [FirstRunSetup.pickFolder]).
  List<_RomRow> get _romRows => [
    _RomRow.no,
    _RomRow.yes,
    if (Platform.isWindows || widget.pickFolder != null) _RomRow.dialog,
  ];

  /// Browser rows: inside a folder, "Use this folder" and "Up" come first,
  /// then the subfolders (paths). At the starting places, only those.
  List<String> get _browseRows => [
    if (_browsePath != null) ...[_kUseRow, _kUpRow],
    ..._browseItems,
  ];

  static const _kUseRow = '<use>';
  static const _kUpRow = '<up>';

  String get _romStatus {
    final choice = _romWanted ? _romChoice : null;
    final count = _romCounting
        ? '?'
        : choice == null
        ? '0'
        : '${_romCount ?? 0}';
    return 'roms=$count rom=${choice ?? 'none'}';
  }

  String get _browseStatus {
    if (_step != SetupStep.rom || !_browsing) {
      return '';
    }
    final rows = _browseRows;
    final focus = _inFooter || rows.isEmpty
        ? 'none'
        : switch (rows[_content.clamp(0, rows.length - 1)]) {
            _kUseRow => 'use',
            _kUpRow => 'up',
            final path => path,
          };
    return 'busy=${_browseBusy ? 1 : 0} items=${_browseItems.length} '
        'path=${_browsePath ?? 'roots'} focus=$focus';
  }

  int get _columns => _step == SetupStep.pins ? 5 : 1;

  List<_FooterAction> get _footerActions {
    if (_scanning || _step == SetupStep.scan) {
      return const [];
    }
    return [
      if (_step != SetupStep.welcome) _FooterAction.back,
      _FooterAction.skip,
      _FooterAction.next,
    ];
  }

  String get _status =>
      'step=${_step.name} stores=${_selected.length} pins=${_pins.length} '
      'theme=$_theme layout=$_layout $_romStatus';

  void _syncPeers() {
    if (!mounted || _finishing) {
      return;
    }
    final actions = _footerActions;
    final peers = _PeerState(
      status: _status,
      back: actions.contains(_FooterAction.back),
      skip: actions.contains(_FooterAction.skip),
      next: actions.contains(_FooterAction.next),
      look: _step == SetupStep.look,
      rom: _step == SetupStep.rom && !_browsing,
      browse: _browseStatus,
    );
    FirstRunSetup.peerStatus = peers.status;
    FirstRunSetup.browseStatus = peers.browse;
    if (!Platform.isWindows || peers == _sentPeers) {
      return;
    }
    _sentPeers = peers;
    unawaited(
      WindowsNativeBridge.setSetupPeers(
        status: peers.status,
        back: peers.back,
        skip: peers.skip,
        next: peers.next,
        look: peers.look,
        rom: peers.rom,
        browse: peers.browse,
      ),
    );
  }

  void _goTo(SetupStep step) {
    _update(() {
      _step = step;
      _browsing = false;
      _content = 0;
      // Every step opens on Next, so A / Enter alone walks setup with its
      // defaults; Up reaches the step's rows (Ally gate 8 @ 3c33064: a
      // bare Enter toggled Epic, a pin and the sign-in switch).
      _inFooter = true;
      _footer = _FooterAction.next;
    });
    if (step == SetupStep.scan) {
      unawaited(_runScan());
    }
  }

  // ---- actions -------------------------------------------------------------

  bool get _blocked => _finishing || _scanning || _advancing || _dialogOpen;

  /// The Windows folder dialog is up: setup ignores every input until it
  /// returns (the dialog owns the keyboard; the runner hook stands down).
  bool _dialogOpen = false;

  void _next() {
    if (_blocked) {
      return;
    }
    switch (_step) {
      case SetupStep.welcome:
        _goTo(SetupStep.look);
      case SetupStep.look:
        unawaited(_advance(_commitLook, SetupStep.stores));
      case SetupStep.stores:
        _goTo(SetupStep.rom);
      case SetupStep.rom:
        unawaited(
          _advance(
            _commitRom,
            _selected.isEmpty ? SetupStep.pins : SetupStep.scan,
          ),
        );
      case SetupStep.scan:
        break;
      case SetupStep.pins:
        _goTo(SetupStep.autostart);
      case SetupStep.autostart:
        unawaited(_finish(apply: true));
    }
  }

  void _back() {
    if (_blocked) {
      return;
    }
    switch (_step) {
      case SetupStep.welcome:
      case SetupStep.scan:
        break;
      case SetupStep.look:
        _goTo(SetupStep.welcome);
      case SetupStep.stores:
        _goTo(SetupStep.look);
      case SetupStep.rom:
        if (_browsing) {
          _browseUp();
        } else {
          _goTo(SetupStep.stores);
        }
      case SetupStep.pins:
        _goTo(SetupStep.rom);
      case SetupStep.autostart:
        _goTo(SetupStep.pins);
    }
  }

  void _skip() {
    if (_blocked) {
      return;
    }
    unawaited(_finish(apply: false));
  }

  /// Runs [commit] (a preference write), then moves to [to]. Input waits
  /// meanwhile so a second Next cannot skip a step.
  Future<void> _advance(Future<void> Function() commit, SetupStep to) async {
    _advancing = true;
    final step = _step;
    try {
      await commit();
    } catch (error) {
      // A failed write must not strand setup; Settings can fix it later.
      // M83: the bell says so instead of failing silently.
      _library.notifications.setupError(switch (step) {
        SetupStep.look => 'saving your look',
        SetupStep.rom => 'saving the ROM folder',
        _ => 'saving ${step.name}',
      }, error);
    } finally {
      _advancing = false;
    }
    if (mounted) {
      _goTo(to);
    }
  }

  ThemePreset? get _themePreset =>
      kThemePresets.where((preset) => preset.id == _theme).firstOrNull;

  /// Look & layout Next: writes the theme preset and Home layout when they
  /// differ from what is saved (the same edits Appearance makes).
  Future<void> _commitLook() async {
    final state = _library.state;
    final preset = _themePreset;
    if (preset != null && state.appearance.preset != preset.id) {
      await _library.updateAppearance((s) => applyThemePreset(s, preset));
    }
    if (_library.state.layoutSelection != _layout) {
      await _library.setLayoutSelection(_layout);
    }
  }

  /// ROM step Next: saves the chosen folder (Settings shows it after).
  /// "No" leaves a folder saved earlier alone; it only keeps ROMs out of
  /// this scan.
  Future<void> _commitRom() async {
    final choice = _romChoice;
    if (_romWanted &&
        choice != null &&
        _library.state.romRoot != WindowsPaths.normalize(choice)) {
      await _library.setRomRoot(choice);
    }
  }

  void _cycleTheme(int delta) {
    final ids = [for (final preset in kThemePresets) preset.id];
    _update(() => _theme = cycle(ids, _theme, delta));
  }

  void _cycleLayout(int delta) {
    _update(() => _layout = cycle(kHomeLayouts, _layout, delta));
  }

  // ---- ROM folder ----------------------------------------------------------

  void _romNo() {
    _update(() {
      _romWanted = false;
      _browsing = false;
      _selected.remove(SetupStore.roms);
    });
  }

  void _romYes() {
    final choice = _romChoice;
    _update(() {
      _browsing = true;
      _content = 0;
      _inFooter = false;
    });
    unawaited(_browse(choice == null ? null : setupParentFolder(choice)));
  }

  Future<void> _romDialog() async {
    if (_dialogOpen) {
      return;
    }
    String? path;
    _update(() => _dialogOpen = true);
    try {
      final pick = widget.pickFolder;
      path = pick != null
          ? await pick()
          : await pickFolderModal(confirmButtonText: 'Use ROM folder');
    } catch (_) {
      path = null;
    } finally {
      if (mounted) {
        _update(() => _dialogOpen = false);
      } else {
        _dialogOpen = false;
      }
    }
    if (!mounted || path == null || path.trim().isEmpty) {
      return;
    }
    _chooseRom(path.trim());
  }

  void _chooseRom(String path) {
    _update(() {
      _romChoice = path;
      _romWanted = true;
      _browsing = false;
      _selected.add(SetupStore.roms);
      _content = _RomRow.yes.index;
      _inFooter = false;
    });
    unawaited(_countRoms(path));
  }

  Future<void> _countRoms(String path) async {
    final seq = ++_romCountSeq;
    _update(() => _romCounting = true);
    var count = 0;
    try {
      final custom = widget.countRoms;
      if (custom != null) {
        count = await custom(path);
      } else {
        // A typical ROM folder is counted right here (a few thousand
        // entries at most): a worker isolate's result was seen to sit
        // unread for 15s on a CI runner while the window was idle. Only a
        // bigger tree goes to the worker.
        final quick = countRomFilesBudgetedSync(
          path,
          maxEntries: kSetupRomInlineEntries,
        );
        count = quick.complete
            ? quick.count
            : await widget.offThread(_countJob(path));
      }
    } catch (_) {
      count = 0;
    }
    if (!mounted || seq != _romCountSeq) {
      return;
    }
    _update(() {
      _romCount = count;
      _romCounting = false;
    });
  }

  /// Lists [path] (null = the starting places) in the browser.
  Future<void> _browse(String? path) async {
    final seq = ++_browseSeq;
    _update(() {
      _browsePath = path;
      _browseBusy = true;
      _browseItems = const [];
      _content = 0;
      _inFooter = false;
    });
    List<String> items;
    try {
      if (path == null) {
        final custom = widget.folderRoots;
        // The starting places are cheap (a drive bitmask, a few local
        // folder checks), so they are read here: an isolate round-trip for
        // them stalled for 15s on a CI runner.
        items = custom != null ? await custom() : setupFolderRootsSync();
      } else {
        final custom = widget.listFolders;
        items = custom != null
            ? await custom(path)
            : await widget.offThread(_listJob(path));
      }
    } catch (_) {
      items = const [];
    }
    if (!mounted || seq != _browseSeq) {
      return;
    }
    _update(() {
      _browseItems = items;
      if (path == null) {
        _browseRoots = items;
      }
      _browseBusy = false;
      // Inside a folder, land on its first subfolder (or "Use").
      _content = path != null && items.isNotEmpty ? 2 : 0;
    });
  }

  /// B / Up in the browser: the parent folder; from a starting place or a
  /// drive root, the starting places; from those, close the browser.
  void _browseUp() {
    final path = _browsePath;
    if (path == null) {
      _update(() {
        _browsing = false;
        _content = _RomRow.yes.index;
        _inFooter = false;
      });
      return;
    }
    final lower = path.toLowerCase();
    final isRoot = _browseRoots.any((root) => root.toLowerCase() == lower);
    unawaited(_browse(isRoot ? null : setupParentFolder(path)));
  }

  void _browseActivate() {
    if (_browseBusy) {
      return;
    }
    final rows = _browseRows;
    if (_content >= rows.length) {
      return;
    }
    switch (rows[_content]) {
      case _kUseRow:
        final path = _browsePath;
        if (path != null) {
          _chooseRom(path);
        }
      case _kUpRow:
        _browseUp();
      case final folder:
        unawaited(_browse(folder));
    }
  }

  Future<void> _finish({required bool apply}) async {
    _finishing = true;
    if (apply) {
      for (final id in _pins) {
        if (!_library.isOnHome(id)) {
          await _library.pinToHome(id);
        }
      }
      final window = _library.state.window;
      if (window.startAtSignIn != _autostart) {
        await _library.setWindowPrefs(
          window.copyWith(startAtSignIn: _autostart),
        );
      }
    }
    await widget.store.markCompleted();
    if (mounted) {
      widget.onDone();
    }
  }

  Future<int> Function() _importFor(SetupStore store) => switch (store) {
    SetupStore.epic => _library.importEpic,
    SetupStore.steam => _library.importDiscovered,
    SetupStore.gog => _library.importGog,
    SetupStore.ubisoft => _library.importUbisoft,
    SetupStore.ea => _library.importEa,
    SetupStore.battlenet => _library.importBattlenet,
    SetupStore.xbox => _library.importXbox,
    SetupStore.roms => _library.importRoms,
    SetupStore.startMenu => _library.importStartMenu,
  };

  Future<void> _runScan() async {
    final stores = [
      for (final store in SetupStore.values)
        if (_selected.contains(store)) store,
    ];
    _update(() {
      _scanning = true;
      _scanDone = 0;
      _scanTotal = stores.length;
      _scanAdded = 0;
    });
    // M83: one "N new games added" for the whole setup scan.
    _library.beginScanBatch();
    try {
      await _scanStores(stores);
    } finally {
      _library.endScanBatch();
    }
    if (!mounted) {
      return;
    }
    _update(() {
      _scanning = false;
      _scanStore = null;
    });
    _goTo(SetupStep.pins);
  }

  Future<void> _scanStores(List<SetupStore> stores) async {
    for (final store in stores) {
      if (!mounted) {
        return;
      }
      _update(() => _scanStore = store);
      var added = 0;
      try {
        added = await _importFor(store)();
      } catch (_) {
        // One store failing must not stop the rest (same as Rescan all).
      }
      if (!mounted) {
        return;
      }
      _update(() {
        _scanDone++;
        _scanAdded += added;
      });
    }
  }

  void _activate() {
    if (_blocked) {
      return;
    }
    if (_inFooter || _contentCount == 0) {
      switch (_footer) {
        case _FooterAction.back:
          _back();
        case _FooterAction.skip:
          _skip();
        case _FooterAction.next:
          _next();
      }
      return;
    }
    switch (_step) {
      case SetupStep.look:
        if (_content == 0) {
          _cycleTheme(1);
        } else {
          _cycleLayout(1);
        }
      case SetupStep.rom:
        if (_browsing) {
          _browseActivate();
          return;
        }
        final rows = _romRows;
        if (_content >= rows.length) {
          return;
        }
        switch (rows[_content]) {
          case _RomRow.no:
            _romNo();
          case _RomRow.yes:
            _romYes();
          case _RomRow.dialog:
            unawaited(_romDialog());
        }
      case SetupStep.stores:
        final store = SetupStore.values[_content];
        _update(() {
          _storesTouched = true;
          if (!_selected.remove(store)) {
            _selected.add(store);
          }
        });
      case SetupStep.pins:
        final games = _games;
        if (_content >= games.length) {
          return;
        }
        final id = games[_content].id;
        if (_library.isOnHome(id)) {
          return;
        }
        _update(() {
          if (!_pins.remove(id) && _pins.length < kSetupMaxPins) {
            _pins.add(id);
          }
        });
      case SetupStep.autostart:
        _update(() => _autostart = !_autostart);
      case SetupStep.welcome:
      case SetupStep.scan:
        break;
    }
  }

  void _move(TraversalDirection direction) {
    if (_blocked) {
      return;
    }
    final count = _contentCount;
    // Look & layout: left / right change the focused row's value.
    if (_step == SetupStep.look &&
        !_inFooter &&
        (direction == TraversalDirection.left ||
            direction == TraversalDirection.right)) {
      final delta = direction == TraversalDirection.left ? -1 : 1;
      if (_content == 0) {
        _cycleTheme(delta);
      } else {
        _cycleLayout(delta);
      }
      return;
    }
    final actions = _footerActions;
    final cols = _columns;
    _update(() {
      if (_inFooter || count == 0) {
        var index = actions.indexOf(_footer);
        if (index < 0) {
          index = actions.length - 1;
        }
        switch (direction) {
          case TraversalDirection.left:
            index = (index - 1).clamp(0, actions.length - 1);
          case TraversalDirection.right:
            index = (index + 1).clamp(0, actions.length - 1);
          case TraversalDirection.up:
            if (count > 0) {
              _inFooter = false;
              _content = _content.clamp(0, count - 1);
            }
          case TraversalDirection.down:
            break;
        }
        if (actions.isNotEmpty) {
          _footer = actions[index];
        }
        return;
      }
      final col = _content % cols;
      final lastRow = (count - 1) ~/ cols;
      switch (direction) {
        case TraversalDirection.left:
          if (col > 0) {
            _content--;
          }
        case TraversalDirection.right:
          if (col < cols - 1 && _content + 1 < count) {
            _content++;
          }
        case TraversalDirection.up:
          if (_content - cols >= 0) {
            _content -= cols;
          }
        case TraversalDirection.down:
          if (_content ~/ cols < lastRow) {
            _content = (_content + cols).clamp(0, count - 1);
          } else if (actions.isNotEmpty) {
            _inFooter = true;
            _footer = _FooterAction.next;
          }
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _revealFocused());
  }

  void _revealFocused() {
    final context = _focusedItemKey.currentContext;
    if (context == null || !context.mounted) {
      return;
    }
    unawaited(
      Scrollable.ensureVisible(
        context,
        alignment: 0.5,
        duration: const Duration(milliseconds: 120),
      ),
    );
  }

  // ---- input ---------------------------------------------------------------

  static const _enterWindow = Duration(milliseconds: 250);

  /// One Enter press reaches setup up to three times on Windows: the
  /// Flutter key event plus `launchFocused` from both the runner's
  /// keyboard hook and its window procedure. Act on the first only.
  void _enter({required bool native}) {
    final now = DateTime.now();
    final recentNative = now.difference(_lastNativeEnter) < _enterWindow;
    final recentKey = now.difference(_lastKeyEnter) < _enterWindow;
    if (native) {
      _lastNativeEnter = now;
    } else {
      _lastKeyEnter = now;
    }
    if (recentNative || (native && recentKey)) {
      return;
    }
    _activate();
  }

  bool _onKey(KeyEvent event) {
    if (!mounted || (event is! KeyDownEvent && event is! KeyRepeatEvent)) {
      return false;
    }
    final key = event.logicalKey;
    if (widget.gamepad?.isConnected == true && _isGamepadKey(key)) {
      return true;
    }
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        key == LogicalKeyboardKey.space) {
      if (event is KeyDownEvent) {
        _enter(native: false);
      }
      return true;
    }
    if (key == LogicalKeyboardKey.escape) {
      _back();
      return true;
    }
    final direction = switch (key) {
      LogicalKeyboardKey.arrowLeft => TraversalDirection.left,
      LogicalKeyboardKey.arrowRight => TraversalDirection.right,
      LogicalKeyboardKey.arrowUp => TraversalDirection.up,
      LogicalKeyboardKey.arrowDown => TraversalDirection.down,
      _ => null,
    };
    if (direction != null) {
      _move(direction);
      return true;
    }
    return false;
  }

  static bool _isGamepadKey(LogicalKeyboardKey key) =>
      key == LogicalKeyboardKey.gameButtonA ||
      key == LogicalKeyboardKey.gameButtonB ||
      key == LogicalKeyboardKey.gameButtonX ||
      key == LogicalKeyboardKey.gameButtonY ||
      key == LogicalKeyboardKey.gameButtonLeft1 ||
      key == LogicalKeyboardKey.gameButtonRight1 ||
      key == LogicalKeyboardKey.gameButtonStart ||
      key == LogicalKeyboardKey.gameButtonSelect;

  void _onGamepad(GamepadButton button) {
    if (!mounted) {
      return;
    }
    switch (button) {
      case GamepadButton.a:
        _activate();
      case GamepadButton.b:
        _back();
      case GamepadButton.start:
        _next();
      case GamepadButton.dpadLeft:
        _move(TraversalDirection.left);
      case GamepadButton.dpadRight:
        _move(TraversalDirection.right);
      case GamepadButton.dpadUp:
        _move(TraversalDirection.up);
      case GamepadButton.dpadDown:
        _move(TraversalDirection.down);
      case GamepadButton.x:
      case GamepadButton.y:
      case GamepadButton.lb:
      case GamepadButton.rb:
      case GamepadButton.lt:
      case GamepadButton.rt:
      case GamepadButton.back:
      // M93: the right stick pages Home / Library only; setup ignores it.
      case GamepadButton.rsUp:
      case GamepadButton.rsDown:
      case GamepadButton.rsLeft:
      case GamepadButton.rsRight:
        break;
    }
  }

  Future<void> _nudgeFromNative(String direction) async {
    if (!mounted) {
      return;
    }
    final dir = switch (direction) {
      'left' => TraversalDirection.left,
      'right' => TraversalDirection.right,
      'up' => TraversalDirection.up,
      'down' => TraversalDirection.down,
      _ => null,
    };
    if (dir != null) {
      _move(dir);
    }
  }

  Future<void> _backFromNative() async {
    if (mounted) {
      _back();
    }
  }

  Future<void> _enterFromNative() async {
    if (!mounted) {
      return;
    }
    _enter(native: true);
  }

  void _peerFromNative(String action) {
    if (!mounted) {
      return;
    }
    switch (action) {
      case 'next':
        _next();
      case 'back':
        _back();
      case 'skip':
        _skip();
      // M81 harness peers; each applies only on its own step.
      case 'theme' when _step == SetupStep.look && !_blocked:
        _cycleTheme(1);
      case 'layout' when _step == SetupStep.look && !_blocked:
        _cycleLayout(1);
      case 'rom-yes' when _step == SetupStep.rom && !_blocked:
        _romYes();
      case 'rom-no' when _step == SetupStep.rom && !_blocked:
        _romNo();
      case 'rom-down' when _browsing && !_blocked:
        _move(TraversalDirection.down);
      case 'rom-open' when _browsing && !_blocked:
        final rows = _browseRows;
        if (!_browseBusy &&
            !_inFooter &&
            _content < rows.length &&
            rows[_content] != _kUseRow &&
            rows[_content] != _kUpRow) {
          _browseActivate();
        }
      case 'rom-up' when _browsing && !_blocked:
        _browseUp();
      case 'rom-use' when _browsing && !_blocked && !_browseBusy:
        final path = _browsePath;
        if (path != null) {
          _chooseRom(path);
        }
    }
  }

  // ---- build ---------------------------------------------------------------

  /// The saved appearance with the pending theme preset over it: the look
  /// step previews it on the whole setup screen before Next saves it.
  AppearancePrefs get _previewPrefs {
    final prefs = _library.state.appearance;
    final preset = _themePreset;
    if (preset == null || prefs.preset == preset.id) {
      return prefs;
    }
    return prefs.copyWith(
      preset: preset.id,
      accent: preset.accent,
      background: preset.background,
      text: preset.text,
    );
  }

  _Palette _pal = _Palette.of(const AppearancePrefs());

  @override
  Widget build(BuildContext context) {
    _pal = _Palette.of(_previewPrefs);
    final metrics = HomeDeckMetrics.of(MediaQuery.sizeOf(context));
    final scale = metrics.scale;
    // Art IO only on the pins step, after the scan has committed.
    _library.art.active =
        _step == SetupStep.pins && !_scanning && _games.isNotEmpty;
    return Scaffold(
      key: const Key('first-run-setup'),
      backgroundColor: _pal.background,
      body: AnimatedContainer(
        key: const Key('setup-backdrop'),
        duration: const Duration(milliseconds: 200),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [_pal.backdropTop, _pal.background],
          ),
        ),
        child: SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              40 * scale,
              28 * scale,
              40 * scale,
              20 * scale,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _header(scale),
                SizedBox(height: 20 * scale),
                Expanded(child: _body(scale)),
                SizedBox(height: 16 * scale),
                _footerRow(scale),
                SizedBox(height: 10 * scale),
                _hints(scale),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static const _titles = {
    SetupStep.welcome: 'Welcome to HomeDeck',
    SetupStep.look: 'Pick your look',
    SetupStep.stores: 'Where are your games?',
    SetupStep.rom: 'Emulator ROMs',
    SetupStep.scan: 'Finding your games',
    SetupStep.pins: 'Pin games to Home',
    SetupStep.autostart: 'Make HomeDeck your home',
  };

  Widget _header(double scale) {
    return Row(
      children: [
        HomeDeckMark(size: 52 * scale),
        SizedBox(width: 16 * scale),
        Expanded(
          child: Text(
            _titles[_step]!,
            key: const Key('setup-title'),
            style: TextStyle(
              color: _pal.ink,
              fontWeight: FontWeight.w800,
              fontSize: 30 * scale,
            ),
          ),
        ),
        for (final step in SetupStep.values)
          Container(
            margin: EdgeInsets.only(left: 8 * scale),
            width: (step == _step ? 26 : 10) * scale,
            height: 10 * scale,
            decoration: BoxDecoration(
              color: step == _step
                  ? _pal.accent
                  : step.index < _step.index
                  ? _pal.accentDeep.withValues(alpha: 0.6)
                  : HomeDeckColors.tileEmpty,
              borderRadius: BorderRadius.circular(5 * scale),
            ),
          ),
      ],
    );
  }

  Widget _body(double scale) {
    return switch (_step) {
      SetupStep.welcome => _welcome(scale),
      SetupStep.look => _lookStep(scale),
      SetupStep.stores => _stores(scale),
      SetupStep.rom => _romStep(scale),
      SetupStep.scan => _scan(scale),
      SetupStep.pins => _pinsGrid(scale),
      SetupStep.autostart => _autostartStep(scale),
    };
  }

  TextStyle _bodyText(double scale) =>
      TextStyle(color: _pal.muted, fontSize: 18 * scale, height: 1.4);

  Widget _welcome(double scale) {
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 640 * scale),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            HomeDeckMark(size: 120 * scale),
            SizedBox(height: 24 * scale),
            Text(
              'Let\'s find the games on this PC and put your favourites on '
              'Home. It takes a minute, and you can run it again from '
              'Settings.',
              textAlign: TextAlign.center,
              style: _bodyText(scale),
            ),
          ],
        ),
      ),
    );
  }

  // ---- look & layout -------------------------------------------------------

  Widget _lookStep(double scale) {
    final preset = _themePreset;
    final themeLabel = preset?.label ?? 'Custom (current)';
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 5,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Left and right change the focused row; the screen shows it '
                'at once. You can change both later from Home (+ menu, '
                'Appearance).',
                style: _bodyText(scale),
              ),
              SizedBox(height: 14 * scale),
              _pickerRow(
                index: 0,
                rowKey: const Key('setup-theme'),
                label: 'Theme',
                value: themeLabel,
                scale: scale,
                swatches: [
                  for (final p in kThemePresets)
                    _Swatch(color: Color(p.accent), selected: p.id == _theme),
                ],
              ),
              _pickerRow(
                index: 1,
                rowKey: const Key('setup-layout'),
                label: 'Home layout',
                value: kHomeLayoutLabels[_layout] ?? 'Standard',
                scale: scale,
              ),
            ],
          ),
        ),
        SizedBox(width: 24 * scale),
        Expanded(
          flex: 4,
          child: _LayoutPreview(
            key: Key('setup-layout-preview-$_layout'),
            layout: _layout,
            palette: _pal,
            scale: scale,
          ),
        ),
      ],
    );
  }

  Widget _pickerRow({
    required int index,
    required Key rowKey,
    required String label,
    required String value,
    required double scale,
    List<Widget> swatches = const [],
  }) {
    final focused = !_inFooter && _content == index;
    return _Focusable(
      accent: _pal.accent,
      key: focused ? _focusedItemKey : rowKey,
      focused: focused,
      scale: scale,
      onTap: () {
        _update(() {
          _inFooter = false;
          _content = index;
        });
        _activate();
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    color: _pal.ink,
                    fontWeight: FontWeight.w700,
                    fontSize: 20 * scale,
                  ),
                ),
              ),
              Icon(Icons.chevron_left, color: _pal.muted, size: 28 * scale),
              Text(
                value,
                key: Key('${(rowKey as ValueKey<String>).value}-value'),
                style: TextStyle(
                  color: _pal.accent,
                  fontWeight: FontWeight.w800,
                  fontSize: 19 * scale,
                ),
              ),
              Icon(Icons.chevron_right, color: _pal.muted, size: 28 * scale),
            ],
          ),
          if (swatches.isNotEmpty) ...[
            SizedBox(height: 8 * scale),
            Row(
              children: [
                for (final swatch in swatches)
                  Padding(
                    padding: EdgeInsets.only(right: 10 * scale),
                    child: SizedBox.square(
                      dimension: 22 * scale,
                      child: swatch,
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  // ---- ROM folder ----------------------------------------------------------

  Widget _romStep(double scale) {
    if (_browsing) {
      return _romBrowser(scale);
    }
    final choice = _romChoice;
    final count = _romCount;
    final summary = !_romWanted || choice == null
        ? 'ROMs are skipped. HomeDeck still finds your PC games.'
        : _romCounting
        ? 'Counting ROM files in $choice…'
        : '${_countLabel(count ?? 0)} found in $choice. The scan adds '
              'them to Library.';
    final rows = _romRows;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Do you keep emulator ROMs (ISO, NSP, GBA, …) in a folder? '
          'Pick it and HomeDeck adds them to Library. You can change it '
          'later in Settings.',
          style: _bodyText(scale),
        ),
        SizedBox(height: 12 * scale),
        for (var i = 0; i < rows.length; i++) _romRowWidget(rows[i], i, scale),
        SizedBox(height: 14 * scale),
        Text(
          summary,
          key: const Key('setup-rom-summary'),
          style: TextStyle(
            color: _romWanted && choice != null ? _pal.accent : _pal.muted,
            fontWeight: FontWeight.w700,
            fontSize: 17 * scale,
          ),
        ),
      ],
    );
  }

  String _countLabel(int count) {
    final plus = count >= kSetupRomCountLimit ? '+' : '';
    return count == 1 ? '1 ROM file' : '$count$plus ROM files';
  }

  Widget _romRowWidget(_RomRow row, int index, double scale) {
    final focused = !_inFooter && _content == index;
    final choice = _romChoice;
    final checked = switch (row) {
      _RomRow.no => !_romWanted || choice == null,
      _RomRow.yes => _romWanted && choice != null,
      _RomRow.dialog => false,
    };
    final label = switch (row) {
      _RomRow.no => 'No, skip ROMs',
      _RomRow.yes =>
        choice == null ? 'Yes, choose my ROM folder' : 'Yes: $choice',
      _RomRow.dialog => 'Choose with the Windows folder dialog…',
    };
    return _Focusable(
      accent: _pal.accent,
      key: focused ? _focusedItemKey : Key('setup-rom-${row.name}'),
      focused: focused,
      scale: scale,
      onTap: () {
        _update(() {
          _inFooter = false;
          _content = index;
        });
        _activate();
      },
      child: Row(
        children: [
          Icon(
            row == _RomRow.dialog
                ? Icons.folder_open_rounded
                : checked
                ? Icons.radio_button_checked
                : Icons.radio_button_off,
            color: checked ? _pal.accent : _pal.muted,
            size: 26 * scale,
          ),
          SizedBox(width: 14 * scale),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: _pal.ink,
                fontWeight: FontWeight.w700,
                fontSize: 19 * scale,
              ),
            ),
          ),
          if (row == _RomRow.yes)
            Text(
              choice == null ? 'Browse' : 'Change',
              style: TextStyle(color: _pal.muted, fontSize: 15 * scale),
            ),
        ],
      ),
    );
  }

  Widget _romBrowser(double scale) {
    final path = _browsePath;
    final rows = _browseRows;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          path ??
              'Pick a drive or folder. ${FaceButtonScope.of(context).select} '
                  'opens it, ${FaceButtonScope.of(context).back} goes up.',
          key: const Key('setup-rom-path'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: path == null ? _pal.muted : _pal.ink,
            fontWeight: FontWeight.w700,
            fontSize: 18 * scale,
          ),
        ),
        SizedBox(height: 10 * scale),
        Expanded(
          child: _browseBusy
              ? Center(child: CircularProgressIndicator(color: _pal.accent))
              : ListView(
                  key: const Key('setup-rom-browser'),
                  children: [
                    for (var i = 0; i < rows.length; i++)
                      _browseRow(rows[i], i, scale),
                    if (_browseItems.isEmpty)
                      Padding(
                        padding: EdgeInsets.all(12 * scale),
                        child: Text(
                          path == null
                              ? 'No drives found.'
                              : 'No folders inside this one.',
                          style: _bodyText(scale),
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _browseRow(String row, int index, double scale) {
    final focused = !_inFooter && _content == index;
    final (icon, label) = switch (row) {
      _kUseRow => (Icons.check_circle_rounded, 'Use this folder'),
      _kUpRow => (
        Icons.arrow_upward_rounded,
        setupParentFolder(_browsePath!) == null ||
                _browseRoots.contains(_browsePath)
            ? 'Back to drives'
            : 'Up',
      ),
      _ => (
        Icons.folder_rounded,
        _browsePath == null ? row : row.split(RegExp(r'[\\/]')).last,
      ),
    };
    return _Focusable(
      accent: _pal.accent,
      key: focused ? _focusedItemKey : ValueKey('setup-rom-row-$index'),
      focused: focused,
      scale: scale,
      onTap: () {
        _update(() {
          _inFooter = false;
          _content = index;
        });
        _activate();
      },
      child: Row(
        children: [
          Icon(
            icon,
            color: row == _kUseRow ? _pal.accent : _pal.muted,
            size: 24 * scale,
          ),
          SizedBox(width: 12 * scale),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: _pal.ink,
                fontWeight: FontWeight.w700,
                fontSize: 18 * scale,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _stores(double scale) {
    final detected = _detected;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          detected == null
              ? 'Looking for installed stores…'
              : 'Stores we found are ticked. A turns a store on or off.',
          style: _bodyText(scale),
        ),
        SizedBox(height: 12 * scale),
        Expanded(
          child: ListView(
            children: [
              for (var i = 0; i < SetupStore.values.length; i++)
                _storeRow(SetupStore.values[i], i, scale),
            ],
          ),
        ),
      ],
    );
  }

  Widget _storeRow(SetupStore store, int index, double scale) {
    final focused = !_inFooter && _content == index;
    final on = _selected.contains(store);
    final found = _detected?[store.name] == true;
    return _Focusable(
      accent: _pal.accent,
      key: focused ? _focusedItemKey : null,
      focused: focused,
      scale: scale,
      onTap: () {
        _update(() {
          _inFooter = false;
          _content = index;
        });
        _activate();
      },
      child: Row(
        children: [
          Icon(
            on ? Icons.check_box_rounded : Icons.check_box_outline_blank,
            color: on ? _pal.accent : _pal.muted,
            size: 28 * scale,
          ),
          SizedBox(width: 14 * scale),
          Expanded(
            child: Text(
              store.label,
              style: TextStyle(
                color: _pal.ink,
                fontWeight: FontWeight.w700,
                fontSize: 20 * scale,
              ),
            ),
          ),
          Text(
            _detected == null
                ? ''
                : found
                ? 'Found'
                : 'Not found',
            style: TextStyle(
              color: found ? _pal.accent : _pal.muted,
              fontSize: 15 * scale,
            ),
          ),
        ],
      ),
    );
  }

  Widget _scan(double scale) {
    final store = _scanStore;
    final progress = _scanTotal == 0 ? null : _scanDone / _scanTotal;
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 560 * scale),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              store == null
                  ? 'Getting ready…'
                  : 'Scanning ${store.label} '
                        '(${_scanDone + 1} of $_scanTotal)',
              key: const Key('setup-scan-label'),
              style: TextStyle(
                color: _pal.ink,
                fontWeight: FontWeight.w700,
                fontSize: 22 * scale,
              ),
            ),
            SizedBox(height: 18 * scale),
            ClipRRect(
              borderRadius: BorderRadius.circular(6 * scale),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 10 * scale,
                color: _pal.accent,
                backgroundColor: HomeDeckColors.tileEmpty,
              ),
            ),
            SizedBox(height: 14 * scale),
            Text(
              _scanAdded == 1
                  ? '1 game found so far'
                  : '$_scanAdded games found so far',
              style: _bodyText(scale),
            ),
          ],
        ),
      ),
    );
  }

  Widget _pinsGrid(double scale) {
    final games = _games;
    if (games.isEmpty) {
      return Center(
        child: Text(
          'No games found yet. Add games later from Library (Add game or '
          'Rescan all).',
          textAlign: TextAlign.center,
          style: _bodyText(scale),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Pick up to $kSetupMaxPins games for Home. '
          '${_pins.length} picked.',
          key: const Key('setup-pins-count'),
          style: _bodyText(scale),
        ),
        SizedBox(height: 12 * scale),
        Expanded(
          child: GridView.builder(
            padding: EdgeInsets.all(6 * scale),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: _columns,
              mainAxisSpacing: 14 * scale,
              crossAxisSpacing: 14 * scale,
              childAspectRatio: 0.62,
            ),
            itemCount: games.length,
            itemBuilder: (context, index) =>
                _gameTile(games[index], index, scale),
          ),
        ),
      ],
    );
  }

  Widget _gameTile(AppRecord app, int index, double scale) {
    final focused = !_inFooter && _content == index;
    final onHome = _library.isOnHome(app.id);
    final picked = onHome || _pins.contains(app.id);
    final cover = _library.artFor(app)?.artCover ?? _library.iconFile(app);
    return GestureDetector(
      key: focused ? _focusedItemKey : ValueKey('setup-game-${app.id}'),
      onTap: () {
        _update(() {
          _inFooter = false;
          _content = index;
        });
        _activate();
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        decoration: BoxDecoration(
          color: HomeDeckColors.glass,
          borderRadius: BorderRadius.circular(14 * scale),
          border: Border.all(
            color: focused
                ? _pal.accent
                : picked
                ? _pal.accentDeep.withValues(alpha: 0.6)
                : HomeDeckColors.tileEmptyEdge,
            width: (focused ? 4 : 2) * scale,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(11 * scale),
                    ),
                    child: _cover(cover, app, scale),
                  ),
                  if (picked)
                    Positioned(
                      top: 8 * scale,
                      right: 8 * scale,
                      child: Icon(
                        onHome ? Icons.home_rounded : Icons.check_circle,
                        color: _pal.accent,
                        size: 30 * scale,
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: 8 * scale,
                vertical: 6 * scale,
              ),
              child: Text(
                app.displayName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: _pal.ink,
                  fontWeight: FontWeight.w700,
                  fontSize: 14 * scale,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _cover(File? file, AppRecord app, double scale) {
    Widget placeholder() => ColoredBox(
      color: HomeDeckColors.deepIndigo,
      child: Center(
        child: Text(
          app.displayName.isEmpty ? '?' : app.displayName[0].toUpperCase(),
          style: TextStyle(
            color: _pal.muted,
            fontWeight: FontWeight.w800,
            fontSize: 40 * scale,
          ),
        ),
      ),
    );
    if (file == null) {
      return placeholder();
    }
    return Image.file(
      file,
      fit: BoxFit.cover,
      cacheWidth: 320,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => placeholder(),
    );
  }

  Widget _autostartStep(double scale) {
    final focused = !_inFooter && _content == 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'HomeDeck can open when you sign in to Windows, like a console '
          'home screen. You can change this later in Settings.',
          style: _bodyText(scale),
        ),
        SizedBox(height: 18 * scale),
        _Focusable(
          accent: _pal.accent,
          key: const Key('setup-autostart'),
          focused: focused,
          scale: scale,
          onTap: () {
            _update(() {
              _inFooter = false;
              _content = 0;
            });
            _activate();
          },
          child: Row(
            children: [
              Expanded(
                child: Text(
                  kSettingsAutostartLabel,
                  style: TextStyle(
                    color: _pal.ink,
                    fontWeight: FontWeight.w700,
                    fontSize: 20 * scale,
                  ),
                ),
              ),
              Text(
                _autostart ? 'On' : 'Off',
                style: TextStyle(
                  color: _autostart ? _pal.accent : _pal.muted,
                  fontWeight: FontWeight.w700,
                  fontSize: 18 * scale,
                ),
              ),
              SizedBox(width: 12 * scale),
              Icon(
                _autostart ? Icons.toggle_on : Icons.toggle_off,
                color: _autostart ? _pal.accent : _pal.muted,
                size: 40 * scale,
              ),
            ],
          ),
        ),
      ],
    );
  }

  String _footerLabel(_FooterAction action) => switch (action) {
    _FooterAction.back => 'Back',
    _FooterAction.skip => 'Skip setup',
    _FooterAction.next => switch (_step) {
      SetupStep.welcome => 'Get started',
      SetupStep.rom => _selected.isEmpty ? 'Next' : 'Scan',
      SetupStep.autostart => 'Finish',
      SetupStep.look ||
      SetupStep.stores ||
      SetupStep.scan ||
      SetupStep.pins => 'Next',
    },
  };

  Widget _footerRow(double scale) {
    final actions = _footerActions;
    return SizedBox(
      height: 56 * scale,
      child: Row(
        children: [
          for (final action in actions) ...[
            if (action == _FooterAction.next) const Spacer(),
            Padding(
              padding: EdgeInsets.only(right: 12 * scale),
              child: _Focusable(
                accent: _pal.accent,
                key: Key('setup-${action.name}'),
                focused: (_inFooter || _contentCount == 0) && _footer == action,
                scale: scale,
                primary: action == _FooterAction.next,
                onTap: () {
                  _update(() {
                    _inFooter = true;
                    _footer = action;
                  });
                  _activate();
                },
                child: Text(
                  _footerLabel(action),
                  style: TextStyle(
                    color: _pal.ink,
                    fontWeight: FontWeight.w800,
                    fontSize: 18 * scale,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _hints(double scale) {
    // M91 Settings "Swap A/B and X/Y" ("Run setup again" keeps the swap).
    final buttons = FaceButtonScope.of(context);
    return Text(
      _scanning
          ? 'Scanning… this can take a moment on a big library.'
          : 'D-pad move  ·  ${buttons.select} select  ·  '
                '${buttons.back} back  ·  Start next',
      key: const Key('setup-hints'),
      style: TextStyle(color: _pal.muted, fontSize: 14 * scale),
    );
  }
}

class _Focusable extends StatelessWidget {
  const _Focusable({
    super.key,
    required this.focused,
    required this.scale,
    required this.onTap,
    required this.child,
    required this.accent,
    this.primary = false,
  });

  final Color accent;
  final bool focused;
  final double scale;
  final VoidCallback onTap;
  final Widget child;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        margin: EdgeInsets.symmetric(vertical: 4 * scale),
        padding: EdgeInsets.symmetric(
          horizontal: 20 * scale,
          vertical: 10 * scale,
        ),
        decoration: BoxDecoration(
          color: focused
              ? accent.withValues(alpha: 0.24)
              : primary
              ? HomeDeckColors.glass
              : HomeDeckColors.pill,
          borderRadius: BorderRadius.circular(14 * scale),
          border: Border.all(
            color: focused ? accent : HomeDeckColors.glassEdge,
            width: (focused ? 3 : 1) * scale,
          ),
        ),
        child: child,
      ),
    );
  }
}

class _PeerState {
  const _PeerState({
    required this.status,
    required this.back,
    required this.skip,
    required this.next,
    required this.look,
    required this.rom,
    required this.browse,
  });

  final String status;
  final bool back;
  final bool skip;
  final bool next;
  final bool look;
  final bool rom;
  final String browse;

  @override
  bool operator ==(Object other) =>
      other is _PeerState &&
      other.status == status &&
      other.back == back &&
      other.skip == skip &&
      other.next == next &&
      other.look == look &&
      other.rom == rom &&
      other.browse == browse;

  @override
  int get hashCode => Object.hash(status, back, skip, next, look, rom, browse);
}

/// Setup colours from a theme: accent for focus and progress, the theme
/// text (kept readable) for titles, and the background for the backdrop.
class _Palette {
  const _Palette({
    required this.accent,
    required this.accentDeep,
    required this.ink,
    required this.muted,
    required this.background,
    required this.backdropTop,
  });

  factory _Palette.of(AppearancePrefs prefs) {
    final accent = Color(prefs.accent);
    final background = Color(prefs.background);
    final ink = readableOn(background, Color(prefs.text));
    return _Palette(
      accent: accent,
      accentDeep: Color.lerp(accent, background, 0.35)!,
      ink: ink,
      muted: readableOn(background, Color.lerp(ink, background, 0.25)!),
      background: background,
      backdropTop: Color.alphaBlend(
        accent.withValues(alpha: 0.16),
        Color.alphaBlend(const Color(0x14FFFFFF), background),
      ),
    );
  }

  final Color accent;
  final Color accentDeep;
  final Color ink;
  final Color muted;
  final Color background;
  final Color backdropTop;
}

class _Swatch extends StatelessWidget {
  const _Swatch({required this.color, required this.selected});

  final Color color;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(
          color: selected ? Colors.white : Colors.transparent,
          width: 2,
        ),
      ),
    );
  }
}

/// A small sketch of Home in [layout] (Standard grid, Carousel row, XMB
/// cross) in the previewed theme colours.
class _LayoutPreview extends StatelessWidget {
  const _LayoutPreview({
    super.key,
    required this.layout,
    required this.palette,
    required this.scale,
  });

  final String layout;
  final _Palette palette;
  final double scale;

  @override
  Widget build(BuildContext context) {
    final tile = palette.ink.withValues(alpha: 0.16);
    Widget box({double? w, double? h, bool focus = false}) => Container(
      width: w,
      height: h,
      decoration: BoxDecoration(
        color: focus ? palette.accent.withValues(alpha: 0.35) : tile,
        borderRadius: BorderRadius.circular(6 * scale),
        border: focus
            ? Border.all(color: palette.accent, width: 2.5 * scale)
            : null,
      ),
    );
    final Widget sketch = switch (layout) {
      'carousel' => Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(child: box(h: 70 * scale)),
          SizedBox(width: 8 * scale),
          Expanded(flex: 2, child: box(h: 120 * scale, focus: true)),
          SizedBox(width: 8 * scale),
          Expanded(child: box(h: 70 * scale)),
        ],
      ),
      'xmb' => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              for (var i = 0; i < 5; i++) ...[
                box(w: 30 * scale, h: 30 * scale, focus: i == 1),
                SizedBox(width: 10 * scale),
              ],
            ],
          ),
          SizedBox(height: 10 * scale),
          for (var i = 0; i < 3; i++)
            Padding(
              padding: EdgeInsets.only(left: 40 * scale, bottom: 8 * scale),
              child: box(w: 140 * scale, h: 20 * scale, focus: i == 0),
            ),
        ],
      ),
      _ => GridView.count(
        crossAxisCount: 5,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 8 * scale,
        crossAxisSpacing: 8 * scale,
        childAspectRatio: 0.7,
        children: [for (var i = 0; i < 10; i++) box(focus: i == 0)],
      ),
    };
    return Container(
      padding: EdgeInsets.all(16 * scale),
      decoration: BoxDecoration(
        color: Color.alphaBlend(const Color(0x22000000), palette.background),
        borderRadius: BorderRadius.circular(16 * scale),
        border: Border.all(color: palette.accent.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Preview',
            style: TextStyle(
              color: palette.muted,
              fontWeight: FontWeight.w700,
              fontSize: 14 * scale,
            ),
          ),
          SizedBox(height: 12 * scale),
          sketch,
        ],
      ),
    );
  }
}
