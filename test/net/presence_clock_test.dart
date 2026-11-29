import 'package:flutter_test/flutter_test.dart';
import 'package:august/data/repositories.dart';
import 'package:august/net/api.dart';
import 'package:august/net/presence.dart';

/// The partner's "here" holds 12 s past the last word from them, and their
/// beats keep it; a phone that goes quiet turns into "last seen" then.
void main() {
  late List<PresenceChanged> heard;
  late TheirPresence theirs;

  setUp(() {
    heard = [];
    theirs = TheirPresence(heard.add);
    addTearDown(theirs.dispose);
  });

  testWidgets('beats keep them here; silence makes it last seen', (t) async {
    theirs.update(const LivePresence(here: true, hidden: false, age: 0));
    expect(heard.last.here, isTrue);
    // A beat every 5 s: still here at 40 s.
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(seconds: 5));
      theirs.update(const LivePresence(here: true, hidden: false, age: 0));
    }
    expect(heard.where((e) => !e.here), isEmpty);
    // Then nothing (lost signal): 12 s after the last beat, gone, seen then.
    final last = DateTime.now();
    await t.pump(const Duration(seconds: 11));
    expect(heard.last.here, isTrue);
    await t.pump(const Duration(seconds: 2));
    expect(heard.last.here, isFalse);
    expect(heard.last.lastSeen!.difference(last).inSeconds.abs(), lessThan(2));
  });

  testWidgets('word that is already old: last seen straight away', (t) async {
    theirs.update(const LivePresence(here: true, hidden: false, age: 30000));
    expect(heard.single.here, isFalse);
  });

  testWidgets('left: last seen, no clock left running', (t) async {
    theirs.update(const LivePresence(here: true, hidden: false, age: 0));
    theirs.update(const LivePresence(here: false, hidden: false, age: 0));
    await t.pump(const Duration(seconds: 30));
    expect(heard.map((e) => e.here), [true, false]);
  });

  testWidgets('hidden: nothing to show', (t) async {
    theirs.update(const LivePresence(here: false, hidden: true));
    expect(heard.single.hidden, isTrue);
    expect(heard.single.lastSeen, isNull);
  });
}
