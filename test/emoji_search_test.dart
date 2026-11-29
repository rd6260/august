import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:august/app/app.dart';
import 'package:august/data/models.dart';
import 'package:august/data/providers.dart';
import 'package:august/features/common/emoji_data.dart';
import 'package:august/features/common/emoji_words.dart';

/// Search in the reaction sheet: by name or what people type, best first.
void main() {
  test('every emoji in the sheet can be found', () {
    for (final (_, emoji) in emojiCategories) {
      for (final e in emoji) {
        expect(emojiWords[e], isNotNull, reason: e);
      }
    }
  });

  test('whole words first, then starts, then contains; all words count', () {
    expect(searchEmoji('lol').take(4), containsAll(['😆', '🤣', '😂']));
    expect(searchEmoji('love'), contains('❤️'));
    // "red heart": only what has both.
    expect(searchEmoji('red heart').first, '❤️');
    expect(searchEmoji('red heart'), isNot(contains('💙')));
    // A start of a word finds it too, after whole words.
    expect(searchEmoji('pizz'), ['🍕']);
    expect(searchEmoji('CAT'), contains('🐱'));
    expect(searchEmoji('  '), isEmpty);
    expect(searchEmoji('qwxzy'), isEmpty);
  });

  testWidgets('typing in the sheet shows matches; a tap reacts', (t) async {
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
    final m = c
        .read(messagesProvider)
        .lastWhere((m) => m.body is TextBody && m.reactions.isEmpty);
    await t.longPress(find.text((m.body as TextBody).text).last);
    await frames();
    await t.tap(find.bySemanticsLabel('More reactions'));
    await frames();
    await t.enterText(find.byType(EditableText).last, 'pizza');
    await frames();
    expect(find.text('Smileys'), findsNothing);
    expect(find.text('🍕'), findsOneWidget);
    await t.tap(find.text('🍕'));
    await frames();
    expect(
      c
          .read(messagesProvider)
          .firstWhere((x) => x.id == m.id)
          .reactions
          .single
          .emoji,
      '🍕',
    );
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(seconds: 5));
  });
}
