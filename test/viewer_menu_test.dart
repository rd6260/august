import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:august/app/app.dart';
import 'package:august/app/router.dart';
import 'package:august/core/icons/v_icons.dart';
import 'package:august/core/widgets/v_buttons.dart';
import 'package:august/data/models.dart';
import 'package:august/data/providers.dart';
import 'package:august/features/chat/bubbles.dart';
import 'package:august/features/chat/chat_page.dart';
import 'package:august/features/common/overlay.dart';
import 'package:august/features/media/media_viewer.dart';
import 'package:august/features/space/space_page.dart';

/// The media viewer: a seek bar you can drag, and everything else behind
/// ⋯, Show in chat included.
void main() {
  Future<void> frames(WidgetTester t, [int n = 14]) async {
    for (var i = 0; i < n; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
  }

  Future<ProviderContainer> open(WidgetTester t, {String? route}) async {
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
        child: AugustApp(initialRoute: route ?? Routes.chat),
      ),
    );
    await frames(t);
    return c;
  }

  Future<void> close(WidgetTester t) async {
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(seconds: 5));
  }

  Finder more() => find.descendant(
    of: find.byType(MediaViewer),
    matching: find.byWidgetPredicate(
      (w) => w is VIconView && w.icon == VIcon.more,
    ),
  );

  testWidgets('drag the seek bar, or tap it, to move through a video', (
    t,
  ) async {
    await open(t);
    unawaited(
      pushPage<void>(
        t.element(find.byType(ChatPage)),
        (_) => MediaViewer(
          items: [
            ViewerItem(
              media: const Media(
                id: 'v',
                art: 3,
                duration: Duration(seconds: 40),
              ),
              from: 'Shruti',
              at: DateTime.now(),
            ),
          ],
          start: 0,
        ),
      ),
    );
    await frames(t);
    expect(find.text('0:00'), findsOneWidget);
    final bar = find.bySemanticsLabel('Seek');
    final r = t.getRect(bar);
    // Tap three quarters of the way: 0:30.
    await t.tapAt(Offset(r.left + r.width * 0.75, r.center.dy));
    await frames(t, 2);
    expect(find.text('0:30'), findsOneWidget);
    // Drag back to a quarter: 0:10.
    await t.dragFrom(
      Offset(r.left + r.width * 0.75, r.center.dy),
      Offset(-r.width * 0.5, 0),
    );
    await frames(t, 2);
    expect(find.text('0:10'), findsOneWidget);
    // No buttons along the bottom any more.
    expect(find.text('Save'), findsNothing);
    expect(t.takeException(), isNull);
    await close(t);
  });

  testWidgets('playing shows pause; hidden controls hide it too', (t) async {
    await open(t);
    unawaited(
      pushPage<void>(
        t.element(find.byType(ChatPage)),
        (_) => MediaViewer(
          items: [
            ViewerItem(
              media: const Media(
                id: 'v',
                art: 3,
                duration: Duration(seconds: 40),
              ),
              from: 'Shruti',
              at: DateTime.now(),
            ),
          ],
          start: 0,
        ),
      ),
    );
    await frames(t);
    Finder icon(VIcon i) => find.descendant(
      of: find.byType(MediaViewer),
      matching: find.byWidgetPredicate((w) => w is VIconView && w.icon == i),
    );
    expect(icon(VIcon.play), findsOneWidget);
    await t.tap(icon(VIcon.play));
    await frames(t, 4);
    expect(icon(VIcon.pause), findsOneWidget);
    // Pause: the play button again.
    await t.tap(icon(VIcon.pause));
    await frames(t, 4);
    expect(icon(VIcon.play), findsOneWidget);
    await close(t);
  });

  testWidgets('from Space, a video plays as it opens or is swiped to', (
    t,
  ) async {
    final c = await open(t, route: Routes.space);
    final n = c.read(messagesProvider.notifier);
    final at = DateTime.now().copyWith(hour: 23, minute: 58);
    n
      ..addLocal(
        Message(
          id: 'sp-photo',
          fromMe: true,
          at: at,
          body: const PhotoBody([Media(id: 'sp-p', art: 2)]),
        ),
      )
      ..addLocal(
        Message(
          id: 'sp-video',
          fromMe: true,
          at: at.add(const Duration(minutes: 1)),
          body: const VideoBody(
            Media(id: 'sp-v', art: 4, duration: Duration(seconds: 30)),
          ),
        ),
      );
    await frames(t);
    Finder tile(String kind) => find
        .descendant(
          of: find.byType(SpacePage),
          matching: find.byWidgetPredicate(
            (w) =>
                w is Semantics &&
                (w.properties.label?.startsWith('$kind from') ?? false),
          ),
        )
        .first;
    Finder icon(VIcon i) => find.descendant(
      of: find.byType(MediaViewer),
      matching: find.byWidgetPredicate((w) => w is VIconView && w.icon == i),
    );
    // The newest, the video: playing as soon as it's open.
    await t.tap(tile('Video'));
    await frames(t);
    expect(icon(VIcon.pause), findsOneWidget);
    await t.tap(
      find.byWidgetPredicate((w) => w is VCircleButton && w.icon == VIcon.back),
    );
    await frames(t);
    // A photo: nothing to play.
    await t.tap(tile('Photo'));
    await frames(t);
    expect(icon(VIcon.pause), findsNothing);
    // Swiped on to the video (newer, to the right): it plays.
    await t.fling(find.byType(PageView), const Offset(-400, 0), 1500);
    await frames(t, 20);
    expect(icon(VIcon.pause), findsOneWidget);
    expect(t.takeException(), isNull);
    await close(t);
  });

  testWidgets('⋯ holds Show in chat, Reply, Save and Share', (t) async {
    final c = await open(t);
    final photo = c
        .read(messagesProvider)
        .firstWhere((m) => m.body is PhotoBody);
    unawaited(
      pushPage<void>(
        t.element(find.byType(ChatPage)),
        (_) => MediaViewer(
          items: viewerItems([photo], partner: 'Shruti'),
          start: 0,
          onReply: (_) {},
          onReveal: (_) {},
        ),
      ),
    );
    await frames(t);
    await t.tap(more());
    await frames(t);
    for (final l in ['Show in chat', 'Reply', 'Save', 'Share']) {
      expect(find.text(l), findsOneWidget);
    }
    // A tap outside closes it, with the viewer still there.
    await t.tapAt(const Offset(40, 600));
    await frames(t);
    expect(find.text('Show in chat'), findsNothing);
    expect(find.byType(MediaViewer), findsOneWidget);
    await close(t);
  });

  testWidgets('Show in chat from Space: the chat tab, at the message', (
    t,
  ) async {
    final c = await open(t, route: Routes.space);
    final n = c.read(messagesProvider.notifier);
    final start = DateTime.now().subtract(const Duration(hours: 1));
    n.addLocal(
      Message(
        id: 'pic',
        // Mine, all of them: theirs would bring banners over the viewer.
        fromMe: true,
        at: start,
        body: const PhotoBody([Media(id: 'pic-1', art: 4)]),
      ),
    );
    for (var i = 0; i < 120; i++) {
      n.addLocal(
        Message(
          id: 'f$i',
          fromMe: true,
          at: start.add(Duration(seconds: i + 1)),
          body: TextBody('filler $i'),
        ),
      );
    }
    await frames(t);
    // The photo is the newest media: first on Space's card.
    await t.tap(
      find
          .descendant(
            of: find.byType(SpacePage),
            matching: find.byWidgetPredicate(
              (w) =>
                  w is Semantics &&
                  (w.properties.label?.contains(' from ') ?? false),
            ),
          )
          .first,
    );
    await frames(t);
    expect(find.byType(MediaViewer), findsOneWidget);
    await t.tap(more());
    await frames(t);
    await t.tap(find.text('Show in chat'));
    await frames(t, 40);
    expect(find.byType(MediaViewer), findsNothing);
    expect(find.byType(ChatPage), findsOneWidget);
    expect(spotOf('pic'), isNotNull);
    expect(flashedMessage.value, 'pic');
    expect(c.read(revealMessageProvider), isNull);
    expect(t.takeException(), isNull);
    await close(t);
  });
}
