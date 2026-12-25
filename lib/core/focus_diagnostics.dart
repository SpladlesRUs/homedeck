import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

/// Diagnostic-only metadata. No focus requests, key consumption or typed text.
class FocusDiagnostics {
  static const compiled = bool.fromEnvironment('HOMEDECK_FOCUS_DIAG');
  static bool get profileRequested => Platform.environment['HOMEDECK_FOCUS_DIAG'] == '1';
  static bool get enabled => compiled && profileRequested;
  static const channel = MethodChannel('homedeck/win32');
  static const limit = 1024;
  static int _count = 0;
  static final Object _inputZone = Object();
  static int get inputId => Zone.current[_inputZone] as int? ?? 0;
  static int generation = 0;
  static int _listeners = 0;
  static const sources = {'ready','callback_home','semantics','traversal','frame','hardware','nudge','focus_id','passive_np','passive_game','accessibility_game','tap_np','tap_game','power_heal','layout_heal','dock_request','confirm_dispatch','confirm_complete','confirm_entry','confirm_guard','confirm_action'};
  static void _semantics(ui.SemanticsActionEvent event) {
    // Never inspect or serialize action.arguments (which can contain text).
    if (event.type == ui.SemanticsAction.didGainAccessibilityFocus ||
        event.type == ui.SemanticsAction.didLoseAccessibilityFocus ||
        event.type == ui.SemanticsAction.focus) {
      note('semantics', node: event.nodeId, detail: event.type == ui.SemanticsAction.didGainAccessibilityFocus ? 1 : event.type == ui.SemanticsAction.didLoseAccessibilityFocus ? 2 : 3);
    }
  }
  static void start() { if (enabled && _listeners++ == 0) SemanticsBinding.instance.addSemanticsActionListener(_semantics); }
  static void stop() { if (enabled && _listeners > 0 && --_listeners == 0) SemanticsBinding.instance.removeSemanticsActionListener(_semantics); }
  static const keys = {0,9,13,16,37,38,39,40};

  /// A diagnostic build must never fall back to the user's real profile.
  static Directory profileOverride() {
    final path = Platform.environment['HOMEDECK_FOCUS_DIAG_ROOT'] ?? '';
    final dir = Directory(path);
    if (path.isEmpty || !dir.isAbsolute ||
        !File('${dir.path}/.homedeck-focus-fixture').existsSync() ||
        File('${dir.path}/.homedeck-focus-fixture').readAsStringSync().trim() != 'homedeck-focus-fixture-v1') {
      throw StateError('Isolated focus fixture profile required');
    }
    return dir;
  }
  static String direction(Object? raw) => raw is String ? raw : enabled && raw is Map && raw['direction'] is String ? raw['direction'] as String : '';
  static int token(Object? raw) => enabled && raw is Map && raw['focusDiagInput'] is int && (raw['focusDiagInput'] as int) >= 0 ? raw['focusDiagInput'] as int : 0;
  static Future<void> withInput(Object? raw, Future<void> Function() action) =>
      runZoned(action, zoneValues: {_inputZone: token(raw)});
  static Future<void> deliverConfirm(Object? raw, Future<void> Function()? handler, int route) =>
      withInput(raw, () async {
        note('confirm_dispatch', key: 13, detail: route);
        try {
          if (handler != null) await handler();
        } finally {
          note('confirm_complete', key: 13, detail: route);
        }
      });
  static int selection(String? id) => id == null ? 0 : id == '__homedeck_nowplaying__' ? 1 : id.startsWith('focus-fixture-') ? 2 : 3;
  static void note(String source, {int key = 0, int node = 0, int owner = 0, int selected = 0, int detail = 0, int created = 0}) {
    if (!enabled || !sources.contains(source) || !keys.contains(key) || _count >= limit) return;
    _count++;
    // Only explicit channel entry/completion carries an exact input receipt.
    // Other callbacks carry execution context, never an asserted input origin.
    final exact = source == 'nudge' || source == 'confirm_dispatch' || source == 'confirm_complete';
    final data = <String,Object>{'source':source,'seq':_count,'input':exact ? inputId : 0,'context':inputId,'key':key,'node':node & 0x7fffffff,'owner':owner & 15,'selected':selected & 3,'detail':detail & 0xffff,'generation':generation & 0x7fffffff,'created':created & 0x7fffffff};
    unawaited(channel.invokeMethod<void>('focusDiagnosticEvent',data).catchError((Object _) {}));
  }
}
