import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/manage_media.dart';
import 'package:homedeck/core/off_thread.dart';
import 'package:homedeck/core/steamgriddb.dart';
import 'package:homedeck/ui/game_media_panel.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/steamgriddb.dart' as mock;

// Portable offline regression. No real credential, request or launch occurs.
void main() {
  testWidgets('API key Save follows controller focus at 960x600 150%', (
    t,
  ) async {
    t.view.physicalSize = const Size(960, 600);
    t.view.devicePixelRatio = 1.5;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final credentials = mock.MemoryCredentials()..value = null;
    final client = mock.Client();
    final dir = Directory.systemTemp.createTempSync('review103-key-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final s = MediaSession(
      gameId: 'synthetic',
      title: 'Game 01',
      root: dir.path,
      folders: [dir.path],
      offThread: runInline,
      onChanged: () async {},
      onlineService: SteamGridDb(
        credentials: credentials,
        client: () => client,
      ),
    );
    addTearDown(s.dispose);
    s.openOnline();
    s.editKey();
    await t.pumpWidget(
      MaterialApp(
        home: AnimatedBuilder(
          animation: s,
          builder: (context, child) =>
              GameMediaPanel(session: s, art: null, onClose: () {}),
        ),
      ),
    );
    s.move(0, 1);
    s.move(0, 1);
    s.move(1, 0);
    s.move(1, 0);
    await t.pump();
    await t.pump();
    expect(s.keyFocus, 18);
    final save = find.byKey(const Key('media-key-key-Save'));
    final viewport = t.getRect(
      find.ancestor(of: save, matching: find.byType(Scrollable)).first,
    );
    final rect = t.getRect(save);
    expect(client.requests, isEmpty);
    expect(credentials.reads, 0);
    expect(t.takeException(), isNull);
    expect(rect.top, greaterThanOrEqualTo(viewport.top - .01));
    expect(rect.bottom, lessThanOrEqualTo(viewport.bottom + .01));
  });
}
