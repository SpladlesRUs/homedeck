import 'dart:async';

import 'package:homedeck/core/gamepad.dart';
import 'package:homedeck/core/library_controller.dart';
import 'package:homedeck/core/menu_music.dart';
import 'package:homedeck/core/scan_trace.dart';
import 'package:homedeck/platform/windows_native_bridge.dart';

/// Outcome of the after-resume background rescan, for `power-state`.
enum PowerRescan { none, pending, running, ran, skipped }

/// M74 sleep / resume (iiSU parity gap 9). The runner folds the
/// WM_POWERBROADCAST and display events of one sleep into one [suspend] and
/// one [resume].
///
/// - Suspend: flush controller.json and recents.json off the UI isolate and
///   duck (pause) the music.
/// - Resume with a game in front: nothing else. The music stays ducked, no
///   focus heal and no rescan.
/// - Resume with HomeDeck in front: re-poll the pad, heal the focus ring
///   onto the last focused tile, bring the music back to the user volume,
///   and after [rescanDelay] (debounced across resumes) run a background
///   rescan when the last scan is older than [rescanAfter].
/// - Resume with HomeDeck behind the shell or the lock screen: the runner
///   keeps trying to reclaim; [reclaimed] then heals and restores music.
class PowerResumeController {
  PowerResumeController({
    required this.controller,
    this.music,
    this.gamepad,
    this.rescanAfter = const Duration(minutes: 10),
    this.rescanDelay = const Duration(seconds: 5),
    DateTime Function()? clock,
    Future<bool?> Function()? isForeground,
    this.blocked,
    this.onState,
  }) : _clock = clock ?? DateTime.now,
       _isForeground = isForeground ?? WindowsNativeBridge.isForeground {
    _startedAt = _clock();
  }

  final LibraryController controller;
  final MenuMusicController? music;
  final GamepadSource? gamepad;

  /// The background rescan runs only when the last scan is older.
  final Duration rescanAfter;

  /// Quiet time after the last resume before the rescan check.
  final Duration rescanDelay;

  /// True while something else owns the screen (first-run setup): no
  /// rescan.
  final bool Function()? blocked;

  /// [stateLabel] after every change (runner `power-state` UIA peer).
  final void Function(String state)? onState;

  final DateTime Function() _clock;
  final Future<bool?> Function() _isForeground;
  late final DateTime _startedAt;

  /// Home registers these while it is mounted.
  String Function()? healFocus;
  bool Function()? scanBusy;

  bool _suspended = false;
  String _last = 'none';
  int _count = 0;
  PowerRescan _rescan = PowerRescan.none;
  String _rescanReason = '';
  String _heal = 'none';
  Timer? _rescanTimer;
  // Bumped by every schedule and suspend; a stale check does nothing.
  int _rescanGen = 0;
  bool _disposed = false;

  bool get suspended => _suspended;

  int get resumeCount => _count;

  PowerRescan get rescan => _rescan;

  String get rescanReason => _rescanReason;

  /// `last=<none|suspend|resume> count=<n> rescan=<none|pending|running|ran|
  /// skipped>[ reason=<why>] heal=<ok|moved|none|overlay|waiting|game>`.
  String get stateLabel {
    final reason = _rescanReason.isEmpty ? '' : ' reason=$_rescanReason';
    return 'last=$_last count=$_count rescan=${_rescan.name}$reason '
        'heal=$_heal';
  }

  void _report() {
    if (_disposed) {
      return;
    }
    final state = stateLabel;
    ScanTrace.write('power_state $state');
    onState?.call(state);
  }

  Future<void> suspend(String src) async {
    if (_disposed || _suspended) {
      return;
    }
    _suspended = true;
    _last = 'suspend';
    _rescanGen += 1;
    if (_rescanTimer?.isActive ?? false) {
      _rescanTimer?.cancel();
      _setRescan(PowerRescan.skipped, 'suspend');
    }
    _report();
    controller.recents.flush();
    final flushed = controller.flushOffThread();
    await music?.duck();
    await flushed;
  }

  Future<void> resume(PowerResumeEvent event) async {
    if (_disposed) {
      return;
    }
    _suspended = false;
    _last = 'resume';
    _count += 1;
    gamepad?.resync();
    if (event.game) {
      // Leave the game alone: the music stays ducked and nothing rescans.
      _heal = 'game';
      _rescanGen += 1;
      _rescanTimer?.cancel();
      _setRescan(PowerRescan.skipped, 'game');
      _report();
      return;
    }
    if (event.front) {
      _heal = healFocus?.call() ?? 'none';
    } else {
      _heal = 'waiting';
    }
    _scheduleRescan();
    _report();
    if (event.front) {
      await music?.unduck();
    }
  }

  /// The runner brought HomeDeck back in front after the resume.
  Future<void> reclaimed() async {
    if (_disposed || _suspended) {
      return;
    }
    _heal = healFocus?.call() ?? 'none';
    _report();
    await music?.unduck();
  }

  void _scheduleRescan() {
    _rescanTimer?.cancel();
    _setRescan(PowerRescan.pending, '');
    final gen = ++_rescanGen;
    _rescanTimer = Timer(rescanDelay, () => unawaited(_maybeRescan(gen)));
  }

  void _setRescan(PowerRescan rescan, String reason) {
    _rescan = rescan;
    _rescanReason = reason;
  }

  Future<String?> _skipReason() async {
    if (_suspended) {
      return 'suspend';
    }
    if (blocked?.call() ?? false) {
      return 'blocked';
    }
    // The empty library has its own Rescan (M60); never race it.
    if (controller.apps.isEmpty) {
      return 'empty';
    }
    if (controller.backgroundScanBusy || (scanBusy?.call() ?? false)) {
      return 'busy';
    }
    final last = controller.lastScanAt ?? _startedAt;
    if (_clock().difference(last) < rescanAfter) {
      return 'recent';
    }
    final front = await _isForeground();
    if (front == false) {
      return 'game';
    }
    return null;
  }

  Future<void> _maybeRescan(int gen) async {
    if (_disposed || gen != _rescanGen) {
      return;
    }
    final reason = await _skipReason();
    if (_disposed || gen != _rescanGen) {
      return;
    }
    if (reason != null) {
      _setRescan(PowerRescan.skipped, reason);
      ScanTrace.write('power_rescan skipped reason=$reason');
      _report();
      return;
    }
    _setRescan(PowerRescan.running, '');
    _report();
    final added = await controller.backgroundRescan();
    if (_disposed) {
      return;
    }
    _setRescan(PowerRescan.ran, '');
    ScanTrace.write('power_rescan ran added=$added');
    _report();
  }

  void dispose() {
    _disposed = true;
    _rescanTimer?.cancel();
  }
}
