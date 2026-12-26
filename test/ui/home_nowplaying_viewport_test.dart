import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/gamepad.dart';
import 'package:homedeck/core/menu_playlist.dart';
import 'package:homedeck/platform/windows_native_bridge.dart';
import 'package:homedeck/ui/app_tile.dart';
import 'package:homedeck/ui/home_screen.dart';
import 'package:homedeck/ui/menu_chrome.dart';
import 'package:homedeck/ui/now_playing_tile.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_harness.dart';

/// `_handleConfirm` debounces on the wall clock (220ms).
Future<void> _settleConfirm(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 260)),
  );
  await tester.pump();
}

const _tile = Key('now-playing-tile');
const _required = [
  'now-playing-label',
  'now-playing-toggle',
  'now-playing-next',
];
const _parts = [
  'now-playing-label',
  'now-playing-title',
  'now-playing-subtitle',
  'now-playing-index',
  'now-playing-toggle',
  'now-playing-next',
];

// Physical client sizes and Windows scale; 960x600 at 150% is logical
// 640x400, the reported overflow.
const _sizes = [
  (Size(960, 600), 1.5),
  (Size(1280, 800), 1.5),
  (Size(1280, 800), 1.0),
];

// Playlist index (skips from the harness start index 0): 9 is the shortest
// title, 3 the longest.
const _titles = {'short': 9, 'long': 3};

/// The tile's own Focus (its control buttons carry nested ones).
bool _tileFocused(WidgetTester tester) {
  final focus = tester.widget<Focus>(
    find.descendant(of: find.byKey(_tile), matching: find.byType(Focus)).first,
  );
  return focus.focusNode?.hasFocus ?? false;
}

void main() {
  test('title fixtures are the shortest and longest playlist titles', () {
    final byLength = [...MenuPlaylist.titles]
      ..sort((a, b) => a.length.compareTo(b.length));
    expect(MenuPlaylist.titleAt(_titles['short']!), byLength.first);
    expect(MenuPlaylist.titleAt(_titles['long']!), byLength.last);
  });

  test('NowPlayingFit never lays out more than its box', () {
    for (final scale in [0.72, 1.0, 1.4]) {
      for (var w = 0.0; w <= 420; w += 7) {
        for (var h = 0.0; h <= 560; h += 7) {
          final label = 15 * scale;
          final title = 32 * scale;
          final fit = NowPlayingFit.of(
            size: Size(w, h),
            scale: scale,
            labelLine: label,
            titleLine: title,
            subtitleLine: 16 * scale,
            indexLine: 15 * scale,
          );
          final header = 22 * scale;
          final used =
              header +
              (fit.titleLines > 0 ? fit.titleGap + fit.titleLines * title : 0) +
              (fit.subtitle ? 8 * scale + 16 * scale : 0) +
              (fit.index ? 4 * scale + 15 * scale : 0) +
              fit.control;
          final reason = 'scale=$scale ${w}x$h';
          if (h >= header) {
            expect(used, lessThanOrEqualTo(h + 0.01), reason: reason);
          }
          if (fit.control > 0) {
            expect(
              2 * fit.control + 8 * scale,
              lessThanOrEqualTo(w + 0.01),
              reason: reason,
            );
          }
          expect(fit.index, fit.index && fit.subtitle, reason: reason);
          expect(fit.titleLines, inInclusiveRange(0, 3), reason: reason);
          final natural = 36 * scale + 16;
          if (h >= header + natural + 12 * scale + 3 * title + 43 * scale &&
              w >= 2 * natural + 8 * scale) {
            // Room for everything: the original layout.
            expect(fit.titleLines, 3, reason: reason);
            expect(fit.titleGap, closeTo(12 * scale, 0.001), reason: reason);
            expect(fit.subtitle && fit.index, isTrue, reason: reason);
            expect(fit.control, natural, reason: reason);
            expect(fit.controlIcon, 36 * scale, reason: reason);
          }
        }
      }
    }
  });

  for (final (size, ratio) in _sizes) {
    for (final MapEntry(key: titleName, value: skips) in _titles.entries) {
      for (final running in [false, true]) {
        final name =
            'Home Now playing ${size.width.toInt()}x${size.height.toInt()} '
            '@${(ratio * 100).toInt()}% title=$titleName running=$running';
        testWidgets(name, (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = ratio;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          final h = await createHarnessForWidgets(tester);
          await addSampleAppsForWidgets(tester, h, count: 3);
          await pumpHomeDeck(tester, h);
          await tester.pump();
          // Overflow stripes are reported as framework exceptions.
          expect(tester.takeException(), isNull);

          if (running) {
            // An intentional launch through the fake adapter: Jump back in
            // appears above the grid and menu music ducks.
            await tester.tap(find.byKey(const ValueKey('tile-app-1')));
            await tester.pump();
            await tester.pump();
            await _settleConfirm(tester);
            await tester.runAsync(() => h.controller.recents.idle);
            await tester.pump();
            await tester.pump();
            expect(h.adapter.launchCount, 1);
            expect(HomeScreen.jumpBackPeerStatus, startsWith('count=1 '));
          }
          for (var i = 0; i < skips; i++) {
            await tester.runAsync(h.music.skipNext);
          }
          await tester.pump();
          expect(h.music.currentIndex, skips);
          final title = h.music.currentTitle;
          expect(tester.takeException(), isNull);

          Future<void> press(GamepadButton button) async {
            h.gamepad.emit(button);
            await tester.pump();
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 150));
            await tester.pump();
          }

          // Keyboard/controller route only (a tap could confirm a launch):
          // Left along the top row reaches the featured tile.
          final launchesBefore = h.adapter.launchCount;
          for (var i = 0; i < 6 && !_tileFocused(tester); i++) {
            await press(GamepadButton.dpadLeft);
          }

          void visible(String step) {
            final reason = '$name / $step';
            expect(tester.takeException(), isNull, reason: reason);
            expect(
              HomeScreen.homeLayoutPeerStatus,
              contains('focus=now-playing '),
              reason: reason,
            );
            expect(_tileFocused(tester), isTrue, reason: reason);
            final face = tester.widget<TileFace>(
              find.descendant(
                of: find.byKey(_tile),
                matching: find.byType(TileFace),
              ),
            );
            expect(face.focused, isTrue, reason: reason);
            // Painted bounds include the 1.08 focused scale.
            final painted = tester.getRect(
              find
                  .descendant(
                    of: find.byKey(_tile),
                    matching: find.byType(Stack),
                  )
                  .first,
            );
            final view = Offset.zero & (size / ratio);
            expect(view.contains(painted.topLeft), isTrue, reason: reason);
            expect(
              painted.right,
              lessThanOrEqualTo(view.right + 0.01),
              reason: reason,
            );
            expect(
              painted.bottom,
              lessThanOrEqualTo(view.bottom + 0.01),
              reason: reason,
            );
            for (final part in _required) {
              expect(
                find.byKey(Key(part)),
                findsOneWidget,
                reason: '$reason $part',
              );
            }
            for (final part in _parts) {
              if (find.byKey(Key(part)).evaluate().isEmpty) {
                continue;
              }
              final rect = tester.getRect(find.byKey(Key(part)));
              expect(
                rect.left,
                greaterThanOrEqualTo(painted.left - 0.01),
                reason: '$reason $part',
              );
              expect(
                rect.top,
                greaterThanOrEqualTo(painted.top - 0.01),
                reason: '$reason $part',
              );
              expect(
                rect.right,
                lessThanOrEqualTo(painted.right + 0.01),
                reason: '$reason $part',
              );
              expect(
                rect.bottom,
                lessThanOrEqualTo(painted.bottom + 0.01),
                reason: '$reason $part',
              );
            }
            // The label ellipsizes only when its text is wider than the
            // space the header row can give it.
            final label = tester.renderObject<RenderParagraph>(
              find.descendant(
                of: find.byKey(const Key('now-playing-label')),
                matching: find.byType(RichText),
              ),
            );
            expect(
              label.didExceedMaxLines,
              label.getMaxIntrinsicWidth(double.infinity) >
                  label.constraints.maxWidth + 0.01,
              reason: reason,
            );
            final titleText = find.byKey(const Key('now-playing-title'));
            if (titleText.evaluate().isNotEmpty) {
              final text = tester.widget<Text>(titleText);
              expect(text.data, title, reason: reason);
              expect(text.overflow, TextOverflow.ellipsis, reason: reason);
            }
            // The full title stays in the tile's accessible name.
            final labels = tester
                .widgetList<Semantics>(
                  find.descendant(
                    of: find.byKey(_tile),
                    matching: find.byType(Semantics),
                  ),
                )
                .where((w) => w.properties.button ?? false)
                .map((w) => w.properties.label)
                .toList();
            expect(labels, contains('Now playing $title'), reason: reason);
          }

          visible('initial');
          final fits = size == const Size(1280, 800);
          if (fits) {
            // Content already fits: the unchanged layout, every row shown,
            // a three-line title budget and full-size controls.
            for (final part in _parts) {
              expect(find.byKey(Key(part)), findsOneWidget, reason: part);
            }
            final label = tester.renderObject<RenderParagraph>(
              find.descendant(
                of: find.byKey(const Key('now-playing-label')),
                matching: find.byType(RichText),
              ),
            );
            expect(label.didExceedMaxLines, isFalse);
            final titleText = find.byKey(const Key('now-playing-title'));
            expect(tester.widget<Text>(titleText).maxLines, 3);
            final paragraph = tester.renderObject<RenderParagraph>(
              find.descendant(of: titleText, matching: find.byType(RichText)),
            );
            if (titleName == 'short') {
              // Ellipsis only when the text overflows its three lines.
              expect(paragraph.didExceedMaxLines, isFalse);
            }
            final scale = (size.shortestSide / ratio / 800).clamp(0.72, 2.2);
            expect(
              tester.getSize(find.byKey(const Key('now-playing-toggle'))),
              Size.square(36 * scale + 16),
            );
          }

          // Resize while focused: focus stays on a fully visible tile.
          for (final (other, otherRatio) in [..._sizes, (size, ratio)]) {
            tester.view.physicalSize = other;
            tester.view.devicePixelRatio = otherRatio;
            await tester.pump();
            await tester.pump();
            final saved = (size, ratio);
            final current = (other, otherRatio);
            if (current != saved) {
              expect(tester.takeException(), isNull, reason: '$name -> $other');
              expect(_tileFocused(tester), isTrue);
            }
          }
          visible('after resize');

          // Leave and return through the controller.
          await press(GamepadButton.dpadRight);
          expect(_tileFocused(tester), isFalse);
          await press(GamepadButton.dpadLeft);
          visible('after return');

          // A on Now playing toggles music, never a launch.
          await press(GamepadButton.a);
          await _settleConfirm(tester);
          visible('after A');
          expect(h.adapter.launchCount, launchesBefore);
          expect(h.adapter.launchCount, running ? 1 : 0);
        });
      }
    }
  }

  // 960x600 at 150% after one launch: the dock idle-hides 2.5s after the
  // last activity, which gives the grid back the dock's height. The tile is
  // only constrained while the dock is up (after a launch, or for
  // dockIdleHideDelay after a reveal).
  testWidgets(
    'Home Now playing 960x600 @150% running: dock-hidden and dock-reveal',
    (tester) async {
      const size = Size(960, 600);
      const ratio = 1.5;
      final semantics = tester.ensureSemantics();
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = ratio;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final h = await createHarnessForWidgets(tester);
      await addSampleAppsForWidgets(tester, h, count: 3);
      await pumpHomeDeck(tester, h);
      await tester.pump();

      await tester.tap(find.byKey(const ValueKey('tile-app-1')));
      await tester.pump();
      await tester.pump();
      await _settleConfirm(tester);
      await tester.runAsync(() => h.controller.recents.idle);
      await tester.pump();
      await tester.pump();
      expect(h.adapter.launchCount, 1);
      expect(HomeScreen.jumpBackPeerStatus, startsWith('count=1 '));

      Future<void> press(GamepadButton button) async {
        h.gamepad.emit(button);
        await tester.pump();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 150));
        await tester.pump();
      }

      for (var i = 0; i < 6 && !_tileFocused(tester); i++) {
        await press(GamepadButton.dpadLeft);
      }
      expect(_tileFocused(tester), isTrue);

      const scale = 0.72; // logical 640x400 is under the scale floor.
      const fullControl = 36 * scale + 16;
      Rect painted() => tester.getRect(
        find
            .descendant(of: find.byKey(_tile), matching: find.byType(Stack))
            .first,
      );

      void check(String step, {required bool constrained}) {
        final reason = 'dock $step';
        expect(tester.takeException(), isNull, reason: reason);
        expect(_tileFocused(tester), isTrue, reason: reason);
        expect(
          HomeScreen.homeLayoutPeerStatus,
          contains('focus=now-playing '),
          reason: reason,
        );
        final tile = painted();
        final view = Offset.zero & (size / ratio);
        expect(view.contains(tile.topLeft), isTrue, reason: reason);
        expect(tile.bottom, lessThanOrEqualTo(view.bottom + 0.01));
        expect(tile.right, lessThanOrEqualTo(view.right + 0.01));
        final shown = _parts
            .where((part) => find.byKey(Key(part)).evaluate().isNotEmpty)
            .toList();
        for (final part in shown) {
          final rect = tester.getRect(find.byKey(Key(part)));
          expect(
            tile.inflate(0.01).contains(rect.topLeft) &&
                tile.inflate(0.01).contains(rect.bottomRight),
            isTrue,
            reason: '$reason $part',
          );
        }
        final title = find.byKey(const Key('now-playing-title'));
        if (title.evaluate().isNotEmpty) {
          expect(tester.widget<Text>(title).maxLines, 1, reason: reason);
        }
        // Painted (focused 1.08) control and the tile's layout box.
        final control = tester
            .getRect(find.byKey(const Key('now-playing-toggle')))
            .size;
        final face = tester.getSize(
          find.descendant(
            of: find.byKey(_tile),
            matching: find.byType(TileFace),
          ),
        );
        final secondBand = tester
            .renderObject<RenderTopBarBands>(find.byType(TopBarBands))
            .secondBand;
        if (secondBand) {
          // The square test glyphs make the status cluster too wide to sit
          // beside the centered pill, so it takes a second band and the
          // tile is shorter. NowPlayingFit leaves out the subtitle and
          // index rows, and with the dock shown the title line too. The
          // label and controls stay whole and unclipped (checked above),
          // full size with the dock hidden, and the title stays in the
          // tile semantics. Real fonts keep one band and today's rows (see
          // the Nunito test below).
          expect(shown, [
            'now-playing-label',
            if (!constrained) 'now-playing-title',
            'now-playing-toggle',
            'now-playing-next',
          ], reason: reason);
          if (!constrained) {
            expect(control.width, closeTo(fullControl * 1.08, 0.5));
          }
          expect(
            find.bySemanticsLabel(RegExp(r'^Now playing \S')),
            findsOneWidget,
            reason: reason,
          );
        } else if (constrained) {
          // Label, one title line and ~32 logical controls.
          expect(shown, [
            'now-playing-label',
            'now-playing-title',
            'now-playing-toggle',
            'now-playing-next',
          ], reason: reason);
          expect(control.width, closeTo(32.4, 1), reason: reason);
          expect(control.width, lessThan(fullControl), reason: reason);
          expect(face.height, closeTo(102.5, 1), reason: reason);
        } else {
          // A ~165 logical tall tile (~179 at the 1.08 focus scale), every
          // row and full-size controls.
          expect(shown, _parts, reason: reason);
          expect(control.width, closeTo(fullControl * 1.08, 0.5));
          expect(face.height, closeTo(165.3, 1), reason: reason);
          expect(face.height * 1.08, closeTo(179, 1.5), reason: reason);
        }
      }

      // Dock-hidden steady state.
      await tester.pump(
        HomeScreen.dockIdleHideDelay + const Duration(milliseconds: 100),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(TabDock), findsNothing);
      expect(HomeScreen.dockRevealPeerVisible, isTrue);
      check('hidden', constrained: false);

      // Reveal through the native `dock-reveal-hit` peer: focus stays.
      WindowsNativeBridge.onDockRevealPeer!();
      await tester.pump();
      expect(find.byType(TabDock), findsOneWidget);
      expect(HomeScreen.dockRevealPeerVisible, isFalse);
      await tester.pump(const Duration(milliseconds: 300));
      check('revealed +0.3s', constrained: true);
      await tester.pump(const Duration(milliseconds: 1900));
      expect(find.byType(TabDock), findsOneWidget);
      check('revealed +2.2s', constrained: true);

      // Idle again: back to the dock-hidden layout.
      await tester.pump(HomeScreen.dockIdleHideDelay);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(TabDock), findsNothing);
      check('hidden again', constrained: false);

      // The pointer strip reveals the same way.
      await tester.tap(find.byKey(const Key('dock-reveal-hit')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(TabDock), findsOneWidget);
      check('strip revealed +0.3s', constrained: true);
      expect(h.adapter.launchCount, 1);
      semantics.dispose();
    },
  );

  // The real Ally layout: the bundled Nunito (Appearance > Rounded) instead
  // of the square test glyphs. At 100% text the top bar keeps one band at
  // both Ally window sizes, and the dock-hidden tile shows all six rows.
  for (final (size, ratio) in [(const Size(960, 600), 1.5), (_sizes[1])]) {
    testWidgets(
      'Home Now playing Nunito ${size.width.toInt()}x${size.height.toInt()} '
      '@${(ratio * 100).toInt()}% keeps one top bar band and every row',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = ratio;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.runAsync(() async {
          final loader = FontLoader('Nunito');
          for (final name in [
            'Nunito-Regular.ttf',
            'Nunito-Bold.ttf',
            'Nunito-ExtraBold.ttf',
          ]) {
            loader.addFont(rootBundle.load('assets/fonts/$name'));
          }
          await loader.load();
        });
        final h = await createHarnessForWidgets(tester);
        await addSampleAppsForWidgets(tester, h, count: 3);
        await tester.runAsync(() => h.controller.setFontSelection('rounded'));
        await pumpHomeDeck(tester, h);
        await tester.pump();
        expect(
          Theme.of(tester.element(find.byType(HomeScreen)))
              .textTheme
              .bodyMedium!
              .fontFamily,
          'Nunito',
        );

        await tester.tap(find.byKey(const ValueKey('tile-app-1')));
        await tester.pump();
        await tester.pump();
        await _settleConfirm(tester);
        await tester.runAsync(() => h.controller.recents.idle);
        await tester.pump();
        await tester.pump();
        expect(h.adapter.launchCount, 1);
        for (var i = 0; i < 6 && !_tileFocused(tester); i++) {
          h.gamepad.emit(GamepadButton.dpadLeft);
          await tester.pump();
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 150));
          await tester.pump();
        }
        expect(_tileFocused(tester), isTrue);

        void check(String step, List<String> parts) {
          final reason = '$step ${size.width}';
          expect(tester.takeException(), isNull, reason: reason);
          final bands = tester.renderObject<RenderTopBarBands>(
            find.byType(TopBarBands),
          );
          expect(bands.secondBand, isFalse, reason: reason);
          final bar = tester.getRect(find.byType(HomeTopBar));
          expect(bar.height, moreOrLessEquals(70 * 0.72), reason: reason);
          final pill = tester.getRect(find.byKey(const Key('title-pill')));
          for (final side in [StatusCluster, ProfileCluster]) {
            expect(
              tester.getRect(find.byType(side)).overlaps(pill),
              isFalse,
              reason: '$reason $side',
            );
          }
          final tile = tester.getRect(
            find
                .descendant(of: find.byKey(_tile), matching: find.byType(Stack))
                .first,
          );
          final view = Offset.zero & (size / ratio);
          expect(view.contains(tile.topLeft), isTrue, reason: reason);
          expect(tile.bottom, lessThanOrEqualTo(view.bottom + 0.01));
          final shown = _parts
              .where((part) => find.byKey(Key(part)).evaluate().isNotEmpty)
              .toList();
          expect(shown, parts, reason: reason);
          for (final part in shown) {
            final rect = tester.getRect(find.byKey(Key(part)));
            expect(
              tile.inflate(0.01).contains(rect.topLeft) &&
                  tile.inflate(0.01).contains(rect.bottomRight),
              isTrue,
              reason: '$reason $part',
            );
          }
        }

        await tester.pump(
          HomeScreen.dockIdleHideDelay + const Duration(milliseconds: 100),
        );
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byType(TabDock), findsNothing);
        check('hidden', _parts);
        // The dock shown keeps the same one-band bar and today's rows.
        WindowsNativeBridge.onDockRevealPeer!();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byType(TabDock), findsOneWidget);
        check(
          'revealed',
          size.width == 960
              ? const [
                  'now-playing-label',
                  'now-playing-title',
                  'now-playing-toggle',
                  'now-playing-next',
                ]
              : _parts,
        );
        expect(h.adapter.launchCount, 1);
      },
    );
  }
}
