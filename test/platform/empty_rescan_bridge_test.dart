import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/platform/windows_native_bridge.dart';

// M66: the runner sends `emptyRescan` with the request seq and re-sends it
// until Dart answers `emptyRescanAck(seq)`.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('homedeck/win32');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    WindowsNativeBridge.onEmptyRescan = null;
    messenger.setMockMethodCallHandler(channel, null);
  });

  Future<void> sendFromRunner(String method, Object? args) async {
    await messenger.handlePlatformMessage(
      channel.name,
      const StandardMethodCodec().encodeMethodCall(MethodCall(method, args)),
      (_) {},
    );
  }

  test('emptyRescan passes the runner seq to the handler', () async {
    WindowsNativeBridge.ensureInitialized();
    final seen = <int>[];
    WindowsNativeBridge.onEmptyRescan = seen.add;
    await sendFromRunner('emptyRescan', 7);
    await sendFromRunner('emptyRescan', 7);
    expect(seen, [7, 7]);
  }, skip: !Platform.isWindows);

  test('emptyRescan without a seq reaches the handler as 0', () async {
    WindowsNativeBridge.ensureInitialized();
    final seen = <int>[];
    WindowsNativeBridge.onEmptyRescan = seen.add;
    await sendFromRunner('emptyRescan', null);
    expect(seen, [0]);
  }, skip: !Platform.isWindows);

  test('ackEmptyRescan sends emptyRescanAck with the seq', () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return true;
    });
    await WindowsNativeBridge.ackEmptyRescan(4);
    expect(calls, hasLength(1));
    expect(calls.single.method, 'emptyRescanAck');
    expect(calls.single.arguments, 4);
  }, skip: !Platform.isWindows);
}
