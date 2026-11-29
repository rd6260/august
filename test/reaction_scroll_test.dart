import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:august/app/app.dart';
import 'package:august/data/models.dart';
import 'package:august/data/providers.dart';
import 'package:august/features/common/reaction_bar.dart';

void main() {
  testWidgets('in the long-press menu, the bar scrolls', (t) async {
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
    Future<void> frames() async {
      for (var i = 0; i < 12; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
    }

    await frames();
    final m = c.read(messagesProvider).lastWhere((m) => m.body is TextBody);
    await t.longPress(find.text((m.body as TextBody).text).last);
    await frames();
    final list = find.descendant(
      of: find.byType(ReactionBar),
      matching: find.byType(Scrollable),
    );
    expect(list, findsOneWidget);
    final pos = t.state<ScrollableState>(list).position;
    expect(pos.maxScrollExtent, greaterThan(0));
    await t.drag(list, const Offset(-300, 0));
    await frames();
    expect(pos.pixels, greaterThan(100));
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(seconds: 5));
  });
}
