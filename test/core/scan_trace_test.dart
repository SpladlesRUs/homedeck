import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/scan_trace.dart';

class _TraceFile implements File {
  final lines = <String>[];
  Completer<void>? gate;
  bool failNext = false;
  bool syncCalled = false;

  @override
  Future<File> writeAsString(
    String contents, {
    FileMode mode = FileMode.write,
    bool flush = false,
    Encoding encoding = utf8,
  }) async {
    lines.add(contents);
    await gate?.future;
    if (failNext) {
      failNext = false;
      throw const FileSystemException('diagnostic target unavailable');
    }
    return this;
  }

  @override
  void writeAsStringSync(
    String contents, {
    FileMode mode = FileMode.write,
    bool flush = false,
    Encoding encoding = utf8,
  }) {
    syncCalled = true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late bool enabled;
  setUp(() {
    enabled = ScanTrace.enabled;
    ScanTrace.enabled = true;
  });
  tearDown(() async {
    await ScanTrace.idle;
    ScanTrace.enabled = enabled;
  });

  test(
    'blocked diagnostic append returns immediately and preserves order',
    () async {
      final gate = Completer<void>();
      final file = _TraceFile()..gate = gate;
      addTearDown(() {
        if (!gate.isCompleted) gate.complete();
      });
      IOOverrides.runZoned(() {
        ScanTrace.write('first');
        ScanTrace.write('second');
        expect(file.syncCalled, isFalse);
        expect(file.lines, isEmpty);
      }, createFile: (_) => file);
      await Future<void>.delayed(Duration.zero);
      expect(file.lines, hasLength(1));
      expect(file.lines.single, matches(r'^\d+ first\n$'));
      gate.complete();
      await ScanTrace.idle;
      expect(file.lines, hasLength(2));
      expect(file.lines.last, matches(r'^\d+ second\n$'));
    },
  );

  test('failed append does not discard later diagnostic events', () async {
    final file = _TraceFile()..failNext = true;
    IOOverrides.runZoned(() {
      ScanTrace.write('unwritable');
      ScanTrace.write('recovered');
    }, createFile: (_) => file);
    await ScanTrace.idle;
    expect(file.lines, hasLength(2));
    expect(file.lines.last, endsWith(' recovered\n'));
  });
}
