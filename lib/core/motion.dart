/// M95 Settings "Motion" (iiSU Settings → Appearance → Motion: page
/// transition, animate heroes, asset settle delay). Before M95 HomeDeck
/// used fixed values: pages cut instantly, hero art crossfaded, and hero art
/// waited 120 ms (Home backdrop) / 350 ms (folder portrait) after focus
/// rested.
///
/// Every default keeps that pre-M95 behaviour, so nothing moves until the
/// user picks a value: Page transition Off, Animate heroes On, Art settle
/// Standard.
library;

/// Page transition: pages cut instantly (the default; the key is omitted).
const String kPageTransitionOff = 'off';

/// Page transition: the new page slides in from the side it came from.
const String kPageTransitionSlide = 'slide';

/// Page transition: the new page pops in (scales up from 92 % and fades
/// in, iiSU's "Pop").
const String kPageTransitionPop = 'pop';

/// Every page transition, in the order the Settings row cycles them.
const List<String> kPageTransitions = [
  kPageTransitionOff,
  kPageTransitionSlide,
  kPageTransitionPop,
];

/// How long a Slide / Pop page transition plays.
const Duration kPageTransitionDuration = Duration(milliseconds: 220);

/// [raw] as a known page transition; anything else (missing key, a typo, a
/// newer build's value) is Off.
String normalizePageTransition(Object? raw) =>
    raw is String && kPageTransitions.contains(raw) ? raw : kPageTransitionOff;

/// The transition after [value] in [kPageTransitions], wrapping.
String nextPageTransition(String value) {
  final index = kPageTransitions.indexOf(normalizePageTransition(value));
  return kPageTransitions[(index + 1) % kPageTransitions.length];
}

/// User-facing name: "Off", "Slide" or "Pop".
String pageTransitionLabel(String value) =>
    switch (normalizePageTransition(value)) {
      kPageTransitionSlide => 'Slide',
      kPageTransitionPop => 'Pop',
      _ => 'Off',
    };

/// Art settle: the pre-M95 delays (the default; the key is omitted).
const String kArtSettleStandard = 'standard';

/// Art settle: hero art waits longer, so a quick sweep swaps it less.
const String kArtSettleCalm = 'calm';

/// Art settle: hero art waits about a second.
const String kArtSettleSlow = 'slow';

/// Every art settle value, in the order the Settings row cycles them.
const List<String> kArtSettles = [
  kArtSettleStandard,
  kArtSettleCalm,
  kArtSettleSlow,
];

/// [raw] as a known art settle value; anything else is Standard.
String normalizeArtSettle(Object? raw) =>
    raw is String && kArtSettles.contains(raw) ? raw : kArtSettleStandard;

/// The value after [value] in [kArtSettles], wrapping.
String nextArtSettle(String value) {
  final index = kArtSettles.indexOf(normalizeArtSettle(value));
  return kArtSettles[(index + 1) % kArtSettles.length];
}

/// User-facing name: "Standard", "Calm" or "Slow".
String artSettleLabel(String value) => switch (normalizeArtSettle(value)) {
  kArtSettleCalm => 'Calm',
  kArtSettleSlow => 'Slow',
  _ => 'Standard',
};

/// How long focus must rest on a game before the Home / Library backdrop
/// follows it (M84's `artSettleDelay` is the Standard value).
Duration backdropSettleFor(String value) => switch (normalizeArtSettle(value)) {
  kArtSettleCalm => const Duration(milliseconds: 400),
  kArtSettleSlow => const Duration(milliseconds: 900),
  _ => const Duration(milliseconds: 120),
};

/// How long focus must rest on a game inside a console folder before the
/// hero portrait follows it (the pre-M95 `FolderHero.settle`, 350 ms, is
/// the Standard value).
Duration folderHeroSettleFor(String value) =>
    switch (normalizeArtSettle(value)) {
      kArtSettleCalm => const Duration(milliseconds: 600),
      kArtSettleSlow => const Duration(milliseconds: 1000),
      _ => const Duration(milliseconds: 350),
    };

// The three descriptions never depend on the value, so a row keeps its
// height when its value changes (the value sits in a fixed-width slot):
// the focused row cannot grow out of the Settings viewport.

/// Settings "Art settle" description (the same for every value; the
/// seconds are [folderHeroSettleFor] each value).
const String kArtSettleHint =
    'How long hero art waits after focus rests in a folder: Standard '
    '0.35 s, Calm 0.6 s, Slow 1 s. Longer swaps art less in a fast sweep';

/// Settings "Page transition" description (the same for every value).
const String kPageTransitionHint =
    'Animates Home and Library page turns. Slide comes in from the side '
    'you paged toward; Pop scales in';

/// Settings "Animate heroes" description (the same for both values).
const String kAnimateHeroesHint =
    'Crossfade hero and backdrop art when focus moves to another game';

/// UIA Name of the `settings-page-transition` peer, e.g.
/// `Page transition: Pop`.
String pageTransitionRowName(String value) =>
    'Page transition: ${pageTransitionLabel(value)}';

/// UIA Name of the `settings-animate-heroes` peer, e.g.
/// `Animate heroes: On`.
String animateHeroesRowName(bool on) => 'Animate heroes: ${on ? 'On' : 'Off'}';

/// UIA Name of the `settings-art-settle` peer, e.g. `Art settle: Calm`.
String artSettleRowName(String value) => 'Art settle: ${artSettleLabel(value)}';

/// `motion-state` Name: the three values and the last page transition
/// played (`none`, or e.g. `home page=2/3 style=pop`), with a count of the
/// transitions played since start.
String motionStatus({
  required String pageTransition,
  required bool animateHeroes,
  required String artSettle,
  String last = 'none',
  int played = 0,
}) =>
    'transition=${normalizePageTransition(pageTransition)} '
    'heroes=${animateHeroes ? 'on' : 'off'} '
    'settle=${normalizeArtSettle(artSettle)} '
    'played=$played last=$last';
