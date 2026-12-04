import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:august/app/app.dart';
import 'package:august/app/router.dart';
import 'package:august/data/models.dart';
import 'package:august/data/providers.dart';

/// The doodles screen lists boards by when they were last drawn on, the
/// newest first.
void main() {
  testWidgets('the board drawn on last comes first', (t) async {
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
    Future<void> frames() async {
      for (var i = 0; i < 16; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
    }

    await frames();
    // Left to right, then down: the "New doodle" tile, then the boards.
    List<String> order() {
      final names = [for (final d in c.read(doodlesProvider)) d.name];
      final at = {
        for (final n in names) n: t.getRect(find.text(n).first).topLeft,
      };
      return names..sort((a, b) {
        final dy = at[a]!.dy.compareTo(at[b]!.dy);
        return dy != 0 ? dy : at[a]!.dx.compareTo(at[b]!.dx);
      });
    }

    final before = order();
    final oldest = before.last;
    final id = c.read(doodlesProvider).firstWhere((d) => d.name == oldest).id;
    c.read(doodlesProvider.notifier).setStrokes(id, const <Stroke>[]);
    await frames();
    expect(order(), [oldest, ...before.take(before.length - 1)]);

    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(seconds: 5));
  });
}
