import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/ui/branding.dart';
import 'package:homedeck/ui/menu_chrome.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final small in [false, true]) {
    for (final factor in [1.0, 2.0, 2.25, 2.5]) {
      for (final title in ['Home', 'Notifications']) {
        testWidgets('$title chrome taps small=$small text=$factor', (t) async {
          t.view.physicalSize = small
              ? const Size(960, 600)
              : const Size(1280, 800);
          t.view.devicePixelRatio = small ? 1.5 : 1;
          addTearDown(t.view.resetPhysicalSize);
          addTearDown(t.view.resetDevicePixelRatio);
          t.platformDispatcher.textScaleFactorTestValue = factor;
          addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
          var edits = 0;
          var notifications = 0;
          var friends = 0;
          final size = t.view.physicalSize / t.view.devicePixelRatio;
          await t.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: Column(
                  children: [
                    HomeTopBar(
                      homeLayout: true,
                      metrics: HomeDeckMetrics.of(size),
                      title: title,
                      now: DateTime(2026, 12, 21, 12, 34),
                      batteryPercent: 100,
                      fullscreen: true,
                      unreadNotifications: 1,
                      onEdit: () => edits++,
                      onNotifications: () => notifications++,
                      onFriends: () => friends++,
                    ),
                  ],
                ),
              ),
            ),
          );
          expect(t.takeException(), isNull);
          for (final key in [
            'home-edit-button',
            'notifications-open-hit',
            'friends-open-hit',
          ]) {
            final hit = find.byKey(Key(key));
            final rect = t.getRect(hit);
            expect(rect.left, greaterThanOrEqualTo(0));
            expect(rect.right, lessThanOrEqualTo(size.width));
            await t.tap(hit);
            await t.pump();
          }
          expect(edits, 1);
          expect(notifications, 1);
          expect(friends, 1);
          final text = find.text('12:34');
          expect(
            MediaQuery.textScalerOf(t.element(text)).scale(14),
            14 * factor,
          );
          expect(find.byKey(const Key('fullscreen-badge')), findsOneWidget);
          expect(t.takeException(), isNull);
        });
      }
    }
  }
}
