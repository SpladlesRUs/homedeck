import 'dart:convert';
import 'dart:io';

import 'package:homedeck/core/app_paths.dart';
import 'package:homedeck/core/off_thread.dart';
import 'package:homedeck/core/models/home_deck_state.dart';
import 'package:path/path.dart' as p;

/// JSON library stored under [path_provider] application support.
class PreferencesRepository {
  PreferencesRepository(this.paths);

  final AppPaths paths;

  Future<HomeDeckState> load() async {
    final file = paths.libraryJsonFile();
    if (!await file.exists()) {
      // Seed an empty library.json on first launch so Ally's AppData check
      // (`%AppData%\Horton Press\HomeDeck\library.json`) is a real file even
      // before the first add. icons\ alone from IconCache.ensureReady is not
      // enough — Phase2 failed with only icons\ present.
      try {
        await save(const HomeDeckState());
      } on FileSystemException {
        // Support dir unwritable (tests); still return empty state.
      }
      return const HomeDeckState();
    }
    try {
      final content = await file.readAsString();
      if (content.trim().isEmpty) {
        return const HomeDeckState();
      }
      final decoded = jsonDecode(content);
      if (decoded is! Map) {
        return const HomeDeckState();
      }
      return HomeDeckState.fromJson(
        decoded.map((key, value) => MapEntry('$key', value)),
      );
    } on FormatException {
      return const HomeDeckState();
    } on FileSystemException {
      return const HomeDeckState();
    }
  }

  /// Writes [state] directly to `library.json` with flush.
  ///
  /// Ally re-smoke at 2417533 saw a durable file after add, but
  /// apps/layout/home were empty at close ("no tiles had been saved").
  /// After writing we re-read and refuse success when the on-disk apps
  /// count does not match [state] — empty-file-only is treated as a
  /// product bug, not harness timing.
  ///
  /// Sync so M38 Ally VK_RIGHT → libFinger sees `storeFolderOrder` without
  /// waiting on a Dart microtask write chain.
  Future<void> save(HomeDeckState state) async {
    saveSync(state);
  }

  /// Same write as [save], synchronous for Ally SendKeys races and
  /// fake-async widget tests that cannot await a chained Future.
  ///
  /// [flush] false still leaves library.json complete and readable by other
  /// processes when this returns; it only skips FlushFileBuffers, which on
  /// the merged UI/window thread stalled input for up to 1.6s on CI (cdb
  /// stack in NtFlushBuffersFile on library.json). Callers that skip it must
  /// follow with [flushOffThread].
  void saveSync(HomeDeckState state, {bool flush = true}) {
    final file = paths.libraryJsonFile();
    final dir = file.parent;
    dir.createSync(recursive: true);
    // Ally @9800850: refuse to clobber a non-empty on-disk library with an
    // empty apps[] write (stale window/audio prefs snapshot, or close-time
    // race). Keep existing apps/layout/home; still apply window/audio.
    var toWrite = state;
    if (state.apps.isEmpty && file.existsSync() && file.lengthSync() > 0) {
      try {
        final raw = file.readAsStringSync();
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          final existing = HomeDeckState.fromJson(
            decoded.map((key, value) => MapEntry('$key', value)),
          );
          if (existing.apps.isNotEmpty) {
            toWrite = existing.copyWith(
              window: state.window,
              audio: state.audio,
              romRoot: state.romRoot,
              clearRomRoot: state.romRoot == null,
              extraRomFolders: state.extraRomFolders,
            );
          }
        }
      } on FormatException {
        // Fall through — write [state] as given.
      } on FileSystemException {
        // Fall through.
      }
    }
    const encoder = JsonEncoder.withIndent('  ');
    final payload = encoder.convert(toWrite.toJson());
    // Write via temp then copy+replace so a half-written file is never left
    // as library.json, but always finish with a direct overwrite as well so
    // Windows rename quirks cannot hide the file from Ally. Unflushed saves
    // skip the copy: Dart's Windows copy deletes library.json before the
    // rename, and a handle open at that moment (the off-thread flush, a
    // scanner) leaves it delete-pending, which readers see as access denied.
    if (flush) {
      final temp = File(p.join(dir.path, 'library.json.tmp'));
      temp.writeAsStringSync(payload, flush: true);
      try {
        temp.copySync(file.path);
      } on FileSystemException {
        file.writeAsStringSync(payload, flush: true);
      }
      if (temp.existsSync()) {
        try {
          temp.deleteSync();
        } on FileSystemException {
          // Best-effort cleanup; library.json is what Ally checks.
        }
      }
    }
    // Final authoritative write — guarantees library.json bytes on disk.
    file.writeAsStringSync(payload, flush: flush);
    if (!file.existsSync() || file.lengthSync() <= 0) {
      throw FileSystemException(
        'library.json was not present after save',
        file.path,
      );
    }
    _verifyRoundTrip(file, toWrite, flush: flush);
  }

  /// FlushFileBuffers on library.json via [offThread], after a
  /// `saveSync(flush: false)`. It never rewrites the file, so it cannot put
  /// an older snapshot over a newer UI-isolate write.
  Future<void> flushOffThread(OffThreadRunner offThread) {
    return offThread(_flushTask(paths.libraryFile));
  }

  static void Function() _flushTask(String path) => () {
    final file = File(path);
    if (!file.existsSync()) {
      return;
    }
    final raf = file.openSync(mode: FileMode.append);
    try {
      raf.flushSync();
    } finally {
      raf.closeSync();
    }
  };

  /// [saveSync] for scan imports: encode + flushed write + round-trip check
  /// run via [offThread]. Only for states whose apps[] is non-empty (imports
  /// only append), so the empty-clobber guard in [saveSync] cannot apply.
  Future<void> saveOffThread(HomeDeckState state, OffThreadRunner offThread) {
    if (state.apps.isEmpty) {
      return Future<void>.sync(() => saveSync(state));
    }
    return offThread(
      _writeJsonTask(paths.libraryFile, state.toJson(), state.apps.length),
    );
  }

  static void Function() _writeJsonTask(
    String path,
    Map<String, Object?> json,
    int appCount,
  ) =>
      () => _writeJsonSync(path, json, appCount);

  static void _writeJsonSync(
    String path,
    Map<String, Object?> json,
    int appCount,
  ) {
    final file = File(path);
    file.parent.createSync(recursive: true);
    final payload = const JsonEncoder.withIndent('  ').convert(json);
    final temp = File(p.join(file.parent.path, 'library.json.tmp'));
    temp.writeAsStringSync(payload, flush: true);
    try {
      temp.copySync(file.path);
    } on FileSystemException {
      file.writeAsStringSync(payload, flush: true);
    }
    if (temp.existsSync()) {
      try {
        temp.deleteSync();
      } on FileSystemException {
        // Best-effort cleanup.
      }
    }
    file.writeAsStringSync(payload, flush: true);
    final decoded = jsonDecode(file.readAsStringSync());
    final apps = decoded is Map ? decoded['apps'] : null;
    if (apps is! List || apps.length != appCount) {
      file.writeAsStringSync(payload, flush: true);
      final again = jsonDecode(file.readAsStringSync());
      final appsAgain = again is Map ? again['apps'] : null;
      if (appsAgain is! List || appsAgain.length != appCount) {
        throw FileSystemException(
          'library.json apps length != $appCount after save',
          path,
        );
      }
    }
  }

  void _verifyRoundTrip(File file, HomeDeckState state, {bool flush = true}) {
    try {
      final raw = file.readAsStringSync();
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        throw FileSystemException(
          'library.json did not decode as an object after save',
          file.path,
        );
      }
      final loaded = HomeDeckState.fromJson(
        decoded.map((key, value) => MapEntry('$key', value)),
      );
      if (loaded.apps.length != state.apps.length) {
        // Rewrite once more — Ally saw empty apps[] despite a successful add.
        file.writeAsStringSync(
          const JsonEncoder.withIndent('  ').convert(state.toJson()),
          flush: flush,
        );
        final again = file.readAsStringSync();
        final decodedAgain = jsonDecode(again);
        if (decodedAgain is! Map) {
          throw FileSystemException(
            'library.json apps were empty after save',
            file.path,
          );
        }
        final reloaded = HomeDeckState.fromJson(
          decodedAgain.map((key, value) => MapEntry('$key', value)),
        );
        if (reloaded.apps.length != state.apps.length) {
          throw FileSystemException(
            'library.json apps length ${reloaded.apps.length} != '
            '${state.apps.length} after save',
            file.path,
          );
        }
      }
    } on FormatException catch (error) {
      throw FileSystemException(
        'library.json was not valid JSON after save: $error',
        file.path,
      );
    }
  }

  /// True when [candidate] is the library file inside [paths.supportRoot].
  bool isLibraryFile(File candidate) {
    return p.equals(p.normalize(candidate.path), p.normalize(paths.libraryFile));
  }
}
