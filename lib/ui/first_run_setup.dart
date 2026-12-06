import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:homedeck/core/first_run.dart';
import 'package:homedeck/core/gamepad.dart';
import 'package:homedeck/core/library_controller.dart';
import 'package:homedeck/core/models/app_record.dart';
import 'package:homedeck/core/off_thread.dart';
import 'package:homedeck/platform/windows_native_bridge.dart';
import 'package:homedeck/ui/branding.dart';
import 'package:homedeck/ui/settings_stub.dart';
import 'package:material_ui/material_ui.dart';

/// Steps of the first-run flow, in order. The name is the `step=` value of
/// the `setup-state` UIA peer.
enum SetupStep { welcome, stores, scan, pins, autostart }

/// Most games the pins step adds (Home page 1 holds 5×3).
const int kSetupMaxPins = 15;

Map<String, bool> Function() _detectJob(String? romRoot) =>
    () => detectSetupStoresSync(romRoot: romRoot);

/// M69 first-run setup: welcome → stores → scan → pins → start at sign-in,
/// then Home. Fully controller-driven: D-pad moves, A selects, B goes back a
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
  });

  final LibraryController controller;
  final FirstRunStore store;

  /// Setup finished or was skipped; `setup.json` is already marked done.
  final VoidCallback onDone;
  final GamepadSource? gamepad;
  final OffThreadRunner offThread;

  /// Test seam for store detection (store name → detected).
  final Future<Map<String, bool>> Function()? detectStores;

  /// Last `setup-state` Name computed (empty = hidden); read by tests.
  static String peerStatus = '';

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
    SetupStep.stores => SetupStore.values.length,
    SetupStep.pins => _games.length,
    SetupStep.autostart => 1,
  };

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
      'step=${_step.name} stores=${_selected.length} pins=${_pins.length}';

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
    );
    FirstRunSetup.peerStatus = peers.status;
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
      ),
    );
  }

  void _goTo(SetupStep step) {
    _update(() {
      _step = step;
      _content = 0;
      _inFooter = _contentCount == 0;
      _footer = _FooterAction.next;
    });
    if (step == SetupStep.scan) {
      unawaited(_runScan());
    }
  }

  // ---- actions -------------------------------------------------------------

  void _next() {
    if (_finishing || _scanning) {
      return;
    }
    switch (_step) {
      case SetupStep.welcome:
        _goTo(SetupStep.stores);
      case SetupStep.stores:
        _goTo(_selected.isEmpty ? SetupStep.pins : SetupStep.scan);
      case SetupStep.scan:
        break;
      case SetupStep.pins:
        _goTo(SetupStep.autostart);
      case SetupStep.autostart:
        unawaited(_finish(apply: true));
    }
  }

  void _back() {
    if (_finishing || _scanning) {
      return;
    }
    switch (_step) {
      case SetupStep.welcome:
      case SetupStep.scan:
        break;
      case SetupStep.stores:
        _goTo(SetupStep.welcome);
      case SetupStep.pins:
        _goTo(SetupStep.stores);
      case SetupStep.autostart:
        _goTo(SetupStep.pins);
    }
  }

  void _skip() {
    if (_finishing || _scanning) {
      return;
    }
    unawaited(_finish(apply: false));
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
    if (!mounted) {
      return;
    }
    _update(() {
      _scanning = false;
      _scanStore = null;
    });
    _goTo(SetupStep.pins);
  }

  void _activate() {
    if (_finishing || _scanning) {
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
    if (_finishing || _scanning) {
      return;
    }
    final count = _contentCount;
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
    }
  }

  // ---- build ---------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final metrics = HomeDeckMetrics.of(MediaQuery.sizeOf(context));
    final scale = metrics.scale;
    // Art IO only on the pins step, after the scan has committed.
    _library.art.active =
        _step == SetupStep.pins && !_scanning && _games.isNotEmpty;
    return Scaffold(
      key: const Key('first-run-setup'),
      backgroundColor: HomeDeckColors.canvasDeep,
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [HomeDeckColors.deepIndigo, HomeDeckColors.canvasDeep],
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
    SetupStep.stores: 'Where are your games?',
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
              color: HomeDeckColors.ink,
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
                  ? HomeDeckColors.cyan
                  : step.index < _step.index
                  ? HomeDeckColors.cyanDeep.withValues(alpha: 0.6)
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
      SetupStep.stores => _stores(scale),
      SetupStep.scan => _scan(scale),
      SetupStep.pins => _pinsGrid(scale),
      SetupStep.autostart => _autostartStep(scale),
    };
  }

  TextStyle _bodyText(double scale) =>
      TextStyle(color: HomeDeckColors.muted, fontSize: 18 * scale, height: 1.4);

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
            color: on ? HomeDeckColors.cyan : HomeDeckColors.muted,
            size: 28 * scale,
          ),
          SizedBox(width: 14 * scale),
          Expanded(
            child: Text(
              store.label,
              style: TextStyle(
                color: HomeDeckColors.ink,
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
              color: found ? HomeDeckColors.cyan : HomeDeckColors.muted,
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
                color: HomeDeckColors.ink,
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
                color: HomeDeckColors.cyan,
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
                ? HomeDeckColors.cyan
                : picked
                ? HomeDeckColors.cyanDeep.withValues(alpha: 0.6)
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
                        color: HomeDeckColors.cyan,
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
                  color: HomeDeckColors.ink,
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
            color: HomeDeckColors.muted,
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
                    color: HomeDeckColors.ink,
                    fontWeight: FontWeight.w700,
                    fontSize: 20 * scale,
                  ),
                ),
              ),
              Text(
                _autostart ? 'On' : 'Off',
                style: TextStyle(
                  color: _autostart
                      ? HomeDeckColors.cyan
                      : HomeDeckColors.muted,
                  fontWeight: FontWeight.w700,
                  fontSize: 18 * scale,
                ),
              ),
              SizedBox(width: 12 * scale),
              Icon(
                _autostart ? Icons.toggle_on : Icons.toggle_off,
                color: _autostart ? HomeDeckColors.cyan : HomeDeckColors.muted,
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
      SetupStep.stores => _selected.isEmpty ? 'Next' : 'Scan',
      SetupStep.autostart => 'Finish',
      SetupStep.scan || SetupStep.pins => 'Next',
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
                    color: HomeDeckColors.ink,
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
    return Text(
      _scanning
          ? 'Scanning… this can take a moment on a big library.'
          : 'D-pad move  ·  A select  ·  B back  ·  Start next',
      style: TextStyle(color: HomeDeckColors.muted, fontSize: 14 * scale),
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
    this.primary = false,
  });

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
              ? HomeDeckColors.cyanDeep.withValues(alpha: 0.28)
              : primary
              ? HomeDeckColors.glass
              : HomeDeckColors.pill,
          borderRadius: BorderRadius.circular(14 * scale),
          border: Border.all(
            color: focused ? HomeDeckColors.cyan : HomeDeckColors.glassEdge,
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
  });

  final String status;
  final bool back;
  final bool skip;
  final bool next;

  @override
  bool operator ==(Object other) =>
      other is _PeerState &&
      other.status == status &&
      other.back == back &&
      other.skip == skip &&
      other.next == next;

  @override
  int get hashCode => Object.hash(status, back, skip, next);
}
