import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/launch_return.dart';

const _home = ForegroundKind.homeDeck;
const _steam = ForegroundKind.neutral;
const _game = ForegroundKind.game;

void main() {
  test('classify: HomeDeck, Steam client / shell / unknown, game', () {
    expect(classifyForeground(self: true, exe: 'homedeck.exe'), _home);
    for (final exe in [
      'steam.exe',
      'steamwebhelper.exe',
      'SteamWebHelper.EXE',
      'gameoverlayui64.exe',
    ]) {
      expect(classifyForeground(self: false, exe: exe), _steam, reason: exe);
    }
    expect(classifyForeground(self: false, exe: ''), _steam);
    expect(
      classifyForeground(self: false, shell: true, exe: 'explorer.exe'),
      _steam,
    );
    expect(classifyForeground(self: false, exe: 'Kingdom.exe'), _game);
  });

  test('start-up flap does not count; the real return does, once', () {
    final t = LaunchReturnTracker()..arm();
    expect(t.sample(_home), isFalse); // the launch press
    expect(t.sample(_game, exe: 'Armello.exe'), isFalse);
    expect(t.sample(_home), isFalse); // flap
    expect(t.gameSeen, isFalse);
    for (var i = 0; i < 12; i++) {
      expect(t.sample(_game, exe: 'Armello.exe'), isFalse);
    }
    expect(t.gameSeen, isTrue);
    expect(t.gameExe, 'Armello.exe');
    expect(t.sample(_home), isFalse);
    expect(t.sample(_home), isFalse);
    expect(t.sample(_home), isTrue);
    t.disarm();
    expect(t.sample(_home), isFalse);
  });

  test('Ally FAIL @ 886456b: Steam helper in front, then HomeDeck 3+ '
      'samples, then the game, then HomeDeck: one return, after the game', () {
    final t = LaunchReturnTracker()..arm();
    for (var i = 0; i < 4; i++) {
      expect(t.sample(_steam, exe: 'steamwebhelper.exe'), isFalse);
    }
    expect(t.gameSeen, isFalse, reason: 'Steam is not the game');
    for (var i = 0; i < 5; i++) {
      expect(t.sample(_home), isFalse, reason: 'no false return');
    }
    // Steam helper again, interleaved with the game's first frames:
    // neutral samples neither add to nor reset the game count.
    expect(t.sample(_game, exe: 'Kingdom.exe'), isFalse);
    expect(t.sample(_steam, exe: 'steamwebhelper.exe'), isFalse);
    expect(t.gameSeen, isFalse);
    expect(t.sample(_game, exe: 'Kingdom.exe'), isFalse);
    expect(t.gameSeen, isTrue);
    expect(t.gameExe, 'Kingdom.exe');
    for (var i = 0; i < 10; i++) {
      expect(t.sample(_game, exe: 'Kingdom.exe'), isFalse);
    }
    var returns = 0;
    for (var i = 0; i < 6; i++) {
      if (t.sample(_home)) {
        returns++;
        t.disarm();
      }
    }
    expect(returns, 1);
  });

  test('Steam helper only, then HomeDeck: no game_front, no return; a '
      'tracked exit still confirms', () {
    final t = LaunchReturnTracker()..arm();
    for (var i = 0; i < 6; i++) {
      t.sample(_steam, exe: 'steamwebhelper.exe');
    }
    for (var i = 0; i < 10; i++) {
      expect(t.sample(_home), isFalse);
    }
    expect(t.gameSeen, isFalse);
    expect(t.armed, isTrue, reason: 'still waiting; fallbacks apply');
    expect(t.exited(), isTrue);
  });

  test('HomeDeck sample resets the game count; a game window after a '
      'return-in-progress restarts the front count', () {
    final t = LaunchReturnTracker()..arm();
    t
      ..sample(_game)
      ..sample(_home)
      ..sample(_game);
    expect(t.gameSeen, isFalse);
    t.sample(_game);
    expect(t.gameSeen, isTrue);
    expect(t.sample(_home), isFalse);
    expect(t.sample(_home), isFalse);
    expect(t.sample(_steam), isFalse); // Steam overlay / helper pops up
    expect(t.sample(_home), isFalse);
    expect(t.sample(_home), isFalse);
    expect(t.sample(_home), isTrue);
  });

  test('unarmed never confirms; exit confirms only while armed', () {
    final t = LaunchReturnTracker();
    expect(t.sample(_game), isFalse);
    expect(t.sample(_home), isFalse);
    expect(t.exited(), isFalse);
    t.arm();
    expect(t.exited(), isTrue);
  });
}
