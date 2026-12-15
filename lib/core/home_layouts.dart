import 'package:homedeck/core/library_groups.dart';
import 'package:homedeck/core/models/app_record.dart';
import 'package:homedeck/core/models/home_layout.dart';

/// M75: the Home layouts Appearance > Layout can pick. The Library tab
/// never changes with the layout; only Home does.
const kHomeLayouts = <String>['standard', 'carousel', 'xmb'];

const kHomeLayoutLabels = <String, String>{
  'standard': 'Standard',
  'carousel': 'Carousel',
  'xmb': 'XMB',
};

/// A stored layout id, or `standard` for anything unknown.
String normalizeHomeLayout(Object? raw) {
  final value = raw is String ? raw.trim().toLowerCase() : '';
  return kHomeLayouts.contains(value) ? value : 'standard';
}

/// Carousel: tiles one LB / RB press jumps over.
const kCarouselPageStep = 5;

/// Carousel index after a D-pad / bumper step of [delta] from [index] in a
/// row of [count]. The row stops at both ends (no wrap), for single steps
/// and page jumps alike. Null when nothing moves (already at that end), so
/// the caller can hand LB / RB on to the tab switch.
int? carouselStep(int index, int count, int delta) {
  if (count <= 0 || delta == 0) {
    return null;
  }
  final from = index.clamp(0, count - 1);
  final to = (from + delta).clamp(0, count - 1);
  return to == from ? null : to;
}

/// M86: one Home pin as Carousel and the XMB Home column show it: a game,
/// or a collection (its Library folder) pinned to Home.
class HomePin {
  const HomePin.game(AppRecord this.app) : collection = null;
  const HomePin.collection(LibrarySection this.collection) : app = null;

  final AppRecord? app;
  final LibrarySection? collection;

  /// The Home slot / focus id: the game id or `collection:<id>`.
  String get id => app?.id ?? collectionSlotId(collection!.collectionId!);

  String get title => app?.displayName ?? collection!.title;
}

/// What an XMB item does on A.
enum XmbItemKind { game, action, collection }

/// One row in an XMB column.
class XmbItem {
  const XmbItem.game(AppRecord this.app)
    : focusId = null,
      kind = XmbItemKind.game,
      label = null;

  const XmbItem.action(String this.focusId, String this.label)
    : app = null,
      kind = XmbItemKind.action;

  /// M86: a collection pinned to Home; [focusId] is its slot id.
  const XmbItem.collection(String this.focusId, String this.label)
    : app = null,
      kind = XmbItemKind.collection;

  final XmbItemKind kind;
  final AppRecord? app;
  final String? focusId;
  final String? label;

  /// The id Home focuses for this row (the game id, or an
  /// `xmb-action:<name>` id).
  String get id => app?.id ?? focusId!;

  String get title => app?.displayName ?? label!;
}

/// XMB Settings-column actions. Their focus ids start with
/// [xmbActionPrefix] so they never collide with a game id.
const xmbActionPrefix = 'xmb-action:';

bool isXmbActionId(String id) => id.startsWith(xmbActionPrefix);

String xmbActionName(String id) => id.substring(xmbActionPrefix.length);

const kXmbSettingsActions = <(String, String)>[
  ('settings', 'Settings'),
  ('layout', 'Layout'),
  ('theme', 'Theme editor'),
  ('search', 'Search'),
  ('recents', 'Recents drawer'),
];

/// Icon hint for a category glyph (the widget maps it to an icon).
enum XmbGlyph { home, recents, folder, settings }

/// One column of the cross: a category and the items under it.
class XmbCategory {
  const XmbCategory({
    required this.id,
    required this.label,
    required this.glyph,
    required this.items,
  });

  /// Stable id: `home`, `recents`, `library:<folder title>`, `settings`.
  final String id;
  final String label;
  final XmbGlyph glyph;
  final List<XmbItem> items;

  int indexOfId(String? id) =>
      id == null ? -1 : items.indexWhere((item) => item.id == id);
}

/// The XMB categories, left to right: Home pins (if any), Recents (if
/// any), one per Library folder ([sections], as the Library tab groups
/// them) and Settings (always). Empty categories are left out.
/// [homePins] (M86: games and collections in slot order) replaces [pins]
/// for the Home column when given.
List<XmbCategory> buildXmbCategories({
  required List<AppRecord> pins,
  required List<AppRecord> recents,
  required List<(String, List<AppRecord>)> sections,
  List<HomePin>? homePins,
}) {
  final home = homePins == null
      ? [for (final app in pins) XmbItem.game(app)]
      : [
          for (final pin in homePins)
            pin.app != null
                ? XmbItem.game(pin.app!)
                : XmbItem.collection(pin.id, pin.title),
        ];
  return [
    if (home.isNotEmpty)
      XmbCategory(id: 'home', label: 'Home', glyph: XmbGlyph.home, items: home),
    if (recents.isNotEmpty)
      XmbCategory(
        id: 'recents',
        label: 'Recents',
        glyph: XmbGlyph.recents,
        items: [for (final app in recents) XmbItem.game(app)],
      ),
    for (final (title, apps) in sections)
      if (apps.isNotEmpty)
        XmbCategory(
          id: 'library:$title',
          label: title,
          glyph: XmbGlyph.folder,
          items: [for (final app in apps) XmbItem.game(app)],
        ),
    XmbCategory(
      id: 'settings',
      label: 'Settings',
      glyph: XmbGlyph.settings,
      items: [
        for (final (name, label) in kXmbSettingsActions)
          XmbItem.action('$xmbActionPrefix$name', label),
      ],
    ),
  ];
}

/// Where XMB focus lands for game [id]: the first category holding it
/// (Home pins, then Recents, then its Library folder), or null.
({int category, int item})? xmbLocate(
  List<XmbCategory> categories,
  String? id,
) {
  if (id == null) {
    return null;
  }
  for (var c = 0; c < categories.length; c++) {
    final i = categories[c].indexOfId(id);
    if (i >= 0) {
      return (category: c, item: i);
    }
  }
  return null;
}

/// `home-layout-state` UIA Name:
/// `layout=<id> [category=<id> ]focus=<id> index=<n>/<total> game=<title>`.
/// [index] is 1-based (0 when nothing is focused).
String homeLayoutStatus({
  required String layout,
  String? category,
  required String? focusId,
  required int index,
  required int total,
  String? title,
}) {
  final parts = <String>[
    'layout=$layout',
    if (category != null) 'category=${category.replaceAll(' ', '_')}',
    'focus=${focusId ?? 'none'}',
    'index=$index/$total',
    'game=${title ?? ''}',
  ];
  return parts.join(' ');
}
