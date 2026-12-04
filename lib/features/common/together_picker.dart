import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/v_text.dart';
import '../../core/widgets/v_buttons.dart';
import '../../core/widgets/v_glass.dart';
import '../../core/widgets/v_ink.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/together.dart';

/// Picks the day you two got together: a day, month and year wheel (none
/// later than today), and what it comes to under it ("2 years 14 days").
class TogetherPicker extends StatelessWidget {
  const TogetherPicker({super.key, required this.day, required this.onChanged});

  final DateTime day;
  final ValueChanged<DateTime> onChanged;

  @override
  Widget build(BuildContext context) {
    final ink = VInk.of(context);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 180,
          child: CupertinoTheme(
            data: CupertinoThemeData(
              textTheme: CupertinoTextThemeData(
                dateTimePickerTextStyle: VText.inter(19).copyWith(color: ink),
              ),
            ),
            child: CupertinoDatePicker(
              mode: CupertinoDatePickerMode.date,
              dateOrder: DatePickerDateOrder.dmy,
              initialDateTime: day.isAfter(today) ? today : day,
              maximumDate: today,
              minimumYear: 1950,
              maximumYear: today.year,
              onDateTimeChanged: (d) =>
                  onChanged(DateTime(d.year, d.month, d.day)),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          '${daysTogether(day)} days · ${togetherSpan(day)}',
          textAlign: TextAlign.center,
          style: VText.secondary.copyWith(color: ink.withValues(alpha: 0.6)),
        ),
      ],
    );
  }
}

/// Settings › Together since: changes the day, for both of you, or goes
/// back to the day you paired.
Future<void> editTogether(BuildContext context, WidgetRef ref) async {
  final set = ref.read(togetherProvider);
  DateTime day = set ?? ref.read(togetherSinceProvider);
  final pick = await showVSheet<({DateTime? day})>(
    context,
    title: 'Together since',
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TogetherPicker(day: day, onChanged: (d) => setState(() => day = d)),
          const SizedBox(height: 16),
          VButton.primary(
            'Save',
            onPressed: () => Navigator.of(context).pop((day: day)),
          ),
          if (set != null) ...[
            const SizedBox(height: 8),
            VButton.ghost(
              'Count from the day you paired',
              onPressed: () => Navigator.of(context).pop((day: null)),
            ),
          ],
        ],
      ),
    ),
  );
  if (pick == null) return;
  ref.read(togetherProvider.notifier).set(pick.day);
  if (pick.day == set) return;
  // In the chat, as a theme change is: "You changed …", by name on theirs.
  ref
      .read(messagesProvider.notifier)
      .send(
        SystemBody(
          SystemKind.together,
          pick.day == null
              ? 'You set your days together to count from the day you paired'
              : 'You set the day you got together to ${togetherDate(pick.day!)}',
        ),
      );
}
