import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:august/app/app.dart';
import 'package:august/data/models.dart';
import 'package:august/data/providers.dart';
import 'package:august/features/chat/bubbles.dart';
import 'package:august/features/media/media_viewer.dart';

/// A round video plays in the chat itself: a tap grows it and plays it,
/// and it shrinks back when it ends.
void main() {
  testWidgets('tap: it grows and plays here; at the end, back', (t) async {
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
    await t.pump(const Duration(milliseconds: 600));
    c
        .read(messagesProvider.notifier)
        .addLocal(
          Message(
            id: 'rv',
            fromMe: true,
            at: DateTime.now(),
            body: const RoundVideoBody(
              Media(id: 'rv-1', art: 3, duration: Duration(seconds: 2)),
            ),
          ),
        );
    await t.pump(const Duration(milliseconds: 600));
    double size() => spotOf('rv')!.bounds.width;
    final small = size();

    await t.tap(
      find.byWidgetPredicate((w) => w.runtimeType.toString() == '_RoundVideo'),
    );
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }
    expect(find.byType(MediaViewer), findsNothing);
    expect(size(), greaterThan(small + 80));

    // Two seconds on, it has ended and shrunk back.
    for (var i = 0; i < 30; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(size(), closeTo(small, 1));
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('a message coming in leaves it playing', (t) async {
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
    await t.pump(const Duration(milliseconds: 600));
    c
        .read(messagesProvider.notifier)
        .addLocal(
          Message(
            id: 'rv',
            fromMe: true,
            at: DateTime.now(),
            body: const RoundVideoBody(
              Media(id: 'rv-1', art: 3, duration: Duration(seconds: 20)),
            ),
          ),
        );
    await t.pump(const Duration(milliseconds: 600));
    double size() => spotOf('rv')!.bounds.width;
    final small = size();
    // This one (the sample chat has round videos of its own).
    final round = find.byWidgetPredicate(
      (w) =>
          w.runtimeType.toString() == '_RoundVideo' &&
          ((w as dynamic).m as Message).id == 'rv',
    );
    await t.tap(round);
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }
    expect(size(), greaterThan(small + 80));
    final playing = t.state(round);

    // Their text comes in below it.
    c
        .read(messagesProvider.notifier)
        .addLocal(
          Message(
            id: 'hi',
            fromMe: false,
            at: DateTime.now(),
            body: const TextBody('hey, watching it now'),
          ),
        );
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }
    // The same one, still playing, still big.
    expect(identical(t.state(round), playing), isTrue);
    expect(size(), greaterThan(small + 80));
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(seconds: 5));
  });
}
