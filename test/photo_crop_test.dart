import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:august/core/theme/v_colors.dart';
import 'package:august/features/settings/photo_crop.dart';

/// Your picture's fitting: the photo always covers the circle, and Use
/// saves what's in it as a square; Cancel saves nothing.
void main() {
  late Directory tmp;
  late String photo;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('august-crop');
  });

  tearDown(() async => tmp.delete(recursive: true));

  Future<void> open(WidgetTester t, List<String?> result) async {
    t.view.physicalSize = const Size(1170, 2532);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    // Where it saves (the app's support folder) is the temp folder.
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => tmp.path,
    );
    addTearDown(
      () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        null,
      ),
    );
    // A wide photo, 600 × 400.
    photo = (await t.runAsync(() async {
      final rec = ui.PictureRecorder();
      Canvas(rec).drawRect(
        const Rect.fromLTWH(0, 0, 600, 400),
        Paint()..color = VColors.white,
      );
      final image = await rec.endRecording().toImage(600, 400);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      final f = File('${tmp.path}/photo.png');
      await f.writeAsBytes(png!.buffer.asUint8List());
      return f.path;
    }))!;
    await t.pumpWidget(
      CupertinoApp(
        home: Builder(
          builder: (context) => GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () async => result.add(
              await Navigator.of(context).push<String>(
                CupertinoPageRoute(builder: (_) => PhotoCrop(photo: photo)),
              ),
            ),
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
    await t.tap(find.byType(GestureDetector).first);
    // The photo decodes on real time, not the test's.
    for (var i = 0; i < 40 && find.byType(RawImage).evaluate().isEmpty; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await t.pump(const Duration(milliseconds: 50));
    }
    await t.pump(const Duration(milliseconds: 600));
    expect(find.byType(RawImage), findsOneWidget);
  }

  /// The circle, as the page lays it out on this phone.
  Rect circle(WidgetTester t) {
    final s = t.getSize(find.byType(PhotoCrop));
    final d = (s.width - 48).clamp(0.0, s.height * 0.55);
    return Rect.fromCircle(
      center: Offset(s.width / 2, s.height * 0.46),
      radius: d / 2,
    );
  }

  testWidgets('a drag never uncovers the circle; Use saves a square', (
    t,
  ) async {
    final result = <String?>[];
    await open(t, result);
    final c = circle(t);
    // Shorter side across the circle: a wide photo just covers it top to
    // bottom.
    final at = t.getRect(find.byType(RawImage));
    expect(at.height, moreOrLessEquals(c.height, epsilon: 0.5));
    expect(at.width, greaterThan(c.width));

    // Dragged far right, it stops where its left edge meets the circle.
    await t.drag(find.byType(RawImage), const Offset(600, 300));
    await t.pump(const Duration(milliseconds: 100));
    final moved = t.getRect(find.byType(RawImage));
    expect(moved.left, moreOrLessEquals(c.left, epsilon: 0.5));
    expect(moved.top, moreOrLessEquals(c.top, epsilon: 0.5));

    await t.tap(find.text('Use'));
    for (var i = 0; i < 40 && result.isEmpty; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(result.single, isNot(photo));
    final size = await t.runAsync(() async {
      final bytes = await File(result.single!).readAsBytes();
      final frame = await (await ui.instantiateImageCodec(bytes))
          .getNextFrame();
      return Size(frame.image.width.toDouble(), frame.image.height.toDouble());
    });
    expect(size, const Size(640, 640));
  });

  testWidgets('Cancel saves nothing', (t) async {
    final result = <String?>[];
    await open(t, result);
    await t.tap(find.text('Cancel'));
    await t.pump(const Duration(milliseconds: 600));
    expect(result, [null]);
  });
}
