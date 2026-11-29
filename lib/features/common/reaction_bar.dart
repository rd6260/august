import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/icons/v_icons.dart';
import '../../core/theme/v_colors.dart';
import '../../core/theme/v_palette.dart';
import '../../core/theme/v_text.dart';
import '../../core/widgets/v_buttons.dart';
import '../../core/widgets/v_glass.dart';
import '../../core/widgets/v_ink.dart';
import '../../data/providers.dart';
import 'emoji_data.dart';

export '../../data/providers.dart' show quickReactions;

/// The row of quick reactions over a long-pressed message (or sticker): a
/// glass pill of your six latest emoji (the defaults until you've used
/// some), and "+" for every emoji.
class ReactionBar extends ConsumerWidget {
  const ReactionBar({super.key, required this.onPick});

  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void pick(String e) {
      HapticFeedback.selectionClick();
      ref.read(recentReactionsProvider.notifier).used(e);
      onPick(e);
    }

    return VGlass(
      radius: 999,
      tint: VPalette.of(context).glassSheet,
      blur: 14,
      border: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final e in quickBar(ref.watch(recentReactionsProvider)))
              Semantics(
                button: true,
                label: 'React $e',
                child: VTappable(
                  onTap: () => pick(e),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(e, style: const TextStyle(fontSize: 26)),
                  ),
                ),
              ),
            const SizedBox(width: 4),
            Semantics(
              button: true,
              label: 'More reactions',
              child: VTappable(
                onTap: () async {
                  final e = await showEmojiSheet(context);
                  if (e != null) pick(e);
                },
                child: Container(
                  width: 32,
                  height: 32,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: VInk.of(context).withValues(alpha: 0.1),
                    shape: BoxShape.circle,
                  ),
                  child: const VIconView(VIcon.plus, size: 18),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Every emoji, in a bottom sheet: Recent first, then each category under
/// its heading. A tap picks one. It doesn't take the keyboard's focus, so
/// a half-typed message keeps its keyboard (like the long-press menu).
Future<String?> showEmojiSheet(BuildContext context) {
  return Navigator.of(context, rootNavigator: true).push<String>(
    PageRouteBuilder<String>(
      opaque: false,
      requestFocus: false,
      barrierDismissible: true,
      barrierColor: VPalette.of(context).popupScrim,
      transitionDuration: const Duration(milliseconds: 260),
      reverseTransitionDuration: const Duration(milliseconds: 200),
      pageBuilder: (context, _, _) => const _EmojiSheet(),
      transitionsBuilder: (context, animation, _, child) => SlideTransition(
        position: Tween(begin: const Offset(0, 1), end: Offset.zero).animate(
          CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
            reverseCurve: Curves.easeInCubic,
          ),
        ),
        child: child,
      ),
    ),
  );
}

class _EmojiSheet extends ConsumerWidget {
  const _EmojiSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recent = ref.watch(recentReactionsProvider);
    final ink = VInk.of(context);
    final sections = [
      if (recent.isNotEmpty) ('Recent', recent),
      ...emojiCategories,
    ];
    Widget heading(String title) => Padding(
      padding: const EdgeInsets.fromLTRB(4, 14, 4, 8),
      child: Text(
        title,
        style: VText.doto(
          16,
          weight: 700,
        ).copyWith(color: ink.withValues(alpha: 0.7)),
      ),
    );
    return Align(
      alignment: Alignment.bottomCenter,
      child: VSheet(
        title: 'Reactions',
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.5,
          child: CustomScrollView(
            slivers: [
              for (final (title, emoji) in sections) ...[
                SliverToBoxAdapter(child: heading(title)),
                SliverGrid(
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 8,
                  ),
                  delegate: SliverChildBuilderDelegate(
                    (context, i) => Semantics(
                      button: true,
                      label: 'React ${emoji[i]}',
                      child: VTappable(
                        onTap: () => Navigator.of(context).pop(emoji[i]),
                        child: Center(
                          child: Text(
                            emoji[i],
                            style: const TextStyle(
                              fontSize: 28,
                              color: VColors.black,
                            ),
                          ),
                        ),
                      ),
                    ),
                    childCount: emoji.length,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
