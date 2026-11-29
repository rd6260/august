import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:august/app/app.dart';
import 'package:august/core/icons/v_icons.dart';
import 'package:august/data/lyrics.dart';
import 'package:august/data/models.dart';
import 'package:august/data/providers.dart';
import 'package:august/features/common/lyrics_view.dart';
import 'package:august/net/lrclib.dart';

/// Synced lyrics (LRCLIB): read, matched to the song, and shown as it
/// plays; and the 15 s picker playing by itself when the wave settles.
void main() {
  test('LRC: times, several on a line, pauses; the line at a time', () {
    final l = Lyrics.parse('''
[ar: someone]
[00:01.50] first
[00:05.00][00:20.00] chorus
[00:09.25]
[00:12] last''');
    expect(l.lines.map((x) => x.text), [
      'first',
      'chorus',
      '',
      'last',
      'chorus',
    ]);
    expect(l.indexAt(Duration.zero), -1);
    expect(l.indexAt(const Duration(seconds: 6)), 1);
    expect(l.indexAt(const Duration(seconds: 25)), 4);
  });

  test("YouTube's extras come off the title", () {
    expect(
      LrclibLyrics.clean('The Marías - Sienna (Official Video)'),
      'Sienna',
    );
    expect(
      LrclibLyrics.clean('Teri Meri Pehli Shaam ft. Anuksha | Punit Singh'),
      'Teri Meri Pehli Shaam',
    );
    expect(LrclibLyrics.clean('Sienna [Lyrics]'), 'Sienna');
  });

  test('LRCLIB: the synced match closest in length', () async {
    final asked = <Uri>[];
    final client = MockClient((req) async {
      asked.add(req.url);
      return http.Response(
        jsonEncode([
          {'duration': 300, 'syncedLyrics': '[00:01.00] too long'},
          {'duration': 178, 'syncedLyrics': null, 'plainLyrics': 'plain'},
          {'duration': 176, 'syncedLyrics': '[00:01.00] this one'},
        ]),
        200,
      );
    });
    final l = await LrclibLyrics(client: client).find(
      const Song(
        videoId: 'v',
        title: 'Sienna (Official Video)',
        artist: 'The Marías',
        length: Duration(minutes: 2, seconds: 57),
        art: 0,
      ),
    );
    expect(l!.lines.single.text, 'this one');
    expect(asked.first.host, 'lrclib.net');
    expect(asked.first.queryParameters['track_name'], 'Sienna');
  });

  testWidgets('the picker: lyrics at the chosen 15 s, and it plays as the '
      'wave settles', (t) async {
    t.view.physicalSize = const Size(1170, 2532);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final c = ProviderContainer();
    addTearDown(c.dispose);
    c
        .read(sessionProvider.notifier)
        .set(c.read(sessionProvider).copyWith(locked: false));
    await t.pumpWidget(
      UncontrolledProviderScope(container: c, child: const AugustApp()),
    );
    Future<void> frames([int n = 14]) async {
      for (var i = 0; i < n; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
    }

    await frames();
    await t.tap(
      find.byWidgetPredicate((w) => w is VIconView && w.icon == VIcon.plus),
    );
    await frames();
    await t.tap(find.text('Music'));
    await frames();
    await t.enterText(find.byType(EditableText).last, 'sienna');
    await frames(30);
    await t.tap(find.text('Sienna').first);
    await frames(20);
    expect(find.byType(LyricsView), findsOneWidget);
    // Playing as it opened.
    expect(find.bySemanticsLabel('Stop preview'), findsOneWidget);
    // Drag the wave: the old 15 s stop; when it comes to rest, the new
    // ones play.
    final wave = find.byWidgetPredicate(
      (w) => w is ListView && w.scrollDirection == Axis.horizontal,
    );
    final g = await t.startGesture(t.getCenter(wave));
    for (var i = 0; i < 6; i++) {
      await g.moveBy(const Offset(-20, 0));
      await t.pump(const Duration(milliseconds: 16));
    }
    expect(find.bySemanticsLabel('Play preview'), findsOneWidget);
    await g.up();
    await frames(40);
    expect(find.bySemanticsLabel('Stop preview'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(seconds: 5));
  });
}
