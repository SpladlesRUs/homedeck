import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/focus_diagnostics.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('concurrent channel receipts stay scoped and hardware is not assigned an origin', () async {
    final events = <Map<Object?, Object?>>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(FocusDiagnostics.channel, (call) async {
      events.add(call.arguments as Map<Object?, Object?>);
      return null;
    });
    final release = Completer<void>();
    final entered = Completer<void>();
    final first = FocusDiagnostics.deliverConfirm({'focusDiagInput': 17}, () async {
      expect(FocusDiagnostics.inputId, FocusDiagnostics.enabled ? 17 : 0);
      entered.complete();
      await release.future;
      expect(FocusDiagnostics.inputId, FocusDiagnostics.enabled ? 17 : 0);
      FocusDiagnostics.note('hardware', key: 13);
      FocusDiagnostics.note('semantics', node: 111, detail: 1);
    }, 1);
    await entered.future;
    expect(FocusDiagnostics.inputId, 0);
    await FocusDiagnostics.deliverConfirm({'focusDiagInput': 29}, () async {
      expect(FocusDiagnostics.inputId, FocusDiagnostics.enabled ? 29 : 0);
    }, 2);
    release.complete();
    await first;
    expect(FocusDiagnostics.inputId, 0);
    await Future<void>.value();
    if (!FocusDiagnostics.enabled) {
      expect(events, isEmpty);
      return;
    }
    expect(events.where((e) => e['source'] == 'confirm_dispatch').map((e) => e['input']), [17, 29]);
    expect(events.where((e) => e['source'] == 'confirm_complete').map((e) => e['input']), [29, 17]);
    for (final event in events.where((e) => e['source'] == 'hardware' || e['source'] == 'semantics')) {
      expect(event['input'], 0);
      expect(event['context'], 17);
    }
  });
  test('throwing channel handler restores context and propagates failure', () async {
    await expectLater(
      FocusDiagnostics.deliverConfirm({'focusDiagInput': 37}, () async {
        throw StateError('synthetic handler failure');
      }, 2),
      throwsStateError,
    );
    expect(FocusDiagnostics.inputId, 0);
    expect(FocusDiagnostics.token({'focusDiagInput': 'secret text'}), 0);
  });
}
