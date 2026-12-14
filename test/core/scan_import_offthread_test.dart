import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/app_paths.dart';
import 'package:homedeck/core/icon_cache.dart';
import 'package:homedeck/core/library_controller.dart';
import 'package:homedeck/core/models/audio_prefs.dart';
import 'package:homedeck/core/models/app_platform.dart';
import 'package:homedeck/core/models/game_source.dart';
import 'package:homedeck/core/models/launch_target.dart';
import 'package:homedeck/core/off_thread.dart';
import 'package:homedeck/core/png_encoder.dart';
import 'package:homedeck/core/preferences_repository.dart';
import 'package:homedeck/core/scan_trace.dart';
import 'package:homedeck/platform/platform_adapter.dart';
import 'package:path/path.dart' as p;

import '../helpers/fake_platform_adapter.dart';
import '../helpers/test_harness.dart';

DiscoveredApp _steam(int n, {String? name}) => DiscoveredApp(
      displayName: name ?? 'Game $n',
      target: LaunchTarget(
        platform: AppPlatform.windows,
        kind: LaunchTargetKind.windowsUri,
        value: 'steam://rungameid/$n',
      ),
    );

Future<({LibraryController controller, FakePlatformAdapter adapter, AppPaths paths})>
    _controller({
  required List<DiscoveredApp> found,
  OffThreadRunner offThread = runInline,
}) async {
  final dir = Directory.systemTemp.createTempSync('homedeck_m63_');
  addTearDown(() async {
    for (var i = 0; i < 10; i++) {
      try {
        dir.deleteSync(recursive: true);
        return;
      } on FileSystemException {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }
  });
  final paths = AppPaths(dir);
  final adapter = FakePlatformAdapter(discoverResult: found);
  final controller = LibraryController(
    adapter: adapter,
    preferences: PreferencesRepository(paths),
    icons: IconCache(paths, offThread: offThread),
    idFactory: SequentialIds().call,
    offThread: offThread,
  );
  await controller.load();
  return (controller: controller, adapter: adapter, paths: paths);
}

int _diskAppCount(AppPaths paths) {
  final decoded = jsonDecode(File(paths.libraryFile).readAsStringSync()) as Map;
  return (decoded['apps'] as List).length;
}

void main() {
  group('M63 chunked scan import', () {
    test('keeps discover order and dedupe across chunks', () async {
      final found = <DiscoveredApp>[
        for (var i = 1; i <= 20; i++) _steam(i),
        _steam(3, name: 'Game 3 again'),
        _steam(7, name: 'Game 7 again'),
      ];
      final h = await _controller(found: found);
      await h.controller.addRecord(
        displayName: 'Manual 5',
        target: const LaunchTarget(
          platform: AppPlatform.windows,
          kind: LaunchTargetKind.windowsUri,
          value: 'STEAM://rungameid/5',
        ),
      );

      final added = await h.controller.importDiscovered();

      expect(added, 19);
      expect(h.controller.apps.map((a) => a.displayName).toList(), [
        'Manual 5',
        for (var i = 1; i <= 20; i++)
          if (i != 5) 'Game $i',
      ]);
      expect(
        h.controller.apps.map((a) => a.position).toList(),
        List<int>.generate(20, (i) => i),
      );
      expect(h.controller.apps.skip(1).every((a) => a.store == Storefront.steam), isTrue);
      expect(h.controller.home.slots.whereType<String>(), isEmpty);
      expect(_diskAppCount(h.paths), 20);

      expect(await h.controller.importDiscovered(), 0);
      expect(h.controller.apps, hasLength(20));
    });

    test('publishes tiles progressively, one commit per chunk', () async {
      final h = await _controller(
        found: [for (var i = 1; i <= 20; i++) _steam(i)],
      );
      final seen = <int>[];
      h.controller.addListener(() => seen.add(h.controller.apps.length));

      await h.controller.importDiscovered();

      const chunk = LibraryController.importChunkSize;
      expect(seen, [chunk, chunk * 2, 20]);
    });

    test('every imported tile has a PNG and gets one queued art upgrade',
        () async {
      final h = await _controller(
        found: [for (var i = 1; i <= 10; i++) _steam(i)],
      );
      await h.controller.importDiscovered();
      for (final app in h.controller.apps) {
        expect(h.controller.iconFile(app), isNotNull, reason: app.displayName);
      }
      await h.controller.iconUpgradesIdle;
      expect(
        h.adapter.upgradedIcons,
        h.controller.apps.map((a) => a.id).toList(),
      );
    });

    test('isolate runner: library.json and PNGs are durable on return',
        () async {
      final h = await _controller(
        found: [for (var i = 1; i <= 30; i++) _steam(i)],
        offThread: runInIsolate,
      );

      final added = await h.controller.importDiscovered();

      expect(added, 30);
      expect(_diskAppCount(h.paths), 30);
      for (final app in h.controller.apps) {
        final file = File(p.join(h.paths.iconsDirectory, '${app.id}.png'));
        expect(file.existsSync(), isTrue, reason: app.id);
      }
      await h.controller.iconUpgradesIdle;
    });

    test('a sync commit during an import still ends with the latest state',
        () async {
      final h = await _controller(
        found: [for (var i = 1; i <= 20; i++) _steam(i)],
        offThread: runInIsolate,
      );
      final import = h.controller.importDiscovered();
      await h.controller.setDynamicBorders(true);
      await import;
      final decoded =
          jsonDecode(File(h.paths.libraryFile).readAsStringSync()) as Map;
      expect((decoded['apps'] as List).length, 20);
      expect(decoded['dynamicBorders'], isTrue);
    });
  });

  group('encodePngRgba', () {
    test('writes a valid RGBA PNG whose IDAT inflates to the pixels', () {
      const w = 3, h = 2;
      final rgba = Uint8List.fromList(List<int>.generate(w * h * 4, (i) => i * 7));
      final png = encodePngRgba(rgba, w, h);

      expect(png.sublist(0, 8), [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
      final bd = ByteData.sublistView(png);
      expect(String.fromCharCodes(png.sublist(12, 16)), 'IHDR');
      expect(bd.getUint32(16), w);
      expect(bd.getUint32(20), h);
      expect(png[24], 8);
      expect(png[25], 6);
      // IHDR CRC for this header, then IDAT.
      final idatLen = bd.getUint32(33);
      expect(String.fromCharCodes(png.sublist(37, 41)), 'IDAT');
      final raw = ZLibDecoder().convert(png.sublist(41, 41 + idatLen));
      expect(raw, hasLength(h * (w * 4 + 1)));
      for (var y = 0; y < h; y++) {
        expect(raw[y * (w * 4 + 1)], 0);
        expect(
          raw.sublist(y * (w * 4 + 1) + 1, (y + 1) * (w * 4 + 1)),
          rgba.sublist(y * w * 4, (y + 1) * w * 4),
        );
      }
      // IEND with its fixed CRC.
      expect(png.sublist(png.length - 8), [0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82]);
    });
  });

  group('ScanTrace', () {
    test('writes begin / end with phases, counts and loop lag', () async {
      final prior = ScanTrace.enabled;
      final priorAppend = ScanTrace.appendForTest;
      // Other test files emit diagnostics concurrently on Windows. Keep this
      // reader's events out of the shared product / smoke trace.
      await ScanTrace.idle;
      final dir = Directory.systemTemp.createTempSync('homedeck-scan-trace-');
      final file = File(p.join(dir.path, ScanTrace.fileName));
      ScanTrace.enabled = true;
      ScanTrace.appendForTest = (_, line) async {
        await file.writeAsString(line, mode: FileMode.append);
      };
      addTearDown(() async {
        await ScanTrace.idle;
        ScanTrace.enabled = prior;
        ScanTrace.appendForTest = priorAppend;
        dir.deleteSync(recursive: true);
      });

      final trace = ScanTrace.begin('unit');
      trace.phase('discover');
      trace.end(found: 3, added: 2);
      await ScanTrace.idle;

      final lines = file.readAsLinesSync();
      expect(lines, hasLength(2));
      expect(lines.first, matches(RegExp(r' scan_begin unit tid=\d+$')));
      expect(
        lines.last,
        matches(RegExp(r' scan_end unit discover=\d+ms total=\d+ms found=3 added=2 maxLoopLagMs=-?\d+$')),
      );
    });
  });

  group('commit flush stays off the UI isolate', () {
    test('library.json is current before the off-thread flush runs', () async {
      final dir = Directory.systemTemp.createTempSync('homedeck_flush_');
      addTearDown(() {
        try {
          dir.deleteSync(recursive: true);
        } on FileSystemException {
          // Best-effort.
        }
      });
      final paths = AppPaths(dir);
      final gate = Completer<void>();
      var offThreadCalls = 0;
      Future<R> gated<R>(R Function() computation) async {
        offThreadCalls++;
        await gate.future;
        return computation();
      }

      final controller = LibraryController(
        adapter: FakePlatformAdapter(),
        preferences: PreferencesRepository(paths),
        icons: IconCache(paths),
        idFactory: SequentialIds().call,
        offThread: gated,
      );
      await controller.load();
      final before = offThreadCalls;

      bool diskMusic() {
        final decoded =
            jsonDecode(File(paths.libraryFile).readAsStringSync()) as Map;
        return (decoded['audio'] as Map)['musicEnabled'] as bool;
      }

      await controller.setAudioPrefs(const AudioPrefs(musicEnabled: false));
      expect(diskMusic(), isFalse);
      await Future<void>.delayed(Duration.zero);
      await controller.setAudioPrefs(const AudioPrefs(musicEnabled: true));
      expect(diskMusic(), isTrue);
      expect(offThreadCalls, greaterThan(before));

      gate.complete();
      await controller.persist();
      expect(diskMusic(), isTrue);
    });
  });
}
