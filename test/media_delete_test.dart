import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:august/app/app.dart';
import 'package:august/app/router.dart';
import 'package:august/data/models.dart';
import 'package:august/data/providers.dart';
import 'package:august/features/media/media_viewer.dart';
import 'package:august/features/space/space_page.dart';
import 'package:august/net/wire.dart';

/// Deleting photos and videos: the files go from this phone, the
/// messages stay and say so.
void main() {
  Future<void> frames(WidgetTester t, [int n = 14]) async {
    for (var i = 0; i < n; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
  }

  Future<ProviderContainer> open(WidgetTester t, String route) async {
    t.view.physicalSize = const Size(1170, 2532);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final c = ProviderContainer();
    addTearDown(c.dispose);
    c
        .read(sessionProvider.notifier)
        .set(c.read(sessionProvider).copyWith(locked: false));
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: AugustApp(initialRoute: route),
      ),
    );
    await frames(t);
    return c;
  }

  Future<void> close(WidgetTester t) async {
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(seconds: 5));
  }

  test('a deleted one is kept marked', () {
    final m = Message(
      id: 'm1',
      fromMe: true,
      at: DateTime(2026),
      body: const PhotoBody([Media(id: 'a', art: 1, gone: true)]),
    );
    final back = Wire.message(Wire.fromMessage(m, local: true));
    expect((back.body as PhotoBody).photos.single.gone, isTrue);
  });

  testWidgets('deleted: out of Space, and the chat says so', (t) async {
    final c = await open(t, Routes.chat);
    final before = viewerItems(c.read(messagesProvider), partner: 'x');
    // The newest: on screen at the bottom of the chat.
    final first = before.last;
    final whole = switch (first.message!.body) {
      PhotoBody(:final photos) when photos.length > 1 => 'Photos deleted',
      PhotoBody() => 'Photo deleted',
      RoundVideoBody() => 'Round video deleted',
      _ => 'Video deleted',
    };
    // Every piece of the first media message.
    final ids = switch (first.message!.body) {
      PhotoBody(:final photos) => [for (final p in photos) p.id],
      VideoBody(:final video) => [video.id],
      RoundVideoBody(:final video) => [video.id],
      _ => <String>[],
    };
    c.read(messagesProvider.notifier).deleteMedia({first.message!.id: ids});
    final after = viewerItems(c.read(messagesProvider), partner: 'x');
    expect(after.length, before.length - ids.length);
    expect(
      c.read(messagesProvider).any((m) => m.id == first.message!.id),
      isTrue,
      reason: 'the message stays',
    );
    // Scroll the chat to it.
    await t.pump();
    await frames(t);
    expect(find.text(whole, skipOffstage: false), findsWidgets);
    await close(t);
  });

  testWidgets('Media: a long press picks, ⋯ deletes the picked', (t) async {
    final c = await open(t, Routes.space);
    final total = viewerItems(c.read(messagesProvider), partner: 'x').length;
    await t.tap(find.text('Media in the chat'));
    await frames(t);
    expect(find.byType(AllMediaPage), findsOneWidget);
    final thumbs = find.descendant(
      of: find.byType(MediaGrid),
      matching: find.byType(GestureDetector),
    );
    await t.longPress(thumbs.first);
    await frames(t, 4);
    expect(find.text('1 selected'), findsOneWidget);
    await t.tap(thumbs.at(1));
    await frames(t, 4);
    expect(find.text('2 selected'), findsOneWidget);
    await t.tap(find.bySemanticsLabel('More'));
    await frames(t);
    await t.tap(find.text('Delete'));
    await frames(t);
    expect(find.text('Delete 2 items?'), findsOneWidget);
    await t.tap(find.text('Delete').last);
    await frames(t);
    expect(
      viewerItems(c.read(messagesProvider), partner: 'x').length,
      total - 2,
    );
    expect(find.text('Media'), findsOneWidget, reason: 'picking ends');
    await close(t);
  });
}
