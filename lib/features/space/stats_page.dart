import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/icons/v_icons.dart';
import '../../core/theme/v_colors.dart';
import '../../core/theme/v_palette.dart';
import '../../core/theme/v_text.dart';
import '../../core/widgets/v_buttons.dart';
import '../../core/widgets/v_glass.dart';
import '../../core/widgets/v_ink.dart';
import '../../core/widgets/v_surface.dart';
import '../../data/providers.dart';
import '../../data/stats.dart';
import '../common/overlay.dart';
import '../../core/widgets/v_page.dart';

/// The two of you in numbers, from the chat on this phone. Empty in the
/// decoy chat.
final statsProvider = Provider<Stats>((ref) {
  if (ref.watch(sessionProvider).decoy) return Stats.of(const []);
  return Stats.of(ref.watch(messagesProvider));
});

/// Days since you paired, counting today.
int _together(DateTime since) {
  final now = DateTime.now();
  return DateTime(
        now.year,
        now.month,
        now.day,
      ).difference(DateTime(since.year, since.month, since.day)).inDays +
      1;
}

/// Space's "Us" card: the streak, today, and days together; it opens the
/// rest.
class UsCard extends ConsumerWidget {
  const UsCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(statsProvider);
    final since = ref.watch(pairingProvider.select((p) => p.since));
    final ink = VInk.of(context);
    return VGlass(
      radius: 22,
      tint: VPalette.of(context).glassCard,
      child: VTappable(
        onTap: () => pushPage<void>(context, (_) => const StatsPage()),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 12, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: Text('Us', style: VText.rowTitle)),
                  Text(
                    'All stats',
                    style: VText.secondary.copyWith(
                      color: ink.withValues(alpha: 0.55),
                    ),
                  ),
                  const SizedBox(width: 4),
                  VIconView(
                    VIcon.chevron,
                    size: 18,
                    color: ink.withValues(alpha: 0.5),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _Figure(
                      value: '${s.streak}',
                      lead: s.streak > 0 ? '🔥' : null,
                      label: s.streak == 1 ? 'day streak' : 'day streak',
                      dim: s.streak > 0 && !s.talkedToday,
                    ),
                  ),
                  Expanded(
                    child: _Figure(value: '${s.today}', label: 'today'),
                  ),
                  Expanded(
                    child: _Figure(
                      value: '${_together(since)}',
                      label: 'days together',
                    ),
                  ),
                ],
              ),
              if (s.streak > 0 && !s.talkedToday) ...[
                const SizedBox(height: 10),
                Text(
                  'Talk today to keep the streak going',
                  style: VText.secondary.copyWith(
                    color: ink.withValues(alpha: 0.6),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// A number over its label, the number in the dot face.
class _Figure extends StatelessWidget {
  const _Figure({
    required this.value,
    required this.label,
    this.lead,
    this.dim = false,
  });

  final String value;
  final String label;
  final String? lead;

  /// Not yet won today: drawn a little faded.
  final bool dim;

  @override
  Widget build(BuildContext context) {
    final ink = VInk.of(context);
    return Opacity(
      opacity: dim ? 0.55 : 1,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (lead case final l?) ...[
                Text(l, style: const TextStyle(fontSize: 20)),
                const SizedBox(width: 4),
              ],
              Flexible(
                child: Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: VText.doto(28, weight: 900, height: 1.1),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: VText.secondary.copyWith(color: ink.withValues(alpha: 0.6)),
          ),
        ],
      ),
    );
  }
}

/// Everything: the streak, then tiles of the rest, two to a row.
class StatsPage extends ConsumerWidget {
  const StatsPage({super.key});

  static String _hours(Duration d) {
    if (d.inMinutes < 1) return '${d.inSeconds}s';
    if (d.inHours < 1) return '${d.inMinutes}m';
    return '${d.inHours}h ${d.inMinutes % 60}m';
  }

  static String _hour(int h) {
    final h12 = h % 12 == 0 ? 12 : h % 12;
    return '$h12 ${h < 12 ? 'am' : 'pm'}';
  }

  static String _pct(int part, int whole) =>
      whole == 0 ? '–' : '${(part * 100 / whole).round()}%';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(statsProvider);
    final pairing = ref.watch(pairingProvider);
    final partner = pairing.partner.name.isEmpty
        ? 'Them'
        : pairing.partner.name;
    final ink = VInk.of(context);
    final firsts = s.firstMine + s.firstTheirs;
    final tiles = <Widget>[
      _Tile(
        label: 'Today',
        value: '${s.today}',
        sub: 'You ${s.todayMine} · $partner ${s.todayTheirs}',
      ),
      _Tile(
        label: 'Messages',
        value: '${s.messages}',
        sub: 'You ${s.messagesMine} · $partner ${s.messagesTheirs}',
        split: s.messages == 0 ? null : s.messagesMine / s.messages,
      ),
      _Tile(
        label: 'Days together',
        value: '${_together(pairing.since)}',
        sub: 'Talked on ${s.daysTalked}',
      ),
      _Tile(
        label: 'Photos & videos',
        value: '${s.photos + s.videos}',
        sub: '${s.photos} photos · ${s.videos} videos',
      ),
      _Tile(label: 'Voice notes', value: _hours(s.voice), sub: 'of listening'),
      _Tile(
        label: 'On calls',
        value: _hours(s.calls),
        sub: s.longestCall == Duration.zero
            ? 'No calls yet'
            : 'Longest ${_hours(s.longestCall)}',
      ),
      _Tile(
        label: 'Favourite emoji',
        value: '',
        sub: 'in texts and reactions',
        // Each of yours side by side, with whose it is under it.
        figure: Row(
          children: [
            Expanded(child: _Fav(s.topEmojiMine, 'You')),
            Expanded(child: _Fav(s.topEmojiTheirs, partner)),
          ],
        ),
      ),
      _Tile(
        label: 'Busiest hour',
        value: s.busiestHour == null ? '–' : _hour(s.busiestHour!),
        sub: 'when you two talk most',
      ),
      _Tile(
        label: 'Says hi first',
        value: s.firstMine >= s.firstTheirs ? 'You' : partner,
        sub:
            'You ${_pct(s.firstMine, firsts)} · '
            '$partner ${_pct(s.firstTheirs, firsts)}',
        split: firsts == 0 ? null : s.firstMine / firsts,
      ),
      _Tile(
        label: 'Moments',
        value: '${s.moments.values.fold(0, (a, b) => a + b)}',
        sub: switch (s.topMoment) {
          final m? => 'Mostly ${m.label.toLowerCase()}s ${m.emoji}',
          null => 'Hugs, kisses and pokes',
        },
        // Each kind, and who sent how many.
        onTap: s.moments.isEmpty
            ? null
            : () => _popup(
                context,
                title: 'Moments',
                child: _MomentsDetail(s, partner: partner),
              ),
      ),
    ];
    return VQuiet(
      child: Stack(
        fit: StackFit.expand,
        children: [
          const VVeil(),
          SafeArea(
            bottom: false,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              children: [
                Row(
                  children: [
                    Semantics(
                      button: true,
                      label: 'Back',
                      child: VCircleButton(
                        icon: VIcon.back,
                        size: 44,
                        onTap: () => Navigator.of(context).pop(),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text('Us', style: VText.doto(28, weight: 700)),
                  ],
                ),
                const SizedBox(height: 16),
                // The streak, large.
                VGlass(
                  radius: 22,
                  tint: VPalette.of(context).glassCard,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
                    child: Row(
                      children: [
                        Text(
                          s.streak > 0 ? '🔥' : '🌱',
                          style: const TextStyle(fontSize: 40),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${s.streak}',
                                style: VText.doto(44, weight: 900, height: 1),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                s.streak == 0
                                    ? 'Message each other today to start a streak'
                                    : s.talkedToday
                                    ? 'days in a row you both talked'
                                    : 'days in a row · talk today to keep it',
                                style: VText.secondary,
                              ),
                            ],
                          ),
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              '${s.bestStreak}',
                              style: VText.doto(22, weight: 700),
                            ),
                            Text(
                              'best',
                              style: VText.secondary.copyWith(
                                color: ink.withValues(alpha: 0.6),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                // The rest, two to a row.
                for (var i = 0; i < tiles.length; i += 2) ...[
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: tiles[i]),
                        const SizedBox(width: 12),
                        Expanded(
                          child: i + 1 < tiles.length
                              ? tiles[i + 1]
                              : const SizedBox.shrink(),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                // The week, and a tapped day by the hour.
                _Activity(s.week),
                const SizedBox(height: 12),
                if (s.firstMessage case final f?)
                  Padding(
                    padding: const EdgeInsets.only(top: 4, left: 4),
                    child: Text(
                      'Counted from ${f.day}/${f.month}/${f.year}, on this '
                      'phone.',
                      style: VText.secondary.copyWith(
                        color: ink.withValues(alpha: 0.55),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// One stat: its name, the figure in the dot face (or an emoji), a line
/// under it, and for a you-and-them figure a thin bar of the split.
class _Tile extends StatelessWidget {
  const _Tile({
    required this.label,
    required this.value,
    required this.sub,
    this.split,
    this.figure,
    this.onTap,
  });

  /// Opens more about it.
  final VoidCallback? onTap;

  /// In place of [value]: a figure of its own.
  final Widget? figure;

  final String label;
  final String value;
  final String sub;

  /// Your share, 0–1 (null: no bar).
  final double? split;

  @override
  Widget build(BuildContext context) {
    final ink = VInk.of(context);
    final tile = VGlass(
      radius: 20,
      tint: VPalette.of(context).glassCard,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: VText.secondary.copyWith(
                color: ink.withValues(alpha: 0.6),
              ),
            ),
            const SizedBox(height: 6),
            if (figure case final f?)
              f
            else
              Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: VText.doto(26, weight: 900, height: 1.15),
              ),
            const Spacer(),
            const SizedBox(height: 6),
            if (split case final p?) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: SizedBox(
                  height: 4,
                  child: Row(
                    children: [
                      Expanded(
                        flex: (p * 1000).round().clamp(1, 999),
                        child: ColoredBox(color: ink),
                      ),
                      Expanded(
                        flex: ((1 - p) * 1000).round().clamp(1, 999),
                        child: ColoredBox(color: ink.withValues(alpha: 0.2)),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 6),
            ],
            Text(
              sub,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: VText.secondary.copyWith(
                fontSize: 12,
                color: ink.withValues(alpha: 0.6),
              ),
            ),
          ],
        ),
      ),
    );
    final tap = onTap;
    if (tap == null) return tile;
    return Semantics(
      button: true,
      child: VTappable(onTap: tap, child: tile),
    );
  }
}

/// One of you and your most-used emoji: the emoji, then whose.
class _Fav extends StatelessWidget {
  const _Fav(this.emoji, this.who);

  final String? emoji;
  final String who;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      emoji == null
          ? Text('–', style: VText.doto(26, weight: 900, height: 1.15))
          : Text(emoji!, style: const TextStyle(fontSize: 30, height: 1.15)),
      const SizedBox(height: 2),
      Text(
        who,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: VText.secondary.copyWith(
          fontSize: 12,
          color: VInk.of(context).withValues(alpha: 0.6),
        ),
      ),
    ],
  );
}

/// A card in the middle of the screen over a dim: [title] and [child],
/// popping in; a tap outside (or its ×) closes it.
Future<void> _popup(
  BuildContext context, {
  required String title,
  required Widget child,
}) => Navigator.of(context, rootNavigator: true).push<void>(
  PageRouteBuilder<void>(
    opaque: false,
    barrierDismissible: true,
    barrierColor: VPalette.of(context).popupScrim,
    transitionDuration: const Duration(milliseconds: 220),
    reverseTransitionDuration: const Duration(milliseconds: 160),
    pageBuilder: (context, _, _) => VQuiet(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: VGlass(
              radius: 26,
              tint: VPalette.of(context).glassSheet,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            title,
                            style: VText.doto(22, weight: 700),
                          ),
                        ),
                        Semantics(
                          button: true,
                          label: 'Close',
                          child: VCircleButton(
                            icon: VIcon.close,
                            size: 36,
                            onTap: () => Navigator.of(context).pop(),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    child,
                    const SizedBox(height: 6),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
    transitionsBuilder: (context, a, _, child) {
      final c = CurvedAnimation(
        parent: a,
        curve: Curves.easeOutBack,
        reverseCurve: Curves.easeInCubic,
      );
      return FadeTransition(
        opacity: a,
        child: ScaleTransition(
          scale: Tween(begin: 0.92, end: 1.0).animate(c),
          child: child,
        ),
      );
    },
  ),
);

/// The moments, in full: each kind with how many each of you sent, and
/// who sent how many altogether.
class _MomentsDetail extends StatelessWidget {
  const _MomentsDetail(this.s, {required this.partner});

  final Stats s;
  final String partner;

  @override
  Widget build(BuildContext context) {
    final ink = VInk.of(context);
    int total(Map<VMoment, int> m) => m.values.fold(0, (a, b) => a + b);
    final quiet = VText.secondary.copyWith(color: ink.withValues(alpha: 0.6));
    Widget row(Widget lead, String label, String mine, String theirs) =>
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              SizedBox(width: 34, child: lead),
              Expanded(child: Text(label, style: VText.inter(15))),
              SizedBox(
                width: 64,
                child: Text(
                  mine,
                  textAlign: TextAlign.right,
                  style: VText.doto(16, weight: 700),
                ),
              ),
              SizedBox(
                width: 64,
                child: Text(
                  theirs,
                  textAlign: TextAlign.right,
                  style: VText.doto(16, weight: 700),
                ),
              ),
            ],
          ),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Whose column is whose.
        Row(
          children: [
            const Spacer(),
            SizedBox(
              width: 64,
              child: Text('You', textAlign: TextAlign.right, style: quiet),
            ),
            SizedBox(
              width: 64,
              child: Text(
                partner,
                textAlign: TextAlign.right,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: quiet,
              ),
            ),
          ],
        ),
        for (final m in s.moments.keys)
          row(
            Text(m.emoji, style: const TextStyle(fontSize: 20)),
            m.label,
            '${s.momentsMine[m] ?? 0}',
            '${s.momentsTheirs[m] ?? 0}',
          ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: SizedBox(
            height: 0.5,
            child: ColoredBox(color: ink.withValues(alpha: 0.15)),
          ),
        ),
        row(
          const SizedBox.shrink(),
          'Altogether',
          '${total(s.momentsMine)}',
          '${total(s.momentsTheirs)}',
        ),
      ],
    );
  }
}

/// Two charts: messages on each of the last seven days (a tap picks a
/// day; today to start), then that day hour by hour.
class _Activity extends StatefulWidget {
  const _Activity(this.week);

  final List<DayActivity> week;

  @override
  State<_Activity> createState() => _ActivityState();
}

class _ActivityState extends State<_Activity> {
  /// The picked day, from the end (0: today).
  var _back = 0;

  static const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  @override
  Widget build(BuildContext context) {
    final week = widget.week;
    if (week.isEmpty) return const SizedBox.shrink();
    final ink = VInk.of(context);
    final quiet = VText.secondary.copyWith(
      fontSize: 12,
      color: ink.withValues(alpha: 0.55),
    );
    final picked = week[week.length - 1 - _back];
    final weekMax = week.fold(0, (a, d) => d.total > a ? d.total : a);
    final hourMax = picked.hours.fold(0, (a, b) => b > a ? b : a);
    String dayName(DayActivity d) => d == week.last
        ? 'Today'
        : d == week[week.length - 2]
        ? 'Yesterday'
        : _days[d.day.weekday - 1];
    Widget card(String title, String trailing, Widget child) => VGlass(
      radius: 20,
      tint: VPalette.of(context).glassCard,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: VText.secondary.copyWith(
                      color: ink.withValues(alpha: 0.6),
                    ),
                  ),
                ),
                Text(trailing, style: VText.doto(15, weight: 700)),
              ],
            ),
            const SizedBox(height: 12),
            child,
          ],
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        card(
          'Last 7 days',
          '${week.fold(0, (a, d) => a + d.total)}',
          SizedBox(
            height: 150,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < week.length; i++)
                  Expanded(
                    child: Semantics(
                      button: true,
                      selected: week.length - 1 - i == _back,
                      label: '${dayName(week[i])}: ${week[i].total} messages',
                      child: VTappable(
                        onTap: () =>
                            setState(() => _back = week.length - 1 - i),
                        child: _Bar(
                          value: week[i].total,
                          max: weekMax,
                          label: dayName(week[i]) == 'Yesterday'
                              ? _days[week[i].day.weekday - 1]
                              : dayName(week[i]) == 'Today'
                              ? 'Today'
                              : dayName(week[i]),
                          picked: week.length - 1 - i == _back,
                          count: true,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        card(
          '${dayName(picked)} by the hour',
          '${picked.total}',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 90,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  child: Row(
                    key: ValueKey(_back),
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (var h = 0; h < 24; h++)
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 1),
                            child: _Fill(
                              f: hourMax == 0 ? 0 : picked.hours[h] / hourMax,
                              color: picked.hours[h] == hourMax && hourMax > 0
                                  ? ink
                                  : ink.withValues(alpha: 0.45),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (final t in ['12a', '6a', '12p', '6p', '12a'])
                    Text(t, style: quiet),
                ],
              ),
              if (picked.total == 0)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text('Nothing said this day', style: quiet),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// A day's bar: its count over it, its name under it; the picked one full
/// ink, the rest faded.
class _Bar extends StatelessWidget {
  const _Bar({
    required this.value,
    required this.max,
    required this.label,
    required this.picked,
    this.count = false,
  });

  final int value;
  final int max;
  final String label;
  final bool picked;
  final bool count;

  @override
  Widget build(BuildContext context) {
    final ink = VInk.of(context);
    final quiet = VText.secondary.copyWith(
      fontSize: 11,
      color: ink.withValues(alpha: picked ? 0.9 : 0.5),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Column(
        children: [
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (count) Text('$value', style: quiet),
                const SizedBox(height: 4),
                Flexible(
                  child: _Fill(
                    f: max == 0 ? 0 : value / max,
                    color: picked ? ink : ink.withValues(alpha: 0.3),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Text(label, maxLines: 1, style: quiet),
        ],
      ),
    );
  }
}

/// A rounded bar filling [f] of the height it's given (a sliver at 0),
/// growing to it.
class _Fill extends StatelessWidget {
  const _Fill({required this.f, required this.color});

  final double f;
  final Color color;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => Align(
      alignment: Alignment.bottomCenter,
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: f),
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
        builder: (context, v, _) => AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          height: (box.maxHeight * v).clamp(3, box.maxHeight).toDouble(),
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(4),
          ),
        ),
      ),
    ),
  );
}
