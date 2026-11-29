import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/library_groups.dart';
import 'package:homedeck/core/models/app_record.dart';
import 'package:homedeck/core/models/game_source.dart';
import 'package:homedeck/core/models/tile_kind.dart';

void main() {
  test('applyFolderOrder skips empty tracked titles when hide-empty on', () {
    final sections = [
      const LibrarySection(
        title: 'SNES',
        apps: [
          AppRecord(
            id: '1',
            displayName: 'Music Box',
            position: 0,
            kind: TileKind.emulated,
            console: ConsoleSystem.snes,
          ),
        ],
      ),
    ];
    final ordered = applyFolderOrder(sections, const ['SNES', 'Saturn']);
    expect(ordered.map((s) => s.title), ['SNES']);
  });

  test('applyFolderOrder includes empty tracked titles when hide-empty off', () {
    final sections = [
      const LibrarySection(
        title: 'SNES',
        apps: [
          AppRecord(
            id: '1',
            displayName: 'Music Box',
            position: 0,
            kind: TileKind.emulated,
            console: ConsoleSystem.snes,
          ),
        ],
      ),
    ];
    final ordered = applyFolderOrder(
      sections,
      const ['SNES', 'Saturn', 'Bogus'],
      includeEmptyFromOrder: true,
    );
    expect(ordered.map((s) => s.title), ['SNES', 'Saturn']);
    expect(ordered[1].apps, isEmpty);
  });

  test('isKnownGroupTitle accepts console/store labels only', () {
    expect(isKnownGroupTitle('Saturn'), isTrue);
    expect(isKnownGroupTitle('Native'), isTrue);
    expect(isKnownGroupTitle('Steam'), isTrue);
    expect(isKnownGroupTitle('Bogus Console'), isFalse);
  });
}
