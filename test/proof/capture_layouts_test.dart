import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/app.dart';
import 'package:homedeck/core/gamepad.dart';
import 'package:homedeck/ui/home_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../helpers/test_harness.dart';

/// M75 proof screenshots of the Carousel and XMB Home layouts
/// (`SAVE_PROOF=1 flutter test test/proof/capture_layouts_test.dart`).
void main() {
  testWidgets('capture Carousel and XMB Home at 1280x800', (tester) async {
    if (Platform.environment['SAVE_PROOF'] != '1') {
      return;
    }
    await _loadFonts();
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    HomeScreen.tickClock = false;
    HomeScreen.clock = () => DateTime(2026, 12, 7, 9, 41);
    addTearDown(() {
      HomeScreen.tickClock = true;
      HomeScreen.clock = DateTime.now;
    });
    final dir = Directory(p.join(Directory.current.path, 'docs', 'proof', 'ui'))
      ..createSync(recursive: true);
    final harness = await createHarnessForWidgets(tester, seedDemo: true);
    for (final layout in ['carousel', 'xmb']) {
      await tester.runAsync(
        () => harness.controller.updateAppearance(
          (s) => s.copyWith(layoutSelection: layout),
        ),
      );
      await tester.pumpWidget(
        RepaintBoundary(
          child: HomeDeckApp(
            controller: harness.controller,
            windowMode: harness.windowMode,
            gamepad: harness.gamepad,
            deviceStatus: harness.deviceStatus,
            music: harness.music,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      harness.gamepad.emit(GamepadButton.dpadRight);
      await tester.pump();
      harness.gamepad.emit(
        layout == 'xmb' ? GamepadButton.dpadDown : GamepadButton.dpadRight,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await _save(tester, p.join(dir.path, 'm75-$layout-home.png'));
      await tester.pumpWidget(const SizedBox());
    }
  });
}

Future<void> _loadFonts() async {
  final home = Platform.environment['HOME'] ?? '';
  for (final root in [
    '/opt/flutter/bin/cache/artifacts/material_fonts',
    '$home/flutter/bin/cache/artifacts/material_fonts',
  ]) {
    if (!Directory(root).existsSync()) {
      continue;
    }
    await _loadFamily('Roboto', [
      '$root/Roboto-Regular.ttf',
      '$root/Roboto-Medium.ttf',
      '$root/Roboto-Bold.ttf',
    ]);
    await _loadFamily('MaterialIcons', ['$root/MaterialIcons-Regular.otf']);
    return;
  }
}

Future<void> _loadFamily(String family, List<String> paths) async {
  final loader = FontLoader(family);
  for (final path in paths) {
    final bytes = File(path).readAsBytesSync();
    loader.addFont(Future.value(ByteData.view(bytes.buffer)));
  }
  await loader.load();
}

Future<void> _save(WidgetTester tester, String path) async {
  await tester.runAsync(() async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byType(RepaintBoundary).first,
    );
    final image = await boundary.toImage(pixelRatio: 1);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File(path).writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}
