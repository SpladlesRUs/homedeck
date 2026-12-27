import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/models/home_deck_state.dart';
import 'package:homedeck/core/motion.dart';

void main() {
  test('page transition: Off by default, cycles Off -> Slide -> Pop', () {
    expect(normalizePageTransition(null), kPageTransitionOff);
    expect(normalizePageTransition('zoom'), kPageTransitionOff);
    expect(normalizePageTransition(3), kPageTransitionOff);
    expect(normalizePageTransition('pop'), kPageTransitionPop);
    expect(nextPageTransition(kPageTransitionOff), kPageTransitionSlide);
    expect(nextPageTransition(kPageTransitionSlide), kPageTransitionPop);
    expect(nextPageTransition(kPageTransitionPop), kPageTransitionOff);
    expect(nextPageTransition('junk'), kPageTransitionSlide);
    expect(kPageTransitions.map(pageTransitionLabel), ['Off', 'Slide', 'Pop']);
    expect(pageTransitionRowName('pop'), 'Page transition: Pop');
  });

  test('art settle: Standard keeps the pre-M95 delays; Calm / Slow wait '
      'longer', () {
    expect(normalizeArtSettle(null), kArtSettleStandard);
    expect(normalizeArtSettle('fast'), kArtSettleStandard);
    expect(nextArtSettle(kArtSettleStandard), kArtSettleCalm);
    expect(nextArtSettle(kArtSettleCalm), kArtSettleSlow);
    expect(nextArtSettle(kArtSettleSlow), kArtSettleStandard);
    expect(kArtSettles.map(artSettleLabel), ['Standard', 'Calm', 'Slow']);
    // M84 artSettleDelay and the pre-M95 FolderHero.settle.
    expect(
      backdropSettleFor(kArtSettleStandard),
      const Duration(milliseconds: 120),
    );
    expect(
      folderHeroSettleFor(kArtSettleStandard),
      const Duration(milliseconds: 350),
    );
    var previousBackdrop = Duration.zero;
    var previousFolder = Duration.zero;
    for (final value in kArtSettles) {
      expect(backdropSettleFor(value), greaterThan(previousBackdrop));
      expect(folderHeroSettleFor(value), greaterThan(previousFolder));
      previousBackdrop = backdropSettleFor(value);
      previousFolder = folderHeroSettleFor(value);
    }
    // The (value-independent) description names every value's delay.
    expect(kArtSettleHint, contains('Standard 0.35 s'));
    expect(kArtSettleHint, contains('Calm 0.6 s'));
    expect(kArtSettleHint, contains('Slow 1 s'));
    expect(folderHeroSettleFor(kArtSettleCalm).inMilliseconds, 600);
    expect(folderHeroSettleFor(kArtSettleSlow).inMilliseconds, 1000);
    expect(artSettleRowName('calm'), 'Art settle: Calm');
  });

  test('animate heroes names and the motion-state line', () {
    expect(animateHeroesRowName(true), 'Animate heroes: On');
    expect(animateHeroesRowName(false), 'Animate heroes: Off');
    expect(kAnimateHeroesHint, contains('Crossfade'));
    expect(kPageTransitionHint, contains('Slide'));
    expect(
      motionStatus(
        pageTransition: 'off',
        animateHeroes: true,
        artSettle: 'standard',
      ),
      'transition=off heroes=on settle=standard played=0 last=none',
    );
    expect(
      motionStatus(
        pageTransition: 'pop',
        animateHeroes: false,
        artSettle: 'slow',
        played: 2,
        last: 'home page=2/3 style=pop',
      ),
      'transition=pop heroes=off settle=slow played=2 '
      'last=home page=2/3 style=pop',
    );
  });

  test('HomeDeckState: defaults are not written; values round-trip; unknown '
      'values fall back', () {
    const plain = HomeDeckState();
    expect(plain.pageTransition, kPageTransitionOff);
    expect(plain.animateHeroes, isTrue);
    expect(plain.artSettle, kArtSettleStandard);
    final json = plain.toJson();
    expect(json.containsKey('pageTransition'), isFalse);
    expect(json.containsKey('animateHeroes'), isFalse);
    expect(json.containsKey('artSettle'), isFalse);

    final moved = plain.copyWith(
      pageTransition: kPageTransitionPop,
      animateHeroes: false,
      artSettle: kArtSettleSlow,
    );
    expect(moved, isNot(plain));
    expect(moved.hashCode, isNot(plain.hashCode));
    final written = moved.toJson();
    expect(written['pageTransition'], 'pop');
    expect(written['animateHeroes'], false);
    expect(written['artSettle'], 'slow');
    final back = HomeDeckState.fromJson(written);
    expect(back.pageTransition, kPageTransitionPop);
    expect(back.animateHeroes, isFalse);
    expect(back.artSettle, kArtSettleSlow);
    expect(back, moved);

    final odd = HomeDeckState.fromJson({
      'pageTransition': 'spin',
      'animateHeroes': 'no',
      'artSettle': 7,
    });
    expect(odd.pageTransition, kPageTransitionOff);
    expect(odd.animateHeroes, isTrue);
    expect(odd.artSettle, kArtSettleStandard);
    expect(
      plain.copyWith(pageTransition: 'bogus').pageTransition,
      kPageTransitionOff,
    );
  });
}
