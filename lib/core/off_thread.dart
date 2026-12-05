import 'dart:async';
import 'dart:isolate';

/// Runs blocking work (file IO, FFI icon extract, JSON encode) away from the
/// UI isolate. With Flutter's merged platform/UI thread on Windows the UI
/// isolate *is* the window thread, so sync work there stalls input (M63).
///
/// [computation] must only capture sendable values (strings, typed data,
/// JSON maps) — build it in a static/top-level helper, not inside a method
/// whose context also holds `this`.
typedef OffThreadRunner = Future<R> Function<R>(R Function() computation);

/// Production runner: a short-lived background isolate per call.
Future<R> runInIsolate<R>(R Function() computation) =>
    Isolate.run<R>(computation);

/// Test / fallback runner: same call shape, runs on the caller's isolate.
/// Widget tests use it because real isolate messages never complete inside
/// the fake-async zone.
Future<R> runInline<R>(R Function() computation) async => computation();
