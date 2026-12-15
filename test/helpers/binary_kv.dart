import 'dart:convert';
import 'dart:typed_data';

/// Test-only Valve binary KeyValues writer (the inverse of
/// `parseBinaryKeyValues`). Maps nest, [String] is type 1, [int] is int32
/// (type 2), [double] is float32 (type 3). Used to build small synthetic
/// Steam stats fixtures — never real user data.
Uint8List encodeBinaryKeyValues(Map<String, Object?> root) {
  final out = BytesBuilder();
  void cString(String value) {
    out.add(utf8.encode(value));
    out.addByte(0);
  }

  void map(Map<String, Object?> value) {
    for (final entry in value.entries) {
      final v = entry.value;
      if (v is Map<String, Object?>) {
        out.addByte(0x00);
        cString(entry.key);
        map(v);
        out.addByte(0x08);
      } else if (v is String) {
        out.addByte(0x01);
        cString(entry.key);
        cString(v);
      } else if (v is int) {
        out.addByte(0x02);
        cString(entry.key);
        final b = ByteData(4)..setInt32(0, v.toSigned(32), Endian.little);
        out.add(b.buffer.asUint8List());
      } else if (v is double) {
        out.addByte(0x03);
        cString(entry.key);
        final b = ByteData(4)..setFloat32(0, v, Endian.little);
        out.add(b.buffer.asUint8List());
      } else {
        throw ArgumentError('unsupported ${v.runtimeType}');
      }
    }
  }

  map(root);
  out.addByte(0x08);
  return out.toBytes();
}

/// Unix seconds for a fixed UTC date (fixtures stay deterministic).
int unixSeconds(int year, int month, int day, [int hour = 12]) =>
    DateTime.utc(year, month, day, hour).millisecondsSinceEpoch ~/ 1000;

/// Synthetic fixture games used by the parser tests, widget tests and the
/// CI smoke (`tool/windows_achievements_smoke.ps1`).
///
/// - 900001 "Achievement Alpha": five achievements, three unlocked (with
///   times and cached colour icons), one locked, one hidden + locked.
///   Schema uses int `type` 4 and per-language display maps.
/// - 900002 "Achievement Bravo": two achievements (string `type`
///   ACHIEVEMENTS, plain display strings), one unlocked; played last.
/// - 900003 "Achievement Charlie": no schema ("No achievement data").
abstract final class AchievementFixtures {
  static const alpha = '900001';
  static const bravo = '900002';
  static const charlie = '900003';
  static const account = '12345678';

  static Map<String, Object?> _bit(
    String api,
    int bit,
    String name,
    String desc, {
    bool hidden = false,
  }) => {
    'name': api,
    'bit': bit,
    'display': {
      'name': {'english': name, 'german': '$name (de)', 'token': '#$api'},
      'desc': {'english': desc, 'token': '#${api}_DESC'},
      'hidden': hidden ? 1 : 0,
      'icon': '${api.toLowerCase()}.jpg',
      'icon_gray': '${api.toLowerCase()}_gray.jpg',
    },
  };

  static Map<String, Object?> get alphaSchema => {
    alpha: {
      'gamename': 'Achievement Alpha',
      'version': 7,
      'stats': {
        '1': {
          'type': 4,
          'id': 1,
          'bits': {
            '0': _bit('ACH_FIRST', 0, 'First Steps', 'Finish the tutorial'),
            '1': _bit('ACH_SECOND', 1, 'Second Wind', 'Win a match'),
            '2': _bit('ACH_THIRD', 2, 'Third Time', 'Win three matches'),
            '3': _bit('ACH_LOCKED', 3, 'Collector', 'Collect every card'),
            '4': _bit(
              'ACH_SECRET',
              4,
              'The Secret',
              'Find the hidden room',
              hidden: true,
            ),
          },
        },
        // A plain int stat: not an achievement bitfield.
        '2': {'type': 1, 'id': 2, 'name': 'WINS'},
      },
    },
  };

  static Map<String, Object?> get alphaStats => {
    'cache': {
      'crc': 1234,
      'PendingChanges': 0,
      '1': {
        'data': 0x7, // bits 0..2
        'AchievementTimes': {
          '0': unixSeconds(2026, 3, 1),
          '1': unixSeconds(2026, 3, 5),
          '2': unixSeconds(2026, 4, 2),
        },
      },
      '2': {'data': 3},
    },
  };

  static Map<String, Object?> get bravoSchema => {
    bravo: {
      'gamename': 'Achievement Bravo',
      'stats': {
        '5': {
          'type': 'ACHIEVEMENTS',
          'id': '5',
          'bits': {
            '0': {
              'name': 'BRAVO_ONE',
              'bit': '0',
              'display': {
                'name': 'Bravo One',
                'desc': 'Start a run',
                'hidden': '0',
                'icon': 'bravo_one.jpg',
              },
            },
            '1': {
              'name': 'BRAVO_TWO',
              'bit': '1',
              'display': {
                'name': 'Bravo Two',
                'desc': 'Finish a run',
                'hidden': '0',
              },
            },
          },
        },
      },
    },
  };

  static Map<String, Object?> get bravoStats => {
    'cache': {
      '5': {
        'data': 0x1,
        'AchievementTimes': {'0': unixSeconds(2026, 5, 10)},
      },
    },
  };

  /// `userdata/<account>/config/localconfig.vdf`: Bravo played after Alpha.
  static String get localConfig =>
      '''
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
          "$alpha"
          {
            "LastPlayed"    "${unixSeconds(2026, 4, 2, 18)}"
            "Playtime"    "120"
          }
          "$bravo"
          {
            "LastPlayed"    "${unixSeconds(2026, 5, 10, 18)}"
          }
        }
      }
    }
  }
}
''';

  /// Unix seconds of the Steam client's (library cache) unlock time for
  /// ACH_THIRD; the stats file says 2026-04-02 for it (Ally @ 8e4d26f saw
  /// the two disagree by days; the client shows the library cache's).
  static int get thirdClientUnlock => unixSeconds(2026, 7, 30, 19) + 48 * 60;

  /// `userdata/<account>/config/librarycache/900001.json`, shaped like the
  /// Steam client's library cache (a list of `[key, {data}]` pairs).
  static String get alphaLibraryCache => jsonEncode([
    [
      'friends',
      {
        'data': {'played_ever': []},
        'version': 1,
      },
    ],
    [
      'achievements',
      {
        'version': 3,
        'data': {
          'vecHighlight': [
            {
              'strID': 'ACH_THIRD',
              'strName': 'Third Time',
              'bAchieved': true,
              'rtUnlocked': thirdClientUnlock,
              'strImage':
                  'https://cdn.example.invalid/apps/900001/ach_third.jpg',
            },
          ],
          'vecUnachieved': [
            {'strID': 'ACH_LOCKED', 'bAchieved': false, 'rtUnlocked': 0},
          ],
          'nTotal': 5,
          'nAchieved': 3,
        },
      },
    ],
  ]);

  /// Relative path → bytes for the fixture Steam root's stats cache.
  static Map<String, Uint8List> get files => {
    'appcache/stats/UserGameStatsSchema_$alpha.bin': encodeBinaryKeyValues(
      alphaSchema,
    ),
    'appcache/stats/UserGameStats_${account}_$alpha.bin': encodeBinaryKeyValues(
      alphaStats,
    ),
    'appcache/stats/UserGameStatsSchema_$bravo.bin': encodeBinaryKeyValues(
      bravoSchema,
    ),
    'appcache/stats/UserGameStats_${account}_$bravo.bin': encodeBinaryKeyValues(
      bravoStats,
    ),
    'userdata/$account/config/librarycache/$alpha.json': utf8.encode(
      alphaLibraryCache,
    ),
  };
}
