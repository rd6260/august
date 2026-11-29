import 'package:flutter/widgets.dart';

import '../../core/widgets/v_ink.dart';

/// A placeholder shaped like what's coming: a soft tile in the ink, with a
/// gentle sheen sweeping across while it [loads] (still when nothing is
/// on its way).
class Skeleton extends StatefulWidget {
  const Skeleton({
    super.key,
    this.radius = BorderRadius.zero,
    this.loads = true,
    this.child,
  });

  final BorderRadius radius;
  final bool loads;
  final Widget? child;

  @override
  State<Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<Skeleton>
    with SingleTickerProviderStateMixin {
  late final _sweep = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  @override
  void initState() {
    super.initState();
    if (widget.loads) _sweep.repeat();
  }

  @override
  void didUpdateWidget(Skeleton old) {
    super.didUpdateWidget(old);
    if (widget.loads && !_sweep.isAnimating) {
      _sweep.repeat();
    } else if (!widget.loads) {
      _sweep.stop();
    }
  }

  @override
  void dispose() {
    _sweep.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ink = VInk.of(context);
    final base = ink.withValues(alpha: 0.07);
    final sheen = ink.withValues(alpha: 0.14);
    return ClipRRect(
      borderRadius: widget.radius,
      child: AnimatedBuilder(
        animation: _sweep,
        builder: (context, child) {
          // A band of light crossing from left to right, past both edges.
          final t = widget.loads ? _sweep.value * 3 - 1 : -2.0;
          return DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment(-1 + t * 2 - 1, -0.3),
                end: Alignment(1 + t * 2 - 1, 0.3),
                colors: [base, sheen, base],
                stops: const [0.35, 0.5, 0.65],
              ),
            ),
            child: child,
          );
        },
        child: SizedBox.expand(child: widget.child),
      ),
    );
  }
}
