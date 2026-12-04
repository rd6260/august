/// Time together, from the day you two got together (or paired): the
/// count the Us card, Stats and the "Time together" widget show. The first
/// day is day 1. TogetherWidget.kt counts the same way.
library;

/// [day] as a date alone, in UTC so a clock change never moves it.
DateTime _date(DateTime day) => DateTime.utc(day.year, day.month, day.day);

/// Days together on [now] (today), counting [since] as day 1; 0 before it.
int daysTogether(DateTime since, {DateTime? now}) {
  final days = _date(now ?? DateTime.now()).difference(_date(since)).inDays + 1;
  return days < 0 ? 0 : days;
}

/// The same days as whole years (anniversaries passed) and the days since
/// the last one: "3 years 142 days", "1 year 1 day", "142 days".
String togetherSpan(DateTime since, {DateTime? now}) {
  final today = _date(now ?? DateTime.now());
  final start = _date(since);
  if (today.isBefore(start)) return '0 days';
  // The anniversary in [y] years (29 Feb falls on 28 Feb off leap years).
  DateTime anniversary(int y) {
    final year = start.year + y;
    final last = DateTime.utc(year, start.month + 1, 0).day;
    return DateTime.utc(year, start.month, start.day > last ? last : start.day);
  }

  var years = today.year - start.year;
  if (years > 0 && anniversary(years).isAfter(today)) years--;
  final days = today.difference(anniversary(years)).inDays + 1;
  final d = '$days ${days == 1 ? 'day' : 'days'}';
  if (years == 0) return d;
  return '$years ${years == 1 ? 'year' : 'years'} $d';
}

/// "14 Feb 2023".
String togetherDate(DateTime day) {
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  return '${day.day} ${months[day.month - 1]} ${day.year}';
}
