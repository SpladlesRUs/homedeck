import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/recents_fixture_diagnostic.dart';

void main() {
  final env = <String, String>{
    'GITHUB_ACTIONS': 'true',
    'CI': 'true',
    'HOMEDECK_STORES_FIXTURE_ONLY': '1',
    'HOMEDECK_EPIC_ROOT': r'C:\Temp\homedeck-m67-recents\epic',
    'HOMEDECK_START_MENU_ROOT': r'C:\Temp\homedeck-m67-recents\startmenu',
  };
  test('guard requires every fixture condition and Windows', () {
    expect(RecentsFixtureDiagnostic.allowed({}, windows: true), isFalse);
    expect(RecentsFixtureDiagnostic.allowed(env, windows: false), isFalse);
    expect(RecentsFixtureDiagnostic.allowed(env, windows: true), isTrue);
    for (final key in env.keys) {
      expect(
        RecentsFixtureDiagnostic.allowed({...env}..remove(key), windows: true),
        isFalse,
      );
      expect(
        RecentsFixtureDiagnostic.allowed({
          ...env,
          key: 'unrelated',
        }, windows: true),
        isFalse,
      );
    }
  });
  test('disabled instance emits nothing', () {
    final lines = <String>[];
    final d = RecentsFixtureDiagnostic(false, lines.add)..open();
    d.record(
      RecentsDiagnosticEvent.confirm,
      focused: true,
      ready: true,
      queued: 0,
    );
    expect(lines, isEmpty);
  });
  test(
    'bounded enum-only records support positive local ordering, not absence',
    () {
      final lines = <String>[];
      final d = RecentsFixtureDiagnostic(true, lines.add);
      d.noteReturn(false);
      d.noteReturn(true);
      d.record(
        RecentsDiagnosticEvent.confirm,
        focused: true,
        ready: true,
        queued: 0,
      );
      expect(lines, isEmpty);
      for (var episode = 0; episode < 6; episode++) {
        d.open();
        for (var i = 0; i < 10; i++) {
          d.record(
            RecentsDiagnosticEvent.move,
            focused: false,
            ready: true,
            queued: 999,
          );
        }
      }
      expect(lines, hasLength(32));
      expect(
        lines.first,
        contains('episode=1 seq=1 returnsEntered=1 returnsDone=1 event=move'),
      );
      expect(lines[7], contains('capped=1'));
      expect(lines.last, contains('episode=4 seq=32'));
      expect(lines.every((s) => s.contains('queued=30')), isTrue);
      expect(
        lines.every(
          (s) => RegExp(
            r'^recents_diag producer=dart episode=\d+ seq=\d+ returnsEntered=1 returnsDone=1 event=move focused=[01] ready=[01] queued=30 capped=[01]$',
          ).hasMatch(s),
        ),
        isTrue,
      );
      // Missing seqs can mean collection loss; never infer a missing operation.
      final retained = [lines[0], lines[3]];
      expect(retained.last, contains('seq=4'));
      expect(retained.any((s) => s.contains('seq=2 ')), isFalse);
    },
  );
}
