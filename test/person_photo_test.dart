import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:august/app/app.dart';
import 'package:august/data/providers.dart';
import 'package:august/features/common/avatar.dart';
import 'package:august/features/common/person_photo.dart';

/// A tap on their picture at the top of the chat shows it full screen;
/// with just their initial, there's nothing to open.
void main() {
  // The smallest PNG there is: one clear pixel.
  const png = [
    0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0x00, 0x00, 0x00, 0x0d, //
    0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
    0x08, 0x06, 0x00, 0x00, 0x00, 0x1f, 0x15, 0xc4, 0x89, 0x00, 0x00, 0x00,
    0x0d, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9c, 0x63, 0x00, 0x01, 0x00, 0x00,
    0x05, 0x00, 0x01, 0x0d, 0x0a, 0x2d, 0xb4, 0x00, 0x00, 0x00, 0x00, 0x49,
    0x45, 0x4e, 0x44, 0xae, 0x42, 0x60, 0x82,
  ];

  Future<ProviderContainer> open(WidgetTester t, {String? photo}) async {
    t.view.physicalSize = const Size(1170, 2532);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final c = ProviderContainer();
    addTearDown(c.dispose);
    c
        .read(sessionProvider.notifier)
        .set(c.read(sessionProvider).copyWith(locked: false));
    final p = c.read(pairingProvider);
    c
        .read(pairingProvider.notifier)
        .set(
          p.copyWith(
            partner: photo == null
                ? p.partner.copyWith(clearPhoto: true)
                : p.partner.copyWith(photo: photo),
          ),
        );
    await t.pumpWidget(
      UncontrolledProviderScope(container: c, child: const AugustApp()),
    );
    await frames(t);
    return c;
  }

  Future<void> close(WidgetTester t) async {
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(seconds: 5));
  }

  testWidgets('their picture opens full screen, and back closes it', (t) async {
    final dir = Directory.systemTemp.createTempSync('pfp');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/partner')..writeAsBytesSync(png);
    final c = await open(t, photo: file.path);
    final name = c.read(pairingProvider).partner.name;

    await t.tap(find.bySemanticsLabel('$name’s picture').first);
    await frames(t);
    expect(find.byType(PersonPhotoPage), findsOneWidget);
    expect(
      t.widget<PersonPhotoPage>(find.byType(PersonPhotoPage)).path,
      file.path,
    );

    await t.tap(find.bySemanticsLabel('Back'));
    await frames(t);
    expect(find.byType(PersonPhotoPage), findsNothing);
    await close(t);
  });

  testWidgets('a swipe down closes it too', (t) async {
    final dir = Directory.systemTemp.createTempSync('pfp');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/partner')..writeAsBytesSync(png);
    final c = await open(t, photo: file.path);
    final name = c.read(pairingProvider).partner.name;
    await t.tap(find.bySemanticsLabel('$name’s picture').first);
    await frames(t);

    await t.drag(find.byType(PersonPhotoPage), const Offset(0, 300));
    await frames(t);
    expect(find.byType(PersonPhotoPage), findsNothing);
    await close(t);
  });

  testWidgets('just their initial: a tap opens nothing', (t) async {
    await open(t);
    await t.tap(find.byType(Avatar).first);
    await frames(t);
    expect(find.byType(PersonPhotoPage), findsNothing);
    await close(t);
  });
}

Future<void> frames(WidgetTester t) async {
  for (var i = 0; i < 16; i++) {
    await t.pump(const Duration(milliseconds: 50));
  }
}
