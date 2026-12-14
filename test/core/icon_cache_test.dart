import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/app_paths.dart';
import 'package:homedeck/core/icon_cache.dart';
import 'package:homedeck/core/placeholder_png.dart';

void main() {
  test('absoluteFile touches the disk only until a tile PNG is seen', () async {
    final dir = Directory.systemTemp.createTempSync('homedeck_icons_');
    addTearDown(() {
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });
    final icons = IconCache(AppPaths(dir));
    await icons.ensureReady();

    // A miss is not remembered: a PNG written later is found.
    expect(icons.absoluteFile('icons/late.png'), isNull);
    icons.fileInIconsDir('late.png').writeAsBytesSync(placeholderPng);
    expect(icons.absoluteFile('icons/late.png'), isNotNull);

    // Once seen, builds no longer stat it (the file is gone, the answer
    // stands: HomeDeck never deletes tile PNGs).
    icons.fileInIconsDir('late.png').deleteSync();
    expect(
      icons.absoluteFile('icons/late.png')?.path,
      icons.fileInIconsDir('late.png').path,
    );

    expect(icons.absoluteFile(null), isNull);
    expect(icons.absoluteFile('icons/..'), isNull);
  });
}
