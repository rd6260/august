import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:august/app/app.dart';
import 'package:august/core/icons/v_icons.dart';
import 'package:august/data/models.dart';
import 'package:august/data/providers.dart';
import 'package:august/features/chat/reminder.dart';

/// Records what would be scheduled with Android's alarms.
class _Alarms extends ReminderAlarms {
  final scheduled = <String>[];
  final cancelled = <String>[];

  @override
  Future<void> schedule(
    String id,
    ReminderBody r, {
    required String from,
  }) async => scheduled.add('$id:$from');

  @override
  Future<void> cancel(String id) async => cancelled.add(id);
}

/// Reminders: set from the + menu, a card in the chat, rung on each phone,
/// and a "now" card when they come due.
void main() {
  group('reminderWhen', () {
    final now = DateTime(2026, 11, 28, 12);
    test('says today, tomorrow, or the day', () {
      expect(reminderWhen(DateTime(2026, 11, 28, 18), now: now), 'Today 18:00');
      expect(
        reminderWhen(DateTime(2026, 11, 29, 9, 5), now: now),
        'Tomorrow 09:05',
      );
      expect(
        reminderWhen(DateTime(2026, 12, 4, 18, 30), now: now),
        'Fri 4 Dec 18:30',
      );
      expect(
        reminderWhen(DateTime(2027, 1, 4, 8), now: now),
        'Mon 4 Jan 2027 08:00',
      );
    });
  });

  Future<(ProviderContainer, _Alarms)> open(WidgetTester t) async {
    t.view.physicalSize = const Size(1170, 2532);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final alarms = _Alarms();
    final c = ProviderContainer(
      overrides: [reminderAlarmsProvider.overrideWithValue(alarms)],
    );
    addTearDown(c.dispose);
    c
        .read(sessionProvider.notifier)
        .set(c.read(sessionProvider).copyWith(locked: false));
    await t.pumpWidget(
      UncontrolledProviderScope(container: c, child: const AugustApp()),
    );
    await frames(t);
    return (c, alarms);
  }

  testWidgets('set from the + menu: a card for both, and it rings here', (
    t,
  ) async {
    final (c, alarms) = await open(t);
    await t.tap(
      find.byWidgetPredicate((w) => w is VIconView && w.icon == VIcon.plus),
    );
    await frames(t);
    await t.tap(find.text('Reminder'));
    await frames(t);
    // The sheet's title field (the composer's is first in the tree; the
    // sheet's two come last: title, then note).
    final fields = find.byType(EditableText);
    await t.enterText(
      fields.at(fields.evaluate().length - 2),
      'Book the train',
    );
    await t.tap(find.text('Tomorrow 09:00'));
    await frames(t);
    await t.tap(find.text('Set reminder'));
    await frames(t);

    final last = c.read(messagesProvider).last;
    final r = last.body as ReminderBody;
    expect(last.fromMe, isTrue);
    expect(r.title, 'Book the train');
    expect(r.at.hour, 9);
    // In the chat, one line; a tap opens the card.
    expect(find.text('Reminder set: Tomorrow 09:00'), findsOneWidget);
    expect(find.text('Book the train'), findsNothing);
    await t.tap(find.text('Reminder set: Tomorrow 09:00'));
    await frames(t);
    expect(find.text('Book the train'), findsOneWidget);
    expect(find.textContaining('Reminder · Tomorrow 09:00'), findsOneWidget);
    expect(alarms.scheduled, contains('${last.id}:you'));
    expect(t.takeException(), isNull);
    await close(t);
  });

  testWidgets('come due, a "now" card at the bottom, once', (t) async {
    final (c, alarms) = await open(t);
    final n = c.read(messagesProvider.notifier);
    // One of hers, its time already past (set while August was closed).
    n.addLocal(
      Message(
        id: 'r1',
        fromMe: false,
        at: DateTime.now().subtract(const Duration(hours: 2)),
        body: ReminderBody(
          title: 'Call mum',
          note: 'Her birthday',
          at: DateTime.now().subtract(const Duration(minutes: 1)),
        ),
      ),
    );
    await frames(t);
    n.addLocal(
      Message(
        id: 'other',
        fromMe: true,
        at: DateTime.now(),
        body: const TextBody('a message after it'),
      ),
    );
    await frames(t);
    final due = c
        .read(messagesProvider)
        .where((m) => m.body is ReminderBody && (m.body as ReminderBody).due);
    expect(due.length, 1);
    expect((due.single.body as ReminderBody).of, 'r1');
    expect(find.text('Reminder · now'), findsOneWidget);
    // Past: nothing to schedule for it.
    expect(alarms.scheduled.where((s) => s.startsWith('r1')), isEmpty);
    expect(t.takeException(), isNull);
    await close(t);
  });

  testWidgets('deleted, its notification is taken back', (t) async {
    final (c, alarms) = await open(t);
    final n = c.read(messagesProvider.notifier);
    n.addLocal(
      Message(
        id: 'r2',
        fromMe: true,
        at: DateTime.now(),
        body: ReminderBody(
          title: 'Dinner',
          at: DateTime.now().add(const Duration(days: 1)),
        ),
      ),
    );
    await frames(t);
    expect(alarms.scheduled, contains('r2:you'));
    n.delete('r2');
    await frames(t);
    expect(alarms.cancelled, contains('r2'));
    await close(t);
  });
}

Future<void> frames(WidgetTester t) async {
  for (var i = 0; i < 14; i++) {
    await t.pump(const Duration(milliseconds: 50));
  }
}

Future<void> close(WidgetTester t) async {
  await t.pumpWidget(const SizedBox.shrink());
  await t.pump(const Duration(seconds: 5));
}
