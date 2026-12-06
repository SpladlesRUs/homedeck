import 'dart:async';

import 'package:homedeck/core/device_status.dart';
import 'package:homedeck/core/first_run.dart';
import 'package:homedeck/core/gamepad.dart';
import 'package:homedeck/core/library_controller.dart';
import 'package:homedeck/core/menu_music.dart';
import 'package:homedeck/core/off_thread.dart';
import 'package:homedeck/core/scan_trace.dart';
import 'package:homedeck/core/shared_gamepad.dart';
import 'package:homedeck/core/window_mode.dart';
import 'package:homedeck/platform/windows_native_bridge.dart';
import 'package:homedeck/ui/branding.dart';
import 'package:homedeck/ui/first_run_setup.dart';
import 'package:homedeck/ui/home_screen.dart';
import 'package:material_ui/material_ui.dart';

class HomeDeckApp extends StatefulWidget {
  /// Whether a HomeDeck window is in front (null when unknown); tests
  /// replace it so blur ducking does not depend on the host.
  @visibleForTesting
  static Future<bool?> Function() isForeground =
      WindowsNativeBridge.isForeground;

  const HomeDeckApp({
    super.key,
    required this.controller,
    required this.windowMode,
    this.gamepad,
    this.deviceStatus,
    this.music,
    this.autostart = false,
    this.firstRun,
    this.showFirstRun = false,
    this.offThread = runInline,
    this.detectStores,
  });

  final LibraryController controller;
  final WindowModeController windowMode;
  final GamepadSource? gamepad;
  final DeviceStatus? deviceStatus;
  final MenuMusicController? music;

  /// Launched by the sign-in Run key (`--autostart`): always open in
  /// fullscreen console mode on Home, whatever the saved chrome.
  final bool autostart;

  /// M69 first-run flag store. Null hides Settings "Run setup again".
  final FirstRunStore? firstRun;

  /// Open first-run setup instead of Home on launch.
  final bool showFirstRun;

  /// Runs setup's store detection off the UI isolate.
  final OffThreadRunner offThread;

  /// Test seam for setup's installed-store detection.
  final Future<Map<String, bool>> Function()? detectStores;

  @override
  State<HomeDeckApp> createState() => _HomeDeckAppState();
}

class _HomeDeckAppState extends State<HomeDeckApp> with WidgetsBindingObserver {
  late bool _setupActive = widget.firstRun != null && widget.showFirstRun;
  GamepadSource? _homeGamepad;
  GamepadSource? _setupGamepad;

  @override
  void initState() {
    super.initState();
    final gamepad = widget.gamepad;
    if (gamepad != null) {
      final shared = SharedGamepad(gamepad);
      _homeGamepad = shared.view();
      _setupGamepad = shared.view();
    }
    if (widget.firstRun != null) {
      WindowsNativeBridge.onRunSetup = _runSetup;
    }
    WidgetsBinding.instance.addObserver(this);
    widget.windowMode.addFocusListener(_onWindowFocus);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await widget.windowMode.prepareInitialFrame();
      final prefs = widget.controller.state.window;
      final fullscreen = widget.autostart || prefs.fullscreen;
      if (fullscreen || prefs.borderless) {
        await widget.windowMode.apply(fullscreen, prefs.borderless);
      }
      await widget.music?.start();
    });
  }

  @override
  void dispose() {
    if (identical(WindowsNativeBridge.onRunSetup, _runSetup)) {
      WindowsNativeBridge.onRunSetup = null;
    }
    WidgetsBinding.instance.removeObserver(this);
    widget.windowMode.removeFocusListener(_onWindowFocus);
    super.dispose();
  }

  /// Settings "Run setup again" (row or `settings-run-setup` peer).
  void _runSetup() {
    final store = widget.firstRun;
    if (store == null || _setupActive || !mounted) {
      return;
    }
    unawaited(store.reset());
    setState(() => _setupActive = true);
  }

  void _setupDone() {
    if (mounted) {
      setState(() => _setupActive = false);
    }
  }

  // Bumped by every focus / resume, so a blur check that resolves after the
  // window came back does not duck.
  var _focusSeq = 0;

  void _onWindowFocus(bool focused) {
    if (focused) {
      _focusSeq++;
      widget.music?.unduck();
    } else {
      unawaited(_duckUnlessForeground());
    }
  }

  /// Blur / inactive also arrive while HomeDeck stays in front (focus moved
  /// within our own windows) and no focus event follows, so music stayed
  /// ducked on the launcher. Duck only when another app is in front.
  Future<void> _duckUnlessForeground() async {
    final seq = _focusSeq;
    if (await HomeDeckApp.isForeground() ?? false) {
      ScanTrace.write('music_duck_skipped foreground');
      return;
    }
    if (seq != _focusSeq) {
      return;
    }
    await widget.music?.duck();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        _focusSeq++;
        widget.music?.unduck();
      case AppLifecycleState.inactive:
      case AppLifecycleState.hidden:
        unawaited(_duckUnlessForeground());
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        widget.music?.duck();
        // Flush so Ally's close-time library.json read keeps tiles after add.
        // Refuse-empty still guards a wipe if in-memory state is empty.
        unawaited(widget.controller.persist());
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.firstRun;
    return MaterialApp(
      title: 'HomeDeck',
      debugShowCheckedModeBanner: false,
      theme: homeDeckTheme(),
      home: _setupActive && store != null
          ? FirstRunSetup(
              controller: widget.controller,
              store: store,
              gamepad: _setupGamepad,
              offThread: widget.offThread,
              detectStores: widget.detectStores,
              onDone: _setupDone,
            )
          : HomeScreen(
              controller: widget.controller,
              windowMode: widget.windowMode,
              gamepad: _homeGamepad,
              deviceStatus: widget.deviceStatus,
              music: widget.music,
              onRunSetup: store == null ? null : _runSetup,
            ),
    );
  }
}
