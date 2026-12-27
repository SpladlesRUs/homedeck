/// M96 Settings "Display" (iiSU Settings → Appearance: "Show System Status"
/// and "Button Hints", both on in iiSU).
///
/// * **Button hints** shows or hides the on-screen controller hint bar: the
///   `(B) Back · (-) Details` and `(A) Select · (+) Menu` pills in the
///   bottom corners of Home and Library (`CornerHints`).
/// * **System status** shows or hides the top bar's clock, date, battery
///   and FULLSCREEN readout. The notifications bell is a control, not
///   status, and always stays.
///
/// Both are on by default (the pre-M96 look, and iiSU's default); only an
/// "off" is saved. Hiding either never moves or clips anything else: the
/// bottom band the hints sit in keeps its height (the dock does not drop),
/// and the hidden status readout keeps its width (the bell, pencil, title
/// pill and RT tail stay where they were).
library;

import 'dart:ui' show Rect;

/// Description under the "Button hints" row. The same for both values so
/// toggling never changes the row's height.
const String kButtonHintsHint =
    'The Back / Details and Select / Menu hints in the bottom corners of '
    'Home and Library';

/// Description under the "System status" row (same for both values).
const String kSystemStatusHint =
    'Clock, date and battery in the top bar. The bell always stays';

String _onOff(bool value) => value ? 'On' : 'Off';

/// Name of the `settings-button-hints` peer, e.g. `Button hints: On`.
String buttonHintsRowName(bool shown) => 'Button hints: ${_onOff(shown)}';

/// Name of the `settings-system-status` peer, e.g. `System status: Off`.
String systemStatusRowName(bool shown) => 'System status: ${_onOff(shown)}';

/// Chrome elements reported by the `display-geometry` peer, as
/// `name=key`: the bell, the title pill, the profile cluster, the Home
/// pencil, the dock search button and the two corner hint pills.
const Map<String, String> kDisplayGeometryKeys = {
  'bell': 'notifications-open-hit',
  'title': 'title-pill',
  'profile': 'friends-open-hit',
  'pencil': 'home-edit-button',
  'search': 'dock-search',
  'back': 'hint-back',
  'select': 'hint-select',
};

/// Name of the `display-geometry` peer: every [kDisplayGeometryKeys] entry
/// as `name=L,T,W,H` (logical pixels, rounded) or `name=none` when it is not
/// on screen, in that order. The title pill is `title=T,H` (top, height):
/// its width and centred left follow the focused title by design, and
/// leaving them out keeps the peer from changing on every focus move.
String displayGeometry(Map<String, Rect> rects) => [
  for (final name in kDisplayGeometryKeys.keys)
    '$name=${switch (rects[name]) {
      null => 'none',
      final r when name == 'title' => '${r.top.round()},${r.height.round()}',
      final r => '${r.left.round()},${r.top.round()},'
          '${r.width.round()},${r.height.round()}',
    }}',
].join(' ');

/// Name of the `display-state` peer: `hints=<on|off> status=<on|off>`.
String displayStatus({required bool buttonHints, required bool systemStatus}) =>
    'hints=${buttonHints ? 'on' : 'off'} '
    'status=${systemStatus ? 'on' : 'off'}';
