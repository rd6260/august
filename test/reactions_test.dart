import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:august/app/app.dart';
import 'package:august/data/models.dart';
import 'package:august/data/providers.dart';
import 'package:august/features/common/reaction_bar.dart';

/// "+" on the quick reactions opens every emoji; whatever you react with
/// moves into the quick bar and the sheet's Recent.
void main() {
  test('the quick bar: your latest, the six, then more, each once', () {
    expect(quickRow(const []).take(6), quickReactions);
    expect(quickRow(const []).length, greaterThan(20));
    final row = quickRow(const ['🐸', '🔥']);
    expect(row.take(3), ['🐸', '🔥', '❤️']);
    expect(row.where((e) => e == '🔥'), hasLength(1));
  });

  testWidgets('the bar scrolls to more, the + stays put', (t) async {
    t.view.physicalSize = const Size(1170, 2532);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ProviderScope(
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Center(child: ReactionBar(onPick: (_) {})),
        ),
      ),
    );
    final plus = t.getRect(find.bySemanticsLabel('More reactions'));
    expect(find.text('💀'), findsNothing); // far along: not built yet
    await t.drag(find.byType(ListView), const Offset(-2000, 0));
    await t.pump();
    expect(find.text('💀'), findsOneWidget);
    expect(t.getRect(find.bySemanticsLabel('More reactions')), plus);
  });

  testWidgets('+ opens every emoji; a pick reacts and becomes recent', (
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
      UncontrolledProviderScope(container: c, child: const AugustApp()),
    );
    Future<void> frames([int n = 12]) async {
      for (var i = 0; i < n; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
    }

    await frames();
    final m = c
        .read(messagesProvider)
        .lastWhere((m) => m.body is TextBody && m.reactions.isEmpty);
    await t.longPress(find.text((m.body as TextBody).text).last);
    await frames();
    expect(find.byType(ReactionBar), findsOneWidget);

    await t.tap(find.bySemanticsLabel('More reactions'));
    await frames();
    expect(find.text('REACTIONS'), findsOneWidget);
    expect(find.text('Smileys'), findsOneWidget);
    expect(find.text('Recent'), findsNothing);
    await t.tap(find.text('🤩'));
    await frames();
    // Reacted, the sheet and the menu closed.
    expect(
      c
          .read(messagesProvider)
          .firstWhere((x) => x.id == m.id)
          .reactions
          .single
          .emoji,
      '🤩',
    );
    expect(find.byType(ReactionBar), findsNothing);
    expect(c.read(recentReactionsProvider), ['🤩']);

    // Next time: first in the quick bar, and in the sheet's Recent.
    await t.longPress(find.text((m.body as TextBody).text).last);
    await frames();
    expect(
      find.descendant(of: find.byType(ReactionBar), matching: find.text('🤩')),
      findsOneWidget,
    );
    await t.tap(find.bySemanticsLabel('More reactions'));
    await frames();
    expect(find.text('Recent'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(seconds: 5));
  });
}
