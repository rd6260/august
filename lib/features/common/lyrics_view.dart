import 'package:flutter/widgets.dart';

import '../../core/theme/v_text.dart';
import '../../core/widgets/v_ink.dart';
import '../../data/lyrics.dart';

/// The line of synced [lyrics] being sung at [at]: one soft line, the
/// next sliding up and fading in over it as the song reaches it.
class LyricsView extends StatelessWidget {
  const LyricsView(
    this.lyrics, {
    super.key,
    required this.at,
    this.size = 17,
    this.align = TextAlign.center,
  });

  final Lyrics lyrics;
  final Duration at;
  final double size;
  final TextAlign align;

  @override
  Widget build(BuildContext context) {
    final ink = VInk.of(context);
    final i = lyrics.indexAt(at);
    final text = i < 0 ? '' : lyrics.lines[i].text;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 450),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, a) => FadeTransition(
        opacity: a,
        child: SlideTransition(
          position: Tween(
            begin: const Offset(0, 0.35),
            end: Offset.zero,
          ).animate(a),
          child: child,
        ),
      ),
      layoutBuilder: (current, previous) => Stack(
        alignment: align == TextAlign.center
            ? Alignment.center
            : Alignment.centerLeft,
        children: [...previous, ?current],
      ),
      child: Text(
        text.isEmpty ? '♪' : text,
        key: ValueKey(i),
        textAlign: align,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        // Soft: the words, not a headline.
        style: VText.inter(
          size,
          weight: 400,
          height: 1.35,
        ).copyWith(color: ink.withValues(alpha: 0.78)),
      ),
    );
  }
}
