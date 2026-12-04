import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/icons/v_icons.dart';
import '../../core/theme/v_text.dart';
import '../../core/widgets/v_ink.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../common/action_group.dart';
import '../common/toast.dart';
import '../chat/bubbles.dart' show MessageSpot;
import '../chat/lit_menu.dart';

/// What a [showStickerMenu] hands back for its caller to do; the library
/// changes (keep, favourite, remove) it makes itself.
enum StickerPick {
  /// Chat: reply to the sticker's message.
  reply,

  /// Chat: delete the sticker's message on this phone.
  delete,

  /// Tray: take it off Recent.
  forget,
}

/// The sticker long-press menu, wherever a sticker is: the tray (a pack,
/// Recent, WhatsApp) and the chat (yours and theirs): the sticker lit
/// where it sits, and a small card of what fits:
///
/// - Add to favourites (keeping it, in the hidden "Saved" pack, if it's
///   from elsewhere) or Remove from favourites (which lets go of one from
///   elsewhere; one you made stays in its pack);
/// - one of your packs' (Ours): Delete sticker;
/// - [recent]: Remove from recent; [chat]: Reply and Delete for me.
///
/// [onReact] adds the quick reactions, as on any message; picking one
/// closes the menu. It opens as the chat's floating menu over the sticker
/// itself, lit where it sits ([locate], see [LitMenu]), in the chat and
/// the tray alike; [fromMe] puts the card on the right.
Future<StickerPick?> showStickerMenu(
  BuildContext context,
  Sticker sticker, {
  required String from,
  required MessageSpot? Function() locate,
  bool recent = false,
  bool chat = false,
  ValueChanged<String>? onReact,
  bool fromMe = false,
  String? sent,
}) {
  HapticFeedback.mediumImpact();
  return pushLitMenu<StickerPick>(
    context,
    (_) => _StickerMenu(
      sticker: sticker,
      from: from,
      recent: recent,
      chat: chat,
      onReact: onReact,
      locate: locate,
      fromMe: fromMe,
      sent: sent,
    ),
  );
}

class _StickerMenu extends ConsumerWidget {
  const _StickerMenu({
    required this.sticker,
    required this.from,
    required this.recent,
    required this.chat,
    required this.locate,
    this.onReact,
    this.fromMe = false,
    this.sent,
  });

  final Sticker sticker;

  /// "From Shruti", "From WhatsApp", "Yours"…
  final String from;
  final bool recent;
  final bool chat;
  final ValueChanged<String>? onReact;
  final MessageSpot? Function() locate;
  final bool fromMe;

  /// In the chat: when it was sent, delivered and seen ([sentLine]). In
  /// the tray (null): where it's from, and whether it's a favourite.
  final String? sent;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ink = VInk.of(context);
    final packs = ref.watch(stickersProvider);
    final pack = packs
        .where((p) => p.stickers.any((s) => s.id == sticker.id))
        .firstOrNull;
    // The library's own copy (it carries the favourite), if it's in one.
    final owned = pack?.stickers.firstWhere((s) => s.id == sticker.id);
    final n = ref.read(stickersProvider.notifier);
    // Favourites from elsewhere go in "Saved" when there is one (Neon),
    // else "Ours", else the first pack.
    String? into() => packs.any((p) => p.id == 'saved')
        ? 'saved'
        : packs.any((p) => p.id == 'ours')
        ? 'ours'
        : packs.firstOrNull?.id;

    void done(String? toast, [StickerPick? pick]) {
      HapticFeedback.selectionClick();
      Navigator.of(context).pop(pick);
      if (toast != null) showToast(context, toast);
    }

    // "Saved" is where favourites from elsewhere live; it isn't shown as a
    // pack, so a sticker there that isn't a favourite is as good as unkept.
    final hidden = pack?.id == 'saved';
    final starred = owned?.favourite ?? false;
    final status = starred
        ? (hidden
              ? 'In your favourites'
              : 'In your favourites · "${pack!.name}"')
        : owned == null || hidden
        ? 'Not in your favourites'
        : 'In "${pack!.name}"';

    final rows = <ActionRow>[
      if (!starred)
        ActionRow(VIcon.star, 'Add to favourites', () {
          if (owned != null) {
            n.toggleFavourite(owned.id);
          } else {
            // Kept (in the hidden "Saved"), as a favourite.
            final p = into();
            if (p == null) return;
            n.add(p, sticker.withFavourite(true));
          }
          done('In your favourites');
        })
      else
        ActionRow(VIcon.star, 'Remove from favourites', () {
          // One you made keeps its place in its pack; one
          // from elsewhere goes (it was only a favourite).
          hidden ? n.remove(owned!.id) : n.toggleFavourite(owned!.id);
          done('Not in your favourites');
        }),
      if (owned != null && !hidden)
        ActionRow(VIcon.trash, 'Delete sticker', () {
          n.remove(owned.id);
          done('Sticker deleted');
        }),
      if (recent)
        ActionRow(
          VIcon.close,
          'Remove from recent',
          () => done(null, StickerPick.forget),
        ),
      if (chat) ...[
        ActionRow(VIcon.reply, 'Reply', () => done(null, StickerPick.reply)),
        ActionRow(
          VIcon.trash,
          'Delete for me',
          () => done(null, StickerPick.delete),
        ),
      ],
    ];

    return LitMenu(
      locate: locate,
      fromMe: fromMe,
      onReact: onReact == null
          ? null
          : (e) {
              Navigator.of(context).pop();
              onReact!(e);
            },
      // In the chat, when it was sent, as on any message: who sent it shows
      // by its side, and whether it's a favourite by Add or Remove below.
      // In the tray, where it's from and where it's kept.
      header: sent != null
          ? Text(
              sent!,
              style: VText.secondary.copyWith(
                fontSize: 12,
                color: ink.withValues(alpha: 0.55),
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(from, style: VText.inter(13, weight: 600)),
                const SizedBox(height: 1),
                Text(
                  status,
                  style: VText.secondary.copyWith(
                    fontSize: 12,
                    color: ink.withValues(alpha: 0.55),
                  ),
                ),
              ],
            ),
      rows: rows,
    );
  }
}
