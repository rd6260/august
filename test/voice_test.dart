import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:august/app/app.dart';
import 'package:august/data/models.dart';
import 'package:august/data/providers.dart';
import 'package:august/features/common/parts.dart';

void main() {
  Future<ProviderContainer> open(WidgetTester t) async {
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 2.625;
    addTearDown(t.view.reset);
    final c = ProviderContainer();
    addTearDown(c.dispose);
    c
        .read(sessionProvider.notifier)
        .set(c.read(sessionProvider).copyWith(locked: false));
    await t.pumpWidget(
      UncontrolledProviderScope(container: c, child: const AugustApp()),
    );
    await t.pump(const Duration(milliseconds: 600));
    return c;
  }

  // The recording row replaces the mic button under the finger; letting go
  // must still send (it used to be lost with the button).
  testWidgets('hold the mic, let go: a voice note goes', (t) async {
    final c = await open(t);
    final before = c.read(messagesProvider).length;
    final hold = await t.startGesture(
      t.getCenter(find.bySemanticsLabel('Hold to record, tap for round video')),
    );
    for (var i = 0; i < 30; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(find.text('0:01'), findsOneWidget, reason: 'recording');
    await hold.up();
    await t.pump(const Duration(milliseconds: 300));
    expect(c.read(messagesProvider).length, before + 1);
    expect(c.read(messagesProvider).last.body, isA<VoiceBody>());
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('slide left while holding: nothing goes', (t) async {
    final c = await open(t);
    final before = c.read(messagesProvider).length;
    final hold = await t.startGesture(
      t.getCenter(find.bySemanticsLabel('Hold to record, tap for round video')),
    );
    for (var i = 0; i < 20; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    for (var i = 0; i < 10; i++) {
      await hold.moveBy(const Offset(-16, 0));
      await t.pump(const Duration(milliseconds: 16));
    }
    await hold.up();
    await t.pump(const Duration(milliseconds: 300));
    expect(c.read(messagesProvider).length, before);
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(seconds: 5));
  });

  test('progress carries on smoothly between ticks, never past the end', () {
    final at = DateTime.now().subtract(const Duration(milliseconds: 300));
    final p = Playback(
      'v',
      elapsed: const Duration(seconds: 2),
      total: const Duration(milliseconds: 2400),
      at: at,
    );
    // 300 ms since the tick: about 2.3 s in, and capped at the real end.
    expect(p.now().inMilliseconds, inInclusiveRange(2290, 2400));
    final late = Playback(
      'v',
      elapsed: const Duration(seconds: 2),
      total: const Duration(milliseconds: 2100),
      at: at,
    );
    expect(late.now(), const Duration(milliseconds: 2100));
  });

  Future<Message> aVoiceNote(ProviderContainer c, WidgetTester t) async {
    final m = Message(
      id: 'vn',
      fromMe: false,
      at: DateTime.now().copyWith(hour: 23, minute: 59),
      body: VoiceBody(
        length: const Duration(seconds: 10),
        wave: List.filled(40, 0.5),
      ),
    );
    c.read(messagesProvider.notifier).addLocal(m);
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    return m;
  }

  testWidgets('a tap on the wave plays from there; again later moves it', (
    t,
  ) async {
    final c = await open(t);
    await aVoiceNote(c, t);
    final wave = find.bySemanticsLabel('Voice note position');
    final r = t.getRect(wave);
    // Not playing: a tap at 60 % plays from 6 s.
    await t.tapAt(Offset(r.left + r.width * 0.6, r.center.dy));
    await t.pump(const Duration(milliseconds: 50));
    var p = c.read(playbackProvider)!;
    expect(p.id, 'vn');
    expect(p.now().inMilliseconds, inInclusiveRange(5900, 6300));
    // Playing: a tap at 20 % moves it back to 2 s.
    await t.tapAt(Offset(r.left + r.width * 0.2, r.center.dy));
    await t.pump(const Duration(milliseconds: 50));
    p = c.read(playbackProvider)!;
    expect(p.now().inMilliseconds, inInclusiveRange(1900, 2300));
    // And to the end, where it stops.
    for (var i = 0; i < 100; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(c.read(playbackProvider), isNull);
    // A second play works as the first did.
    await t.tapAt(Offset(r.left + r.width * 0.5, r.center.dy));
    await t.pump(const Duration(milliseconds: 50));
    expect(c.read(playbackProvider)?.id, 'vn');
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(seconds: 5));
  });

  test('a stalled sound holds the bar; a late report never pulls it back', () {
    // 2 s since the last report: carried on only a little past it.
    final stalled = Playback(
      'v',
      elapsed: const Duration(seconds: 1),
      at: DateTime.now().subtract(const Duration(seconds: 2)),
    );
    expect(stalled.now().inMilliseconds, lessThanOrEqualTo(1350));
  });

  testWidgets('dragging the wave shows where; it moves only on letting go', (
    t,
  ) async {
    final c = await open(t);
    await aVoiceNote(c, t);
    final r = t.getRect(
      find
          .ancestor(
            of: find.byType(WaveBars),
            matching: find.byType(GestureDetector),
          )
          .first,
    );
    // From the middle, leftwards in steps a finger makes.
    final g = await t.startGesture(r.center);
    for (var i = 0; i < 4; i++) {
      await g.moveBy(Offset(-r.width * 0.06 - 6, 0));
      await t.pump(const Duration(milliseconds: 16));
    }
    // Mid-drag: nothing plays yet; the time shows where it'd go.
    expect(c.read(playbackProvider), isNull);
    final shown = t
        .widgetList<Text>(find.byType(Text))
        .map((w) => w.data)
        .firstWhere((d) => d != null && RegExp(r'^0:0\d$').hasMatch(d))!;
    expect(shown, isNot('0:10'));
    await g.up();
    await t.pump(const Duration(milliseconds: 50));
    final p = c.read(playbackProvider)!;
    // Started where the finger left it, as shown.
    final at = int.parse(shown.substring(2)) * 1000;
    expect(p.now().inMilliseconds, inInclusiveRange(at - 200, at + 1200));
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('let go: it records half a second more; a quick tap sends '
      'nothing', (t) async {
    final voice = _Voice();
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 2.625;
    addTearDown(t.view.reset);
    final c = ProviderContainer(
      overrides: [voiceProvider.overrideWithValue(voice)],
    );
    addTearDown(c.dispose);
    c
        .read(sessionProvider.notifier)
        .set(c.read(sessionProvider).copyWith(locked: false));
    await t.pumpWidget(
      UncontrolledProviderScope(container: c, child: const AugustApp()),
    );
    await t.pump(const Duration(milliseconds: 600));
    final mic = find.bySemanticsLabel('Hold to record, tap for round video');
    final before = c.read(messagesProvider).length;

    final hold = await t.startGesture(t.getCenter(mic));
    for (var i = 0; i < 40; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    await hold.up();
    await t.pump(const Duration(milliseconds: 300));
    expect(voice.stops, 0, reason: 'still recording the tail');
    await t.pump(const Duration(milliseconds: 300));
    expect(voice.stops, 1);
    await t.pump(const Duration(milliseconds: 50));
    final sent = c.read(messagesProvider).last.body as VoiceBody;
    expect(c.read(messagesProvider).length, before + 1);
    expect(sent.length.inMilliseconds, greaterThanOrEqualTo(2000));

    // A tap-length hold: thrown away, tail or no tail.
    final tap = await t.startGesture(t.getCenter(mic));
    await t.pump(const Duration(milliseconds: 600));
    await tap.up();
    await t.pump(const Duration(seconds: 1));
    expect(c.read(messagesProvider).length, before + 1);
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(seconds: 5));
  });
}

/// A microphone that records nothing, counting stops.
class _Voice implements Voice {
  var stops = 0;

  @override
  Future<bool> start() async => true;

  @override
  Stream<double> get levels => const Stream.empty();

  @override
  Future<String?> stop() async {
    stops++;
    return '/nowhere/note.m4a';
  }

  @override
  Future<void> cancel() async {}

  @override
  Future<void> play(
    String path, {
    Duration from = Duration.zero,
    void Function(Duration elapsed, Duration total)? onTick,
    void Function()? onDone,
  }) async {}

  @override
  Future<void> seek(Duration to) async {}

  @override
  Future<void> stopPlaying() async {}
}
