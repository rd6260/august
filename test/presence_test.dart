import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:august/app/app.dart';
import 'package:august/data/models.dart';
import 'package:august/data/providers.dart';
import 'package:august/data/repositories.dart';
import 'package:august/features/common/last_seen.dart';
import 'package:august/mock/mock_repositories.dart';

/// Online only while their August is on screen; "last seen …" the moment
/// it isn't; nothing when one of you doesn't share it.
void main() {
  group('lastSeenWhen', () {
    final now = DateTime(2026, 11, 29, 18);
    test('today, yesterday, this week, then the date', () {
      expect(lastSeenWhen(DateTime(2026, 11, 29, 14, 32), now: now), '14:32');
      expect(
        lastSeenWhen(DateTime(2026, 11, 28, 22, 10), now: now),
        'yesterday 22:10',
      );
      expect(lastSeenWhen(DateTime(2026, 11, 26, 9, 5), now: now), 'Thu 09:05');
      expect(lastSeenWhen(DateTime(2026, 11, 4, 9), now: now), '4 Nov');
      expect(lastSeenWhen(DateTime(2025, 12, 31, 9), now: now), '31 Dec 2025');
    });
  });

  late MockChatRepository repo;

  Future<ProviderContainer> open(WidgetTester t) async {
    t.view.physicalSize = const Size(1170, 2532);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final c = ProviderContainer(
      overrides: [
        chatRepositoryProvider.overrideWith((ref) {
          repo = MockChatRepository(replyDelay: const Duration(hours: 1));
          ref.onDispose(repo.dispose);
          return repo;
        }),
      ],
    );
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

  Future<void> close(WidgetTester t) async {
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(seconds: 10));
  }

  testWidgets('on screen, then gone: last seen, its time in dots', (t) async {
    final c = await open(t);
    repo.push(const PresenceChanged(here: true));
    await t.pump(const Duration(milliseconds: 100));
    expect(c.read(pairingProvider).presence, Presence.online);
    expect(find.text('online'), findsOneWidget);

    final left = DateTime.now().copyWith(hour: 14, minute: 32);
    repo.push(PresenceChanged(here: false, lastSeen: left));
    await t.pump(const Duration(milliseconds: 100));
    expect(c.read(pairingProvider).presence, Presence.away);
    expect(find.text('online'), findsNothing);
    // "last seen 14:32", the time in the dot-matrix face.
    final status = find.byType(DotNumbers);
    expect(t.widget<DotNumbers>(status).text, 'last seen 14:32');
    expect(t.takeException(), isNull);
    await close(t);
  });

  testWidgets('typing shows over it, and lapses if "stopped" is lost', (
    t,
  ) async {
    final c = await open(t);
    repo.push(PresenceChanged(here: false, lastSeen: DateTime.now()));
    repo.push(const TypingChanged(true));
    await t.pump(const Duration(milliseconds: 100));
    expect(c.read(pairingProvider).presence, Presence.typing);
    // No "stopped" ever comes: 7 s on, back to what it was.
    await t.pump(const Duration(seconds: 8));
    expect(c.read(pairingProvider).presence, Presence.away);
    await close(t);
  });

  testWidgets('not shared: no status at all, and no dot', (t) async {
    final c = await open(t);
    repo.push(PresenceChanged(here: false, lastSeen: DateTime.now()));
    await t.pump(const Duration(milliseconds: 100));
    expect(find.byType(DotNumbers), findsOneWidget);
    repo.push(const PresenceChanged(here: false, hidden: true));
    await t.pump(const Duration(milliseconds: 100));
    expect(c.read(pairingProvider).presence, Presence.hidden);
    expect(c.read(pairingProvider).lastSeen, isNull);
    expect(find.byType(DotNumbers), findsNothing);
    expect(find.text('online'), findsNothing);
    await close(t);
  });

  test('the setting is kept', () {
    const s = AppSettings(shareLastSeen: false);
    expect(AppSettings.fromJson(s.toJson()).shareLastSeen, isFalse);
    expect(const AppSettings().shareLastSeen, isTrue);
  });
}
