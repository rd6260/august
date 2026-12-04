import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:august/app/app.dart';
import 'package:august/data/models.dart';
import 'package:august/data/providers.dart';
import 'package:august/features/calls/call_page.dart';
import 'package:august/features/lock/lock_pages.dart';
import 'package:august/mock/mock_repositories.dart';
import 'package:august/net/push.dart';
import 'package:august/platform/call_platform.dart';

/// Calls end to end on the mock: you call and Shruti answers; she calls
/// back when asked.
void main() {
  Future<void> frames(WidgetTester t, [int ms = 700]) async {
    for (var i = 0; i < ms; i += 50) {
      await t.pump(const Duration(milliseconds: 50));
    }
  }

  Future<ProviderContainer> open(
    WidgetTester t, {
    CallLink? link,
    bool locked = false,
  }) async {
    t.view.physicalSize = const Size(1170, 2532);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final c = ProviderContainer(
      overrides: [
        if (link != null) callLinkProvider.overrideWithValue(link),
        chatRepositoryProvider.overrideWith((ref) {
          final repo = MockChatRepository(
            replyDelay: const Duration(milliseconds: 200),
          );
          ref.onDispose(repo.dispose);
          return repo;
        }),
      ],
    );
    addTearDown(c.dispose);
    c
        .read(sessionProvider.notifier)
        .set(
          c
              .read(sessionProvider)
              .copyWith(locked: locked, pin: locked ? '2468' : null),
        );
    await t.pumpWidget(
      UncontrolledProviderScope(container: c, child: const AugustApp()),
    );
    await frames(t);
    return c;
  }

  Future<void> close(WidgetTester t) async {
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(seconds: 5));
  }

  testWidgets('call Shruti; she answers; hang up and the call is logged', (
    t,
  ) async {
    final c = await open(t);
    await t.tap(find.bySemanticsLabel('Voice call'));
    await frames(t);
    expect(find.text('Ringing…'), findsOneWidget);
    // In the chat from the start, not once it's over.
    final id = c.read(messagesProvider).last.id;
    expect(
      (c.read(messagesProvider).last.body as CallBody).outcome,
      CallOutcome.ringing,
    );
    await frames(t, 4500);
    expect(find.text('Direct, phone to phone · encrypted'), findsOneWidget);
    expect(
      (c.read(messagesProvider).last.body as CallBody).outcome,
      CallOutcome.live,
    );
    await t.tap(find.bySemanticsLabel('End'));
    await frames(t);
    expect(
      c
          .read(messagesProvider)
          .where(
            (m) => m.body is CallBody && (m.body as CallBody).outcome.going,
          ),
      isEmpty,
    );
    final last = c.read(messagesProvider).last;
    expect(last.id, id);
    final row = last.body as CallBody;
    expect(row.outcome, CallOutcome.answered);
    expect(row.length, greaterThan(Duration.zero));
    expect(t.takeException(), isNull);
    await close(t);
  });

  testWidgets('"call me" makes Shruti call back', (t) async {
    await open(t);
    await t.enterText(find.byType(EditableText), 'call me?');
    await frames(t, 200);
    await t.tap(find.bySemanticsLabel('Send'));
    await frames(t, 800);
    expect(find.byType(CallPage), findsOneWidget);
    expect(find.text('is calling you'), findsOneWidget);
    await t.tap(find.bySemanticsLabel('Accept'));
    await frames(t, 600);
    // A video call: her picture and the control bar.
    expect(find.bySemanticsLabel('End call'), findsOneWidget);
    await t.tap(find.bySemanticsLabel('End call'));
    await frames(t);
    expect(find.byType(CallPage), findsNothing);
    expect(t.takeException(), isNull);
    await close(t);
  });

  testWidgets('a call shrinks to its island; the chat works; it comes back', (
    t,
  ) async {
    final c = await open(t);
    await t.tap(find.bySemanticsLabel('Voice call'));
    await frames(t, 4500);
    expect(find.text('Direct, phone to phone · encrypted'), findsOneWidget);
    // Chat: the call shrinks, the chat is usable around it.
    await t.tap(
      find.descendant(
        of: find.byType(CallPage),
        matching: find.bySemanticsLabel('Chat'),
      ),
    );
    await frames(t);
    expect(c.read(callMinimizedProvider), isTrue);
    expect(find.bySemanticsLabel('Back to the call'), findsOneWidget);
    await t.enterText(find.byType(EditableText), 'still on');
    await frames(t, 200);
    await t.tap(find.bySemanticsLabel('Send'));
    await frames(t, 200);
    expect((c.read(messagesProvider).last.body as TextBody).text, 'still on');
    // Back to it, then shrink again with the button, and end from there.
    expect(find.bySemanticsLabel('Back to the call'), findsOneWidget);
    await t.tap(
      find.descendant(
        of: find.byType(CallPage),
        matching: find.text(c.read(pairingProvider).partner.name),
      ),
    );
    await frames(t);
    await frames(t);
    expect(find.text('Direct, phone to phone · encrypted'), findsOneWidget);
    await t.tap(find.bySemanticsLabel('Minimize call'));
    await frames(t);
    await t.tap(find.bySemanticsLabel('End'));
    await frames(t);
    expect(c.read(callSessionProvider), isNull);
    // The call's row stays where the call started, above what was said
    // during it.
    final ms = c.read(messagesProvider);
    final call = ms.lastIndexWhere((m) => m.body is CallBody);
    final said = ms.indexWhere(
      (m) => m.body is TextBody && (m.body as TextBody).text == 'still on',
    );
    expect((ms[call].body as CallBody).outcome, CallOutcome.answered);
    expect(call, lessThan(said));
    expect(t.takeException(), isNull);
    await close(t);
  });

  testWidgets('output and moments on a video call', (t) async {
    final c = await open(t);
    await t.tap(find.bySemanticsLabel('Video call'));
    await frames(t, 4500);
    expect(find.bySemanticsLabel('End call'), findsOneWidget);
    // A tap on the video hides the controls; another brings them back.
    await t.tapAt(const Offset(195, 420));
    await frames(t, 300);
    expect(find.bySemanticsLabel('End call').hitTestable(), findsNothing);
    await t.tapAt(const Offset(195, 420));
    await frames(t, 300);
    expect(find.bySemanticsLabel('End call').hitTestable(), findsOneWidget);
    // A video call starts on the speaker; a tap swaps to the phone.
    expect(find.bySemanticsLabel('Speaker'), findsOneWidget);
    await t.tap(find.bySemanticsLabel('Speaker'));
    await frames(t, 300);
    expect(find.bySemanticsLabel('Phone'), findsOneWidget);
    // Moments: the strip, then a kiss goes.
    await t.tap(find.bySemanticsLabel('Moments'));
    await frames(t, 300);
    await t.tap(find.bySemanticsLabel('Send Kiss'));
    await frames(t, 300);
    expect(
      c.read(messagesProvider).any((m) => m.fromMe && m.body is MomentBody),
      isTrue,
    );
    await t.tap(find.bySemanticsLabel('End call'));
    await frames(t, 2600);
    expect(t.takeException(), isNull);
    await close(t);
  });

  /// Android's answers on the call channel: floating and full screen
  /// both off. Asked for now, as on Android.
  List<String> permissionsOff(WidgetTester t) {
    final asked = <String>[];
    CallPlatform.asksPermissions = true;
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('august/call'),
      (call) async {
        asked.add(call.method);
        return switch (call.method) {
          'canFloat' || 'canFullScreen' => false,
          'unlock' => true,
          _ => null,
        };
      },
    );
    addTearDown(() {
      CallPlatform.asksPermissions = false;
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('august/call'),
        null,
      );
    });
    return asked;
  }

  testWidgets(
    'calling: floating, then full screen, are asked for before it dials',
    (t) async {
      final asked = permissionsOff(t);
      final link = _Link();
      final c = await open(t, link: link);
      await t.tap(find.bySemanticsLabel('Video call'));
      await frames(t);
      expect(find.text('Keep the call outside August'), findsOneWidget);
      expect(c.read(callSessionProvider), isNull);
      await t.tap(find.text('Open settings'));
      // Settings, and back (here: it didn't open, so a moment).
      await frames(t, 2500);
      expect(asked, contains('askFloat'));
      expect(find.text('Keep the call outside August'), findsNothing);
      expect(find.text('Ring over the lock screen'), findsOneWidget);
      expect(c.read(callSessionProvider), isNull);
      await t.tap(find.text('Not now'));
      await frames(t);
      // Now it dials.
      expect(find.text('Ring over the lock screen'), findsNothing);
      expect(c.read(callSessionProvider), isNotNull);
      expect(asked, isNot(contains('askFullScreen')));
      link.say(const CallUpdate(CallPhase.connected));
      await frames(t);
      // The caller was asked already: not again.
      expect(find.text('Keep the call outside August'), findsNothing);
      link.say(const CallUpdate(CallPhase.ended, CallEnd.hungUp));
      await frames(t);
      expect(t.takeException(), isNull);
      await close(t);
    },
  );

  testWidgets('answering: the same two, asked once it connects', (t) async {
    final asked = permissionsOff(t);
    Push.accepted('c3', video: false);
    final link = _Link();
    await open(t, link: link);
    await frames(t);
    expect(find.text('Keep the call outside August'), findsNothing);
    link.say(const CallUpdate(CallPhase.connected));
    await frames(t);
    expect(find.text('Keep the call outside August'), findsOneWidget);
    await t.tap(find.text('Not now'));
    await frames(t);
    expect(find.text('Ring over the lock screen'), findsOneWidget);
    await t.tap(find.text('Open settings'));
    await frames(t, 2500);
    expect(asked, contains('askFullScreen'));
    expect(asked, isNot(contains('askFloat')));
    expect(find.text('Ring over the lock screen'), findsNothing);
    link.say(const CallUpdate(CallPhase.ended, CallEnd.hungUp));
    await frames(t);
    expect(t.takeException(), isNull);
    await close(t);
  });

  testWidgets('opened by Accept: straight to the call, answering', (t) async {
    Push.accepted('c1', video: false);
    final link = _Link();
    final c = await open(t, link: link);
    await frames(t);
    // No ringing stage, no Accept to tap: it's connecting.
    expect(find.text('is calling you'), findsNothing);
    expect(find.text('Connecting…'), findsOneWidget);
    expect(link.answered, 1);
    expect(c.read(callSessionProvider)?.id, 'c1');
    link.say(const CallUpdate(CallPhase.connected));
    await frames(t);
    expect(find.text('Direct, phone to phone · encrypted'), findsOneWidget);
    expect(link.answered, 1);
    link.say(const CallUpdate(CallPhase.ended, CallEnd.hungUp));
    await frames(t);
    expect(t.takeException(), isNull);
    await close(t);
  });

  testWidgets('the network goes mid-call: "Connecting…", still on; back', (
    t,
  ) async {
    Push.accepted('c4', video: false);
    final link = _Link();
    final c = await open(t, link: link);
    await frames(t);
    link.say(const CallUpdate(CallPhase.connected));
    await frames(t, 2100);
    expect(find.text('0:02'), findsOneWidget);

    link.say(const CallUpdate(CallPhase.reconnecting));
    await frames(t);
    expect(find.text('Connecting…'), findsOneWidget);
    expect(find.text('0:02'), findsNothing);
    // Still on: the call, its controls, its time still counting.
    expect(c.read(callSessionProvider)?.id, 'c4');
    expect(find.text('End'), findsOneWidget);

    link.say(const CallUpdate(CallPhase.connected));
    await frames(t);
    expect(find.text('Connecting…'), findsNothing);
    expect(find.text('0:03'), findsOneWidget);
    link.say(const CallUpdate(CallPhase.ended, CallEnd.hungUp));
    await frames(t);
    expect(t.takeException(), isNull);
    await close(t);
  });

  testWidgets(
    'opened by its ringing notification: the call rings, over the PIN lock',
    (t) async {
      Push.rang('c2', video: true);
      final link = _Link();
      final c = await open(t, link: link, locked: true);
      await frames(t);
      // Straight to the call screen, ringing, before its offer's in: above
      // August's lock, which is still there under it.
      expect(c.read(callSessionProvider)?.id, 'c2');
      expect(find.text('is calling you'), findsOneWidget);
      expect(find.byType(LockScreen), findsOneWidget);
      expect(link.expected, ['c2']);
      expect(link.answered, 0);
      link.say(const CallUpdate(CallPhase.ended, CallEnd.theyHungUp));
      await frames(t);
      expect(c.read(callSessionProvider), isNull);
      expect(find.byType(LockScreen), findsOneWidget);
      expect(t.takeException(), isNull);
      await close(t);
    },
  );
}

/// A call on Neon, without the network: it does what it's told to say.
class _Link implements CallLink {
  final _updates = StreamController<CallUpdate>.broadcast();
  void say(CallUpdate u) => _updates.add(u);

  @override
  Stream<CallUpdate> get updates => _updates.stream;
  @override
  String? get callId => null;
  @override
  Future<void> dial({required bool video, required String id}) async =>
      say(const CallUpdate(CallPhase.ringing));
  var answered = 0;
  final expected = <String>[];
  @override
  void expect(String id) => expected.add(id);
  @override
  Future<void> answer() async => answered++;
  @override
  Future<void> hangUp() async =>
      say(const CallUpdate(CallPhase.ended, CallEnd.hungUp));
  @override
  void mute(bool on) {}
  @override
  void cameraOff(bool off) {}
  @override
  Future<void> flip() async {}
  @override
  void speaker(bool on) {}
  @override
  Future<List<AudioOut>> outputs() async => const [
    AudioOut('earpiece', ''),
    AudioOut('speaker', ''),
  ];
  @override
  Future<void> output(String id) async {}
  @override
  Widget? remoteView() => null;
  @override
  Widget? localView({bool mirror = true}) => null;
  @override
  ({String? remote, String? local})? videoTracks() => null;
}
