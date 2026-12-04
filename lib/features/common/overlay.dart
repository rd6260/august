import 'package:flutter/cupertino.dart';

import '../../core/theme/v_colors.dart';
import '../../core/widgets/v_glass.dart';
import '../../core/widgets/v_motion_blur.dart';

/// Puts the keyboard away for good: the field loses focus too, so closing
/// whatever opens next doesn't hand focus back to it and pop the keyboard
/// up again.
void dropKeyboard() => FocusManager.instance.primaryFocus?.unfocus(
  disposition: UnfocusDisposition.scope,
);

/// Opens [builder] over everything as a see-through page for overlays
/// drawn on the chat (message actions, the poke picker, sheets): it fades
/// in and rises a little on iOS's ease-out, and settles back on the way
/// out. [fast] for a small menu that should be there the moment it's
/// asked for (the + menu): quicker, with a shorter rise. [glass] for a
/// page of frosted glass (the + menu, the sticker tray): it isn't faded or
/// motion-blurred as a whole, which would leave its glass unblurred till
/// the end; its glass eases in itself ([VReveal]), and its dim with
/// [VRevealFade].
Future<T?> showOverlayPage<T>(
  BuildContext context,
  WidgetBuilder builder, {
  bool fast = false,
  bool glass = false,
}) {
  dropKeyboard();
  return Navigator.of(context, rootNavigator: true).push<T>(
    PageRouteBuilder<T>(
      opaque: false,
      barrierColor: VColors.transparent,
      transitionDuration: Duration(milliseconds: fast ? 180 : 380),
      reverseTransitionDuration: Duration(milliseconds: fast ? 150 : 260),
      pageBuilder: (context, _, _) => builder(context),
      transitionsBuilder: (context, animation, _, child) {
        final a = CurvedAnimation(
          parent: animation,
          curve: fast ? Curves.easeOutCubic : Curves.easeOutQuart,
          reverseCurve: Curves.easeInCubic,
        );
        final rise = SlideTransition(
          position: Tween(
            begin: Offset(0, fast ? 0.03 : 0.06),
            end: Offset.zero,
          ).animate(a),
          child: ScaleTransition(
            scale: Tween(begin: 0.985, end: 1.0).animate(a),
            child: child,
          ),
        );
        // Moves only (no layer the glass would have to blur through).
        if (glass) return VReveal(animation: a, child: rise);
        return FadeTransition(
          opacity: a,
          child: SlideTransition(
            position: Tween(
              begin: Offset(0, fast ? 0.03 : 0.06),
              end: Offset.zero,
            ).animate(a),
            child: ScaleTransition(
              scale: Tween(begin: 0.985, end: 1.0).animate(a),
              // A blur that rides the rise, gone once it's in place.
              child: VMotionBlur(animation: animation, sigma: 4, child: child),
            ),
          ),
        );
      },
    ),
  );
}

/// Opens a full page (gallery, viewer, music search, settings pages) the
/// iOS way: it slides in from the right over a page that slides back and
/// dims, and a swipe from the left edge takes it back.
Future<T?> pushPage<T>(BuildContext context, WidgetBuilder builder) {
  dropKeyboard();
  return Navigator.of(
    context,
    rootNavigator: true,
  ).push<T>(AugustPageRoute<T>(builder: builder));
}

/// A go_router page that opens as an [AugustPageRoute], for pages with a
/// path of their own (Settings, under Us).
class AugustPage<T> extends Page<T> {
  const AugustPage({super.key, required this.child});

  final Widget child;

  @override
  Route<T> createRoute(BuildContext context) =>
      AugustPageRoute<T>(settings: this, builder: (_) => child);
}

/// iOS's page route (slide, parallax, shadow, edge swipe back), kept
/// see-through so the shared wallpaper shows under every page.
class AugustPageRoute<T> extends PageRoute<T>
    with CupertinoRouteTransitionMixin<T> {
  AugustPageRoute({required this.builder, super.settings});

  final WidgetBuilder builder;

  @override
  Widget buildContent(BuildContext context) => builder(context);

  /// iOS's slide, with a blur that rides it: the page coming in softens as
  /// it moves and lands sharp, and the one it covers blurs as it goes back.
  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => super.buildTransitions(
    context,
    animation,
    secondaryAnimation,
    VMotionBlur(
      animation: secondaryAnimation,
      sigma: 3,
      child: VMotionBlur(animation: animation, child: child),
    ),
  );

  @override
  String? get title => null;

  @override
  bool get maintainState => true;

  @override
  bool get opaque => false;
}
