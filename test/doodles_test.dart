import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:august/app/app.dart';
import 'package:august/app/router.dart';
import 'package:august/data/models.dart';
import 'package:august/data/providers.dart';
import 'package:august/features/doodles/board_page.dart';

/// Doodles end to end: make a board, draw, undo and redo, erase, lasso.
void main() {
  Future<void> frames(WidgetTester t, [int ms = 700]) async {
    for (var i = 0; i < ms; i += 50) {
      await t.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> stroke(WidgetTester t, Offset from, List<Offset> steps) async {
    final g = await t.startGesture(from);
    for (final d in steps) {
      for (var i = 0; i < 8; i++) {
        await g.moveBy(d / 8);
        await t.pump(const Duration(milliseconds: 16));
      }
    }
    await g.up();
    await frames(t, 200);
  }

  testWidgets('a new board: draw, undo, redo, erase, lasso and delete', (
    t,
  ) async {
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
        child: const AugustApp(initialRoute: Routes.doodles),
      ),
    );
    await frames(t);

    await t.tap(find.bySemanticsLabel('New doodle').first);
    await frames(t);
    await t.enterText(find.byType(EditableText), 'Weekend');
    await t.tap(find.text('Create'));
    await frames(t);
    expect(find.byType(BoardPage), findsOneWidget);
    final id = c.read(doodlesProvider).first.id;
    List<Stroke> strokes() =>
        c.read(doodlesProvider).firstWhere((d) => d.id == id).strokes;
    expect(c.read(messagesProvider).last.body, isA<SystemBody>());

    await stroke(t, const Offset(100, 400), [const Offset(150, 40)]);
    await stroke(t, const Offset(100, 600), [const Offset(150, 0)]);
    expect(strokes().length, 2);
    expect(strokes().first.tool, PenTool.brush);

    await t.tap(find.bySemanticsLabel('Undo'));
    await frames(t, 200);
    expect(strokes().length, 1);
    await t.tap(find.bySemanticsLabel('Redo'));
    await frames(t, 200);
    expect(strokes().length, 2);

    // The eraser takes the stroke it crosses.
    await t.tap(find.bySemanticsLabel('Eraser'));
    await frames(t, 200);
    await stroke(t, const Offset(175, 560), [const Offset(0, 80)]);
    expect(strokes().length, 1);

    // The lasso picks the first stroke; Delete takes it away.
    await t.tap(find.bySemanticsLabel('Lasso'));
    await frames(t, 200);
    await stroke(t, const Offset(70, 340), [
      const Offset(220, 0),
      const Offset(0, 140),
      const Offset(-220, 0),
      const Offset(0, -140),
    ]);
    expect(find.text('1 stroke selected'), findsOneWidget);
    await t.tap(find.bySemanticsLabel('Delete'));
    await frames(t, 200);
    expect(strokes(), isEmpty);
    expect(t.takeException(), isNull);

    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('a lasso selection pinches and turns with two fingers', (
    t,
  ) async {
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
        child: const AugustApp(initialRoute: Routes.doodles),
      ),
    );
    await frames(t);
    await t.tap(find.bySemanticsLabel('New doodle').first);
    await frames(t);
    await t.enterText(find.byType(EditableText), 'Pinch');
    await t.tap(find.text('Create'));
    await frames(t);
    final id = c.read(doodlesProvider).first.id;
    Stroke line() =>
        c.read(doodlesProvider).firstWhere((d) => d.id == id).strokes.single;
    // A level line, then the lasso round it.
    await stroke(t, const Offset(120, 400), [const Offset(120, 0)]);
    final width = line().size;
    double span(Stroke s, double Function(Offset) on) =>
        s.points.map(on).reduce(math.max) - s.points.map(on).reduce(math.min);
    final long = span(line(), (p) => p.dx);
    await t.tap(find.bySemanticsLabel('Lasso'));
    await frames(t, 200);
    await stroke(t, const Offset(90, 360), [
      const Offset(180, 0),
      const Offset(0, 80),
      const Offset(-180, 0),
      const Offset(0, -80),
    ]);
    expect(find.text('1 stroke selected'), findsOneWidget);

    // Two fingers, away from it: moving apart, twice as big.
    Future<void> twoFingers(
      List<Offset> from,
      List<Offset> to, {
      int steps = 12,
    }) async {
      final a = await t.startGesture(from[0], pointer: 7);
      final b = await t.startGesture(from[1], pointer: 8);
      for (var i = 1; i <= steps; i++) {
        await a.moveTo(Offset.lerp(from[0], to[0], i / steps)!);
        await b.moveTo(Offset.lerp(from[1], to[1], i / steps)!);
        await t.pump(const Duration(milliseconds: 16));
      }
      await a.up();
      await b.up();
      await frames(t, 200);
    }

    await twoFingers(
      [const Offset(150, 560), const Offset(250, 560)],
      [const Offset(100, 560), const Offset(300, 560)],
    );
    expect(span(line(), (p) => p.dx), closeTo(long * 2, long * 0.15));
    expect(line().size, closeTo(width * 2, width * 0.15));
    // Still picked: a quarter turn makes it stand up.
    expect(find.text('1 stroke selected'), findsOneWidget);
    await twoFingers(
      [const Offset(150, 560), const Offset(250, 560)],
      [const Offset(200, 510), const Offset(200, 610)],
      steps: 20,
    );
    expect(span(line(), (p) => p.dx), lessThan(span(line(), (p) => p.dy) / 4));
    expect(t.takeException(), isNull);

    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(seconds: 5));
  });
}
