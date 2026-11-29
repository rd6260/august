import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:august/app/app.dart';
import 'package:august/app/router.dart';
import 'package:august/core/theme/v_colors.dart';
import 'package:august/data/models.dart';
import 'package:august/data/providers.dart';
import 'package:august/data/stats.dart';
import 'package:august/features/space/stats_page.dart';

/// Space › Us: the two of you in numbers, from the chat.
void main() {
  final now = DateTime(2026, 11, 29, 20);
  var n = 0;
  Message msg(int daysAgo, bool me, Body b, {int hour = 21}) => Message(
    id: 'm${n++}',
    fromMe: me,
    at: DateTime(now.year, now.month, now.day - daysAgo, hour),
    body: b,
  );
  const hi = TextBody('hi');

  test('a streak: days in a row you both talked; today until it ends', () {
    final s = Stats.of([
      // Five days ago only you: breaks the run behind it.
      msg(5, true, hi),
      // 4, 3, 2, 1 days ago: both.
      for (final d in [4, 3, 2, 1]) ...[msg(d, true, hi), msg(d, false, hi)],
      // Today only them so far.
      msg(0, false, hi),
    ], now: now);
    expect(s.streak, 4, reason: "today isn't won yet, yesterday's stands");
    expect(s.talkedToday, isFalse);
    expect(s.todayTheirs, 1);
    final won = Stats.of([
      for (final d in [2, 1, 0]) ...[msg(d, true, hi), msg(d, false, hi)],
    ], now: now);
    expect(won.streak, 3);
    expect(won.talkedToday, isTrue);
  });

  test('the best streak is remembered after one breaks', () {
    final s = Stats.of([
      for (final d in [20, 19, 18, 17, 16]) ...[
        msg(d, true, hi),
        msg(d, false, hi),
      ],
      for (final d in [1, 0]) ...[msg(d, true, hi), msg(d, false, hi)],
    ], now: now);
    expect(s.streak, 2);
    expect(s.bestStreak, 5);
  });

  test('the rest: firsts, emoji, the busy hour, calls, moments, media', () {
    final s = Stats.of([
      msg(2, false, const TextBody('morning ❤️❤️'), hour: 8),
      msg(2, true, const TextBody('hey 😂'), hour: 9),
      msg(1, true, const TextBody('❤️'), hour: 22),
      msg(1, false, const MomentBody(VMoment.hug), hour: 22),
      msg(1, true, const MomentBody(VMoment.hug), hour: 22),
      msg(1, false, const MomentBody(VMoment.kiss), hour: 22),
      msg(
        0,
        true,
        const PhotoBody([Media(id: 'a', art: 1), Media(id: 'b', art: 2)]),
      ),
      msg(
        0,
        false,
        const CallBody(
          video: false,
          outcome: CallOutcome.answered,
          length: Duration(minutes: 12),
        ),
      ),
      msg(0, false, const CallBody(video: true, outcome: CallOutcome.missed)),
      msg(
        0,
        false,
        const VoiceBody(length: Duration(seconds: 30), wave: [0.5]),
      ),
    ], now: now);
    expect(s.topEmoji, '❤️');
    // Theirs: two hearts; yours: a heart and a laugh, the heart first.
    expect(s.topEmojiTheirs, '❤️');
    expect(s.topEmojiMine, anyOf('😂', '❤️'));
    expect(s.busiestHour, 22);
    expect(s.firstTheirs, 1, reason: 'day 2: they started');
    expect(s.firstMine, 2, reason: 'day 1 and today: you');
    expect(s.calls, const Duration(minutes: 12));
    expect(s.longestCall, const Duration(minutes: 12));
    expect(s.topMoment, VMoment.hug);
    expect(s.moments[VMoment.hug], 2);
    expect(s.momentsMine[VMoment.hug], 1);
    expect(s.momentsTheirs[VMoment.kiss], 1);
    expect(s.photos, 2);
    expect(s.voice, const Duration(seconds: 30));
    // Calls aren't messages.
    expect(s.messages, 8);
  });

  test('the week: each day, oldest first, and its hours', () {
    final s = Stats.of([
      msg(0, true, hi, hour: 9),
      msg(0, false, hi, hour: 9),
      msg(2, false, hi, hour: 23),
      msg(9, true, hi),
    ], now: now);
    expect(s.week.length, 7);
    expect(s.week.last.total, 2);
    expect(s.week.last.hours[9], 2);
    expect(s.week[4].theirs, 1);
    expect(s.week[4].hours[23], 1);
    expect(
      s.week.fold(0, (a, d) => a + d.total),
      3,
      reason: '9 days ago is out',
    );
  });

  testWidgets('Space shows the card; it opens every stat', (t) async {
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
    for (var i = 0; i < 12; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(find.byType(UsCard), findsOneWidget);
    expect(find.text('day streak'), findsOneWidget);
    await t.tap(find.text('All stats'));
    for (var i = 0; i < 12; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(find.byType(StatsPage), findsOneWidget);
    expect(find.text('Favourite emoji'), findsOneWidget);
    // One for each of you.
    expect(find.text('You'), findsWidgets);
    // Moments: a tap shows each kind, and who sent how many.
    await t.tap(find.text('Moments'));
    for (var i = 0; i < 12; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(find.text('Altogether'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(seconds: 5));
  });
}
