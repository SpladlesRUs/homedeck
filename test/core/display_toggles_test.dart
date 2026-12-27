import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/display_toggles.dart';
import 'package:homedeck/core/models/home_deck_state.dart';

void main() {
  test('both shown by default, and nothing is written for them', () {
    const state = HomeDeckState();
    expect(state.showButtonHints, isTrue);
    expect(state.showSystemStatus, isTrue);
    final json = state.toJson();
    expect(json.containsKey('showButtonHints'), isFalse);
    expect(json.containsKey('showSystemStatus'), isFalse);
  });

  test('only a hidden value is saved, and it reads back', () {
    final hidden = const HomeDeckState().copyWith(
      showButtonHints: false,
      showSystemStatus: false,
    );
    final json = hidden.toJson();
    expect(json['showButtonHints'], isFalse);
    expect(json['showSystemStatus'], isFalse);
    final back = HomeDeckState.fromJson(json);
    expect(back.showButtonHints, isFalse);
    expect(back.showSystemStatus, isFalse);
    expect(back, hidden);
    expect(back.hashCode, hidden.hashCode);
    expect(hidden == const HomeDeckState(), isFalse);
    final one = HomeDeckState.fromJson(
      const HomeDeckState().copyWith(showSystemStatus: false).toJson(),
    );
    expect(one.showButtonHints, isTrue);
    expect(one.showSystemStatus, isFalse);
  });

  test('a missing or non-bool value loads as shown', () {
    final base = const HomeDeckState().toJson();
    for (final value in [null, 'false', 0, true]) {
      final state = HomeDeckState.fromJson({
        ...base,
        'showButtonHints': value,
        'showSystemStatus': value,
      });
      expect(state.showButtonHints, isTrue, reason: '$value');
      expect(state.showSystemStatus, isTrue, reason: '$value');
    }
  });

  test('peer names and display-state', () {
    expect(buttonHintsRowName(true), 'Button hints: On');
    expect(buttonHintsRowName(false), 'Button hints: Off');
    expect(systemStatusRowName(true), 'System status: On');
    expect(systemStatusRowName(false), 'System status: Off');
    expect(
      displayStatus(buttonHints: true, systemStatus: true),
      'hints=on status=on',
    );
    expect(
      displayStatus(buttonHints: false, systemStatus: true),
      'hints=off status=on',
    );
    expect(
      displayStatus(buttonHints: true, systemStatus: false),
      'hints=on status=off',
    );
  });
}
