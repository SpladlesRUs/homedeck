import 'dart:async';
import 'dart:ffi';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:homedeck/core/off_thread.dart';
import 'package:homedeck/platform/windows_trace_append.dart';

/// Per-store scan phase timings for CI / Ally (M63).
///
/// Appends `<epochMs> <event>` lines to `%TEMP%\homedeck-m63-scan-trace.txt`
/// on Windows; no-op elsewhere (widget tests). While any scan is open a
/// 50ms periodic timer records the worst UI event-loop lag so a stall shows
/// up in the trace even without the native WM_NULL probe.
class ScanTrace {
  ScanTrace._(this.label) : _sw = Stopwatch()..start();

  final String label;
  final Stopwatch _sw;
  int _phaseStartMs = 0;
  final _phases = <String>[];

  static const fileName = 'homedeck-m63-scan-trace.txt';
  static const _lagTick = Duration(milliseconds: 50);

  static int _open = 0;
  static Timer? _lagTimer;
  static Stopwatch? _lagClock;
  static int _lagLastMs = 0;
  static int _maxLagMs = 0;
  static Future<void> _writes = Future<void>.value();

  /// Wait for queued diagnostic appends (tests / orderly shutdown).
  static Future<void> get idle => _writes;

  @visibleForTesting
  static Future<void> Function(String path, String line)? appendForTest;

  static void Function() _windowsAppend(String path, String line) =>
      () => appendWindowsTrace(path, line);

  /// Overridable for tests; defaults to Windows-only.
  static bool enabled = Platform.isWindows;

  static ScanTrace begin(String label) {
    final trace = ScanTrace._(label);
    _open++;
    if (_open == 1) {
      _maxLagMs = 0;
      _lagClock = Stopwatch()..start();
      _lagLastMs = 0;
      _lagTimer = Timer.periodic(_lagTick, (_) {
        final now = _lagClock!.elapsedMilliseconds;
        final lag = now - _lagLastMs - _lagTick.inMilliseconds;
        if (lag > _maxLagMs) {
          _maxLagMs = lag;
        }
        _lagLastMs = now;
      });
    }
    write('scan_begin $label tid=${_threadId()}');
    return trace;
  }

  /// Win32 thread running this isolate — compare with the smoke's window
  /// thread id to see whether Dart work lands on the window thread.
  static int _threadId() {
    if (!Platform.isWindows) {
      return 0;
    }
    try {
      return DynamicLibrary.open('kernel32.dll')
          .lookupFunction<Uint32 Function(), int Function()>(
            'GetCurrentThreadId',
          )();
    } catch (_) {
      return 0;
    }
  }

  /// Close the current phase (time since the previous phase or [begin]).
  void phase(String name) {
    final now = _sw.elapsedMilliseconds;
    _phases.add('$name=${now - _phaseStartMs}ms');
    _phaseStartMs = now;
  }

  void end({int? found, int? added, Object? error}) {
    final parts = <String>[
      'scan_end $label',
      ..._phases,
      'total=${_sw.elapsedMilliseconds}ms',
      if (found != null) 'found=$found',
      if (added != null) 'added=$added',
      'maxLoopLagMs=$_maxLagMs',
      if (error != null) 'error=${'$error'.replaceAll('\n', ' ')}',
    ];
    write(parts.join(' '));
    _open--;
    if (_open <= 0) {
      _open = 0;
      _lagTimer?.cancel();
      _lagTimer = null;
    }
  }

  static void write(String event) {
    if (!enabled) {
      return;
    }
    final dir =
        Platform.environment['TEMP'] ??
        Platform.environment['TMP'] ??
        Directory.systemTemp.path;
    final file = File('$dir${Platform.pathSeparator}$fileName');
    final line = '${DateTime.now().millisecondsSinceEpoch} $event\n';
    // Even an unflushed WriteFile can block for seconds on Windows. Keep
    // diagnostics ordered without performing disk IO on the window isolate.
    _writes = _writes.then((_) async {
      try {
        final override = appendForTest;
        if (override != null) {
          await override(file.path, line);
        } else if (Platform.isWindows) {
          // Dart FileMode.append seeks at open, so concurrent native
          // appends could be overwritten before its later async write.
          await runInIsolate(_windowsAppend(file.path, line));
        } else {
          await file.writeAsString(line, mode: FileMode.append);
        }
      } catch (_) {
        // A failed diagnostic append must not poison the queue.
      }
    });
  }
}
