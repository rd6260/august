import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';

import '../../core/theme/v_colors.dart';
import '../../core/theme/v_text.dart';
import '../../core/widgets/v_buttons.dart';
import '../../core/widgets/v_ink.dart';
import '../../core/widgets/v_surface.dart';
import '../../data/providers.dart';
import '../../platform/data_home.dart';
import '../common/art.dart';
import '../common/overlay.dart';

/// Your picture: a photo from the gallery, then [PhotoCrop] to fit it in
/// the circle. The square it saves, or null if nothing was picked or it
/// was cancelled.
Future<String?> pickProfilePhoto(
  BuildContext context,
  MediaSource source,
) async {
  final picked = await source.gallery();
  final path = picked.where((m) => m.duration == null).firstOrNull?.path;
  if (path == null || !context.mounted) return null;
  return pushPage<String>(context, (_) => PhotoCrop(photo: path));
}

/// Fit a photo for your picture: move and scale it under a circle, the
/// rest dimmed, so what's in the circle is what your avatar shows. Use
/// saves that square; Cancel keeps the picture you had. Always white ink:
/// it sits on the photo.
class PhotoCrop extends StatefulWidget {
  const PhotoCrop({super.key, required this.photo});

  /// The photo's file, or `mock:N` for stand-in art (tests, the mock).
  final String photo;

  /// The side of the saved square, in pixels.
  static const out = 640;

  @override
  State<PhotoCrop> createState() => _PhotoCropState();
}

class _PhotoCropState extends State<PhotoCrop> {
  ui.Image? _image;
  var _scale = 1.0;
  var _offset = Offset.zero;
  var _start = 1.0;
  var _busy = false;

  /// Where the circle sits and how big it is, from the last layout.
  var _circle = Rect.zero;

  bool get _real => !widget.photo.startsWith('mock:');

  /// The photo's own size (stand-in art is a 3 : 4 portrait).
  Size get _natural => switch (_image) {
    final i? => Size(i.width.toDouble(), i.height.toDouble()),
    null => const Size(3, 4),
  };

  @override
  void initState() {
    super.initState();
    if (_real) unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final bytes = await File(widget.photo).readAsBytes();
      // No wider than needed: the circle is a few hundred points across.
      final codec = await ui.instantiateImageCodec(bytes, targetWidth: 2048);
      final image = (await codec.getNextFrame()).image;
      if (mounted) {
        setState(() => _image = image);
      } else {
        image.dispose();
      }
    } on Object {
      // Can't read it: Use keeps the photo as it is.
    }
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  /// The photo at 1×: just covering the circle, its short side across it.
  Size _base(double d) {
    final n = _natural;
    final k = d / math.min(n.width, n.height);
    return Size(n.width * k, n.height * k);
  }

  /// [offset] held so the photo still covers the whole circle at [_scale].
  Offset _keepCovered(Offset offset) {
    final d = _circle.width;
    final b = _base(d);
    final x = (b.width * _scale - d) / 2;
    final y = (b.height * _scale - d) / 2;
    return Offset(offset.dx.clamp(-x, x), offset.dy.clamp(-y, y));
  }

  /// Where the photo is drawn, around the circle's centre.
  Rect get _photoRect {
    final b = _base(_circle.width);
    return Rect.fromCenter(
      center: _circle.center + _offset,
      width: b.width * _scale,
      height: b.height * _scale,
    );
  }

  /// What's in the circle, drawn into a [PhotoCrop.out]-pixel square (the
  /// avatar clips it round).
  Future<String> _crop(ui.Image image) async {
    final k = PhotoCrop.out / _circle.width;
    final rec = ui.PictureRecorder();
    final c = Canvas(rec)
      ..scale(k)
      ..translate(-_circle.left, -_circle.top);
    c.drawImageRect(
      image,
      Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
      _photoRect,
      Paint()..filterQuality = FilterQuality.high,
    );
    final square = await rec.endRecording().toImage(
      PhotoCrop.out,
      PhotoCrop.out,
    );
    final png = (await square.toByteData(format: ui.ImageByteFormat.png))!
        .buffer
        .asUint8List();
    square.dispose();
    final dir = Directory('${(await DataHome.dir()).path}/media');
    await dir.create(recursive: true);
    final stamp = DateTime.now().microsecondsSinceEpoch;
    try {
      final jpg = await FlutterImageCompress.compressWithList(
        png,
        quality: 90,
        format: CompressFormat.jpeg,
      );
      return (await File('${dir.path}/avatar-$stamp.jpg').writeAsBytes(jpg))
          .path;
    } on Object {
      // No compressor (the desktop build): keep the PNG.
      return (await File('${dir.path}/avatar-$stamp.png').writeAsBytes(png))
          .path;
    }
  }

  Future<void> _use() async {
    if (_busy) return;
    var photo = widget.photo;
    final image = _image;
    if (image != null) {
      setState(() => _busy = true);
      try {
        photo = await _crop(image);
      } on Object {
        // Couldn't crop: the whole photo, as it is.
      }
    }
    if (!mounted) return;
    Navigator.of(context).pop(photo);
  }

  @override
  // The clean look (soft Cancel), the circle excepted.
  Widget build(BuildContext context) => VQuiet(
    child: VInkScope(
      ink: VColors.white,
      child: ColoredBox(
        color: VColors.black,
        child: LayoutBuilder(
          builder: (context, box) {
            // A circle across most of the width, a little above the middle.
            final d = math.min(box.maxWidth - 48, box.maxHeight * 0.55);
            _circle = Rect.fromCircle(
              center: Offset(box.maxWidth / 2, box.maxHeight * 0.46),
              radius: d / 2,
            );
            _offset = _keepCovered(_offset);
            final art = _real
                ? 0
                : int.tryParse(widget.photo.substring(5)) ?? 0;
            final image = _image;
            return Stack(
              fit: StackFit.expand,
              children: [
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onScaleStart: (_) => _start = _scale,
                  onScaleUpdate: (u) => setState(() {
                    _scale = (_start * u.scale).clamp(1.0, 4.0);
                    _offset = _keepCovered(_offset + u.focalPointDelta);
                  }),
                  // Double-tap: back to just covering the circle, centred.
                  onDoubleTap: () => setState(() {
                    _scale = 1;
                    _offset = Offset.zero;
                  }),
                  child: Stack(
                    children: [
                      if (!_real || image != null)
                        Positioned.fromRect(
                          rect: _photoRect,
                          child: image != null
                              ? RawImage(
                                  image: image,
                                  fit: BoxFit.fill,
                                  filterQuality: FilterQuality.medium,
                                )
                              : ArtBox(art: art),
                        ),
                    ],
                  ),
                ),
                // Outside the circle dims; a thin ring marks its edge.
                IgnorePointer(child: CustomPaint(painter: _Circle(_circle))),
                SafeArea(
                  child: Column(
                    children: [
                      const SizedBox(height: 14),
                      Text(
                        'Move and scale',
                        style: VText.inter(16, weight: 600),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'What\'s in the circle is your picture',
                        style: VText.secondary.copyWith(
                          color: VColors.white.withValues(alpha: 0.7),
                        ),
                      ),
                      const Spacer(),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                        child: Row(
                          children: [
                            Expanded(
                              child: VButton.secondary(
                                'Cancel',
                                onPressed: () => Navigator.of(context).pop(),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: VButton.primary(
                                _busy ? 'Saving…' : 'Use',
                                onPressed: () => unawaited(_use()),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    ),
  );
}

/// Dims everything but [circle], and rings it.
class _Circle extends CustomPainter {
  _Circle(this.circle);

  final Rect circle;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawPath(
      Path.combine(
        PathOperation.difference,
        Path()..addRect(Offset.zero & size),
        Path()..addOval(circle),
      ),
      Paint()..color = VColors.black.withValues(alpha: 0.6),
    );
    canvas.drawOval(
      circle,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = VColors.white.withValues(alpha: 0.9),
    );
  }

  @override
  bool shouldRepaint(_Circle old) => old.circle != circle;
}
