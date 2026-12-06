import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/game_detail_info.dart';
import 'package:homedeck/core/models/app_platform.dart';
import 'package:homedeck/core/models/app_record.dart';
import 'package:homedeck/core/models/game_source.dart';
import 'package:homedeck/core/models/launch_target.dart';
import 'package:homedeck/core/models/tile_kind.dart';
import 'package:homedeck/core/off_thread.dart';
import 'package:homedeck/ui/game_detail_page.dart';
import 'package:path/path.dart' as p;

AppRecord _app({
  required String id,
  required String target,
  TileKind kind = TileKind.native,
  Storefront? store,
  ConsoleSystem? console,
  String? romPath,
  LaunchTargetKind targetKind = LaunchTargetKind.windowsExecutable,
}) {
  return AppRecord(
    id: id,
    displayName: 'Game $id',
    position: 0,
    kind: kind,
    store: store,
    console: console,
    targets: {
      AppPlatform.windows: LaunchTarget(
        platform: AppPlatform.windows,
        kind: targetKind,
        value: target,
        romPath: romPath,
      ),
    },
  );
}

void main() {
  late Directory temp;
  late String steam;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('homedeck_detail_');
    steam = p.join(temp.path, 'Steam');
    final steamapps = p.join(steam, 'steamapps');
    Directory(steamapps).createSync(recursive: true);
    File(p.join(steamapps, 'appmanifest_620.acf')).writeAsStringSync(
      '"AppState"\n{\n\t"appid"\t\t"620"\n\t"name"\t\t"Portal 2"\n'
      '\t"StateFlags"\t\t"4"\n\t"installdir"\t\t"Portal 2"\n}\n',
    );
    final config = p.join(steam, 'userdata', '12345', 'config');
    Directory(config).createSync(recursive: true);
    File(p.join(config, 'localconfig.vdf')).writeAsStringSync('''
"UserLocalConfigStore"
{
  "Software"
  {
    "Valve"
    {
      "Steam"
      {
        "apps"
        {
          "620"
          {
            "LastPlayed"    "1767225600"
            "Playtime"      "200"
          }
          "400"
          {
            "Playtime"      "5"
          }
        }
      }
    }
  }
}
''');
  });

  tearDown(() {
    if (temp.existsSync()) {
      temp.deleteSync(recursive: true);
    }
  });

  test('readSteamDetailSync reads install dir, last played, play time', () {
    final info = readSteamDetailSync('620', roots: [steam]);
    expect(info.installPath, p.join(steam, 'steamapps', 'common', 'Portal 2'));
    expect(
      info.lastPlayed,
      DateTime.fromMillisecondsSinceEpoch(1767225600 * 1000, isUtc: true),
    );
    expect(info.playTime, const Duration(minutes: 200));
  });

  test('readSteamDetailSync leaves unknown facts null', () {
    final info = readSteamDetailSync('400', roots: [steam]);
    expect(info.installPath, isNull);
    expect(info.lastPlayed, isNull);
    expect(info.playTime, const Duration(minutes: 5));
    expect(readSteamDetailSync('999', roots: [steam]), GameDetailInfo.empty);
    expect(
      readSteamDetailSync('620', roots: [p.join(temp.path, 'missing')]),
      GameDetailInfo.empty,
    );
  });

  test('loader reads Steam games once and resolves others at once', () async {
    final loader = GameDetailInfoLoader(
      offThread: runInline,
      steamRoots: [steam],
    );
    addTearDown(loader.dispose);
    var notified = 0;
    loader.addListener(() => notified++);
    final portal = _app(
      id: 'portal',
      target: 'steam://rungameid/620',
      targetKind: LaunchTargetKind.windowsUri,
    );
    loader.request(portal);
    expect(loader.infoFor('portal'), isNull);
    await pumpEventQueue();
    expect(loader.infoFor('portal')!.playTime, const Duration(minutes: 200));
    expect(notified, 1);
    loader.request(portal);
    await pumpEventQueue();
    expect(notified, 1);

    final native = _app(id: 'native', target: r'C:\Games\native.exe');
    loader.request(native);
    expect(loader.infoFor('native'), GameDetailInfo.empty);
  });

  test('gameDetailStatus is the game-detail-state UIA Name', () {
    final steamGame = _app(
      id: 'a',
      target: 'steam://rungameid/620',
      targetKind: LaunchTargetKind.windowsUri,
    );
    expect(
      gameDetailStatus(steamGame, pinned: false),
      'game=Game a source=steam pinned=no',
    );
    final native = _app(id: 'b', target: r'C:\Games\b.exe');
    expect(
      gameDetailStatus(native, pinned: true),
      'game=Game b source=other pinned=yes',
    );
    final gog = _app(id: 'c', target: r'C:\x.exe', store: Storefront.gog);
    expect(gameSourceId(gog), 'gog');
    final rom = _app(
      id: 'd',
      target: r'C:\Emu\snes9x.exe',
      kind: TileKind.emulated,
      console: ConsoleSystem.snes,
      romPath: r'C:\Roms\mario.sfc',
    );
    expect(gameSourceId(rom), 'rom');
    expect(gameDetailPath(rom, null), r'C:\Roms\mario.sfc');
    expect(gameDetailPath(native, null), r'C:\Games\b.exe');
    expect(
      gameDetailPath(
        steamGame,
        const GameDetailInfo(installPath: r'D:\Steam\common\Portal 2'),
      ),
      r'D:\Steam\common\Portal 2',
    );
  });

  test('play time and last played format for the page', () {
    expect(formatPlayTime(const Duration(minutes: 200)), '3 h 20 min');
    expect(formatPlayTime(const Duration(hours: 2)), '2 h');
    expect(formatPlayTime(const Duration(minutes: 45)), '45 min');
    expect(formatPlayTime(const Duration(seconds: 20)), 'under a minute');
    final now = DateTime(2026, 12, 5, 18);
    expect(formatLastPlayed(DateTime(2026, 12, 5, 14, 5), now), 'Today, 14:05');
    expect(
      formatLastPlayed(DateTime(2026, 12, 4, 9, 30), now),
      'Yesterday, 09:30',
    );
    expect(formatLastPlayed(DateTime(2026, 3, 12), now), '12 Mar 2026');
  });
}
