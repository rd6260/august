import 'package:flutter_test/flutter_test.dart';
import 'package:august/data/together.dart';
import 'package:august/net/wire.dart';

/// Time together: the first day is day 1, years go by anniversaries, and
/// the day travels as a date alone.
void main() {
  test('the first day is day 1, the next day 2', () {
    final since = DateTime(2024, 3, 10);
    expect(daysTogether(since, now: DateTime(2024, 3, 10, 23)), 1);
    expect(daysTogether(since, now: DateTime(2024, 3, 11, 0, 1)), 2);
    expect(daysTogether(since, now: DateTime(2024, 3, 9)), 0);
  });

  test('years by anniversary, then the days since', () {
    final since = DateTime(2021, 6, 1);
    expect(togetherSpan(since, now: DateTime(2021, 6, 1)), '1 day');
    expect(togetherSpan(since, now: DateTime(2021, 12, 1)), '184 days');
    expect(togetherSpan(since, now: DateTime(2022, 5, 31)), '365 days');
    expect(togetherSpan(since, now: DateTime(2022, 6, 1)), '1 year 1 day');
    expect(
      togetherSpan(since, now: DateTime(2024, 10, 19)),
      '3 years 141 days',
    );
    // The two always agree: years' days plus the rest is the count.
    final now = DateTime(2024, 10, 19);
    expect(
      daysTogether(since, now: now),
      DateTime.utc(2024, 6, 1).difference(DateTime.utc(2021, 6, 1)).inDays +
          141,
    );
  });

  test('29 February comes round on 28 February off leap years', () {
    final since = DateTime(2020, 2, 29);
    expect(togetherSpan(since, now: DateTime(2021, 2, 27)), '365 days');
    expect(togetherSpan(since, now: DateTime(2021, 2, 28)), '1 year 1 day');
  });

  test('travels as a date alone, and back', () {
    final env = TogetherEnvelope(DateTime(2023, 2, 14));
    expect(env.toJson(), {'type': 'together', 'day': '2023-02-14'});
    final back = Envelope.fromJson(env.toJson());
    expect((back! as TogetherEnvelope).day, DateTime(2023, 2, 14));
    final cleared = Envelope.fromJson(const TogetherEnvelope(null).toJson());
    expect((cleared! as TogetherEnvelope).day, isNull);
  });
}
