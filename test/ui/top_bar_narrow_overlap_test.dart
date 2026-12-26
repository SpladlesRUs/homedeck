import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/ui/branding.dart';
import 'package:homedeck/ui/menu_chrome.dart';
import 'package:material_ui/material_ui.dart';

/// Narrow clients (560-800 logical px) at 1.0 and 1.5 DPR. Heights keep the
/// metrics scale at its 0.72 floor (the 960x600@1.5 Ally window is 640x400)
/// and also try a taller window where the chrome scale is larger.
const _widths = [560.0, 600.0, 640.0, 680.0, 720.0, 760.0, 800.0, 1280 / 1.5];
const _heights = [400.0, 600.0];
const _dprs = [1.0, 1.5];
const _factors = [1.0, 1.5, 2.0, 2.25, 2.5];

const _probeFamily = 'TopBarNarrowProbe';

/// Proportional glyphs as on device: Segoe UI on Windows CI, the bundled
/// Nunito elsewhere. The default square test font is checked too.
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

/// Every side target stays clear of the centered pill by at least the
/// band gap's half (4 x scale), so they neither overlap nor touch.
void _expectClearOfPill(WidgetTester t, HomeDeckMetrics metrics) {
  final pill = t.getRect(find.byKey(const Key('title-pill')));
  final clearance = pill.inflate(4 * metrics.scale - 0.01);
  // The enlarged Home reflow is a plain Column (tail beside the pill).
  final banded = find.byType(TopBarBands).evaluate().isNotEmpty;
  final tailHidden =
      banded &&
      t.renderObject<RenderTopBarBands>(find.byType(TopBarBands)).tailHidden;
  final sides = <String, Finder>{
    'ProfileCluster': find.byType(ProfileCluster),
    'StatusCluster': find.byType(StatusCluster),
    'home-edit-button': find.byKey(const Key('home-edit-button')),
    // The RT hint and mark, unless the bar dropped them.
    if (banded && !tailHidden) 'StatusTail': find.byType(StatusTail),
  };
  for (final MapEntry(:key, :value) in sides.entries) {
    if (value.evaluate().isEmpty) {
      continue;
    }
    final rect = t.getRect(value);
    expect(
      clearance.overlaps(rect),
      isFalse,
      reason: '$key $rect touches or overlaps the title pill $pill',
    );
  }
}

void main() {
  for (final home in [false, true]) {
    for (final probe in [true, false]) {
      for (final height in _heights) {
        for (final width in _widths) {
          for (final dpr in _dprs) {
            for (final factor in _factors) {
              final logical = Size(width, height);
              final name =
                  '${home ? 'Home' : 'Library'} top bar clear of pill '
                  '${logical.width.round()}x${logical.height.toInt()}@$dpr '
                  'text=$factor font=${probe ? 'proportional' : 'square'}';
              testWidgets(name, (t) async {
                t.view.physicalSize = logical * dpr;
                t.view.devicePixelRatio = dpr;
                addTearDown(t.view.resetPhysicalSize);
                addTearDown(t.view.resetDevicePixelRatio);
                t.platformDispatcher.textScaleFactorTestValue = factor;
                addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
                if (probe) {
                  await t.runAsync(_loadProportionalFont);
                }
                final metrics = HomeDeckMetrics.of(logical);
                final theme = homeDeckTheme();
                var notifications = 0;
                var edits = 0;
                await t.pumpWidget(
                  MaterialApp(
                    theme: probe
                        ? theme.copyWith(
                            textTheme: theme.textTheme.apply(
                              fontFamily: _probeFamily,
                            ),
                          )
                        : theme,
                    home: Scaffold(
                      body: Column(
                        children: [
                          HomeTopBar(
                            homeLayout: home,
                            metrics: metrics,
                            title: home ? 'Home' : 'Library',
                            now: DateTime(2026, 12, 21, 12, 34),
                            batteryPercent: 100,
                            fullscreen: true,
                            unreadNotifications: 1,
                            onNotifications: () => notifications++,
                            onEdit: home ? () => edits++ : null,
                            onFriends: () {},
                          ),
                          const Expanded(child: SizedBox.expand()),
                        ],
                      ),
                    ),
                  ),
                );
                expect(t.takeException(), isNull);
                _expectClearOfPill(t, metrics);
                // With the real proportional font (Segoe UI on Windows CI,
                // Nunito elsewhere), the Ally windows (960x600 and 1280x800
                // at 150%) keep the single design band at normal text: at
                // most the RT hint and mark drop out.
                final ally =
                    (width == 640 && height == 400) || width == 1280 / 1.5;
                if (probe && factor == 1 && ally) {
                  final bands = t.renderObject<RenderTopBarBands>(
                    find.byType(TopBarBands),
                  );
                  expect(bands.secondBand, isFalse);
                  expect(
                    t.getSize(find.byType(HomeTopBar)).height,
                    moreOrLessEquals(70 * metrics.scale),
                  );
                }
                // Targets stay on screen and tappable.
                final bell = find.byKey(const Key('notifications-open-hit'));
                final bellRect = t.getRect(bell);
                expect(bellRect.left, greaterThanOrEqualTo(-0.01));
                expect(bellRect.right, lessThanOrEqualTo(width + 0.01));
                await t.tap(bell);
                expect(notifications, 1);
                if (home) {
                  await t.tap(find.byKey(const Key('home-edit-button')));
                  expect(edits, 1);
                }
                expect(t.takeException(), isNull);
              });
            }
          }
        }
      }
    }
  }
}
