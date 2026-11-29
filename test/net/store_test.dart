import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:august/data/models.dart';
import 'package:august/net/api.dart';
import 'package:august/net/local_store.dart';
import 'package:august/net/wire.dart';

/// The store in `august.db` (drift): saves only what changed, keeps the
/// order, and takes over a `moose.json` from before once.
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
      ..settings = s.settings.copyWith(showPreview: false)
      ..unseen = const ['a', 'b'];
    await s.flush();
    final again = await open();
    expect(again.myName, 'Rohan');
    expect(again.partner?.name, 'Shruti');
    expect(again.settings.showPreview, isFalse);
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

  // TODO(0.37.0): remove with the moose.json import; see AGENT.md ›
  // Pending clean-ups.
  group('from moose.json (up to 0.35)', () {
    void legacy({int v = 3}) {
      Map<String, Object?> stored(Message m) => {
        ...Wire.fromMessage(m, local: true),
        'me': m.fromMe,
        'd': m.delivery.name,
      };
      File('${dir.path}/moose.json').writeAsStringSync(
        jsonEncode({
          'v': v,
          'me': 'Rohan',
          'partner': {'id': 'x', 'name': 'Shruti', 'pubkey': 'k'},
          'since': '2026-01-01T00:00:00.000',
          'settings': {'showPreview': false},
          'unseen': ['m2'],
          'messages': [
            stored(text('m1', 'first')),
            stored(text('m2', 'second', me: false)),
          ],
        }),
      );
    }

    test('imported once, and the file kept as a backup', () async {
      legacy();
      final s = await open();
      expect(s.myName, 'Rohan');
      expect(s.partner?.name, 'Shruti');
      expect(s.unseen, ['m2']);
      expect(s.messages.map((m) => m.id), ['m1', 'm2']);
      expect(s.messages[1].fromMe, isFalse);
      expect(File('${dir.path}/moose.json').existsSync(), isFalse);
      expect(File('${dir.path}/moose.json.pre-drift').existsSync(), isTrue);
      await s.close();
      // Opened again: from the database, nothing twice.
      final again = await open();
      expect(again.messages.map((m) => m.id), ['m1', 'm2']);
      expect(again.partner?.name, 'Shruti');
    });

    test('the app and a push opening at once: imported once', () async {
      legacy();
      final both = await Future.wait([
        LocalStore.open(dir),
        LocalStore.open(dir),
      ]);
      for (final s in both) {
        addTearDown(s.close);
        expect(s.partner?.name, 'Shruti');
        expect(s.messages.map((m) => m.id), ['m1', 'm2']);
      }
    });

    test('older files still get their settings fixed on the way', () async {
      legacy(v: 2);
      final s = await open();
      // Before v3, previews were hidden by default; shown now.
      expect(s.settings.showPreview, isTrue);
    });
  });
}
