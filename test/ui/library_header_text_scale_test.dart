import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/notifications.dart';
import 'package:homedeck/ui/branding.dart';
import 'package:homedeck/ui/menu_chrome.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_harness.dart';

const _views = [
  (size: Size(1280, 800), dpr: 1.0),
  (size: Size(960, 600), dpr: 1.5),
  (size: Size(1280, 800), dpr: 1.5),
];

const _factors = [1.0, 2.0, 2.25, 2.5];

const _probeFamily = 'LibraryHeaderProbe';

/// Proportional glyph widths decide whether the status cluster reaches the
/// centered pill. Windows CI uses the installed Segoe UI, as on device;
/// elsewhere the bundled Nunito stands in.
Future<void> _loadProportionalFont() async {
  final loader = FontLoader(_probeFamily);
  if (Platform.isWindows) {
    for (final name in ['segoeui.ttf', 'segoeuib.ttf']) {
      loader.addFont(
        File('${Platform.environment['WINDIR']}\\Fonts\\$name')
            .readAsBytes()
            .then((b) => ByteData.sublistView(b)),
      );
    }
  } else {
    for (final name in [
      'Nunito-Regular.ttf',
      'Nunito-Bold.ttf',
      'Nunito-ExtraBold.ttf',
    ]) {
      loader.addFont(rootBundle.load('assets/fonts/$name'));
    }
  }
  await loader.load();
}

Rect _global(RenderBox box) =>
    MatrixUtils.transformRect(box.getTransformTo(null), Offset.zero & box.size);

/// Every clipping ancestor of [finder] contains its whole rect.
void _expectUnclipped(WidgetTester t, Finder finder) {
  final box = t.renderObject<RenderBox>(finder);
  final rect = _global(box);
  for (RenderObject? node = box.parent; node != null; node = node.parent) {
    final clips = switch (node) {
      RenderStack(:final clipBehavior) => clipBehavior != Clip.none,
      RenderFlex(:final clipBehavior) => clipBehavior != Clip.none,
      RenderClipRect() || RenderClipRRect() => true,
      _ => false,
    };
    if (clips) {
      final bounds = _global(node as RenderBox).inflate(0.01);
      expect(
        bounds.contains(rect.topLeft) && bounds.contains(rect.bottomRight),
        isTrue,
        reason: '$rect clipped by ${node.runtimeType} at $bounds',
      );
    }
  }
}

/// The centered title is fully visible: one unsqueezed, unelided line
/// inside the pill and every clip above it, clear of the side clusters.
void _expectTitleVisible(
  WidgetTester t,
  double factor, {
  bool clusters = true,
}) {
  final pill = find.byKey(const Key('title-pill'));
  final title = find.descendant(of: pill, matching: find.byType(Text));
  expect(MediaQuery.textScalerOf(t.element(title)).scale(10), factor * 10);
  final paragraph = t.renderObject<RenderParagraph>(
    find.descendant(of: title, matching: find.byType(RichText)),
  );
  expect(paragraph.didExceedMaxLines, isFalse);
  // A tight parent squeezes the paragraph below its line height; its glyphs
  // then paint past the pill, where the bar's Stack clips them.
  expect(
    paragraph.size.height,
    greaterThanOrEqualTo(
      paragraph.getMaxIntrinsicHeight(double.infinity) - 0.01,
    ),
    reason: 'title squeezed to ${paragraph.size.height}',
  );
  _expectUnclipped(t, find.byWidget(t.widget(title)));
  _expectUnclipped(t, pill);
  final pillRect = t.getRect(pill);
  for (final side in [
    if (clusters) ProfileCluster,
    if (clusters) StatusCluster,
  ]) {
    expect(
      t.getRect(find.byType(side)).overlaps(pillRect),
      isFalse,
      reason: '$side overlaps the title pill',
    );
  }
}

void main() {
  for (final view in _views) {
    final logical = view.size / view.dpr;
    final metrics = HomeDeckMetrics.of(logical);
    final reflowWidth = logical.width < 900;
    for (final factor in _factors) {
      testWidgets('HomeTopBar Library title ${view.size}@${view.dpr} '
          'text=$factor', (t) async {
        t.view.physicalSize = view.size;
        t.view.devicePixelRatio = view.dpr;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        t.platformDispatcher.textScaleFactorTestValue = factor;
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        await t.runAsync(_loadProportionalFont);
        await t.pumpWidget(
          MaterialApp(
            theme: homeDeckTheme().copyWith(
              textTheme: homeDeckTheme().textTheme.apply(
                fontFamily: _probeFamily,
              ),
            ),
            home: Scaffold(
              body: Column(
                children: [
                  HomeTopBar(
                    metrics: metrics,
                    title: 'Library',
                    now: DateTime(2026, 12, 21, 12, 34),
                    batteryPercent: 100,
                    fullscreen: true,
                    unreadNotifications: 1,
                    onNotifications: () {},
                    onFriends: () {},
                  ),
                  const Expanded(child: SizedBox.expand()),
                ],
              ),
            ),
          ),
        );
        expect(t.takeException(), isNull);
        expect(find.text('Library'), findsOneWidget);
        _expectTitleVisible(t, factor);
        final bar = t.getRect(find.byType(HomeTopBar));
        final reflow = factor > 1 && reflowWidth;
        final design = (14 + (reflow ? 150 : 48) + 8) * metrics.scale;
        // Design height whenever the title fits; it only grows past it.
        expect(bar.height, greaterThanOrEqualTo(design - 0.01));
        // Normal text keeps the single design band. A wide client keeps the
        // RT hint and mark too; on the 640-px client the status cluster drops
        // them instead of touching the pill.
        final bands = t.renderObject<RenderTopBarBands>(
          find.byType(TopBarBands),
        );
        if (factor == 1) {
          expect(bar.height, moreOrLessEquals(design));
          expect(bands.tailHidden, logical.width < 700);
        }
        // At normal text the side clusters stay centered in the bar band.
        if (factor == 1) {
          final band = Rect.fromLTRB(
            bar.left,
            bar.top + 14 * metrics.scale,
            bar.right,
            bar.bottom - 8 * metrics.scale,
          );
          final profile = t.getRect(find.byType(ProfileCluster));
          expect(profile.center.dy, moreOrLessEquals(band.center.dy));
        }
      });

      testWidgets('Library header retained ${view.size}@${view.dpr} '
          'text=$factor', (t) async {
        t.view.physicalSize = view.size;
        t.view.devicePixelRatio = view.dpr;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        final local = Directory.systemTemp.createTempSync('library-header-');
        addTearDown(() => local.deleteSync(recursive: true));
        for (final file in Directory(
          'test/fixtures/library-scale-one-app',
        ).listSync().whereType<File>()) {
          file.copySync('${local.path}/${file.uri.pathSegments.last}');
        }
        final h = await createHarnessForWidgets(
          t,
          reuseDirectory: local,
          notifications: (p) =>
              NotificationsStore(path: p.notificationsFile)..active = true,
        );
        await t.runAsync(() => h.controller.notifications.idle);
        await pumpHomeDeck(t, h);
        // Enter Library at 100%, then raise the scale while it stays open.
        await t.tap(find.byKey(const Key('home-empty-cta')));
        await t.pump();
        t.platformDispatcher.textScaleFactorTestValue = factor;
        await t.pump();
        await t.pump(const Duration(milliseconds: 1000));
        expect(find.byKey(const Key('home-empty')), findsNothing);
        // The square test glyphs make the status cluster far wider than
        // any real font; it still never reaches the pill.
        _expectTitleVisible(t, factor);
        // The taller bar leaves the Library body usable.
        for (final mode in ['store', 'console']) {
          final chip = find.byKey(Key('library-mode-$mode'));
          await t.ensureVisible(chip);
          await t.pump(const Duration(milliseconds: 400));
          await t.tap(chip);
          await t.pump();
          expect(t.widget<ChoiceChip>(chip).selected, isTrue);
        }
        _expectTitleVisible(t, factor);
        expect(h.adapter.launchCount, 0);
        expect(t.takeException(), isNull);
      });
    }
  }
}
