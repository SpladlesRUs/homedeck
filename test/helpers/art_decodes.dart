import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/art_file_image.dart';

/// Finish queued art reads after unmounting, before deleting their fixture.
/// Real file/codec completions need runAsync; sharing retries use fake timers.
Future<void> drainArtDecodes(WidgetTester tester) async {
  for (
    var attempt = 0;
    attempt < 400 && ArtFileImage.decodesInFlight > 0;
    attempt++
  ) {
    await tester.pump(const Duration(milliseconds: 25));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 1)),
    );
  }
  await tester.pump();
  expect(
    ArtFileImage.decodesInFlight,
    0,
    reason: 'art reads must finish before fixture cleanup',
  );
}
