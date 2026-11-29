import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/icons/v_icons.dart';
import '../../core/theme/v_palette.dart';
import '../../core/theme/v_text.dart';
import '../../core/widgets/v_buttons.dart';
import '../../core/widgets/v_glass.dart';
import '../../core/widgets/v_ink.dart';
import '../../data/providers.dart';
import '../stickers/tray.dart' show SearchPill;
import 'emoji_data.dart';

export '../../data/providers.dart' show quickReactions;

/// The row of quick reactions over a long-pressed message (or sticker): a
/// glass pill of emoji that scrolls sideways (your latest first, then the
/// usual six, then more favourites), and "+" for every emoji, always at
/// its end.
class ReactionBar extends ConsumerWidget {
  const ReactionBar({super.key, required this.onPick});

  final ValueChanged<String> onPick;

  /// Each emoji's slot along the bar.
  static const _slot = 38.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void pick(String e) {
      HapticFeedback.selectionClick();
      ref.read(recentReactionsProvider.notifier).used(e);
      onPick(e);
    }

    final emoji = quickRow(ref.watch(recentReactionsProvider));
    final ink = VInk.of(context);
    return LayoutBuilder(
      builder: (context, box) {
        // Six emoji wide, as it always was (narrower if the screen is);
        // the row scrolls on past them.
        final room = (box.maxWidth.isFinite ? box.maxWidth : 400) - 20 - 40;
        final wide = (math.min(emoji.length, 6) * _slot)
            .clamp(_slot, room)
            .toDouble();
        final more = emoji.length * _slot > wide;
        // The + menu's frosted glass: the chat blurred through it.
        return VGlass(
          radius: 999,
          frosted: true,
          blur: 30,
          tint: VInk.surfaceOf(context).withValues(alpha: 0.5),
          border: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: wide,
                  height: 40,
                  child: ShaderMask(
                    // A soft fade where the row runs on.
                    shaderCallback: (r) => LinearGradient(
                      colors: [
                        ink,
                        ink,
                        if (more) ink.withValues(alpha: 0) else ink,
                      ],
                      stops: const [0, 0.86, 1],
                    ).createShader(r),
                    blendMode: BlendMode.dstIn,
                    child: ListView.builder(
                      scrollDirection: Axis.horizontal,
                      itemExtent: _slot,
                      itemCount: emoji.length,
                      itemBuilder: (context, i) => Semantics(
                        button: true,
                        label: 'React ${emoji[i]}',
                        child: VTappable(
                          onTap: () => pick(emoji[i]),
                          child: Center(
                            child: Text(
                              emoji[i],
                              style: const TextStyle(fontSize: 26),
                            ),
                          ),
                        ),
                      ),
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
                        color: ink.withValues(alpha: 0.1),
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
      },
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

class _EmojiSheet extends ConsumerStatefulWidget {
  const _EmojiSheet();

  @override
  ConsumerState<_EmojiSheet> createState() => _EmojiSheetState();
}

class _EmojiSheetState extends ConsumerState<_EmojiSheet> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final recent = ref.watch(recentReactionsProvider);
    final ink = VInk.of(context);
    final query = _search.text.trim();
    // Searching: one grid of what matches, best first. Otherwise Recent,
    // then every category.
    final sections = query.isNotEmpty
        ? [('', searchEmoji(query))]
        : [if (recent.isNotEmpty) ('Recent', recent), ...emojiCategories];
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
    final nothing = query.isNotEmpty && sections.single.$2.isEmpty;
    return Align(
      alignment: Alignment.bottomCenter,
      child: VSheet(
        title: 'Reactions',
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.5,
          child: Column(
            children: [
              SearchPill(
                controller: _search,
                placeholder: 'Search emoji',
                quiet: true,
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 6),
              Expanded(
                child: nothing
                    ? Padding(
                        padding: const EdgeInsets.only(top: 24),
                        child: Text(
                          'No emoji for “$query”',
                          style: VText.secondary.copyWith(
                            color: ink.withValues(alpha: 0.55),
                          ),
                        ),
                      )
                    : CustomScrollView(
                        // Typing a search starts the results from the top.
                        key: ValueKey(query.isEmpty),
                        slivers: [
                          for (final (title, emoji) in sections) ...[
                            if (title.isNotEmpty)
                              SliverToBoxAdapter(child: heading(title))
                            else
                              const SliverToBoxAdapter(
                                child: SizedBox(height: 8),
                              ),
                            SliverGrid(
                              gridDelegate:
                                  const SliverGridDelegateWithFixedCrossAxisCount(
                                    crossAxisCount: 8,
                                  ),
                              delegate: SliverChildBuilderDelegate(
                                (context, i) => Semantics(
                                  button: true,
                                  label: 'React ${emoji[i]}',
                                  child: VTappable(
                                    onTap: () =>
                                        Navigator.of(context).pop(emoji[i]),
                                    child: Center(
                                      child: Text(
                                        emoji[i],
                                        style: const TextStyle(fontSize: 28),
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
            ],
          ),
        ),
      ),
    );
  }
}
