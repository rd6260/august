import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../../core/theme/v_colors.dart';
import 'moment_copy.dart';

/// A moment arriving: a stream of its emoji and hearts rising over the
/// chat (or over a call), under a soft wash of its colour. It never takes
/// a touch, so whatever you were doing carries on underneath.
///
/// New ones keep setting off for [length] (or until [ending] turns true:
/// the moment's card was closed early); those already in the air finish
/// their rise, a few seconds more. Then [onDone].
class MomentFlight extends StatefulWidget {
  const MomentFlight({
    super.key,
    required this.moment,
    required this.onDone,
    this.length = const Duration(milliseconds: 2200),
    this.count = 22,
    this.wash = 0.18,
    this.ending = false,
  });

  final VMoment moment;
  final VoidCallback onDone;

  /// How long new ones keep setting off.
  final Duration length;

  /// How many rise in all, spread over [length].
  final int count;

  /// How strong the moment's colour washes over the screen.
  final double wash;

  /// Stop sending new ones up; let the rest finish.
  final bool ending;

  @override
  State<MomentFlight> createState() => _MomentFlightState();
}

/// One rising glyph: where across it starts, how far it drifts, when it
/// sets off and how long it takes to rise (s), its size and spin.
typedef _Flyer = ({
  double x,
  double drift,
  double start,
  double rise,
  double size,
  double spin,
  String glyph,
});

class _MomentFlightState extends State<MomentFlight>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(
    (e) => setState(() => _now = e.inMicroseconds / 1e6),
  );
  double _now = 0;

  /// When it was told to stop sending new ones up, in seconds.
  double? _stoppedAt;
  bool _done = false;

  double get _length => widget.length.inMicroseconds / 1e6;

  late final List<_Flyer> _flyers = () {
    final r = math.Random();
    final m = widget.moment;
    final glyphs = [m.emoji, ...m.hearts];
    // Each takes about three seconds to rise (less in a short flight). In
    // a long one they set off evenly right up to its end, a little
    // jittered; a short one (on a call) sends them all up near the start.
    final rise = math.min(3.4, _length * 0.9);
    final window = _length > 4 ? _length : math.max(0.0, _length - rise);
    final n = widget.count;
    return [
      for (var i = 0; i < n; i++)
        () {
          final big = i % 3 == 0;
          return (
            x: 0.06 + r.nextDouble() * 0.88,
            drift: (r.nextDouble() - 0.5) * 0.25,
            start: window * ((i + r.nextDouble() * 0.8) / n),
            rise: rise * (0.75 + r.nextDouble() * 0.25),
            size: big ? 38 + r.nextDouble() * 18 : 20 + r.nextDouble() * 14,
            spin: (r.nextDouble() - 0.5) * 0.8,
            glyph: big ? m.emoji : glyphs[r.nextInt(glyphs.length)],
          );
        }(),
    ];
  }();

  @override
  void initState() {
    super.initState();
    _ticker.start();
  }

  @override
  void didUpdateWidget(MomentFlight old) {
    super.didUpdateWidget(old);
    if (widget.ending && !old.ending) _stoppedAt ??= _now;
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: LayoutBuilder(
      builder: (context, box) {
        final t = _now;
        final cut = _stoppedAt ?? double.infinity;
        final flying = [
          for (final f in _flyers)
            if (f.start <= cut) f,
        ];
        final lands = flying.fold<double>(
          _stoppedAt ?? 0,
          (end, f) => math.max(end, f.start + f.rise),
        );
        if (t >= lands && !_done) {
          _done = true;
          _ticker.stop();
          WidgetsBinding.instance.addPostFrameCallback((_) => widget.onDone());
        }
        // The wash comes up over half a second and goes as the last land.
        final wash =
            widget.wash *
            math.min(
              (t / 0.5).clamp(0.0, 1.0),
              ((lands - t) / 0.8).clamp(0.0, 1.0),
            );
        return Stack(
          children: [
            Positioned.fill(
              child: ColoredBox(
                color: widget.moment.color.withValues(alpha: wash),
              ),
            ),
            for (final f in flying)
              if (t > f.start && t < f.start + f.rise)
                () {
                  final p = (t - f.start) / f.rise;
                  final up = Curves.easeOutCubic.transform(p);
                  return Positioned(
                    left: (f.x + f.drift * p) * box.maxWidth - f.size / 2,
                    top: box.maxHeight * (1.05 - 1.0 * up) - f.size / 2,
                    child: Opacity(
                      opacity:
                          (p < 0.12
                                  ? p / 0.12
                                  : 1 - (p - 0.6).clamp(0, 0.4) / 0.4)
                              .clamp(0.0, 1.0),
                      child: Transform.rotate(
                        angle: f.spin * p,
                        child: Transform.scale(
                          scale:
                              0.6 +
                              0.5 *
                                  Curves.easeOutBack.transform(
                                    (p * 2).clamp(0.0, 1.0),
                                  ),
                          child: Text(
                            f.glyph,
                            style: TextStyle(
                              fontSize: f.size,
                              color: VColors.white,
                              decoration: TextDecoration.none,
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                }(),
          ],
        );
      },
    ),
  );
}
