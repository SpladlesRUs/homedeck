import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/models/home_deck_state.dart';
import 'package:homedeck/core/start_page.dart';

void main() {
  test('normalizeStartPage keeps known pages and maps the rest to Home', () {
    expect(normalizeStartPage('home'), kStartPageHome);
    expect(normalizeStartPage('library'), kStartPageLibrary);
    expect(normalizeStartPage(null), kStartPageHome);
    expect(normalizeStartPage('Library'), kStartPageHome);
    expect(normalizeStartPage('achievements'), kStartPageHome);
    expect(normalizeStartPage(3), kStartPageHome);
  });

  test('nextStartPage cycles Home ↔ Library', () {
    expect(nextStartPage(kStartPageHome), kStartPageLibrary);
    expect(nextStartPage(kStartPageLibrary), kStartPageHome);
    expect(nextStartPage('bogus'), kStartPageLibrary);
  });

  test('labels and the UIA row name', () {
    expect(startPageLabel(kStartPageHome), 'Home');
    expect(startPageLabel(kStartPageLibrary), 'Library');
    expect(startPageRowName(kStartPageLibrary), 'Start on: Library');
  });

  test('HomeDeckState persists only a non-default start page', () {
    const state = HomeDeckState();
    expect(state.startPage, kStartPageHome);
    expect(state.toJson().containsKey('startPage'), isFalse);

    final library = state.copyWith(startPage: kStartPageLibrary);
    expect(library.toJson()['startPage'], 'library');
    expect(library, isNot(state));
    final reloaded = HomeDeckState.fromJson(library.toJson());
    expect(reloaded.startPage, kStartPageLibrary);
    expect(reloaded, library);

    expect(state.copyWith(startPage: 'nope').startPage, kStartPageHome);
    expect(
      HomeDeckState.fromJson({'startPage': 'friends'}).startPage,
      kStartPageHome,
    );
    expect(HomeDeckState.fromJson(const {}).startPage, kStartPageHome);
  });
}
