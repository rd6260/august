import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../core/icons/v_icons.dart';
import '../../core/theme/v_colors.dart';
import '../../core/theme/v_palette.dart';
import '../../core/widgets/v_glass.dart';
import '../../core/widgets/v_ink.dart';
import 'action_group.dart' show ActionRow;

/// One choice in a [showDropMenu].
class DropItem<T> {
  const DropItem(this.value, this.label, this.icon);

  final T value;
  final String label;
  final VIcon icon;
}

/// A small floating menu that drops from the button at [anchor] (its
/// rect on screen), right-aligned under it, with a subtle pop. A tap
/// anywhere else closes it with nothing. The same glass card as the
/// chat's long-press menu; or, [clear], the chat's clean frosted glass
/// ([VClearGlass], as its plus menu).
Future<T?> showDropMenu<T>(
  BuildContext context, {
  required Rect anchor,
  required List<DropItem<T>> items,
  Color? tint,
  bool clear = false,
}) {
  return Navigator.of(context, rootNavigator: true).push<T>(
    PageRouteBuilder<T>(
      opaque: false,
      requestFocus: false,
      barrierColor: VColors.transparent,
      barrierDismissible: true,
      transitionDuration: const Duration(milliseconds: 200),
      reverseTransitionDuration: const Duration(milliseconds: 140),
      pageBuilder: (context, animation, _) => _DropMenu<T>(
        anchor: anchor,
        items: items,
        animation: animation,
        tint: tint,
        clear: clear,
      ),
      transitionsBuilder: (_, _, _, child) => child,
    ),
  );
}

/// The rect of the widget [context] belongs to, on screen: the anchor for
/// [showDropMenu].
Rect rectOf(BuildContext context) {
  final box = context.findRenderObject()! as RenderBox;
  return box.localToGlobal(Offset.zero) & box.size;
}

class _DropMenu<T> extends StatelessWidget {
  const _DropMenu({
    required this.anchor,
    required this.items,
    required this.animation,
    this.tint,
    this.clear = false,
  });

  /// In the chat's clean frosted glass.
  final bool clear;

  /// The card's glass tint; the sheet's by default.
  final Color? tint;

  final Rect anchor;
  final List<DropItem<T>> items;
  final Animation<double> animation;

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final ink = VInk.of(context);
    Widget divider() => Padding(
      padding: const EdgeInsets.only(left: 52),
      child: SizedBox(
        height: 0.5,
        width: double.infinity,
        child: ColoredBox(color: ink.withValues(alpha: 0.14)),
      ),
    );
    final rows = ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, it) in items.indexed) ...[
            if (i > 0) divider(),
            ActionRow(it.icon, it.label, () {
              HapticFeedback.selectionClick();
              Navigator.of(context).pop(it.value);
            }),
          ],
        ],
      ),
    );
    final card = SizedBox(
      width: 240,
      child: clear
          ? VClearGlass(radius: 20, tint: tint, child: rows)
          : VGlass(
              radius: 20,
              tint: tint ?? VPalette.of(context).glassSheet,
              blur: 14,
              border: false,
              child: rows,
            ),
    );
    final grow = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutBack,
      reverseCurve: Curves.easeInCubic,
    );
    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => Navigator.of(context).pop(),
          ),
        ),
        Positioned(
          top: anchor.bottom + 8,
          right: (screen.width - anchor.right).clamp(12.0, screen.width),
          child: FadeTransition(
            opacity: CurvedAnimation(
              parent: animation,
              curve: const Interval(0, 0.6, curve: Curves.easeOut),
            ),
            child: ScaleTransition(
              scale: Tween(begin: 0.92, end: 1.0).animate(grow),
              alignment: Alignment.topRight,
              child: card,
            ),
          ),
        ),
      ],
    );
  }
}
