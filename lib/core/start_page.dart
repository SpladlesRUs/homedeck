/// Settings "Start on" (iiSU "Default launch page"): which dock tab
/// HomeDeck opens on when the process starts (a normal launch or the
/// sign-in Run key). Resume, Settings changes and first-run setup never
/// switch tabs.
library;

/// Open on Home (the default; library.json omits the key).
const String kStartPageHome = 'home';

/// Open on the Library root, focus on the first folder.
const String kStartPageLibrary = 'library';

/// Every start page, in the order the Settings row cycles through them.
const List<String> kStartPages = [kStartPageHome, kStartPageLibrary];

/// [raw] as a known start page; anything else (missing key, a typo, a
/// value from a newer build) is Home.
String normalizeStartPage(Object? raw) =>
    raw is String && kStartPages.contains(raw) ? raw : kStartPageHome;

/// The page after [page] in [kStartPages], wrapping.
String nextStartPage(String page) {
  final index = kStartPages.indexOf(normalizeStartPage(page));
  return kStartPages[(index + 1) % kStartPages.length];
}

/// User-facing name of [page] ("Home" / "Library").
String startPageLabel(String page) =>
    normalizeStartPage(page) == kStartPageLibrary ? 'Library' : 'Home';

/// UIA Name of the `settings-start-page` peer, e.g. `Start on: Library`.
String startPageRowName(String page) => 'Start on: ${startPageLabel(page)}';
