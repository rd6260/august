import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:august/app/app.dart';
import 'package:august/core/icons/v_icons.dart';
import 'package:august/core/theme/v_colors.dart';
import 'package:august/data/chat_theme.dart';
import 'package:august/data/models.dart';
import 'package:august/data/providers.dart';
import 'package:august/data/repositories.dart';
import 'package:august/features/chat/chat_page.dart';
import 'package:august/features/chat/composer.dart';
import 'package:august/features/moments/moment_flight.dart';
import 'package:august/mock/mock_repositories.dart';

/// The chat end to end on the mock: send, Shruti replies, react, reply,
/// change the theme for both, poke, and a moment coming back.
void main() {
  Future<ProviderContainer> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final c = ProviderContainer(
      overrides: [
        chatRepositoryProvider.overrideWith((ref) {
          final repo = MockChatRepository(
            replyDelay: const Duration(milliseconds: 300),
          );
          ref.onDispose(repo.dispose);
          return repo;
        }),
      ],
    );
    addTearDown(c.dispose);
    c
        .read(sessionProvider.notifier)
        .set(c.read(sessionProvider).copyWith(locked: false));
    await tester.pumpWidget(
      UncontrolledProviderScope(container: c, child: const AugustApp()),
    );
    await tester.pump(const Duration(milliseconds: 600));
    return c;
  }

  /// Lets [ms] pass a frame at a time, so animations run to their end.
  Future<void> settle(WidgetTester tester, [int ms = 600]) async {
    for (var t = 0; t < ms; t += 50) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 5));
  }

  testWidgets('send a message; it is seen and Shruti replies', (tester) async {
    final c = await open(tester);
    expect(find.byType(ChatPage), findsOneWidget);
    await tester.enterText(find.byType(EditableText), 'dinner at 8?');
    await settle(tester);
    await tester.tap(
      find.byWidgetPredicate((w) => w is VIconView && w.icon == VIcon.send),
    );
    await settle(tester);
    expect(find.text('dinner at 8?'), findsOneWidget);
    await settle(tester, 2500);
    final last = c.read(messagesProvider).lastWhere((m) => m.fromMe);
    expect(last.delivery, Delivery.seen);
    expect(c.read(messagesProvider).last.fromMe, isFalse);
    expect(tester.takeException(), isNull);
    await close(tester);
  });

  testWidgets('theirs that waited lands before my reply sent after it', (
    tester,
  ) async {
    final c = await open(tester);
    final repo = c.read(chatRepositoryProvider) as MockChatRepository;
    final sentAt = DateTime.now();
    // Mine, as a notification's Reply leaves it (sent while theirs still
    // waited on the server).
    final mine = c.read(messagesProvider.notifier).send(const TextBody('ok!'));
    repo.push(
      Incoming(
        Message(
          id: 'late',
          fromMe: false,
          at: sentAt.subtract(const Duration(minutes: 1)),
          body: const TextBody('see you at 8?'),
        ),
      ),
    );
    await settle(tester, 100);
    final ids = c.read(messagesProvider).map((m) => m.id).toList();
    expect(ids.indexOf('late'), ids.indexOf(mine.id) - 1);
    await close(tester);
  });

  testWidgets('a late "delivered" leaves a seen message seen', (tester) async {
    final c = await open(tester);
    final repo = c.read(chatRepositoryProvider) as MockChatRepository;
    final sent = c.read(messagesProvider.notifier).send(const TextBody('hi'));
    repo.push(DeliveryUpdate(sent.id, Delivery.seen));
    await settle(tester, 100);
    // Said by their closed August's push, arriving after the opened one's.
    repo.push(DeliveryUpdate(sent.id, Delivery.delivered));
    await settle(tester, 100);
    expect(
      c.read(messagesProvider).firstWhere((m) => m.id == sent.id).delivery,
      Delivery.seen,
    );
    await close(tester);
  });

  testWidgets('long-press a message to react and to reply', (tester) async {
    final c = await open(tester);
    await tester.longPress(find.text('that was the best call omg'));
    await settle(tester);
    expect(find.text('Delete for me'), findsOneWidget);
    await tester.tap(find.text('🔥'));
    await settle(tester);
    final m = c
        .read(messagesProvider)
        .firstWhere(
          (m) =>
              m.body is TextBody &&
              (m.body as TextBody).text == 'that was the best call omg',
        );
    expect(m.reactions.single.emoji, '🔥');

    await tester.longPress(find.text('that was the best call omg'));
    await settle(tester);
    await tester.tap(find.text('Reply'));
    await settle(tester);
    // The quote sits above the field until sent or cancelled: the message
    // shows twice, in the chat and in the quote.
    expect(find.text('that was the best call omg'), findsNWidgets(2));
    // And the keyboard comes up to type it.
    expect(tester.testTextInput.isVisible, isTrue);
    expect(tester.takeException(), isNull);
    await close(tester);
  });

  testWidgets('swiping a message to reply brings the keyboard up', (
    tester,
  ) async {
    await open(tester);
    expect(tester.testTextInput.isVisible, isFalse);
    await tester.drag(
      find.text('that was the best call omg'),
      const Offset(140, 0),
    );
    await settle(tester);
    expect(find.text('that was the best call omg'), findsNWidgets(2));
    expect(tester.testTextInput.isVisible, isTrue);
    expect(tester.takeException(), isNull);
    await close(tester);
  });

  testWidgets('the theme sheet changes the wallpaper for both', (tester) async {
    final c = await open(tester);
    // The wallpaper beside one of Shruti's messages (hers sit on the left).
    final chat = tester.getRect(find.byType(ChatPage));
    final beside = Offset(
      chat.right - 12,
      tester.getCenter(find.text('that was the best call omg')).dy,
    );
    await tester.longPressAt(beside);
    await settle(tester);
    expect(find.text('Apply for both'), findsOneWidget);
    await tester.tap(find.text('paper'));
    await settle(tester);
    // Shown live behind the sheet…
    expect(c.read(chatThemeProvider).wallpaper.builtin, 'paper');
    await tester.tap(find.text('Apply for both'));
    await settle(tester);
    // …kept, with a note in the chat.
    expect(c.read(chatThemeProvider).isLight, isTrue);
    final note = c.read(messagesProvider).last.body as SystemBody;
    expect(note.text, 'You changed the theme to Paper');
    expect(tester.takeException(), isNull);

    // Dismissing without Apply puts the old theme back.
    await tester.longPressAt(beside);
    await settle(tester);
    await tester.tap(find.text('moss'));
    await settle(tester);
    await tester.tapAt(Offset(chat.center.dx, chat.top + 80));
    await settle(tester);
    expect(
      c.read(chatThemeProvider).wallpaper,
      const WallpaperRef.builtin('paper'),
    );
    await close(tester);
  });

  testWidgets('poke, then a hug from the picker, and one comes back', (
    tester,
  ) async {
    final c = await open(tester);
    final poke = find.byWidgetPredicate(
      (w) => w is VIconView && w.icon == VIcon.poke,
    );
    // A tap opens the moments; a poke is one of them.
    await tester.tap(poke.first);
    await settle(tester);
    expect(find.text('Hug'), findsOneWidget);
    await tester.tap(find.text('Poke').last);
    await settle(tester);
    expect(
      (c.read(messagesProvider).last.body as MomentBody).moment,
      VMoment.poke,
    );
    // Shruti pokes back: nothing covers the chat. Hers comes in as a
    // message, live with the reply (no Close), and her emoji fly up
    // through the chat. (Yours is in the chat the same way, without it.)
    await settle(tester, 900);
    expect(find.text('POKE'), findsNWidgets(2));
    expect(find.text('Poke back'), findsOneWidget);
    expect(find.byType(MomentFlight), findsOneWidget);
    expect(find.text('Close'), findsNothing);
    // Its 10 s over, the reply folds away by itself; the moment stays.
    for (var i = 0; i < 22; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
    expect(find.text('Poke back'), findsNothing);
    expect(find.textContaining('Shruti poked you'), findsWidgets);
    expect(find.text('POKE'), findsNWidgets(2));

    await tester.tap(poke.first);
    await settle(tester);
    expect(find.text('Hug'), findsOneWidget);
    await tester.tap(find.text('Hug'));
    await settle(tester);
    expect(
      (c.read(messagesProvider).last.body as MomentBody).moment,
      VMoment.hug,
    );
    // Shruti sends it back: live for 10 s, then its buttons fold away.
    await settle(tester, 900);
    expect(find.text('Hug back'), findsOneWidget);
    await settle(tester, 10000);
    expect(find.text('Hug back'), findsNothing);
    expect(find.textContaining('Shruti sent a hug'), findsWidgets);
    expect(tester.takeException(), isNull);
    await close(tester);
  });

  testWidgets("a moment's card answers it", (tester) async {
    final c = await open(tester);
    final poke = find.byWidgetPredicate(
      (w) => w is VIconView && w.icon == VIcon.poke,
    );
    await tester.tap(poke.first);
    await settle(tester);
    await tester.tap(find.text(VMoment.brokenHeart.label));
    await settle(tester, 1500);
    // A broken heart is answered with a hug.
    expect(find.text('Send a hug'), findsOneWidget);
    await tester.tap(find.text('Send a hug'));
    await settle(tester);
    // (Shruti's mock sends each moment back, so look for yours.)
    expect(
      c
          .read(messagesProvider)
          .where(
            (m) =>
                m.fromMe &&
                m.body is MomentBody &&
                (m.body as MomentBody).moment == VMoment.hug,
          ),
      isNotEmpty,
    );
    expect(find.text('Send a hug'), findsNothing);
    await settle(tester, 1500);
    await close(tester);
  });

  testWidgets('a moment leaves the keyboard and the chat alone', (
    tester,
  ) async {
    final c = await open(tester);
    await tester.tap(find.byType(EditableText).first);
    await settle(tester);
    expect(tester.testTextInput.isVisible, isTrue);

    // Her poke lands while typing (as her moments do: its card opens): the
    // keyboard stays, and typing carries on under the emoji flying past.
    final hers = c
        .read(messagesProvider)
        .lastWhere((m) => !m.fromMe && m.body is MomentBody);
    c.read(liveMomentProvider.notifier).open(hers.id);
    await settle(tester);
    expect(find.byType(MomentFlight), findsOneWidget);
    expect(tester.testTextInput.isVisible, isTrue);
    await tester.enterText(find.byType(EditableText).first, 'one sec');
    expect(find.text('one sec'), findsOneWidget);

    // They keep flying as long as the card is open…
    await settle(tester, 8000);
    expect(find.byType(MomentFlight), findsOneWidget);
    // …and once it folds, the last ones finish and they're gone.
    await settle(tester, 6000);
    expect(find.text('Poke back'), findsNothing);
    expect(find.byType(MomentFlight), findsNothing);
    expect(tester.testTextInput.isVisible, isTrue);
    expect(tester.takeException(), isNull);
    await close(tester);
  });

  testWidgets('the decoy chat is empty and sends nothing', (tester) async {
    final c = await open(tester);
    c
        .read(sessionProvider.notifier)
        .set(c.read(sessionProvider).copyWith(decoy: true));
    await settle(tester);
    expect(find.text('Say hi to Neha'), findsOneWidget);
    expect(find.text('that was the best call omg'), findsNothing);
    await close(tester);
  });

  testWidgets('what is typed stays when the connection drops and comes back', (
    tester,
  ) async {
    final c = await open(tester);
    await tester.enterText(find.byType(EditableText), 'half a thought');
    await settle(tester);
    // The same composer all along: not rebuilt as the banner comes and
    // goes, so the text and the keyboard stay as they were.
    final composer = tester.state<ComposerState>(find.byType(Composer));
    c.read(onlineProvider.notifier).set(false);
    await settle(tester);
    expect(find.text('half a thought'), findsOneWidget);
    c.read(onlineProvider.notifier).set(true);
    await settle(tester);
    expect(find.text('half a thought'), findsOneWidget);
    expect(tester.state<ComposerState>(find.byType(Composer)), same(composer));
    expect(tester.takeException(), isNull);
    await close(tester);
  });

  testWidgets('an unsent draft is there again when August is opened again', (
    tester,
  ) async {
    final c = await open(tester);
    await tester.enterText(find.byType(EditableText), 'still deciding');
    await settle(tester);
    expect(c.read(draftProvider), 'still deciding');
    // August closed and opened again (the same kept state).
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpWidget(
      UncontrolledProviderScope(container: c, child: const AugustApp()),
    );
    await settle(tester);
    expect(find.text('still deciding'), findsOneWidget);
    // Sent: the draft goes.
    await tester.tap(
      find.byWidgetPredicate((w) => w is VIconView && w.icon == VIcon.send),
    );
    await settle(tester);
    expect(c.read(draftProvider), isEmpty);
    expect(tester.takeException(), isNull);
    await close(tester);
  });

  testWidgets('the decoy chat never shows the real draft', (tester) async {
    final c = await open(tester);
    await tester.enterText(find.byType(EditableText), 'for her eyes only');
    await settle(tester);
    c
        .read(sessionProvider.notifier)
        .set(c.read(sessionProvider).copyWith(decoy: true));
    await settle(tester);
    expect(find.text('for her eyes only'), findsNothing);
    expect(c.read(draftProvider), 'for her eyes only');
    await close(tester);
  });
}
