import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:august/data/models.dart';
import 'package:august/net/api.dart';
import 'package:august/net/local_store.dart';

/// The store in `august.db` (drift): saves only what changed, and keeps
/// the order.
void main() {
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('august-db');
    addTearDown(() => dir.delete(recursive: true));
  });

  Future<LocalStore> open() async {
    final s = await LocalStore.open(dir);
    addTearDown(s.close);
    return s;
  }

  Message text(String id, String t, {bool me = true}) => Message(
    id: id,
    fromMe: me,
    at: DateTime(2026, 11, 29, 12, int.parse(id.substring(1))),
    body: TextBody(t),
    delivery: Delivery.seen,
  );

  test(
    'edits, removals and an insert in the middle come back as left',
    () async {
      final s = await open();
      s.messages = [for (var i = 0; i < 5; i++) text('m$i', 'hi $i')];
      await s.flush();
      s.messages = [
        s.messages[0],
        // Edited (a reaction), removed (m2), inserted before m3.
        s.messages[1].copyWith(reactions: const [Reaction('❤️', mine: true)]),
        text('m9', 'between'),
        s.messages[3],
        s.messages[4],
      ];
      await s.flush();
      final again = await open();
      expect(again.messages.map((m) => m.id), ['m0', 'm1', 'm9', 'm3', 'm4']);
      expect(again.messages[1].reactions.single.emoji, '❤️');
      expect((again.messages[2].body as TextBody).text, 'between');
    },
  );

  test('one in or out early on moves the rest along, in order', () async {
    final s = await open();
    s.messages = [for (var i = 0; i < 6; i++) text('m$i', 'hi $i')];
    await s.flush();
    // One in near the start: the five after it move along one.
    s.messages = [s.messages[0], text('m8', 'early'), ...s.messages.skip(1)];
    await s.flush();
    expect((await open()).messages.map((m) => m.id), [
      'm0',
      'm8',
      'm1',
      'm2',
      'm3',
      'm4',
      'm5',
    ]);
    // Two out: the rest move back.
    s.messages = [s.messages[0], ...s.messages.skip(3)];
    await s.flush();
    // And one sent at the end, as usual.
    s.messages = [...s.messages, text('m9', 'last')];
    await s.flush();
    expect((await open()).messages.map((m) => m.id), [
      'm0',
      'm2',
      'm3',
      'm4',
      'm5',
      'm9',
    ]);
  });

  test('the rest is kept too, each value under its key', () async {
    final s = await open();
    s
      ..myName = 'Rohan'
      ..partner = const Member(id: 'x', name: 'Shruti', pubkey: 'k')
      ..settings = s.settings.copyWith(hideContent: true)
      ..together = DateTime(2023, 2, 14)
      ..togetherUnsent = true
      ..draft = 'see you at 8'
      ..unseen = const ['a', 'b'];
    await s.flush();
    final again = await open();
    expect(again.together, DateTime(2023, 2, 14));
    expect(again.togetherUnsent, isTrue);
    expect(again.draft, 'see you at 8');
    expect(again.myName, 'Rohan');
    expect(again.partner?.name, 'Shruti');
    expect(again.settings.hideContent, isTrue);
    expect(again.unseen, ['a', 'b']);
  });

  test('clear forgets the partner and every message', () async {
    final s = await open();
    s
      ..partner = const Member(id: 'x', name: 'Shruti', pubkey: 'k')
      ..messages = [text('m1', 'a'), text('m2', 'b')];
    await s.flush();
    await s.clear();
    final again = await open();
    expect(again.paired, isFalse);
    expect(again.messages, isEmpty);
  });
}
