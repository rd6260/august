import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/icons/v_icons.dart';
import '../../core/theme/v_text.dart';
import '../../core/widgets/v_buttons.dart';
import '../../core/widgets/v_glass.dart';
import '../../core/widgets/v_ink.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../net/reminders.dart';
import '../common/parts.dart';

// Reminders: set from the + menu with a title, a note and a time. Sent,
// they're a card in the chat on both phones, and each phone rings for them
// when they're due (a notification on its own loud channel) and adds a
// "now" card at the bottom of the chat.

/// When a reminder is, as people say it: "Today 18:00", "Tomorrow 09:30",
/// "Fri 28 Nov 18:00" (with the year when it isn't this one).
String reminderWhen(DateTime at, {DateTime? now}) {
  final n = now ?? DateTime.now();
  final time =
      '${at.hour.toString().padLeft(2, '0')}:'
      '${at.minute.toString().padLeft(2, '0')}';
  final day = DateTime(at.year, at.month, at.day);
  final today = DateTime(n.year, n.month, n.day);
  final diff = day.difference(today).inDays;
  if (diff == 0) return 'Today $time';
  if (diff == 1) return 'Tomorrow $time';
  if (diff == -1) return 'Yesterday $time';
  const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  final year = at.year == n.year ? '' : ' ${at.year}';
  return '${days[at.weekday - 1]} ${at.day} ${months[at.month - 1]}$year $time';
}

/// The sheet for a new reminder: what, a note, and when. The reminder, or
/// null if it was closed.
Future<ReminderBody?> showReminderSheet(BuildContext context) {
  final title = TextEditingController();
  final note = TextEditingController();
  return showVSheet<ReminderBody>(
    context,
    title: 'Reminder',
    builder: (context) => _ReminderForm(title: title, note: note),
  ).whenComplete(() {
    title.dispose();
    note.dispose();
  });
}

class _ReminderForm extends StatefulWidget {
  const _ReminderForm({required this.title, required this.note});

  final TextEditingController title;
  final TextEditingController note;

  @override
  State<_ReminderForm> createState() => _ReminderFormState();
}

class _ReminderFormState extends State<_ReminderForm> {
  /// Picked from a chip, so the wheel jumps there too.
  int _jumps = 0;
  late DateTime _at = _soon(const Duration(hours: 1));

  /// [d] from now, on the next whole five minutes.
  static DateTime _soon(Duration d) {
    final t = DateTime.now().add(d);
    final up = (5 - t.minute % 5) % 5;
    return DateTime(t.year, t.month, t.day, t.hour, t.minute + up);
  }

  static DateTime _next(int hour) {
    final n = DateTime.now();
    final today = DateTime(n.year, n.month, n.day, hour);
    return today.isAfter(n) ? today : today.add(const Duration(days: 1));
  }

  void _jump(DateTime at) => setState(() {
    _at = at;
    _jumps++;
  });

  @override
  Widget build(BuildContext context) {
    final ink = VInk.of(context);
    final now = DateTime.now();
    final ready =
        widget.title.text.trim().isNotEmpty &&
        _at.isAfter(now.add(const Duration(seconds: 30)));
    final quick = <(String, DateTime)>[
      ('In an hour', _soon(const Duration(hours: 1))),
      ('Tonight 21:00', _next(21)),
      ('Tomorrow 09:00', DateTime(now.year, now.month, now.day + 1, 9)),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        VTextField(
          controller: widget.title,
          placeholder: 'What to remember',
          autofocus: true,
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 10),
        VTextField(
          controller: widget.note,
          placeholder: 'A note (optional)',
          maxLines: 3,
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (label, at) in quick)
              VPill(
                label,
                fill: at == _at ? VFill.filled : VFill.outline,
                onTap: () => _jump(at),
              ),
          ],
        ),
        const SizedBox(height: 6),
        SizedBox(
          height: 160,
          child: CupertinoTheme(
            data: CupertinoThemeData(
              textTheme: CupertinoTextThemeData(
                dateTimePickerTextStyle: VText.inter(19).copyWith(color: ink),
              ),
            ),
            child: CupertinoDatePicker(
              key: ValueKey(_jumps),
              initialDateTime: _at,
              minimumDate: DateTime(
                now.year,
                now.month,
                now.day,
                now.hour,
                now.minute,
              ),
              use24hFormat: true,
              onDateTimeChanged: (at) => setState(() => _at = at),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          reminderWhen(_at),
          textAlign: TextAlign.center,
          style: VText.secondary.copyWith(color: ink.withValues(alpha: 0.6)),
        ),
        const SizedBox(height: 14),
        VButton.primary(
          'Set reminder',
          enabled: ready,
          onPressed: () => Navigator.of(context).pop(
            ReminderBody(
              title: widget.title.text.trim(),
              note: widget.note.text.trim(),
              at: _at,
            ),
          ),
        ),
      ],
    );
  }
}

/// A reminder in the chat. Set, it's one quiet line like the chat's other
/// notes ("Reminder set: Tomorrow 09:00"); a tap opens it into the full
/// card, in the call cards' manner (a dashed card with the bell and when,
/// then what, the note, and who set it), and another folds it back. Come
/// due, its "now" card is that full card, open from the start.
class ReminderCard extends StatefulWidget {
  const ReminderCard(this.m, {super.key, required this.partner});

  final Message m;
  final String partner;

  @override
  State<ReminderCard> createState() => _ReminderCardState();
}

class _ReminderCardState extends State<ReminderCard> {
  bool _open = false;

  ReminderBody get _r => widget.m.body as ReminderBody;

  @override
  Widget build(BuildContext context) {
    final r = _r;
    final open = r.due || _open;
    return Semantics(
      button: !r.due,
      label: r.due
          ? 'Reminder now: ${r.title}'
          : 'Reminder set for ${reminderWhen(r.at)}: ${r.title}',
      child: GestureDetector(
        onTap: r.due ? null : () => setState(() => _open = !_open),
        child: AnimatedSize(
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            child: open
                ? KeyedSubtree(key: const ValueKey('card'), child: _card())
                : KeyedSubtree(key: const ValueKey('line'), child: _line()),
          ),
        ),
      ),
    );
  }

  Widget _line() => SystemPill(
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const VIconView(VIcon.bell, size: 15),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            'Reminder set: ${reminderWhen(_r.at)}',
            textAlign: TextAlign.center,
          ),
        ),
      ],
    ),
  );

  Widget _card() {
    final r = _r;
    final ink = VInk.of(context);
    final set = widget.m.fromMe ? 'you' : widget.partner;
    return SystemPill(
      dashed: true,
      radius: 16,
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 290),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const VIconView(VIcon.bell, size: 16),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    r.due
                        ? 'Reminder · now'
                        : 'Reminder · ${reminderWhen(r.at)}',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(r.title, style: VText.inter(14, weight: 600)),
            if (r.note.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(r.note, style: VText.inter(12, weight: 300, height: 1.35)),
            ],
            const SizedBox(height: 4),
            Text(
              r.due
                  ? 'For ${reminderWhen(r.at)} · set by $set'
                  : 'Set by $set · ${hhmm(widget.m.at)}',
              style: VText.inter(
                11,
                weight: 300,
              ).copyWith(color: ink.withValues(alpha: 0.6)),
            ),
          ],
        ),
      ),
    );
  }
}

/// Schedules and cancels reminders' notifications on this phone; a test
/// can swap it for one that records.
class ReminderAlarms {
  const ReminderAlarms();

  Future<void> schedule(String id, ReminderBody r, {required String from}) =>
      Reminders.schedule(id, r, from: from);

  Future<void> cancel(String id) => Reminders.cancel(id);
}

final reminderAlarmsProvider = Provider<ReminderAlarms>(
  (ref) => const ReminderAlarms(),
);

/// Keeps this phone's reminders: each one still to come has its
/// notification scheduled (again on every launch: the same id, so it just
/// replaces itself), a deleted one is taken back, and when one comes due
/// (now, or while August was closed) its "now" card is added at the bottom
/// of the chat, once. Lives in the shell, beside the other listeners.
class ReminderWatch extends ConsumerStatefulWidget {
  const ReminderWatch({super.key});

  @override
  ConsumerState<ReminderWatch> createState() => _ReminderWatchState();
}

class _ReminderWatchState extends ConsumerState<ReminderWatch> {
  Timer? _next;
  final _scheduled = <String>{};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  @override
  void dispose() {
    _next?.cancel();
    super.dispose();
  }

  void _check() {
    if (!mounted || ref.read(sessionProvider).decoy) return;
    final messages = ref.read(messagesProvider);
    final partner = ref.read(pairingProvider).partner.name;
    final alarms = ref.read(reminderAlarmsProvider);
    final now = DateTime.now();
    final shown = {
      for (final m in messages)
        if (m.body case ReminderBody(due: true, :final of?)) of,
    };
    final live = <String>{};
    DateTime? soonest;
    for (final m in messages) {
      if (m.body case final ReminderBody r when !r.due) {
        live.add(m.id);
        if (r.at.isAfter(now)) {
          if (_scheduled.add(m.id)) {
            unawaited(
              alarms.schedule(m.id, r, from: m.fromMe ? 'you' : partner),
            );
          }
          soonest = soonest == null || r.at.isBefore(soonest) ? r.at : soonest;
        } else if (!shown.contains(m.id)) {
          unawaited(HapticFeedback.heavyImpact());
          ref
              .read(messagesProvider.notifier)
              .addLocal(
                Message(
                  id: 'due-${m.id}',
                  fromMe: m.fromMe,
                  at: now,
                  body: ReminderBody(
                    title: r.title,
                    note: r.note,
                    at: r.at,
                    due: true,
                    of: m.id,
                  ),
                ),
              );
        }
      }
    }
    // Deleted here: no notification for it.
    for (final id in _scheduled.difference(live).toList()) {
      _scheduled.remove(id);
      unawaited(alarms.cancel(id));
    }
    _next?.cancel();
    if (soonest != null) {
      final wait = soonest.difference(DateTime.now());
      _next = Timer(
        Duration(milliseconds: math.max(0, wait.inMilliseconds) + 200),
        _check,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(messagesProvider, (_, _) => _check());
    return const SizedBox.shrink();
  }
}
