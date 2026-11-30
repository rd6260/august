import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:august/core/theme/v_colors.dart';
import 'package:august/data/models.dart';
import 'package:august/net/api.dart';
import 'package:august/net/crypto.dart';
import 'package:august/net/local_store.dart';
import 'package:august/net/push.dart';
import 'package:august/net/vault.dart';
import 'package:august/net/wire.dart';

void main() {
  late MemoryVault mine;
  late LocalStore store;
  late Channel fromShruti;

  setUp(() async {
    mine = MemoryVault();
    final me = await Identity.load(mine);
    final shruti = await Identity.load(MemoryVault());
    final dir = await Directory.systemTemp.createTemp('august-push');
    addTearDown(() => dir.delete(recursive: true));
    store = await LocalStore.open(dir)
      ..partner = Member(id: 'a', name: 'Shruti', pubkey: shruti.publicKey);
    addTearDown(store.close);
    fromShruti = await shruti.channelTo(me.publicKey);
  });

  Future<String> seal(Body body) async => fromShruti.sealJson(
    MessageEnvelope(
      Message(id: 'm', fromMe: true, at: DateTime.now(), body: body),
    ).toJson(),
  );

  test('a message shows its text by default', () async {
    final n = await Push.describe(
      {'kind': 'msg', 'body': await seal(const TextBody('see you at 8'))},
      vault: mine,
      store: store,
    );
    expect(n!.title, 'Shruti');
    expect(n.body, 'see you at 8');
  });

  test('a moment is opened and named, on the loud channel', () async {
    final n = await Push.describe(
      {'kind': 'moment', 'body': await seal(const MomentBody(VMoment.hug))},
      vault: mine,
      store: store,
    );
    expect(n!.body, '${VMoment.hug.emoji} Shruti sent a hug');
    expect(n.moment, isTrue);
  });

  test('a photo, a voice note, a song: what it is, not "New message"', () {
    const photo = Media(id: 'p', art: 0);
    expect(Push.said(const PhotoBody([photo]), name: 'Shruti'), '📷 Photo');
    expect(
      Push.said(const PhotoBody([photo, photo, photo]), name: 'Shruti'),
      '📷 3 photos',
    );
    expect(
      Push.said(const PhotoBody([photo], caption: ' us '), name: 'Shruti'),
      '📷 us',
    );
    expect(
      Push.said(
        const VideoBody(Media(id: 'v', art: 0, duration: Duration(seconds: 7))),
        name: 'Shruti',
      ),
      '🎥 Video (0:07)',
    );
    expect(
      Push.said(
        const VoiceBody(length: Duration(seconds: 72), wave: []),
        name: 'Shruti',
      ),
      '🎤 Voice note (1:12)',
    );
    expect(
      Push.said(
        const MusicBody(
          Song(
            videoId: 'x',
            title: 'Yellow',
            artist: 'Coldplay',
            length: Duration(minutes: 4),
            art: 0,
          ),
          start: Duration.zero,
        ),
        name: 'Shruti',
      ),
      '🎵 Yellow · Coldplay',
    );
    expect(
      Push.said(
        const SystemBody(SystemKind.wallpaper, 'You changed the wallpaper'),
        name: 'Shruti',
      ),
      'Shruti changed the wallpaper',
    );
  });

  test(
    'notifications off: nothing shows, but it still counts as come',
    () async {
      store.settings = store.settings.copyWith(notifications: false);
      final arrived = <String>[];
      final n = await Push.describe(
        {'kind': 'msg', 'body': await seal(const TextBody('hi'))},
        vault: mine,
        store: store,
        arrived: (m) => arrived.add(m.id),
      );
      expect(n, isNull);
      // Still told delivered.
      expect(arrived, ['m']);
    },
  );

  test(
    'content hidden: "August · New message", whoever and whatever',
    () async {
      store.settings = store.settings.copyWith(hideContent: true);
      for (final body in [
        const TextBody('the secret'),
        const MomentBody(VMoment.kiss),
        const PhotoBody([Media(id: 'p', art: 0)], caption: 'us'),
        const VoiceBody(length: Duration(seconds: 4), wave: []),
      ]) {
        final n = await Push.describe(
          {'kind': 'msg', 'body': await seal(body)},
          vault: mine,
          store: store,
        );
        expect(n!.title, 'August');
        expect(n.body, 'New message');
        // Not on the moments' louder channel either.
        expect(n.moment, isFalse);
      }
    },
  );

  test('content hidden: a call still says who', () async {
    store.settings = store.settings.copyWith(hideContent: true);
    final n = await Push.describe(
      {
        'kind': 'msg',
        'body': await seal(
          const CallBody(video: true, outcome: CallOutcome.ringing),
        ),
      },
      vault: mine,
      store: store,
    );
    expect(n!.title, 'Shruti');
    expect(n.body, 'Video call');
  });

  test('calls hidden: no notification for one, the rest as ever', () async {
    store.settings = store.settings.copyWith(hideCalls: true);
    final call = await Push.describe(
      {
        'kind': 'msg',
        'body': await seal(
          const CallBody(video: false, outcome: CallOutcome.ringing),
        ),
      },
      vault: mine,
      store: store,
    );
    expect(call, isNull);
    final text = await Push.describe(
      {'kind': 'msg', 'body': await seal(const TextBody('hi'))},
      vault: mine,
      store: store,
    );
    expect(text!.body, 'hi');
  });

  test('a message says which one came, for its "delivered"', () async {
    final arrived = <String>[];
    await Push.describe(
      {'kind': 'msg', 'body': await seal(const TextBody('hi'))},
      vault: mine,
      store: store,
      arrived: (m) => arrived.add(m.id),
    );
    expect(arrived, ['m']);
    // Typing isn't a message: nothing to say delivered.
    final typing = await fromShruti.sealJson(
      const TypingEnvelope(true).toJson(),
    );
    await Push.describe(
      {'kind': 'typing', 'body': typing},
      vault: mine,
      store: store,
      arrived: (m) => arrived.add(m.id),
    );
    expect(arrived, ['m']);
  });

  test('mail that is not a message stays quiet', () async {
    final doodle = await fromShruti.sealJson(
      const DoodleEnvelope(DoodleRenamed('d1', 'Our wall')).toJson(),
    );
    final typing = await fromShruti.sealJson(
      const TypingEnvelope(true).toJson(),
    );
    for (final data in [
      {'kind': 'doodle', 'body': doodle},
      {'kind': 'typing', 'body': typing},
      {'kind': 'wake'},
      {'kind': 'receipt'},
    ]) {
      expect(
        await Push.describe(data, vault: mine, store: store),
        isNull,
        reason: '${data['kind']}',
      );
    }
  });

  test('too big to ride along: said from the kind alone', () async {
    final n = await Push.describe({'kind': 'msg'}, vault: mine, store: store);
    expect(n!.body, 'New message');
    // A call's offer is always too big: its small "ring" has rung for it,
    // so it says nothing (a "Calling you" without Answer helps no one).
    expect(
      await Push.describe({'kind': 'call'}, vault: mine, store: store),
      isNull,
    );
  });

  test('not sealed by the partner, or not paired: nothing shows', () async {
    final stranger = await (await Identity.load(MemoryVault()))
        .channelTo((await Identity.load(mine)).publicKey);
    final forged = await stranger.sealJson({'type': 'msg'});
    expect(
      await Push.describe(
        {'kind': 'msg', 'body': forged},
        vault: mine,
        store: store,
      ),
      isNull,
    );
    store.partner = null;
    expect(
      await Push.describe({'kind': 'msg'}, vault: mine, store: store),
      isNull,
    );
  });
}
