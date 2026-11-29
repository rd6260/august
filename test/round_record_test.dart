import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:august/app/app.dart';
import 'package:august/core/icons/v_icons.dart';
import 'package:august/data/models.dart';
import 'package:august/data/providers.dart';
import 'package:august/features/chat/composer.dart';

/// Recording a round video: slide up to lock it (hands free, then send),
/// slide down to throw it away.
void main() {
  Future<ProviderContainer> open(WidgetTester t) async {
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 2.625;
    addTearDown(t.view.reset);
    final c = ProviderContainer();
    addTearDown(c.dispose);
    c
        .read(sessionProvider.notifier)
        .set(c.read(sessionProvider).copyWith(locked: false));
    await t.pumpWidget(
      UncontrolledProviderScope(container: c, child: const AugustApp()),
    );
    await t.pump(const Duration(milliseconds: 600));
    // The mic button, switched to round video.
    await t.tap(
      find.byWidgetPredicate((w) => w is VIconView && w.icon == VIcon.mic),
    );
    for (var i = 0; i < 20; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(
      find.byWidgetPredicate(
        (w) => w is VIconView && w.icon == VIcon.roundVideo,
      ),
      findsOneWidget,
    );
    return c;
  }

  Future<void> frames(WidgetTester t, [int n = 10]) async {
    for (var i = 0; i < n; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> slide(TestGesture g, WidgetTester t, double dy) async {
    for (var i = 0; i < 10; i++) {
      await g.moveBy(Offset(0, dy / 10));
      await t.pump(const Duration(milliseconds: 16));
    }
  }

  Finder mic() => find.byWidgetPredicate(
    (w) => w is VIconView && w.icon == VIcon.roundVideo,
  );

  testWidgets('slide up: locked, let go and it keeps going; send sends', (
    t,
  ) async {
    final c = await open(t);
    final before = c.read(messagesProvider).length;
    final hold = await t.startGesture(t.getCenter(mic()));
    await frames(t, 20);
    // The lock bar above the finger, the cancel bar below.
    Finder icon(VIcon i) =>
        find.byWidgetPredicate((w) => w is VIconView && w.icon == i);
    expect(icon(VIcon.lock), findsOneWidget);
    expect(icon(VIcon.trash), findsOneWidget);
    await slide(hold, t, -130);
    await hold.up();
    await frames(t, 20);
    // Still recording, hands free.
    expect(find.text('Locked · tap ■ to send'), findsOneWidget);
    expect(c.read(messagesProvider).length, before);
    await t.tap(find.bySemanticsLabel('Stop and send'));
    await frames(t);
    expect(c.read(messagesProvider).length, before + 1);
    expect(c.read(messagesProvider).last.body, isA<RoundVideoBody>());
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('slide down: thrown away, nothing goes', (t) async {
    final c = await open(t);
    final before = c.read(messagesProvider).length;
    final hold = await t.startGesture(t.getCenter(mic()));
    await frames(t, 20);
    await slide(hold, t, 130);
    await hold.up();
    await frames(t);
    expect(
      find.text('Release to send · up to lock · down to cancel'),
      findsNothing,
    );
    expect(c.read(messagesProvider).length, before);
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('just let go: it sends, as before', (t) async {
    final c = await open(t);
    final before = c.read(messagesProvider).length;
    final hold = await t.startGesture(t.getCenter(mic()));
    await frames(t, 30);
    await hold.up();
    await frames(t);
    expect(c.read(messagesProvider).length, before + 1);
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('the flip button flips the camera', (t) async {
    var flips = 0;
    await t.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(size: Size(400, 860)),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: RoundRecorder(
            length: ValueNotifier(Duration.zero),
            onCancel: () {},
            onStop: () {},
            onFlip: () => flips++,
          ),
        ),
      ),
    );
    await t.tap(
      find.byWidgetPredicate(
        (w) => w is VIconView && w.icon == VIcon.swapCamera,
      ),
    );
    expect(flips, 1);
  });
}
