import 'dart:async';
import 'dart:io';

import 'package:homedeck/core/appearance.dart';
import 'package:homedeck/core/device_status.dart';
import 'package:homedeck/core/face_buttons.dart';
import 'package:homedeck/core/first_run.dart';
import 'package:homedeck/core/gamepad.dart';
import 'package:homedeck/core/library_controller.dart';
import 'package:homedeck/core/right_stick.dart';
import 'package:homedeck/core/menu_music.dart';
import 'package:homedeck/core/off_thread.dart';
import 'package:homedeck/core/power_resume.dart';
import 'package:homedeck/core/scan_trace.dart';
import 'package:homedeck/core/shared_gamepad.dart';
import 'package:homedeck/core/start_page.dart';
import 'package:homedeck/core/window_mode.dart';
import 'package:homedeck/platform/windows_native_bridge.dart';
import 'package:homedeck/ui/appearance_scope.dart';
import 'package:homedeck/ui/branding.dart';
import 'package:homedeck/ui/face_button_scope.dart';
import 'package:homedeck/ui/first_run_setup.dart';
import 'package:homedeck/ui/home_screen.dart';
import 'package:material_ui/material_ui.dart';

class HomeDeckApp extends StatefulWidget {
  /// Whether a HomeDeck window is in front (null when unknown); tests
  /// replace it so blur ducking does not depend on the host.
  @visibleForTesting
  static Future<bool?> Function() isForeground =
      WindowsNativeBridge.isForeground;

  /// Foreground checks after each focus / blur / lifecycle change: a native
  /// game can take the foreground after its blur was delivered, and a stray
  /// focus can arrive while the game is in front.
  @visibleForTesting
  static List<Duration> foregroundRechecks = const [
    Duration.zero,
    Duration(milliseconds: 250),
    Duration(seconds: 1),
  ];

  /// Steady foreground poll: HomeDeck can come back to the front with no
  /// focus event at all (a game that lost the foreground and returned).
  @visibleForTesting
  static Duration foregroundPoll = const Duration(seconds: 1);

  /// Last `power-state` Name (empty until the first sleep); read by tests.
  @visibleForTesting
  static String powerStatus = '';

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
    this.powerRescanAfter = const Duration(minutes: 10),
    this.powerRescanDelay = const Duration(seconds: 5),
  });

  final LibraryController controller;
  final WindowModeController windowMode;
  final GamepadSource? gamepad;
  final DeviceStatus? deviceStatus;
  final MenuMusicController? music;

  /// Launched by the sign-in Run key (`--autostart`): always open in
  /// fullscreen console mode, whatever the saved chrome. The tab is the
  /// Settings "Start on" page (Home by default).
  final bool autostart;

  /// M69 first-run flag store. Null hides Settings "Run setup again".
  final FirstRunStore? firstRun;

  /// Open first-run setup instead of Home on launch.
  final bool showFirstRun;

  /// Runs setup's store detection off the UI isolate.
  final OffThreadRunner offThread;

  /// Test seam for setup's installed-store detection.
  final Future<Map<String, bool>> Function()? detectStores;

  /// M74: after a resume, rescan in the background only when the last scan
  /// is older than this, and only after [powerRescanDelay] of quiet.
  final Duration powerRescanAfter;
  final Duration powerRescanDelay;

  @override
  State<HomeDeckApp> createState() => _HomeDeckAppState();
}

class _HomeDeckAppState extends State<HomeDeckApp> with WidgetsBindingObserver {
  late bool _setupActive = widget.firstRun != null && widget.showFirstRun;

  /// Settings "Start on" applies to the first Home of this process only.
  /// After first-run setup (at launch or "Run setup again") Home opens on
  /// Home, where setup's pins are.
  late bool _setupShown;
  GamepadSource? _homeGamepad;
  GamepadSource? _setupGamepad;

  /// Changes only when an Appearance value does, so library commits (scans,
  /// pins) do not rebuild the theme.
  late final ValueNotifier<HomeDeckAppearance> _appearance = ValueNotifier(
    HomeDeckAppearance.fromState(widget.controller.state),
  );

  /// M91 Settings "Swap A/B and X/Y", for the on-screen hints.
  late final ValueNotifier<bool> _swapFaceButtons = ValueNotifier(
    widget.controller.state.swapFaceButtons,
  );

  late final PowerResumeController _power = PowerResumeController(
    controller: widget.controller,
    music: widget.music,
    gamepad: widget.gamepad,
    rescanAfter: widget.powerRescanAfter,
    rescanDelay: widget.powerRescanDelay,
    isForeground: () => HomeDeckApp.isForeground(),
    blocked: () => _setupActive,
    onState: (state) {
      HomeDeckApp.powerStatus = state;
      unawaited(WindowsNativeBridge.setPowerStatePeer(state));
    },
  );

  @override
  void initState() {
    super.initState();
    // Capture launch setup before completion changes _setupActive.
    _setupShown = _setupActive;
    final gamepad = widget.gamepad;
    if (gamepad != null) {
      // M91: one remap where controller presses enter the app, so Home,
      // setup and every overlay see the swapped buttons alike.
      // M93: right-stick page turns are dropped there too while Settings
      // "Right stick pages" is off.
      final shared = SharedGamepad(
        RightStickGamepad(
          FaceButtonGamepad(
            gamepad,
            swapped: () => widget.controller.state.swapFaceButtons,
          ),
          enabled: () => widget.controller.state.rightStickPaging,
        ),
      );
      _homeGamepad = shared.view();
      _setupGamepad = shared.view();
    }
    if (widget.firstRun != null) {
      WindowsNativeBridge.onRunSetup = _runSetup;
    }
    WidgetsBinding.instance.addObserver(this);
    widget.windowMode.addFocusListener(_onWindowFocus);
    WindowsNativeBridge.onPowerSuspend = _onPowerSuspend;
    WindowsNativeBridge.onPowerResume = _onPowerResume;
    WindowsNativeBridge.onPowerReclaimed = _onPowerReclaimed;
    if (Platform.isWindows) {
      WindowsNativeBridge.ensureInitialized();
    }
    _poll = Timer.periodic(
      HomeDeckApp.foregroundPoll,
      (_) => unawaited(_reconcile(_Why.poll)),
    );
    widget.controller.addListener(_onLibrary);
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
    if (WindowsNativeBridge.onPowerSuspend == _onPowerSuspend) {
      WindowsNativeBridge.onPowerSuspend = null;
    }
    if (WindowsNativeBridge.onPowerResume == _onPowerResume) {
      WindowsNativeBridge.onPowerResume = null;
    }
    if (WindowsNativeBridge.onPowerReclaimed == _onPowerReclaimed) {
      WindowsNativeBridge.onPowerReclaimed = null;
    }
    _power.dispose();
    _poll?.cancel();
    for (final timer in _rechecks) {
      timer.cancel();
    }
    widget.controller.removeListener(_onLibrary);
    _appearance.dispose();
    _swapFaceButtons.dispose();
    super.dispose();
  }

  void _onLibrary() {
    _appearance.value = HomeDeckAppearance.fromState(widget.controller.state);
    _swapFaceButtons.value = widget.controller.state.swapFaceButtons;
  }

  /// Settings "Run setup again" (row or `settings-run-setup` peer).
  void _runSetup() {
    final store = widget.firstRun;
    if (store == null || _setupActive || !mounted) {
      return;
    }
    unawaited(store.reset());
    setState(() {
      _setupActive = true;
      _setupShown = true;
    });
  }

  void _setupDone() {
    if (mounted) {
      setState(() => _setupActive = false);
    }
  }

  Timer? _poll;
  final _rechecks = <Timer>[];

  void _onPowerSuspend(String src) {
    unawaited(_power.suspend(src));
  }

  void _onPowerResume(PowerResumeEvent event) {
    unawaited(_power.resume(event));
    _recheckForeground(_Why.focus);
  }

  void _onPowerReclaimed() {
    unawaited(_power.reclaimed());
  }

  void _onWindowFocus(bool focused) {
    if (focused && !_power.suspended) {
      widget.music?.unduck();
    }
    _recheckForeground(focused ? _Why.focus : _Why.blur);
  }

  void _recheckForeground(_Why why) {
    for (final delay in HomeDeckApp.foregroundRechecks) {
      if (delay <= Duration.zero) {
        unawaited(_reconcile(why));
        continue;
      }
      late final Timer timer;
      timer = Timer(delay, () {
        _rechecks.remove(timer);
        unawaited(_reconcile(why));
      });
      _rechecks.add(timer);
    }
  }

  /// Music is ducked exactly while another app is in front. Blur / inactive
  /// also arrive while HomeDeck stays in front (focus moved between our own
  /// windows) with no focus after them, and a native game can take the
  /// front after its blur, so events only trigger checks of the real
  /// foreground. A launch duck is kept for [MenuMusicController.launchGrace]
  /// while HomeDeck is still in front (the game is starting).
  Future<void> _reconcile(_Why why) async {
    final music = widget.music;
    if (music == null || !mounted || _power.suspended) {
      return;
    }
    final front = await HomeDeckApp.isForeground();
    if (_power.suspended) {
      return;
    }
    if (!mounted) {
      return;
    }
    if (front == null) {
      // Unknown off the runner: a blur ducks, a focus already unducked.
      if (why == _Why.blur && !music.isDucked) {
        await music.duck();
      }
      return;
    }
    if (!front) {
      if (!music.isDucked) {
        ScanTrace.write('music_reconcile duck ${why.name}');
        await music.duck();
      }
      return;
    }
    if (music.isDucked && !music.inLaunchGrace && why != _Why.blur) {
      ScanTrace.write('music_reconcile unduck ${why.name}');
      await music.unduck();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        if (!_power.suspended) {
          widget.music?.unduck();
        }
        _recheckForeground(_Why.focus);
      case AppLifecycleState.inactive:
      case AppLifecycleState.hidden:
        _recheckForeground(_Why.blur);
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
    return ValueListenableBuilder<HomeDeckAppearance>(
      valueListenable: _appearance,
      builder: (context, appearance, _) => MaterialApp(
        title: 'HomeDeck',
        debugShowCheckedModeBanner: false,
        theme: homeDeckTheme(appearance),
        builder: (context, child) => AppearanceScope(
          appearance: appearance,
          child: ValueListenableBuilder<bool>(
            valueListenable: _swapFaceButtons,
            builder: (context, swapped, _) => FaceButtonScope(
              swapped: swapped,
              child: child ?? const SizedBox.shrink(),
            ),
          ),
        ),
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
                power: _power,
                onRunSetup: store == null ? null : _runSetup,
                startPage: _setupShown
                    ? kStartPageHome
                    : widget.controller.state.startPage,
              ),
      ),
    );
  }
}

/// What triggered a foreground check.
enum _Why { focus, blur, poll }
