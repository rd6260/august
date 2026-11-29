import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../core/theme/v_colors.dart';
import '../../data/models.dart';
import 'art.dart';
import 'strokes.dart';

/// The cut-out outlines photo stickers come in (the canvas's blob radii,
/// as fractions of width and height for each corner).
const _shapes = [
  [(.46, .52), (.54, .44), (.42, .56), (.58, .48)],
  [(.50, .50), (.40, .40), (.55, .55), (.45, .45)],
  [(.40, .55), (.60, .45), (.50, .55), (.50, .45)],
  [(.55, .55), (.45, .45), (.40, .40), (.60, .60)],
];

BorderRadius stickerRadius(int shape, double w, double h) {
  final s = _shapes[shape % _shapes.length];
  Radius r((double, double) c) => Radius.elliptical(c.$1 * w, c.$2 * h);
  return BorderRadius.only(
    topLeft: r(s[0]),
    topRight: r(s[1]),
    bottomRight: r(s[2]),
    bottomLeft: r(s[3]),
  );
}

/// A sticker as it shows in the chat and the tray: no bubble, a white
/// outline and a small tilt (S6).
class StickerView extends StatelessWidget {
  const StickerView(
    this.sticker, {
    super.key,
    this.size = 120,
    this.tilt = 0,
    this.border = 4,
    this.shadow = true,
  });

  final Sticker sticker;
  final double size;

  /// Degrees.
  final double tilt;
  final double border;
  final bool shadow;

  @override
  Widget build(BuildContext context) {
    // Decoded at the size it's drawn, in the screen's own pixels: a 34 pt
    // quote thumbnail is ~100 px, not the whole 512 px file.
    final px = (size * (MediaQuery.maybeDevicePixelRatioOf(context) ?? 3))
        .ceil();
    // A cut-out (from the sticker maker, or WhatsApp's): its own shape and
    // outline, as drawn into the PNG or WebP. No check that the file is
    // there first (a disk call on every build): if it's gone, the error
    // falls back to the sticker's art.
    final cutPath = sticker.path;
    if (sticker.id.startsWith('cut-') && cutPath != null) {
      return Transform.rotate(
        angle: tilt * math.pi / 180,
        child: SizedBox.square(
          dimension: size,
          child: Image.file(
            File(cutPath),
            fit: BoxFit.contain,
            cacheWidth: px,
            filterQuality: FilterQuality.medium,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => _photo(null, px),
          ),
        ),
      );
    }
    final Widget art = sticker.isDoodle
        ? SizedBox.square(
            dimension: size,
            // Just the drawing, as drawn: no white rim around the strokes.
            child: StrokesView(sticker.strokes, space: const Size(1, 1)),
          )
        : _photo(sticker.path, px);
    return Transform.rotate(angle: tilt * math.pi / 180, child: art);
  }

  /// A photo sticker: the photo (or its art) in its blob shape, with the
  /// white edge drawn over it so no gap shows between them.
  Widget _photo(String? path, int px) => Container(
    width: size,
    height: size,
    foregroundDecoration: BoxDecoration(
      borderRadius: stickerRadius(sticker.shape, size, size),
      border: Border.all(
        color: VColors.white,
        width: border,
        strokeAlign: BorderSide.strokeAlignInside,
      ),
    ),
    decoration: BoxDecoration(
      borderRadius: stickerRadius(sticker.shape, size, size),
      boxShadow: shadow
          ? [
              BoxShadow(
                color: VColors.black.withValues(alpha: 0.35),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ]
          : null,
    ),
    child: ArtBox(
      art: sticker.art,
      path: path,
      decodeWidth: px,
      radius: stickerRadius(sticker.shape, size, size),
    ),
  );
}
