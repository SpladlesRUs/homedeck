import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/models/home_deck_state.dart';
void main(){
 test('PowerShell isolated fixture parses production schema with no launch targets',(){
  final raw=jsonDecode(File(Platform.environment['HOMEDECK_FOCUS_FIXTURE_JSON']!).readAsStringSync()) as Map<String,dynamic>;
  final state=HomeDeckState.fromJson(raw['fixture'] as Map<String,dynamic>);
  expect(state.apps.length,3);expect(state.apps.every((a)=>a.targets.isEmpty),isTrue);
  expect(state.home.slots,['focus-fixture-alpha','focus-fixture-bravo','focus-fixture-charlie']);
  expect(state.layoutSelection,'standard');expect(state.showJumpBack,isTrue);
  expect(state.window.startAtSignIn,isFalse);expect(state.window.fullscreenOnLaunch,isFalse);expect(state.window.restoreOnExit,isFalse);
  expect(state.audio.musicEnabled,isFalse);expect(state.audio.uiClicksEnabled,isFalse);
  expect(raw['recents_seeded'],isTrue);
 });
}
