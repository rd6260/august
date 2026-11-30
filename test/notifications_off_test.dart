import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:august/app/app.dart';
import 'package:august/app/router.dart';
import 'package:august/core/widgets/v_controls.dart';
import 'package:august/data/providers.dart';
import 'package:august/features/common/overlay.dart';
import 'package:august/features/settings/settings_pages.dart';

/// Settings › Notifications says so when Android won't let August notify
/// (a reinstall drops the permission), and Turn on asks again.
void main() {
  for (final allowed in [false, true]) {
    testWidgets('allowed: $allowed', (t) async {
      t.view.physicalSize = const Size(1170, 2532);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      var asked = 0;
      final c = ProviderContainer(
        overrides: [
          notificationsAllowedProvider.overrideWith((ref) async => allowed),
          askNotificationsProvider.overrideWithValue(() async {
            asked++;
            return true;
          }),
        ],
      );
      addTearDown(c.dispose);
      c
          .read(sessionProvider.notifier)
          .set(c.read(sessionProvider).copyWith(locked: false));
      await t.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: const AugustApp(initialRoute: Routes.settings),
        ),
      );
      await t.pump(const Duration(milliseconds: 600));
      unawaited(
        pushPage<void>(
          t.element(find.byType(Scrollable).first),
          (_) => const NotificationsPage(),
        ),
      );
      for (var i = 0; i < 14; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
      expect(
        find.text('Notifications are off'),
        allowed ? findsNothing : findsOneWidget,
      );
      if (!allowed) {
        await t.tap(find.text('Turn on'));
        await t.pump(const Duration(milliseconds: 100));
        expect(asked, 1);
      }
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump(const Duration(seconds: 5));
    });
  }

  testWidgets('the background check is off until turned on here', (t) async {
    t.view.physicalSize = const Size(1170, 2532);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final turned = <bool>[];
    final c = ProviderContainer(
      overrides: [
        keepCheckingProvider.overrideWithValue((on) async {
          turned.add(on);
          return true;
        }),
      ],
    );
    addTearDown(c.dispose);
    c
        .read(sessionProvider.notifier)
        .set(c.read(sessionProvider).copyWith(locked: false));
    expect(c.read(settingsProvider).backgroundCheck, isFalse);
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: const AugustApp(initialRoute: Routes.settings),
      ),
    );
    await t.pump(const Duration(milliseconds: 600));
    unawaited(
      pushPage<void>(
        t.element(find.byType(Scrollable).first),
        (_) => const NotificationsPage(),
      ),
    );
    for (var i = 0; i < 14; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    final toggle = find.descendant(
      of: find
          .ancestor(
            of: find.text('Check while August is closed'),
            matching: find.byType(Row),
          )
          .first,
      matching: find.byType(VSwitch),
    );
    await t.ensureVisible(toggle);
    await t.pump(const Duration(milliseconds: 100));
    await t.tap(toggle);
    await t.pump(const Duration(milliseconds: 100));
    expect(c.read(settingsProvider).backgroundCheck, isTrue);
    await t.tap(toggle);
    await t.pump(const Duration(milliseconds: 100));
    expect(c.read(settingsProvider).backgroundCheck, isFalse);
    expect(turned, [true, false]);
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('notifications can be turned off, or hidden', (t) async {
    t.view.physicalSize = const Size(1170, 2532);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final c = ProviderContainer();
    addTearDown(c.dispose);
    c
        .read(sessionProvider.notifier)
        .set(c.read(sessionProvider).copyWith(locked: false));
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: const AugustApp(initialRoute: Routes.settings),
      ),
    );
    await t.pump(const Duration(milliseconds: 600));
    unawaited(
      pushPage<void>(
        t.element(find.byType(Scrollable).first),
        (_) => const NotificationsPage(),
      ),
    );
    for (var i = 0; i < 14; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    Finder toggle(String title) => find.descendant(
      of: find.ancestor(of: find.text(title), matching: find.byType(Row)).first,
      matching: find.byType(VSwitch),
    );
    final s = () => c.read(settingsProvider);
    expect(s().notifications, isTrue);
    expect(s().hideContent, isFalse);
    expect(s().hideCalls, isFalse);

    await t.tap(toggle('Hide content'));
    await t.pump(const Duration(milliseconds: 100));
    expect(s().hideContent, isTrue);
    await t.tap(toggle('Hide calls'));
    await t.pump(const Duration(milliseconds: 100));
    expect(s().hideCalls, isTrue);

    await t.tap(toggle('Allow notifications'));
    await t.pump(const Duration(milliseconds: 100));
    expect(s().notifications, isFalse);
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(seconds: 5));
  });
}
