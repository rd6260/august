import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../../core/theme/v_colors.dart';
import '../../core/theme/v_palette.dart';
import '../../core/widgets/v_glass.dart';
import '../../core/widgets/v_ink.dart';
import '../common/action_group.dart' show ActionRow;
import '../common/reaction_bar.dart';
import 'bubbles.dart';

/// Pushes a [LitMenu] page. There's no slide: the page animates its own
/// parts, so the message under it never moves. The keyboard stays as it
/// is: the page doesn't take focus, so a half-typed message keeps it.
Future<T?> pushLitMenu<T>(BuildContext context, WidgetBuilder builder) {
  return Navigator.of(context, rootNavigator: true).push<T>(
    PageRouteBuilder<T>(
      opaque: false,
      requestFocus: false,
      barrierColor: VColors.transparent,
      transitionDuration: const Duration(milliseconds: 220),
      reverseTransitionDuration: const Duration(milliseconds: 150),
      pageBuilder: (context, _, _) => builder(context),
      transitionsBuilder: (_, _, _, child) => child,
    ),
  );
}

/// A long-press menu over a message in the chat (text, media, a sticker):
/// the chat dims around the message itself, lit where it sits, with the
/// quick reactions above it and a small floating card of actions below.
/// Taps on the lit message do nothing; anywhere else closes.
class LitMenu extends StatefulWidget {
  const LitMenu({
    super.key,
    required this.locate,
    required this.fromMe,
    required this.header,
    required this.rows,
    this.onReact,
  });

  /// Finds the message on screen ([spotOf]); asked after every frame, so
  /// the light follows the message if the chat moves under the menu.
  final MessageSpot? Function() locate;

  /// Mine sit on the right, so the reactions and card line up there.
  final bool fromMe;

  /// The card's quiet top line(s): when it was sent, where it's from.
  final Widget header;
  final List<ActionRow> rows;

  /// Picking a quick reaction; it closes the menu (with what it hands back).
  final ValueChanged<String>? onReact;

  @override
  State<LitMenu> createState() => _LitMenuState();
}

class _LitMenuState extends State<LitMenu> {
  MessageSpot? _spot;
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    _spot = widget.locate();
    _follow();
  }

  /// The chat can move under the menu (the keyboard going down, a message
  /// arriving), so after every frame the message is found again and the
  /// light follows it. This only runs when something else drew a frame,
  /// so an idle menu costs nothing.
  void _follow() {
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Once closing, the menu no longer cares where the message is.
      final route = ModalRoute.of(context);
      if (route == null || !route.isCurrent) return;
      final spot = widget.locate();
      if (spot == null) {
        // The message is gone (deleted, say): nothing left to act on.
        if (!_closing && _spot != null) {
          _closing = true;
          Navigator.of(context).pop();
        }
        return;
      }
      if (spot != _spot) setState(() => _spot = spot);
      _follow();
    });
  }

  @override
  Widget build(BuildContext context) {
    final spot = _spot;
    final route = ModalRoute.of(context)?.animation ?? kAlwaysCompleteAnimation;
    final fade = CurvedAnimation(
      parent: route,
      curve: Curves.easeOut,
      reverseCurve: Curves.easeIn,
    );
    final side = widget.fromMe ? Alignment.centerRight : Alignment.centerLeft;
    final react = widget.onReact;

    return Stack(
      fit: StackFit.expand,
      children: [
        // Everything but the message dims; a tap anywhere on it closes.
        GestureDetector(
          onTap: () => Navigator.of(context).pop(),
          child: FadeTransition(
            opacity: fade,
            child: CustomPaint(
              painter: _Dim(VPalette.of(context).popupScrim, spot),
            ),
          ),
        ),
        // The lit message keeps its touches here, so a tap on it neither
        // closes the menu nor reaches the chat underneath.
        if (spot != null)
          for (final lit in [spot.bubble, ?spot.chips])
            Positioned.fromRect(
              rect: lit.outerRect,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {},
                onLongPress: () {},
              ),
            ),
        CustomMultiChildLayout(
          delegate: _AroundMessage(
            spot: spot,
            fromMe: widget.fromMe,
            // The keyboard, if it's up, is the bottom of the screen.
            safe: MediaQuery.paddingOf(context).copyWith(
              bottom: math.max(
                MediaQuery.paddingOf(context).bottom,
                MediaQuery.viewInsetsOf(context).bottom,
              ),
            ),
          ),
          children: [
            if (react != null)
              LayoutId(
                id: _Part.reactions,
                child: _Pop(
                  animation: route,
                  alignment: side,
                  child: ReactionBar(onPick: react),
                ),
              ),
            LayoutId(
              id: _Part.menu,
              child: _Pop(
                animation: route,
                alignment: side,
                child: _Card(header: widget.header, rows: widget.rows),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// A small pop: a fade with a slight grow from the message's side. The
/// fade is the glass's own ([VReveal]): faded as a whole, its blur would
/// show nothing behind it till the end, then snap in.
class _Pop extends StatelessWidget {
  const _Pop({
    required this.animation,
    required this.alignment,
    required this.child,
  });

  final Animation<double> animation;
  final Alignment alignment;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final grow = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutBack,
      reverseCurve: Curves.easeInCubic,
    );
    return VReveal(
      animation: CurvedAnimation(
        parent: animation,
        curve: const Interval(0, 0.6, curve: Curves.easeOut),
      ),
      child: ScaleTransition(
        scale: Tween(begin: 0.92, end: 1.0).animate(grow),
        alignment: alignment,
        child: child,
      ),
    );
  }
}

/// The scrim, with the message cut out of it so the real one shows. A
/// bubble's cut is sharp, its own shape; a sticker or a big emoji has no
/// edge to follow, so it gets a soft spotlight instead of a lit box.
class _Dim extends CustomPainter {
  _Dim(this.color, this.spot);

  final Color color;
  final MessageSpot? spot;

  @override
  void paint(Canvas canvas, Size size) {
    final all = Offset.zero & size;
    canvas.saveLayer(all, Paint());
    canvas.drawRect(all, Paint()..color = color);
    final s = spot;
    if (s != null) {
      final cut = Paint()..blendMode = BlendMode.dstOut;
      if (s.soft) {
        canvas.drawRRect(
          s.bubble.inflate(6),
          cut..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
        );
      } else {
        canvas.drawRRect(s.bubble, cut);
      }
      if (s.chips case final chips?) {
        canvas.drawRRect(chips, Paint()..blendMode = BlendMode.dstOut);
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Dim old) => old.color != color || old.spot != spot;
}

enum _Part { reactions, menu }

/// Puts the reactions just above the message and the menu just below it,
/// on the message's side. Where there's no room the reactions go below
/// too, and the menu above; the message itself never moves.
class _AroundMessage extends MultiChildLayoutDelegate {
  _AroundMessage({
    required this.spot,
    required this.fromMe,
    required this.safe,
  });

  final MessageSpot? spot;
  final bool fromMe;
  final EdgeInsets safe;

  static const _gap = 10.0;
  static const _side = 14.0;
  static const _edge = 16.0;

  @override
  void performLayout(Size size) {
    final top = safe.top + _edge;
    final bottom = size.height - safe.bottom - _edge;
    final loose = BoxConstraints.loose(
      Size(size.width - _side * 2, size.height),
    );
    final r = hasChild(_Part.reactions)
        ? layoutChild(_Part.reactions, loose)
        : null;
    final menu = layoutChild(_Part.menu, loose);

    // Without a spot (it can't be found yet), sit low, near the thumb.
    final bubble =
        spot?.bubble.outerRect ??
        Rect.fromLTWH(
          _side,
          bottom - menu.height - _gap,
          size.width - _side * 2,
          0,
        );
    final lit = spot?.bounds ?? bubble;

    var below = lit.bottom + _gap;
    var ry = bubble.top;
    var above = true;
    if (r != null) {
      above = bubble.top - _gap - r.height >= top;
      if (above) {
        ry = bubble.top - _gap - r.height;
      } else {
        ry = math.max(top, below);
        below = ry + r.height + _gap;
      }
    }
    double my;
    if (below + menu.height <= bottom) {
      my = below;
    } else {
      final over = (above ? ry : bubble.top) - _gap - menu.height;
      my = over >= top ? over : bottom - menu.height;
    }

    // Mine hug the message's right edge, theirs its left.
    double x(Size s) {
      final at = fromMe ? bubble.right - s.width : bubble.left;
      return at.clamp(_side, math.max(_side, size.width - _side - s.width));
    }

    if (r != null) {
      ry = ry.clamp(top, math.max(top, bottom - r.height));
      positionChild(_Part.reactions, Offset(x(r), ry));
    }
    positionChild(_Part.menu, Offset(x(menu), my));
  }

  @override
  bool shouldRelayout(_AroundMessage old) =>
      old.spot != spot || old.fromMe != fromMe || old.safe != safe;
}

/// The floating card of actions, headed by a quiet line or two.
class _Card extends StatelessWidget {
  const _Card({required this.header, required this.rows});

  final Widget header;
  final List<ActionRow> rows;

  @override
  Widget build(BuildContext context) {
    final ink = VInk.of(context);
    Widget divider([double left = 0]) => Padding(
      padding: EdgeInsets.only(left: left),
      child: SizedBox(
        height: 0.5,
        width: double.infinity,
        child: ColoredBox(color: ink.withValues(alpha: 0.14)),
      ),
    );
    return SizedBox(
      width: 280,
      // The + menu's frosted glass: the chat blurred through it.
      child: VGlass(
        radius: 20,
        frosted: true,
        blur: 30,
        tint: VInk.surfaceOf(context).withValues(alpha: 0.5),
        border: false,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
                child: header,
              ),
              divider(),
              for (final (i, r) in rows.indexed) ...[if (i > 0) divider(52), r],
            ],
          ),
        ),
      ),
    );
  }
}
