import 'package:flutter/widgets.dart' show StringCharacters;

import '../core/theme/v_colors.dart';
import 'models.dart';

/// What the two of you add up to, worked out on this phone from the
/// conversation (Space › Us). Nothing leaves the phone for it.
class Stats {
  const Stats({
    required this.streak,
    required this.bestStreak,
    required this.talkedToday,
    required this.todayMine,
    required this.todayTheirs,
    required this.messagesMine,
    required this.messagesTheirs,
    required this.photos,
    required this.videos,
    required this.voice,
    required this.calls,
    required this.longestCall,
    required this.moments,
    required this.momentsMine,
    required this.momentsTheirs,
    required this.topEmoji,
    required this.topEmojiMine,
    required this.topEmojiTheirs,
    required this.busiestHour,
    required this.firstMine,
    required this.firstTheirs,
    required this.daysTalked,
    required this.firstMessage,
    this.week = const [],
  });

  /// The last seven days, oldest first, today last.
  final List<DayActivity> week;

  /// Days in a row you've both sent something, up to today (today counts
  /// once you both have; until then the streak from yesterday still
  /// stands).
  final int streak;
  final int bestStreak;

  /// You've both sent something today.
  final bool talkedToday;
  final int todayMine;
  final int todayTheirs;

  /// Everything sent but the chat's own notes (calls, theme changes).
  final int messagesMine;
  final int messagesTheirs;
  final int photos;
  final int videos;

  /// All voice notes, end to end.
  final Duration voice;

  /// Answered calls, end to end.
  final Duration calls;
  final Duration longestCall;

  /// Each moment sent, both ways, most first.
  final Map<VMoment, int> moments;

  /// Each moment you sent, and each they sent.
  final Map<VMoment, int> momentsMine;
  final Map<VMoment, int> momentsTheirs;

  /// The emoji used most, in texts and reactions (null: none yet).
  final String? topEmoji;

  /// Each of yours: the emoji you use most, and the one they do.
  final String? topEmojiMine;
  final String? topEmojiTheirs;

  /// The hour of the day most messages are sent in (null: none yet).
  final int? busiestHour;

  /// Days each of you sent the day's first message.
  final int firstMine;
  final int firstTheirs;

  /// Days with any message at all.
  final int daysTalked;
  final DateTime? firstMessage;

  int get messages => messagesMine + messagesTheirs;
  int get today => todayMine + todayTheirs;

  /// The moment sent most (null: none yet).
  VMoment? get topMoment => moments.isEmpty ? null : moments.keys.first;

  static DateTime _day(DateTime t) => DateTime(t.year, t.month, t.day);

  /// [messages] as they stand, as of [now].
  factory Stats.of(List<Message> messages, {DateTime? now}) {
    final today = _day(now ?? DateTime.now());
    final mineDays = <DateTime>{};
    final theirDays = <DateTime>{};
    final firstOfDay = <DateTime, bool>{};
    final hours = List.filled(24, 0);
    final emoji = <String, int>{};
    final emojiMine = <String, int>{};
    final emojiTheirs = <String, int>{};
    final moments = <VMoment, int>{};
    final momentsMine = <VMoment, int>{};
    final momentsTheirs = <VMoment, int>{};
    var mine = 0, theirs = 0, todayMine = 0, todayTheirs = 0;
    var photos = 0, videos = 0;
    var voice = Duration.zero, calls = Duration.zero, longest = Duration.zero;
    DateTime? first;
    final week = [
      for (var i = 6; i >= 0; i--)
        DayActivity(DateTime(today.year, today.month, today.day - i)),
    ];

    void add(String e, int n, {required bool mine}) {
      if (n <= 0) return;
      emoji[e] = (emoji[e] ?? 0) + n;
      final own = mine ? emojiMine : emojiTheirs;
      own[e] = (own[e] ?? 0) + n;
    }

    void countEmoji(String text, {required bool mine}) {
      for (final g in text.characters) {
        if (_isEmoji(g)) add(g, 1, mine: mine);
      }
    }

    final sorted = [...messages]..sort((a, b) => a.at.compareTo(b.at));
    for (final m in sorted) {
      // A reaction is yours if you added it; the rest of its count is
      // theirs.
      for (final r in m.reactions) {
        add(r.emoji, r.mine ? 1 : 0, mine: true);
        add(r.emoji, r.count - (r.mine ? 1 : 0), mine: false);
      }
      final b = m.body;
      if (b is CallBody) {
        if (b.outcome == CallOutcome.answered) {
          calls += b.length;
          if (b.length > longest) longest = b.length;
        }
        continue;
      }
      // The chat's own notes, and the "now" cards for reminders, aren't
      // anyone talking.
      if (b is SystemBody || (b is ReminderBody && b.due)) continue;
      final day = _day(m.at);
      first ??= m.at;
      firstOfDay.putIfAbsent(day, () => m.fromMe);
      hours[m.at.hour]++;
      final ago = today.difference(day).inDays;
      if (ago >= 0 && ago < 7) {
        final w = week[6 - ago];
        w.hours[m.at.hour]++;
        if (m.fromMe) {
          w.mine++;
        } else {
          w.theirs++;
        }
      }
      if (m.fromMe) {
        mine++;
        mineDays.add(day);
        if (day == today) todayMine++;
      } else {
        theirs++;
        theirDays.add(day);
        if (day == today) todayTheirs++;
      }
      switch (b) {
        case TextBody(:final text):
          countEmoji(text, mine: m.fromMe);
        case PhotoBody(photos: final shared):
          photos += shared.length;
        case VideoBody() || RoundVideoBody():
          videos++;
        case VoiceBody(:final length):
          voice += length;
        case MomentBody(:final moment):
          moments[moment] = (moments[moment] ?? 0) + 1;
          final own = m.fromMe ? momentsMine : momentsTheirs;
          own[moment] = (own[moment] ?? 0) + 1;
        default:
      }
    }

    // Both of you, on the same day.
    final both = mineDays.intersection(theirDays);
    var streak = 0;
    var d = both.contains(today)
        ? today
        : today.subtract(const Duration(days: 1));
    while (both.contains(d)) {
      streak++;
      d = DateTime(d.year, d.month, d.day - 1);
    }
    var best = 0, run = 0;
    DateTime? last;
    for (final day in both.toList()..sort()) {
      run = last != null && DateTime(last.year, last.month, last.day + 1) == day
          ? run + 1
          : 1;
      if (run > best) best = run;
      last = day;
    }

    int? busiest;
    for (var h = 0; h < 24; h++) {
      if (hours[h] > 0 && (busiest == null || hours[h] > hours[busiest])) {
        busiest = h;
      }
    }
    String? most(Map<String, int> counts) {
      final top = counts.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      return top.isEmpty ? null : top.first.key;
    }

    final momentsMost = Map.fromEntries(
      moments.entries.toList()..sort((a, b) => b.value.compareTo(a.value)),
    );
    final firsts = firstOfDay.values;
    return Stats(
      streak: streak,
      bestStreak: best < streak ? streak : best,
      talkedToday: both.contains(today),
      todayMine: todayMine,
      todayTheirs: todayTheirs,
      messagesMine: mine,
      messagesTheirs: theirs,
      photos: photos,
      videos: videos,
      voice: voice,
      calls: calls,
      longestCall: longest,
      moments: momentsMost,
      momentsMine: momentsMine,
      momentsTheirs: momentsTheirs,
      topEmoji: most(emoji),
      topEmojiMine: most(emojiMine),
      topEmojiTheirs: most(emojiTheirs),
      busiestHour: busiest,
      firstMine: firsts.where((me) => me).length,
      firstTheirs: firsts.where((me) => !me).length,
      daysTalked: mineDays.union(theirDays).length,
      firstMessage: first,
      week: week,
    );
  }

  /// A character that's an emoji: by where its first code point sits
  /// (the symbol and pictograph blocks), not a letter or a digit.
  static bool _isEmoji(String g) {
    final r = g.runes.first;
    return (r >= 0x1F000 && r <= 0x1FAFF) ||
        (r >= 0x2600 && r <= 0x27BF) ||
        (r >= 0x2190 && r <= 0x21FF) ||
        (r >= 0x2B00 && r <= 0x2BFF) ||
        r == 0x2764 ||
        r == 0x3030 ||
        r == 0x303D;
  }
}

/// One day's messages: how many each of you sent, and in which hours.
class DayActivity {
  DayActivity(this.day);

  final DateTime day;
  int mine = 0;
  int theirs = 0;

  /// Messages in each hour, midnight first.
  final hours = List.filled(24, 0);

  int get total => mine + theirs;
}
