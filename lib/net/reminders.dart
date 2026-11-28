import 'package:flutter_local_notifications/flutter_local_notifications.dart'
    hide Message, Person;
import 'package:timezone/timezone.dart' as tz;

import '../core/theme/v_colors.dart';
import '../data/models.dart';

/// Reminders' notifications: each phone schedules its own for when a
/// reminder comes due, with Android's alarm manager, so it rings even with
/// August closed (or after a restart). Works from any isolate: the app,
/// and the push handler when a reminder arrives in the background.
abstract final class Reminders {
  static final _local = FlutterLocalNotificationsPlugin();

  /// Their own channel, at the top: heads-up, sound, on the lock screen.
  static const channel = AndroidNotificationChannel(
    'reminders',
    'Reminders',
    description: 'Reminders you set for each other, when they come due',
    importance: Importance.max,
  );

  /// The notification id for the reminder in message [id]: the same on
  /// every run and in every isolate (FNV-1a), clear of the messages' and
  /// moments' (1 and 2).
  static int idOf(String id) {
    var h = 0x811c9dc5;
    for (final c in id.codeUnits) {
      h = ((h ^ c) * 0x01000193) & 0x7fffffff;
    }
    return 1000 + h % 0x3fffffff;
  }

  /// Rings [r] (the reminder in message [id]) at its time, saying who set
  /// it ([from]: "you", or the partner's name). A time already past, or a
  /// phone that can't schedule (Linux, tests), does nothing.
  static Future<void> schedule(
    String id,
    ReminderBody r, {
    required String from,
  }) async {
    if (!r.at.isAfter(DateTime.now())) return;
    final when = tz.TZDateTime.from(r.at.toUtc(), tz.UTC);
    final details = _details(r, from: from);
    final title = '⏰ ${r.title}';
    final body = r.note.isEmpty ? 'A reminder from $from' : r.note;
    try {
      await _local.zonedSchedule(
        id: idOf(id),
        title: title,
        body: body,
        scheduledDate: when,
        notificationDetails: details,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      );
    } on Object {
      try {
        // No exact alarms allowed: within a few minutes, then.
        await _local.zonedSchedule(
          id: idOf(id),
          title: title,
          body: body,
          scheduledDate: when,
          notificationDetails: details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        );
      } on Object {
        // Nothing to schedule with: the chat still says it when it's due.
      }
    }
  }

  /// Takes back the reminder in message [id] (deleted).
  static Future<void> cancel(String id) async {
    try {
      await _local.cancel(id: idOf(id));
    } on Object {
      // Nothing scheduled here.
    }
  }

  /// Big and to the front: the title, then the note in full, on the
  /// reminders channel as an alarm-like reminder, on the lock screen too.
  static NotificationDetails _details(ReminderBody r, {required String from}) {
    final at =
        '${r.at.hour.toString().padLeft(2, '0')}:'
        '${r.at.minute.toString().padLeft(2, '0')}';
    return NotificationDetails(
      android: AndroidNotificationDetails(
        channel.id,
        channel.name,
        channelDescription: channel.description,
        icon: 'ic_notification',
        importance: Importance.max,
        priority: Priority.max,
        category: AndroidNotificationCategory.reminder,
        visibility: NotificationVisibility.public,
        color: VColors.notifyAccent,
        ticker: r.title,
        styleInformation: BigTextStyleInformation(
          r.note.isEmpty ? 'A reminder from $from' : r.note,
          contentTitle: '⏰ ${r.title}',
          summaryText: 'Reminder · $at · from $from',
        ),
      ),
    );
  }
}
