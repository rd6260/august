import 'package:flutter/widgets.dart';

import '../../core/theme/v_text.dart';
import 'parts.dart';

const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// When [t] was, the way "last seen …" says it: "14:32" today,
/// "yesterday 22:10", "Fri 22:10" this week, then "4 Dec" (and the year
/// when it isn't this one).
String lastSeenWhen(DateTime t, {DateTime? now}) {
  final n = now ?? DateTime.now();
  final today = DateTime(n.year, n.month, n.day);
  final day = DateTime(t.year, t.month, t.day);
  final ago = today.difference(day).inDays;
  if (ago <= 0) return hhmm(t);
  if (ago == 1) return 'yesterday ${hhmm(t)}';
  if (ago < 7) return '${_days[t.weekday - 1]} ${hhmm(t)}';
  final date = '${t.day} ${_months[t.month - 1]}';
  return t.year == n.year ? date : '$date ${t.year}';
}

/// [text] with its numbers in the dot-matrix face, like every time in the
/// chat, and its words in [style].
class DotNumbers extends StatelessWidget {
  const DotNumbers(this.text, {super.key, required this.style});

  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final dots = VText.doto(style.fontSize ?? 13, weight: 700);
    return Text.rich(
      TextSpan(
        children: [
          for (final m in RegExp(r'[0-9:]+|[^0-9:]+').allMatches(text))
            TextSpan(
              text: m[0],
              style: RegExp(r'^[0-9:]+$').hasMatch(m[0]!) ? dots : null,
            ),
        ],
      ),
      style: style,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}
