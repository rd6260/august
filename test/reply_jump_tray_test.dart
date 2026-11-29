import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:august/app/app.dart';
import 'package:august/data/models.dart';
import 'package:august/data/providers.dart';
import 'package:august/features/chat/bubbles.dart';
import 'package:august/features/common/sticker_view.dart';
import 'package:august/net/wire.dart';

/// A reply's quote takes you back to what it answers; the sticker tray is
/// one page of sections whose tabs follow the scroll.
void main() {
  Future<void> frames(WidgetTester t, [int ms = 700]) async {
    for (var i = 0; i < ms; i += 50) {
      await t.pump(const Duration(milliseconds: 50));
    }
  }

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
      UncontrolledProviderScope(container: c, child: const AugustApp()),
    );
    await frames(t);
    return c;
  }

  Future<void> close(WidgetTester t) async {
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(seconds: 5));
  }

  test('a quote carries the id of what it answers, to the other phone', () {
    final m = Message(
      id: 'a',
      fromMe: true,
      at: DateTime.now(),
      body: const TextBody('yes'),
      reply: const Quote(id: 'q', fromMe: true, text: 'hm'),
    );
    final there = Wire.message(Wire.fromMessage(m));
    expect(there.reply!.id, 'q');
    expect(there.reply!.fromMe, isFalse);
  });

  test('a sticker quote keeps its sticker on this phone, not the wire', () {
    final m = Message(
      id: 'a',
      fromMe: true,
      at: DateTime.now(),
      body: const TextBody('ha'),
      reply: const Quote(
        id: 'q',
        fromMe: false,
        text: 'Sticker',
        sticker: Sticker.photo(id: 's1', art: 3, shape: 2),
      ),
    );
    expect(Wire.message(Wire.fromMessage(m)).reply!.sticker, isNull);
    final kept = Wire.message(Wire.fromMessage(m, local: true)).reply!;
    expect(kept.sticker!.id, 's1');
    expect(kept.sticker!.shape, 2);
  });

  testWidgets('a reply to a sticker shows the sticker, here and in the bar', (
    t,
  ) async {
    final c = await open(t);
    final n = c.read(messagesProvider.notifier);
    const st = Sticker.photo(id: 'quoted-st', art: 4, shape: 1);
    final sticker = Message(
      id: 'stk',
      fromMe: false,
      at: DateTime.now(),
      body: const StickerBody(st),
    );
    n.addLocal(sticker);
    n.addLocal(
      Message(
        id: 'ans',
        fromMe: true,
        at: DateTime.now(),
        body: const TextBody('cute'),
        reply: sticker.quote(),
      ),
    );
    await frames(t);
    Finder thumb() => find.byWidgetPredicate(
      (w) => w is StickerView && w.sticker.id == 'quoted-st' && w.size == 34,
    );
    expect(thumb(), findsOneWidget);
    expect(t.takeException(), isNull);
    await close(t);
  });

  testWidgets('a sticker decodes at the size it is drawn', (t) async {
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: Column(
          children: [
            StickerView(
              Sticker.photo(id: 'cut-wa-x', art: 1, path: '/nope/x.webp'),
              size: 34,
            ),
            StickerView(
              Sticker.photo(id: 'p', art: 1, path: '/nope/p.png'),
              size: 34,
            ),
          ],
        ),
      ),
    );
    await t.pump();
    final img = t.widget<Image>(find.byType(Image).first);
    expect((img.image as ResizeImage).width, 102);
    // A plain photo sticker: twice the box, not 1080 px.
    final boxes = t
        .widgetList<Container>(find.byType(Container))
        .map((c) => c.decoration)
        .whereType<BoxDecoration>()
        .where((d) => d.image != null);
    expect((boxes.single.image!.image as ResizeImage).width, 204);
    // The cut-out's file is missing: its art instead, no error.
    await t.pump(const Duration(milliseconds: 100));
    t.takeException();
  });

  testWidgets('tapping a quote goes back to the message, far up', (t) async {
    final c = await open(t);
    final n = c.read(messagesProvider.notifier);
    final start = DateTime.now().subtract(const Duration(minutes: 50));
    n.addLocal(
      Message(
        id: 'old',
        fromMe: false,
        at: start,
        body: const TextBody('the very first one'),
      ),
    );
    for (var i = 0; i < 120; i++) {
      n.addLocal(
        Message(
          id: 'm$i',
          fromMe: i.isEven,
          at: start.add(Duration(seconds: i + 1)),
          body: TextBody('filler $i'),
        ),
      );
    }
    n.addLocal(
      Message(
        id: 'answer',
        fromMe: true,
        at: DateTime.now(),
        body: const TextBody('yes, that one'),
        reply: const Quote(
          id: 'old',
          fromMe: false,
          text: 'the very first one',
        ),
      ),
    );
    await frames(t);
    // Only the quote is drawn: the message itself is far up the chat.
    expect(find.text('the very first one'), findsOneWidget);
    expect(spotOf('old'), isNull);

    await t.tap(find.text('the very first one'));
    await frames(t, 1500);
    expect(spotOf('old'), isNotNull);
    expect(flashedMessage.value, 'old');
    final mid = t.view.physicalSize.height / t.view.devicePixelRatio / 2;
    expect((spotOf('old')!.bounds.center.dy - mid).abs(), lessThan(200));
    expect(t.takeException(), isNull);
    await close(t);
  });

  testWidgets('stickers: one page, Ours holds the chat\'s, tabs follow', (
    t,
  ) async {
    final c = await open(t);
    c
        .read(messagesProvider.notifier)
        .addLocal(
          Message(
            id: 'st',
            fromMe: false,
            at: DateTime.now(),
            body: const StickerBody(
              Sticker.photo(id: 'only-in-chat', art: 2, from: 'partner'),
            ),
          ),
        );
    await frames(t);
    await t.tap(find.bySemanticsLabel('Stickers, GIFs and memes'));
    await frames(t);

    // Headings on the one page.
    expect(find.text('Recent'), findsOneWidget);
    expect(find.text('Favourites'), findsOneWidget);
    expect(
      t.getSemantics(find.bySemanticsLabel('Recent').first),
      containsSemantics(isSelected: true),
    );
    // Ours, further down: its tab goes there. The sticker that was only
    // ever sent in the chat is in it.
    await t.tap(find.bySemanticsLabel('Pack: Ours'));
    await frames(t);
    expect(find.text('Ours'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is StickerView && w.sticker.id == 'only-in-chat' && w.size == 70,
      ),
      findsOneWidget,
    );

    // A tab scrolls to its section, and lights.
    await t.tap(find.bySemanticsLabel('Pack: Cat chaos'));
    await frames(t);
    expect(
      t.getSemantics(find.bySemanticsLabel('Pack: Cat chaos')),
      containsSemantics(isSelected: true),
    );
    expect(
      t.getSemantics(find.bySemanticsLabel('Recent').first),
      containsSemantics(isSelected: false),
    );

    // Scrolled back by hand to the top: Recent lights again.
    await t.fling(find.text('Cat chaos'), const Offset(0, 3000), 3000);
    await frames(t, 1500);
    expect(
      t.getSemantics(find.bySemanticsLabel('Recent').first),
      containsSemantics(isSelected: true),
    );
    expect(t.takeException(), isNull);
    await close(t);
  });
}
