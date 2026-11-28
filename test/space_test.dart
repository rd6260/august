import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:august/app/app.dart';
import 'package:august/app/router.dart';
import 'package:august/core/icons/v_icons.dart';
import 'package:august/core/widgets/v_buttons.dart';
import 'package:august/data/providers.dart';
import 'package:august/features/media/media_viewer.dart';
import 'package:august/features/settings/settings_page.dart';
import 'package:august/features/space/space_page.dart';

/// Space, the third tab: the chat's media (the newest on a card, all of them
/// a tap away), and Settings behind the gear.
void main() {
  Future<ProviderContainer> open(WidgetTester t) async {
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
        child: const AugustApp(initialRoute: Routes.space),
      ),
    );
    await frames(t);
    return c;
  }

  testWidgets('the newest media, then all of it, then one in the viewer', (
    t,
  ) async {
    final c = await open(t);
    final all = viewerItems(
      c.read(messagesProvider),
      partner: c.read(pairingProvider).partner.name,
    );
    expect(all, isNotEmpty);
    expect(find.byType(SpacePage), findsOneWidget);
    expect(find.text('${all.length} photos and videos'), findsOneWidget);
    // The card shows the newest few.
    final card = find.descendant(
      of: find.byType(SpacePage),
      matching: find.byType(MediaGrid),
    );
    expect(
      t.widget<MediaGrid>(card).items.length,
      all.length.clamp(0, SpacePage.recent),
    );

    await t.tap(find.text('Media in the chat'));
    await frames(t);
    expect(find.byType(AllMediaPage), findsOneWidget);
    final grids = t.widgetList<MediaGrid>(
      find.descendant(
        of: find.byType(AllMediaPage),
        matching: find.byType(MediaGrid),
      ),
    );
    expect(grids.fold<int>(0, (n, g) => n + g.items.length), all.length);

    // The newest opens the viewer on the newest.
    final first = find
        .descendant(
          of: find.byType(AllMediaPage),
          matching: find.byWidgetPredicate(
            (w) =>
                w is Semantics &&
                (w.properties.label?.contains(' from ') ?? false),
          ),
        )
        .first;
    await t.tap(first);
    await frames(t);
    final viewer = t.widget<MediaViewer>(find.byType(MediaViewer));
    expect(viewer.start, all.length - 1);
    expect(t.takeException(), isNull);
    await close(t);
  });

  testWidgets('the gear opens Settings, and back is Space', (t) async {
    await open(t);
    await t.tap(
      find.byWidgetPredicate((w) => w is VCircleButton && w.icon == VIcon.settings),
    );
    await frames(t);
    expect(find.byType(SettingsPage), findsOneWidget);
    expect(find.text('Space'), findsWidgets);
    await t.tap(find.text('Space').last);
    await frames(t);
    expect(find.byType(SettingsPage), findsNothing);
    expect(find.byType(SpacePage), findsOneWidget);
    expect(t.takeException(), isNull);
    await close(t);
  });
}

Future<void> frames(WidgetTester t) async {
  for (var i = 0; i < 16; i++) {
    await t.pump(const Duration(milliseconds: 50));
  }
}

Future<void> close(WidgetTester t) async {
  await t.pumpWidget(const SizedBox.shrink());
  await t.pump(const Duration(seconds: 5));
}
