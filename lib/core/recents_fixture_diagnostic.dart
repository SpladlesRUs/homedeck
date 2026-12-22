import 'dart:io';

import 'scan_trace.dart';

enum RecentsDiagnosticEvent {
  open,
  queued,
  move,
  moved,
  confirm,
  activate,
  returnEntry,
  returnDone,
}

/// Best-effort only. Never pass input, titles, paths or focus debug labels.
class RecentsFixtureDiagnostic {
  RecentsFixtureDiagnostic(this.enabled, this.write);
  static bool allowed(Map<String, String> env, {required bool windows}) {
    String root(String key) =>
        (env[key] ?? '').replaceAll('\\', '/').toLowerCase();
    return windows &&
        env['GITHUB_ACTIONS'] == 'true' &&
        env['CI'] == 'true' &&
        env['HOMEDECK_STORES_FIXTURE_ONLY'] == '1' &&
        root('HOMEDECK_EPIC_ROOT').endsWith('/homedeck-m67-recents/epic') &&
        root('HOMEDECK_START_MENU_ROOT')
            .endsWith('/homedeck-m67-recents/startmenu');
  }

  static final instance = RecentsFixtureDiagnostic(
    allowed(Platform.environment, windows: Platform.isWindows),
    ScanTrace.write,
  );
  final bool enabled;
  final void Function(String) write;
  int _episode = 0, _seq = 0, _used = 0;
  int _returnsEntered = 0, _returnsDone = 0;
  void noteReturn(bool done) {
    if (!enabled) return;
    if (done) {
      _returnsDone = (_returnsDone + 1).clamp(0, 30);
    } else {
      _returnsEntered = (_returnsEntered + 1).clamp(0, 30);
    }
  }

  void open() {
    if (!enabled || _episode >= 4) {
      _used = 8;
      return;
    }
    _episode++;
    _used = 0;
  }

  void record(
    RecentsDiagnosticEvent event, {
    required bool focused,
    required bool ready,
    required int queued,
  }) {
    if (!enabled || _episode == 0 || _used >= 8) return;
    _used++;
    write(
      'recents_diag producer=dart episode=$_episode seq=${++_seq} '
      'returnsEntered=$_returnsEntered returnsDone=$_returnsDone event=${event.name} focused=${focused ? 1 : 0} ready=${ready ? 1 : 0} '
      'queued=${queued.clamp(0, 30)} capped=${_used == 8 ? 1 : 0}',
    );
  }
}
