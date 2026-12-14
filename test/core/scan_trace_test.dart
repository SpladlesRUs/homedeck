import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/off_thread.dart';
import 'package:homedeck/core/scan_trace.dart';
import 'package:homedeck/platform/windows_trace_append.dart';

void Function() _batch(String path, String prefix) => () {
  for (var i = 0; i < 100; i++) {
    appendWindowsTrace(path, '$prefix$i\n');
  }
};

void main() {
  late bool enabled;
  setUp(() {
    enabled = ScanTrace.enabled;
    ScanTrace.enabled = true;
  });
  tearDown(() async {
    await ScanTrace.idle;
    ScanTrace.enabled = enabled;
    ScanTrace.appendForTest = null;
  });

  test(
    'blocked diagnostic append returns immediately and preserves order',
    () async {
      final gate = Completer<void>();
      final lines = <String>[];
      ScanTrace.appendForTest = (path, line) async {
        lines.add(line);
        await gate.future;
      };
      addTearDown(() {
        if (!gate.isCompleted) gate.complete();
      });
      ScanTrace.write('first');
      ScanTrace.write('second');
      expect(lines, isEmpty);
      await Future<void>.delayed(Duration.zero);
      expect(lines, hasLength(1));
      expect(lines.single, matches(r'^\d+ first\n$'));
      gate.complete();
      await ScanTrace.idle;
      expect(lines, hasLength(2));
      expect(lines.last, matches(r'^\d+ second\n$'));
    },
  );

  test('failed append does not discard later diagnostic events', () async {
    final lines = <String>[];
    ScanTrace.appendForTest = (path, line) async {
      lines.add(line);
      if (lines.length == 1) throw const FileSystemException('unavailable');
    };
    ScanTrace.write('unwritable');
    ScanTrace.write('recovered');
    await ScanTrace.idle;
    expect(lines, hasLength(2));
    expect(lines.last, endsWith(' recovered\n'));
  });

  test(
    'Windows trace appends do not overwrite concurrent native lines',
    () async {
      final dir = Directory.systemTemp.createTempSync('homedeck-trace-append');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/trace.txt')..writeAsStringSync('');
      // Reproduce the old seek-at-open append race with an intervening
      // runner-style kernel append before Dart performs its deferred write.
      final stale = await file.open(mode: FileMode.append);
      appendWindowsTrace(file.path, 'native\n');
      await stale.writeString('dart\n');
      await stale.close();
      expect(file.readAsStringSync(), isNot(contains('native\n')));
      file.writeAsStringSync('');
      await Future.wait([
        runInIsolate(_batch(file.path, 'native-')),
        runInIsolate(_batch(file.path, 'dart-')),
      ]);
      final lines = file.readAsLinesSync();
      expect(lines, hasLength(200));
      expect(lines.toSet(), {
        for (var i = 0; i < 100; i++) 'native-$i',
        for (var i = 0; i < 100; i++) 'dart-$i',
      });
    },
    skip: !Platform.isWindows,
  );
}
