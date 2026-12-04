import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:august/features/settings/settings_page.dart';
import 'package:august/app/app.dart';
import 'package:august/app/router.dart';
import 'package:august/core/widgets/v_controls.dart';
import 'package:august/core/widgets/v_list.dart';
import 'package:august/data/models.dart';
import 'package:august/data/providers.dart';
import 'package:august/features/onboarding/onboarding_pages.dart';
import 'package:august/features/settings/settings_pages.dart';

/// Settings end to end: storage, lock after, About, and unpairing.
void main() {
  Future<void> frames(WidgetTester t, [int ms = 700]) async {
    for (var i = 0; i < ms; i += 50) {
      await t.pump(const Duration(milliseconds: 50));
    }
  }

  testWidgets('a new name is said in the chat; the same name says nothing', (
    t,
  ) async {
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
    await frames(t);
    Future<void> rename(String to) async {
      await t.tap(find.text('Your name and picture'));
      await frames(t);
      await t.tap(find.text('Change name'));
      await frames(t);
      await t.enterText(find.byType(EditableText), to);
      await t.tap(find.text('Save'));
      await frames(t);
    }

    final count = c.read(messagesProvider).length;
    await rename('Ro');
    expect(c.read(pairingProvider).me.name, 'Ro');
    final note = c.read(messagesProvider).last.body as SystemBody;
    expect(note.kind, SystemKind.name);
    expect(note.text, 'You changed your name to Ro');
    await rename('Ro');
    expect(c.read(messagesProvider).length, count + 1);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('Together since: saved for both, and said in the chat', (
    t,
  ) async {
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
    await frames(t);
    expect(c.read(togetherProvider), isNull);
    await t.tap(find.text('Together since'));
    await frames(t);
    // From the day you paired, as it opens.
    await t.tap(find.text('Save'));
    await frames(t);
    final since = c.read(pairingProvider).since;
    expect(
      c.read(togetherProvider),
      DateTime(since.year, since.month, since.day),
    );
    final note = c.read(messagesProvider).last.body;
    expect(note, isA<SystemBody>());
    expect((note as SystemBody).kind, SystemKind.together);
    expect(note.text, startsWith('You set the day you got together to '));
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('clear photos, set lock after, read About, then unpair', (
    t,
  ) async {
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
    await frames(t);

    // Storage: clearing photos frees them.
    await t.scrollUntilVisible(
      find.text('Media on this phone'),
      300,
      scrollable: settingsList(),
    );
    // Clear of the tab pill floating over the bottom.
    await t.drag(settingsList(), const Offset(0, -220));
    await frames(t);
    await t.tap(find.text('Media on this phone'));
    await frames(t);
    await t.tap(find.text('Clear').first);
    await frames(t, 200);
    expect(c.read(storageProvider).first.bytes, 0);
    await t.tap(find.text('Settings').last);
    await frames(t);

    // Privacy › Lock after.
    await t.scrollUntilVisible(
      find.text('Lock after'),
      300,
      scrollable: settingsList(),
    );
    await t.tap(find.text('Lock after'));
    await frames(t);
    // The menu says it in full, and ticks the current one.
    expect(
      find.bySemanticsLabel(c.read(settingsProvider).lockAfter.long),
      findsOneWidget,
    );
    await t.tap(find.text('After 1 minute'));
    await frames(t);
    expect(c.read(settingsProvider).lockAfter, LockAfter.m1);
    // Settings shows it short.
    expect(find.text('1 min'), findsOneWidget);

    // About: Idris's layout, with the developer.
    await t.scrollUntilVisible(
      find.text('Version 0.37.0 · licences, developer'),
      300,
      scrollable: settingsList(),
    );
    await t.tap(find.text('Version 0.37.0 · licences, developer'));
    await frames(t);
    expect(find.text('August'), findsWidgets);
    await t.scrollUntilVisible(
      find.text('Sapan Gajjar'),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('isg32'), findsOneWidget);
    Navigator.of(t.element(find.byType(AboutPage))).pop();
    await frames(t);

    // Look › Solid panels.
    await t.scrollUntilVisible(
      find.text('Solid panels'),
      -300,
      scrollable: settingsList(),
    );
    await t.ensureVisible(find.text('Solid panels'));
    await frames(t);
    await t.tap(
      find.descendant(
        of: find.ancestor(
          of: find.text('Solid panels'),
          matching: find.byType(VListRow),
        ),
        matching: find.byType(VSwitch),
      ),
    );
    await frames(t, 200);
    expect(c.read(settingsProvider).solidPanels, isTrue);

    // Partner › Unpair, typed to confirm, lands on Welcome.
    await t.scrollUntilVisible(
      find.text('Shruti'),
      -300,
      scrollable: settingsList(),
    );
    // Clear of the status bar at the top.
    await t.drag(settingsList(), const Offset(0, 220));
    await frames(t);
    await t.tap(find.text('Shruti'));
    await frames(t);
    await t.scrollUntilVisible(
      find.bySemanticsLabel('Unpair'),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    await t.tap(find.bySemanticsLabel('Unpair'));
    await frames(t);
    await t.enterText(find.byType(EditableText).last, 'unpair');
    await frames(t, 100);
    await t.tap(find.text('Unpair').last);
    await frames(t, 1000);
    expect(c.read(sessionProvider).paired, isFalse);
    expect(find.byType(WelcomePage), findsOneWidget);
    expect(t.takeException(), isNull);

    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(seconds: 5));
  });
}

/// Settings' own list. It's pushed over the tabs (from Space's settings button), so the
/// tabs' lists are in the tree under it.
Finder settingsList() => find
    .descendant(
      of: find.byType(SettingsPage),
      matching: find.byType(Scrollable),
    )
    .first;
