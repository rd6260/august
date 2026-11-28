import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:august/app/app.dart';
import 'package:august/data/models.dart';
import 'package:august/data/providers.dart';
import 'package:august/features/chat/bubbles.dart';
import 'package:august/features/chat/message_actions.dart';
import 'package:august/features/common/reaction_bar.dart';
import 'package:august/mock/mock_data.dart';

/// The long-press menu offers only what fits the message.
void main() {
  Future<void> actionsFor(WidgetTester t, Message m) async {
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
    await t.pump(const Duration(milliseconds: 600));
    unawaited(
      showMessageActions(
        t.element(find.byType(Scrollable).first),
        m: m,
        locate: () => MessageSpot(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(150, 400, 225, 60),
            const Radius.circular(20),
          ),
        ),
      ),
    );
    for (var i = 0; i < 12; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> close(WidgetTester t) async {
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(seconds: 5));
  }

  testWidgets('a sticker has no Save media', (t) async {
    await actionsFor(
      t,
      MockData.messages().firstWhere((m) => m.body is StickerBody),
    );
    expect(find.text('Save media'), findsNothing);
    expect(find.text('Reply'), findsOneWidget);
    expect(find.text('Delete for me'), findsOneWidget);
    await close(t);
  });

  testWidgets('a photo can be saved; text can be copied', (t) async {
    await actionsFor(
      t,
      MockData.messages().firstWhere((m) => m.body is PhotoBody),
    );
    expect(find.text('Save media'), findsOneWidget);
    expect(find.text('Copy'), findsNothing);
    await close(t);
    await actionsFor(
      t,
      MockData.messages().firstWhere((m) => m.body is TextBody),
    );
    expect(find.text('Copy'), findsOneWidget);
    expect(find.text('Save media'), findsNothing);
    await close(t);
  });

  Future<Finder> longPressMangoes(WidgetTester t) async {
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
    await t.pump(const Duration(milliseconds: 600));
    // Mine, in the middle of the screen: room above and below.
    final bubble = find.text('grabbing the mangoes on the way').first;
    await t.longPress(bubble);
    for (var i = 0; i < 12; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(find.byType(MessageActions), findsOneWidget);
    return bubble;
  }

  testWidgets('the menu lights the message itself, with no copy of it', (
    t,
  ) async {
    final bubble = await longPressMangoes(t);
    expect(
      find.descendant(
        of: find.byType(MessageActions),
        matching: find.byType(MessageView),
      ),
      findsNothing,
    );
    final at = t.getRect(bubble);
    expect(t.getRect(find.byType(ReactionBar)).bottom, lessThan(at.top));
    expect(t.getRect(find.text('Reply')).top, greaterThan(at.bottom));
    await close(t);
  });

  testWidgets('a tap beside the message closes; on the bubble it stays', (
    t,
  ) async {
    final bubble = await longPressMangoes(t);
    // The lit bubble keeps the touch, so the tap "misses" its text.
    await t.tap(bubble, warnIfMissed: false);
    for (var i = 0; i < 12; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(find.byType(MessageActions), findsOneWidget);

    // Mine sit on the right, so the far left of the same row is empty.
    await t.tapAt(Offset(20, t.getCenter(bubble).dy));
    for (var i = 0; i < 12; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(find.byType(MessageActions), findsNothing);
    await close(t);
  });

  testWidgets('the menu and scrolling leave the keyboard up', (t) async {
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
    await t.pump(const Duration(milliseconds: 600));
    final composer = find.byType(EditableText).first;
    await t.showKeyboard(composer);
    await t.pump(const Duration(milliseconds: 300));
    bool typing() =>
        t.widget<EditableText>(composer).focusNode.hasFocus &&
        t.testTextInput.isVisible;
    expect(typing(), isTrue);

    await t.longPress(find.text('grabbing the mangoes on the way').first);
    for (var i = 0; i < 12; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(find.byType(MessageActions), findsOneWidget);
    expect(typing(), isTrue);

    // Closed from outside, the keyboard is still there to type on.
    await t.tapAt(const Offset(20, 300));
    for (var i = 0; i < 12; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(find.byType(MessageActions), findsNothing);
    expect(typing(), isTrue);

    await t.drag(
      find.byWidgetPredicate(
        (w) => w is Scrollable && w.axisDirection == AxisDirection.up,
      ),
      const Offset(0, 300),
    );
    await t.pump(const Duration(milliseconds: 600));
    expect(typing(), isTrue);
    await close(t);
  });
}
