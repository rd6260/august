import 'dart:async';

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
import '../../core/widgets/v_marquee.dart';
import '../../core/widgets/v_progress.dart';
import '../../core/widgets/v_surface.dart';
import '../../data/models.dart';
import '../../data/providers.dart'
    show
        MessagesNotifier,
        Playback,
        playbackProvider,
        liveMomentProvider,
        lyricsProvider,
        messagesProvider,
        momentCooldownProvider;
import '../common/art.dart';
import '../common/lyrics_view.dart';
import '../common/video_frame.dart';
import '../common/parts.dart';
import '../common/sticker_view.dart';
import '../moments/moment_copy.dart';
import 'reminder.dart';

/// What a bubble can ask the chat to do.
class BubbleActions {
  const BubbleActions({
    this.onLongPress,
    this.onReply,
    this.onRetry,
    this.onOpenMedia,
    this.onPlayVoice,
    this.onSeekVoice,
    this.onPlaySong,
    this.onCallBack,
    this.onReact,
    this.onQuote,
  });

  final void Function(Message m)? onLongPress;
  final void Function(Message m)? onReply;
  final void Function(Message m)? onRetry;
  final void Function(Message m, int index)? onOpenMedia;
  final void Function(Message m)? onPlayVoice;

  /// A tap or drag on a voice note's wave: go to [to] (0–1) of it.
  final void Function(Message m, double to)? onSeekVoice;
  final void Function(Message m)? onPlaySong;
  final void Function(Message m)? onCallBack;
  final void Function(Message m, String emoji)? onReact;

  /// The reply quote in [m] was tapped: go back to the message it quotes.
  final void Function(Message m)? onQuote;
}

/// The message the chat has just gone back to (a tapped reply quote): it
/// lights up for a moment, so the eye finds it.
final flashedMessage = ValueNotifier<String?>(null);

/// Where a message is drawn on screen: its bubble, and the reaction chips
/// tucked under it if it has any, in screen coordinates.
@immutable
class MessageSpot {
  const MessageSpot(this.bubble, [this.chips, this.soft = false]);

  final RRect bubble;
  final RRect? chips;

  /// No bubble to outline (a sticker, a big emoji): light it softly.
  final bool soft;

  Rect get bounds => chips == null
      ? bubble.outerRect
      : bubble.outerRect.expandToInclude(chips!.outerRect);

  @override
  bool operator ==(Object other) =>
      other is MessageSpot &&
      other.bubble == bubble &&
      other.chips == chips &&
      other.soft == soft;

  @override
  int get hashCode => Object.hash(bubble, chips, soft);
}

/// Where the message with [id] is drawn on screen now, or null if it
/// isn't (scrolled away, deleted). The long-press menu follows it with this.
MessageSpot? spotOf(String id) {
  final d = _drawn[id];
  final b = _onScreen(d?.bubble);
  if (d == null || b == null) return null;
  final c = _onScreen(d.chips);
  return MessageSpot(
    // A round video is a circle; null stands for that.
    (d.shape ?? BorderRadius.circular(b.shortestSide / 2)).toRRect(b),
    c == null
        ? null
        : RRect.fromRectAndRadius(c, Radius.circular(c.height / 2)),
    d.soft,
  );
}

/// The latest bubble and chips a message was built into. A small entry per
/// message drawn this run; stale contexts are skipped by [_onScreen].
class _Drawn {
  BuildContext? bubble;
  BuildContext? chips;
  BorderRadius? shape;
  bool soft = false;
}

final _drawn = <String, _Drawn>{};

Rect? _onScreen(BuildContext? c) {
  if (c == null || !c.mounted) return null;
  final box = c.findRenderObject();
  if (box is! RenderBox || !box.attached || !box.hasSize) return null;
  return box.localToGlobal(Offset.zero) & box.size;
}

/// One message as the chat draws it (B1–B12).
class MessageView extends StatelessWidget {
  const MessageView({
    super.key,
    required this.message,
    required this.partner,
    this.actions = const BubbleActions(),
    this.playingId,
  });

  final Message message;
  final String partner;
  final BubbleActions actions;

  /// The voice note or song playing now, if any.
  final String? playingId;

  @override
  Widget build(BuildContext context) {
    final m = message;
    if (m.centred) {
      return _Flash(
        id: m.id,
        child: Center(child: _Centred(m, partner, actions)),
      );
    }
    final width = MediaQuery.sizeOf(context).width;
    final bare = switch (m.body) {
      StickerBody(:final sticker) => _StickerMessage(m, sticker),
      RoundVideoBody(:final video, :final playing) when !video.gone =>
        _RoundVideo(m, video, playing: playing),
      TextBody(:final text) when (m.body as TextBody).emojiOnly => _EmojiOnly(
        m,
        text,
      ),
      _ => _Bubble(m, partner, actions, playing: playingId == m.id),
    };
    // A sticker, round video or emoji has no bubble to hold what it
    // answers: the quote sits just over it, as a small card of its own.
    final content = m.reply != null && bare is! _Bubble
        ? Column(
            crossAxisAlignment: m.fromMe
                ? CrossAxisAlignment.end
                : CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: _QuoteView(
                  m.reply!,
                  partner: partner,
                  onInk: true,
                  onTap: actions.onQuote == null
                      ? null
                      : () => actions.onQuote!(m),
                ),
              ),
              bare,
            ],
          )
        : bare;
    final failed = m.fromMe && m.delivery == Delivery.failed;
    // Where this message is drawn, by id: the long-press menu looks it up
    // after every frame, and must find the bubble as drawn now (gaining a
    // reaction rebuilds it), not as it was when it was pressed.
    final drawn = _drawn.putIfAbsent(m.id, _Drawn.new)
      ..shape = switch (m.body) {
        _ when bare is _Bubble && !failed => BorderRadius.only(
          topLeft: const Radius.circular(20),
          topRight: const Radius.circular(20),
          bottomLeft: Radius.circular(m.fromMe ? 20 : 6),
          bottomRight: Radius.circular(m.fromMe ? 6 : 20),
        ),
        RoundVideoBody(:final video) when m.reply == null && !video.gone =>
          null,
        _ when bare is _Bubble => BorderRadius.circular(20),
        _ => BorderRadius.circular(14),
      }
      ..soft = bare is! _Bubble && bare is! _RoundVideo;

    return _Flash(
      id: m.id,
      child: _SwipeToReply(
        onReply: actions.onReply == null ? null : () => actions.onReply!(m),
        child: GestureDetector(
          onLongPress: actions.onLongPress == null
              ? null
              : () {
                  HapticFeedback.mediumImpact();
                  actions.onLongPress!(m);
                },
          child: Align(
            alignment: m.fromMe ? Alignment.centerRight : Alignment.centerLeft,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: width * 0.78),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (failed) ...[
                    VPill(
                      'Retry',
                      leading: const VIconView(VIcon.warning, size: 14),
                      onTap: () => actions.onRetry?.call(m),
                    ),
                    const SizedBox(width: 8),
                  ],
                  Flexible(
                    child: _WithReactions(
                      message: m,
                      onReact: actions.onReact,
                      onChips: (c) => drawn.chips = c,
                      child: Builder(
                        builder: (c) {
                          drawn.bubble = c;
                          return content;
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Lights the whole row of message [id] for a moment when the chat goes
/// back to it ([flashedMessage]): a soft band in the ink, in and out.
class _Flash extends StatefulWidget {
  const _Flash({required this.id, required this.child});

  final String id;
  final Widget child;

  @override
  State<_Flash> createState() => _FlashState();
}

class _FlashState extends State<_Flash> with SingleTickerProviderStateMixin {
  late final _t = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  @override
  void initState() {
    super.initState();
    flashedMessage.addListener(_check);
    _check();
  }

  void _check() {
    if (flashedMessage.value == widget.id) _t.forward(from: 0);
  }

  @override
  void dispose() {
    flashedMessage.removeListener(_check);
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ink = VInk.of(context);
    return AnimatedBuilder(
      animation: _t,
      builder: (context, child) {
        // Quickly up, held, then slowly away.
        final v = _t.value;
        final a = v < 0.15
            ? v / 0.15
            : v < 0.45
            ? 1.0
            : 1 - Curves.easeOut.transform((v - 0.45) / 0.55);
        // A band across the chat, a little taller than the message. Always
        // in the tree, so lighting up doesn't rebuild the message under it.
        return Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              // Edge to edge: out past the chat's 14 pt side padding.
              left: -14,
              right: -14,
              top: -8,
              bottom: -8,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: ink.withValues(alpha: 0.12 * a.clamp(0.0, 1.0)),
                  ),
                ),
              ),
            ),
            child!,
          ],
        );
      },
      child: widget.child,
    );
  }
}

/// The time and, on your messages, the delivery mark.
class _Meta extends StatelessWidget {
  const _Meta(this.m, {this.onMedia = false});

  final Message m;
  final bool onMedia;

  @override
  Widget build(BuildContext context) {
    final failed = m.fromMe && m.delivery == Delivery.failed;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // The time in the dot-matrix face; "Not sent" stays in Inter.
        Text(
          failed ? 'Not sent' : hhmm(m.at),
          style: failed
              ? VText.inter(11, weight: 300)
              : VText.doto(12, weight: 700),
        ),
        if (m.fromMe && !failed) ...[
          const SizedBox(width: 4),
          DeliveryTicks(m.delivery),
        ],
      ],
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble(this.m, this.partner, this.actions, {required this.playing});

  final Message m;
  final String partner;
  final BubbleActions actions;
  final bool playing;

  bool get _media =>
      !_gone(m.body) &&
      (m.body is PhotoBody || m.body is VideoBody || m.body is MemeBody);

  @override
  Widget build(BuildContext context) {
    final ink = VInk.of(context);
    final paper = VInk.surfaceOf(context);
    final out = m.fromMe;
    final failed = out && m.delivery == Delivery.failed;
    final radius = BorderRadius.only(
      topLeft: const Radius.circular(20),
      topRight: const Radius.circular(20),
      bottomLeft: Radius.circular(out ? 20 : 6),
      bottomRight: Radius.circular(out ? 6 : 20),
    );
    // Theirs look like yours (solid ink, no blur): only the side and the
    // tail corner tell them apart.
    final fg = !failed ? paper : ink;
    final body = VInkScope(
      ink: fg,
      child: Padding(
        padding: _media
            ? const EdgeInsets.all(4)
            : const EdgeInsets.fromLTRB(13, 9, 13, 8),
        child: IntrinsicWidth(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (m.reply != null)
                Padding(
                  padding: _media
                      ? const EdgeInsets.fromLTRB(4, 4, 4, 6)
                      : const EdgeInsets.only(bottom: 6),
                  child: _QuoteView(
                    m.reply!,
                    partner: partner,
                    onInk: !failed,
                    onTap: actions.onQuote == null
                        ? null
                        : () => actions.onQuote!(m),
                  ),
                ),
              _content(context),
            ],
          ),
        ),
      ),
    );

    if (failed) {
      // Dashed even in the clean look: the dash is what says it failed.
      return VOutlined(
        radius: 20,
        outline: VOutline.dashed,
        quietable: false,
        child: body,
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(color: ink, borderRadius: radius),
      child: body,
    );
  }

  Widget _content(BuildContext context) {
    if (_gone(m.body)) return _Deleted(m);
    return switch (m.body) {
      TextBody(:final text) => _TextContent(m, text),
      PhotoBody(:final photos, :final caption) => _Photos(
        m,
        // Those deleted leave the album; a tap opens the one tapped.
        [
          for (final p in photos)
            if (!p.gone) p,
        ],
        caption: caption,
        partner: partner,
        onOpen: (i) => actions.onOpenMedia?.call(m, i),
      ),
      VideoBody(:final video) => _Video(
        m,
        video,
        onOpen: () => actions.onOpenMedia?.call(m, 0),
      ),
      VoiceBody() => _Voice(
        m,
        m.body as VoiceBody,
        playing: playing,
        onPlay: () => actions.onPlayVoice?.call(m),
        onSeek: actions.onSeekVoice == null
            ? null
            : (to) => actions.onSeekVoice!(m, to),
      ),
      MusicBody() => _Music(
        m,
        m.body as MusicBody,
        playing: playing,
        onPlay: () => actions.onPlaySong?.call(m),
      ),
      MemeBody(:final meme) => _MemeContent(m, meme),
      _ => const SizedBox.shrink(),
    };
  }
}

class _TextContent extends StatelessWidget {
  const _TextContent(this.m, this.text);

  final Message m;
  final String text;

  @override
  Widget build(BuildContext context) {
    final style = VText.inter(15, height: 1.4);
    // Words that look like links are underlined (B1).
    final spans = <InlineSpan>[];
    final words = text.split(' ');
    for (var i = 0; i < words.length; i++) {
      final w = words[i];
      final link = w.contains('.') && w.contains('/');
      spans.add(
        TextSpan(
          text: w,
          style: link
              ? const TextStyle(
                  decoration: TextDecoration.underline,
                  decorationThickness: 1,
                )
              : null,
        ),
      );
      if (i < words.length - 1) spans.add(const TextSpan(text: ' '));
    }
    // As wide as the text or the reply quote above it, whichever is wider;
    // the text starts at the left, the time sits at the right.
    return IntrinsicWidth(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text.rich(TextSpan(children: spans), style: style),
          const SizedBox(height: 3),
          Align(alignment: Alignment.centerRight, child: _Meta(m)),
        ],
      ),
    );
  }
}

class _EmojiOnly extends StatelessWidget {
  const _EmojiOnly(this.m, this.text);

  final Message m;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 4),
    child: Column(
      crossAxisAlignment: m.fromMe
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(text, style: const TextStyle(fontSize: 44, height: 1.15)),
        _Meta(m),
      ],
    ),
  );
}

/// The reply quote at the top of a bubble (B2).
class _QuoteView extends ConsumerWidget {
  const _QuoteView(
    this.q, {
    required this.partner,
    required this.onInk,
    this.onTap,
  });

  final Quote q;
  final String partner;

  /// Goes back to the quoted message.
  final VoidCallback? onTap;

  /// Inside your ink-filled bubble: drawn on a paper card.
  final bool onInk;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ink = VInk.of(context);
    // A sticker shows itself: this phone's own copy of the quoted message
    // first (a received one has its picture by now), else the quote's.
    final sticker =
        ref.watch(
          messagesProvider.select((all) {
            if (q.id == null) return null;
            for (final m in all) {
              if (m.id == q.id && m.body is StickerBody) {
                return (m.body as StickerBody).sticker;
              }
            }
            return null;
          }),
        ) ??
        q.sticker;
    final Widget thumb = sticker != null
        ? StickerView(sticker, size: 34, border: 1.5, shadow: false)
        : q.art != null
        ? ArtBox(
            art: q.art!,
            width: 32,
            height: 32,
            radius: BorderRadius.circular(8),
          )
        : q.music == true
        ? const VIconView(VIcon.music, size: 18)
        : const SizedBox.shrink();
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 2,
          height: 34,
          decoration: BoxDecoration(
            color: onInk ? VInk.surfaceOf(context) : ink,
            borderRadius: BorderRadius.circular(1),
          ),
        ),
        const SizedBox(width: 8),
        if (sticker != null || q.art != null || q.music == true) ...[
          thumb,
          const SizedBox(width: 8),
        ],
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                q.fromMe ? 'You' : partner,
                style: VText.inter(13, weight: 600, height: 1.3),
              ),
              Text(
                q.text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: VText.inter(13, height: 1.3),
              ),
            ],
          ),
        ),
      ],
    );
    final card = _card(context, ink, content);
    if (onTap == null) return card;
    return Semantics(
      button: true,
      label: 'Go to the message this replies to',
      child: VTappable(onTap: onTap, child: card),
    );
  }

  Widget _card(BuildContext context, Color ink, Widget content) {
    if (onInk) {
      // A paper card inside the ink bubble, in the bubble's own ink.
      return Container(
        padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
        decoration: BoxDecoration(
          color: ink,
          borderRadius: BorderRadius.circular(12),
        ),
        child: VInkScope(ink: VInk.surfaceOf(context), child: content),
      );
    }
    return VOutlined(
      radius: 12,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
        child: content,
      ),
    );
  }
}

/// Reaction chips under a bubble (B3): yours filled.
class _WithReactions extends StatelessWidget {
  const _WithReactions({
    required this.message,
    required this.child,
    this.onReact,
    this.onChips,
  });

  final Message message;
  final Widget child;
  final void Function(Message m, String emoji)? onReact;

  /// Hands over the chips' context, so the long-press menu can light them.
  final ValueSetter<BuildContext>? onChips;

  @override
  Widget build(BuildContext context) {
    final rs = message.reactions;
    if (rs.isEmpty) return child;
    return Column(
      crossAxisAlignment: message.fromMe
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        child,
        Transform.translate(
          // Tucked under a bubble's edge; a sticker's time chip has no
          // edge to tuck under, so there they sit just below it.
          offset: Offset(0, message.body is StickerBody ? 3 : -7),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Builder(
              builder: (c) {
                onChips?.call(c);
                return Wrap(
                  spacing: 4,
                  children: [
                    for (final r in rs)
                      _ReactionChip(
                        r,
                        onTap: onReact == null
                            ? null
                            : () => onReact!(message, r.emoji),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

/// A reaction under a message: the emoji big enough to read at a glance,
/// and how many (in the dot font) when it's more than one. Yours is
/// filled in the ink; the partner's is a solid chip in the panel colour
/// with a faint edge, so it shows on any wallpaper and against either
/// bubble (an outline alone vanished once the chat went soft).
class _ReactionChip extends StatelessWidget {
  const _ReactionChip(this.r, {this.onTap});

  final Reaction r;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final ink = VInk.of(context);
    final fg = r.mine ? VInk.surfaceOf(context) : ink;
    return Semantics(
      button: onTap != null,
      label: r.count > 1 ? '${r.emoji} ${r.count}' : r.emoji,
      child: VTappable(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(
            color: r.mine
                ? ink
                : VGlass.fill(context, VPalette.of(context).glassSheet),
            borderRadius: BorderRadius.circular(999),
            border: r.mine
                ? null
                : Border.all(color: ink.withValues(alpha: 0.55)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              // In the chip's own ink: a heart drawn as a plain glyph
              // (some phones) shows black on your white chip, not white.
              Text(
                r.emoji,
                style: TextStyle(fontSize: 18, height: 1.25, color: fg),
              ),
              if (r.count > 1) ...[
                const SizedBox(width: 4),
                Text(
                  '${r.count}',
                  style: VText.doto(14, weight: 700).copyWith(color: fg),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// A photo or a grid of up to four (B4), with how it's arriving.
class _Photos extends StatelessWidget {
  const _Photos(
    this.m,
    this.photos, {
    required this.partner,
    required this.onOpen,
    this.caption,
  });

  final Message m;
  final List<Media> photos;
  final String partner;
  final String? caption;
  final void Function(int i) onOpen;

  @override
  Widget build(BuildContext context) {
    const w = 252.0;
    final first = photos.first;
    final Widget grid;
    if (photos.length == 1) {
      grid = GestureDetector(
        onTap: () => onOpen(0),
        child: SizedBox(
          width: w,
          height: w / first.aspect,
          child: _MediaTile(
            first,
            messageId: m.id,
            partner: partner,
            radius: BorderRadius.circular(16),
            child: first.transfer == Transfer.done
                ? Align(
                    alignment: Alignment.bottomRight,
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: OnMedia(child: _Meta(m, onMedia: true)),
                    ),
                  )
                : null,
          ),
        ),
      );
    } else {
      final shown = photos.take(4).toList();
      grid = SizedBox(
        width: w,
        child: Wrap(
          spacing: 3,
          runSpacing: 3,
          children: [
            for (var i = 0; i < shown.length; i++)
              GestureDetector(
                onTap: () => onOpen(i),
                child: SizedBox(
                  width: (w - 3) / 2,
                  height: 110,
                  child: _MediaTile(
                    shown[i],
                    messageId: m.id,
                    partner: partner,
                    radius: BorderRadius.circular(i == 0 || i == 1 ? 14 : 4),
                    child: i == 3 && photos.length > 4
                        ? Center(
                            child: OnMedia(
                              child: Text(
                                '+${photos.length - 4}',
                                style: VText.doto(28, weight: 900),
                              ),
                            ),
                          )
                        : null,
                  ),
                ),
              ),
          ],
        ),
      );
    }
    final cloud = first.transfer == Transfer.cloudDownloading;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        grid,
        if (caption != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(9, 6, 9, 2),
            child: Text(caption!, style: VText.inter(15, height: 1.4)),
          ),
        if (cloud)
          SizedBox(
            width: w,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 6, 8, 2),
              child: Text(
                "$partner's phone is offline, so this came the long way.",
                style: VText.inter(11, weight: 300),
              ),
            ),
          ),
        if (photos.length > 1 || caption != null || cloud)
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 2),
            child: Align(alignment: Alignment.centerRight, child: _Meta(m)),
          ),
      ],
    );
  }
}

/// Media art with its transfer state on top (B4): coming direct, waiting
/// in the cloud, downloading, or waiting for the partner's phone.
class _MediaTile extends StatelessWidget {
  const _MediaTile(
    this.media, {
    required this.messageId,
    required this.partner,
    required this.radius,
    this.child,
  });

  final Media media;
  final String messageId;
  final String partner;
  final BorderRadius radius;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    if (media.transfer == Transfer.waiting) {
      return VOutlined(
        radius: 16,
        outline: VOutline.dashed,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              const VIconView(VIcon.warning, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  "$partner's phone is offline.\nIt'll arrive when it's back.",
                  style: VText.inter(13, height: 1.3),
                ),
              ),
            ],
          ),
        ),
      );
    }
    final Widget? state = switch (media.transfer) {
      Transfer.direct => _Receiving(
        media.progress,
        label: "From $partner's phone",
      ),
      Transfer.cloudDownloading => _Receiving(
        media.progress,
        label: _fromCloud(media),
        onCancel: () => _chat(context).cancelDownload(messageId, media.id),
      ),
      Transfer.uploading => _Sending(media),
      Transfer.cloud => _Paused(
        media,
        onTap: () => _chat(context).download(messageId, media.id),
      ),
      _ => null,
    };
    return ArtBox(
      art: media.art,
      path: media.path,
      radius: radius,
      child: OnMedia(
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (state != null) Center(child: state),
            ?child,
          ],
        ),
      ),
    );
  }
}

/// The chat, for starting and stopping downloads from a bubble.
MessagesNotifier _chat(BuildContext context) => ProviderScope.containerOf(
  context,
  listen: false,
).read(messagesProvider.notifier);

/// Their photo or video waiting in the cloud: never fetched, cancelled,
/// or broken off. A tap brings it down, carrying on from what came.
class _Paused extends StatelessWidget {
  const _Paused(this.media, {required this.onTap, this.size = 44});

  final Media media;
  final VoidCallback onTap;
  final double size;

  @override
  Widget build(BuildContext context) {
    final mb = (media.bytes / 1e6).toStringAsFixed(1);
    final p = media.progress;
    final label = p > 0
        ? '${(media.bytes * p / 1e6).toStringAsFixed(1)} of $mb MB'
        : '$mb MB';
    return Semantics(
      container: true,
      button: true,
      label: p > 0 ? 'Carry on downloading' : 'Download',
      child: VTappable(
        onTap: onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: VColors.black.withValues(alpha: 0.35),
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  // What came before, still kept.
                  if (p > 0)
                    VRing(
                      value: p,
                      size: size,
                      strokeWidth: 4,
                      color: VColors.white,
                    ),
                  const VIconView(
                    VIcon.download,
                    size: 20,
                    color: VColors.white,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Text(label, style: VText.inter(11, weight: 500)),
          ],
        ),
      ),
    );
  }
}

/// "From the cloud · 1.2 of 2.4 MB" (just the size until bytes come).
String _fromCloud(Media m) {
  final mb = (m.bytes / 1e6).toStringAsFixed(1);
  if (m.progress <= 0) return 'From the cloud · $mb MB';
  final got = (m.bytes * m.progress / 1e6).toStringAsFixed(1);
  return 'From the cloud · $got of $mb MB';
}

/// Their photo or video coming down: a ring that spins until the first
/// bytes arrive, then fills with them, eased so chunky steps glide.
class _Receiving extends StatelessWidget {
  const _Receiving(this.progress, {this.label, this.size = 44, this.onCancel});

  final double progress;
  final String? label;
  final double size;

  /// The × in the ring: stops it, keeping what came.
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final ring = progress <= 0
        ? VInkScope(
            ink: VColors.white,
            child: VSpinner(size: size, strokeWidth: 4),
          )
        : TweenAnimationBuilder<double>(
            tween: Tween(end: progress),
            duration: const Duration(milliseconds: 250),
            builder: (context, p, _) => VRing(
              value: p,
              size: size,
              strokeWidth: 4,
              color: VColors.white,
            ),
          );
    final cancel = onCancel;
    return Semantics(
      label: 'Downloading, ${(progress * 100).round()} percent',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (cancel == null)
            ring
          else
            Semantics(
              container: true,
              button: true,
              label: 'Cancel download',
              child: VTappable(
                onTap: cancel,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    ring,
                    const VIconView(
                      VIcon.close,
                      size: 18,
                      color: VColors.white,
                    ),
                  ],
                ),
              ),
            ),
          if (label case final l?) ...[
            const SizedBox(height: 6),
            Text(l, style: VText.inter(11, weight: 500)),
          ],
        ],
      ),
    );
  }
}

/// Your photo or video going up to the cloud: a ring that fills as it
/// goes, and how much of it has gone.
class _Sending extends StatelessWidget {
  const _Sending(this.media);

  final Media media;

  @override
  Widget build(BuildContext context) {
    final mb = (media.bytes / 1e6).toStringAsFixed(1);
    final got = (media.bytes * media.progress / 1e6).toStringAsFixed(1);
    return Semantics(
      label: 'Sending, ${(media.progress * 100).round()} percent',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Eased, so chunky progress steps still glide.
          TweenAnimationBuilder<double>(
            tween: Tween(end: media.progress),
            duration: const Duration(milliseconds: 250),
            builder: (context, p, _) =>
                VRing(value: p, size: 44, strokeWidth: 4, color: VColors.white),
          ),
          const SizedBox(height: 6),
          Text('Sending · $got of $mb MB', style: VText.inter(11, weight: 500)),
        ],
      ),
    );
  }
}

class _Video extends StatelessWidget {
  const _Video(this.m, this.video, {required this.onOpen});

  final Message m;
  final Media video;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onOpen,
    child: SizedBox(
      width: 252,
      height: 252 / video.aspect,
      child: ArtBox(
        art: video.art,
        radius: BorderRadius.circular(16),
        child: OnMedia(
          child: Stack(
            children: [
              if (video.path case final path?)
                ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: VideoFrame(path),
                ),
              Center(
                child: video.transfer == Transfer.uploading
                    ? _Sending(video)
                    : video.transfer == Transfer.cloudDownloading ||
                          video.transfer == Transfer.direct
                    ? _Receiving(
                        video.progress,
                        label: video.transfer == Transfer.cloudDownloading
                            ? _fromCloud(video)
                            : null,
                        onCancel: video.transfer == Transfer.cloudDownloading
                            ? () =>
                                  _chat(context).cancelDownload(m.id, video.id)
                            : null,
                      )
                    : video.transfer == Transfer.cloud
                    ? _Paused(
                        video,
                        onTap: () => _chat(context).download(m.id, video.id),
                      )
                    : Container(
                        width: 52,
                        height: 52,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: VColors.black.withValues(alpha: 0.4),
                          border: Border.all(color: VColors.white),
                        ),
                        child: const Center(
                          child: VIconView(
                            VIcon.play,
                            size: 24,
                            color: VColors.white,
                          ),
                        ),
                      ),
              ),
              Positioned(
                left: 10,
                bottom: 8,
                child: Text(
                  mss(video.duration ?? Duration.zero),
                  style: VText.doto(13),
                ),
              ),
              Positioned(right: 8, bottom: 8, child: _Meta(m, onMedia: true)),
            ],
          ),
        ),
      ),
    ),
  );
}

/// A round video note (B6): a circle, no bubble, with its progress ring
/// while playing, or muted autoplay.
/// The round video playing in the chat, by message id: one at a time, so
/// tapping another stops this one.
final _roundNow = ValueNotifier<String?>(null);

class _RoundVideo extends StatefulWidget {
  const _RoundVideo(this.m, this.video, {required this.playing});

  final Message m;
  final Media video;
  final bool playing;

  @override
  State<_RoundVideo> createState() => _RoundVideoState();
}

class _RoundVideoState extends State<_RoundVideo> {
  /// Not on this phone yet: coming down from the cloud, or waiting there.
  bool get _away =>
      widget.video.path == null &&
      (widget.video.transfer == Transfer.cloud ||
          widget.video.transfer == Transfer.cloudDownloading ||
          widget.video.transfer == Transfer.direct);

  /// How far through the video is, for the ring.
  final _progress = ValueNotifier<double>(0);

  @override
  void initState() {
    super.initState();
    _roundNow.addListener(_changed);
  }

  @override
  void dispose() {
    _roundNow.removeListener(_changed);
    // Scrolled away (or deleted) mid-play: nothing left playing.
    if (_roundNow.value == widget.m.id) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_roundNow.value == widget.m.id) _roundNow.value = null;
      });
    }
    _progress.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Message get m => widget.m;
  Media get video => widget.video;

  /// Playing here in the chat, with its sound, grown.
  bool get playing => widget.playing || _roundNow.value == m.id;

  /// A tap plays it right here, bigger, and a second tap stops it; it
  /// shrinks back when it ends. Not here yet: its own control handles it.
  void _tap() {
    if (_away || video.transfer == Transfer.uploading) return;
    HapticFeedback.selectionClick();
    _progress.value = 0;
    _roundNow.value = _roundNow.value == m.id ? null : m.id;
  }

  void _ended() {
    if (_roundNow.value == m.id) _roundNow.value = null;
  }

  @override
  Widget build(BuildContext context) {
    // Grown to most of the message width while it plays.
    final big = (MediaQuery.sizeOf(context).width * 0.78 - 8).clamp(
      150.0,
      300.0,
    );
    return TweenAnimationBuilder<double>(
      tween: Tween(end: playing ? big : 150.0),
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
      builder: (context, size, _) => _round(context, size),
    );
  }

  Widget _round(BuildContext context, double size) {
    // The ring hugs the outside of the video, 5 px out ([VRing] draws its
    // circle at 0.44 of its box, so the box is sized for that).
    final ring = (size / 2 + 5) / 0.44;
    // Let out past the box the video sits in, so it isn't squeezed back.
    Widget ringAt(double p) => OverflowBox(
      maxWidth: ring,
      maxHeight: ring,
      child: VRing(value: p, size: ring, strokeWidth: 4),
    );
    return GestureDetector(
      onTap: _tap,
      child: Column(
        crossAxisAlignment: m.fromMe
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox.square(
            dimension: size + 20,
            child: Stack(
              alignment: Alignment.center,
              // The ring's box is bigger than this; its circle isn't.
              clipBehavior: Clip.none,
              children: [
                ClipOval(
                  child: video.path == null
                      ? ArtBox(art: video.art, width: size, height: size)
                      : SizedBox.square(
                          dimension: size,
                          child: RoundPlayer(
                            video.path!,
                            playing: playing,
                            progress: _progress,
                            onEnded: _ended,
                          ),
                        ),
                ),
                if (video.transfer == Transfer.uploading)
                  // Going up: the ring fills with the upload.
                  TweenAnimationBuilder<double>(
                    tween: Tween(end: video.progress),
                    duration: const Duration(milliseconds: 250),
                    builder: (context, p, _) => ringAt(p),
                  )
                else if (video.path == null &&
                    (video.transfer == Transfer.cloudDownloading ||
                        video.transfer == Transfer.direct))
                  _Receiving(
                    video.progress,
                    size: size + 8,
                    onCancel: video.transfer == Transfer.cloudDownloading
                        ? () =>
                              _chat(context)
                                  .cancelDownload(widget.m.id, video.id)
                        : null,
                  )
                else if (video.path == null && video.transfer == Transfer.cloud)
                  _Paused(
                    video,
                    size: 56,
                    onTap: () => _chat(context).download(widget.m.id, video.id),
                  )
                else if (!playing)
                  ringAt(0)
                else if (video.path != null)
                  ValueListenableBuilder(
                    valueListenable: _progress,
                    builder: (context, p, _) => ringAt(p),
                  )
                else
                  // The mock has no player: the ring runs on a clock.
                  TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: 1),
                    duration: video.duration ?? const Duration(seconds: 10),
                    onEnd: _ended,
                    builder: (context, p, _) => ringAt(p),
                  ),
                if (video.transfer == Transfer.uploading)
                  OnMedia(
                    child: Text(
                      '${(video.progress * 100).round()}%',
                      style: VText.doto(22, weight: 900),
                    ),
                  )
                // Coming down, or waiting to: its own control is there.
                else if (!playing && !_away)
                  const OnMedia(
                    child: VIconView(
                      VIcon.mute,
                      size: 22,
                      color: VColors.white,
                    ),
                  ),
                Positioned(
                  bottom: 14,
                  child: OnMedia(
                    child: Text(
                      mss(video.duration ?? Duration.zero),
                      style: VText.doto(13),
                    ),
                  ),
                ),
              ],
            ),
          ),
          _Meta(m),
        ],
      ),
    );
  }
}

class _Voice extends StatefulWidget {
  const _Voice(
    this.m,
    this.v, {
    required this.playing,
    required this.onPlay,
    this.onSeek,
  });

  final Message m;
  final VoiceBody v;
  final bool playing;
  final VoidCallback onPlay;

  /// Let go on the wave (after a tap or a drag): there, 0–1.
  final ValueChanged<double>? onSeek;

  @override
  State<_Voice> createState() => _VoiceState();
}

class _VoiceState extends State<_Voice> {
  /// Where the finger is on the wave, 0–1, while it's down: the wave and
  /// time show it; the note only moves there when it's let go.
  double? _drag;

  Message get m => widget.m;
  VoiceBody get v => widget.v;

  @override
  Widget build(BuildContext context) {
    final onSeek = widget.onSeek;
    final drag = _drag;
    return SizedBox(
      width: 252,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              VCircleButton(
                icon: widget.playing ? VIcon.pause : VIcon.play,
                size: 36,
                onTap: widget.onPlay,
              ),
              const SizedBox(width: 10),
              Expanded(
                // The wave is the seek bar: tap a point or drag along it.
                // (Measured when touched: the bubble sizes itself to its
                // content, which a LayoutBuilder can't be part of.)
                child: Builder(
                  builder: (context) {
                    double at(Offset p) {
                      final w = context.size?.width ?? 0;
                      return w > 0 ? (p.dx / w).clamp(0.0, 1.0) : 0;
                    }

                    void go(double to) {
                      setState(() => _drag = null);
                      onSeek?.call(to);
                    }

                    return Semantics(
                      slider: true,
                      label: 'Voice note position',
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTapUp: onSeek == null
                            ? null
                            : (d) => go(at(d.localPosition)),
                        onHorizontalDragStart: onSeek == null
                            ? null
                            : (d) =>
                                  setState(() => _drag = at(d.localPosition)),
                        onHorizontalDragUpdate: onSeek == null
                            ? null
                            : (d) =>
                                  setState(() => _drag = at(d.localPosition)),
                        onHorizontalDragEnd: onSeek == null
                            ? null
                            : (_) => go(_drag ?? 0),
                        onHorizontalDragCancel: () =>
                            setState(() => _drag = null),
                        child: SizedBox(
                          height: 36,
                          child: drag != null
                              ? FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.centerLeft,
                                  child: WaveBars(v.wave, played: drag),
                                )
                              : _Progress(
                                  m.id,
                                  playing: widget.playing,
                                  builder: (p) => FittedBox(
                                    fit: BoxFit.scaleDown,
                                    alignment: Alignment.centerLeft,
                                    child: WaveBars(
                                      v.wave,
                                      played: _share(p, v.length),
                                    ),
                                  ),
                                ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  // Counts up while it plays; while dragged, where it'd go.
                  if (drag != null)
                    Text(mss(v.length * drag), style: VText.doto(13))
                  else
                    _Progress(
                      m.id,
                      playing: widget.playing,
                      builder: (p) => Text(
                        mss(p == null ? v.length : p.now(v.length)),
                        style: VText.doto(13),
                      ),
                    ),
                  const SizedBox(height: 3),
                  Opacity(
                    opacity: v.played || m.fromMe ? 0 : 1,
                    child: Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: VInk.of(context),
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 2),
          _Meta(m),
        ],
      ),
    );
  }
}

/// A 15 s song clip (B8): loading, playing (the bar and time follow the
/// clip, a long title scrolls), or not playable now.
class _Music extends StatelessWidget {
  const _Music(this.m, this.b, {required this.playing, required this.onPlay});

  final Message m;
  final MusicBody b;
  final bool playing;
  final VoidCallback onPlay;

  static const _clip = Duration(seconds: 15);

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 262,
      child: _Progress(
        m.id,
        playing: playing,
        builder: (p) {
          final loading = p?.loading ?? false;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  ArtBox(
                    art: b.song.art,
                    url: b.song.thumb,
                    width: 48,
                    height: 48,
                    radius: BorderRadius.circular(12),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Title and artist in the dot-matrix face.
                        VMarquee(
                          b.song.title,
                          style: VText.doto(17, weight: 900, height: 1.15),
                          running: playing,
                        ),
                        const SizedBox(height: 2),
                        Opacity(
                          opacity: 0.75,
                          child: VMarquee(
                            b.song.artist,
                            style: VText.doto(13, weight: 700, height: 1.15),
                            running: playing,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Opacity(
                    opacity: b.unavailable ? 0.35 : 1,
                    child: SizedBox.square(
                      dimension: 36,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          VCircleButton(
                            icon: b.unavailable
                                ? VIcon.warning
                                : playing
                                ? VIcon.pause
                                : VIcon.play,
                            size: 36,
                            onTap: b.unavailable ? null : onPlay,
                          ),
                          // Finding and loading the song: round the button.
                          if (loading)
                            const IgnorePointer(
                              child: VSpinner(size: 36, strokeWidth: 2),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              // Playing: the line being sung, crossfading as it moves on.
              if (p != null && !loading)
                _SungLine(song: b.song, at: b.start + p.now(_clip)),
              const SizedBox(height: 10),
              VBar(value: _share(p, _clip), height: 4),
              const SizedBox(height: 6),
              Row(
                children: [
                  // The clip's times in the dot-matrix face (words stay
                  // in Inter).
                  Text(
                    '${mss(b.start)} – ${mss(b.end)}',
                    style: VText.doto(12, weight: 700),
                  ),
                  const Spacer(),
                  Text(
                    b.unavailable
                        ? "Can't play right now"
                        : loading
                        ? 'Loading…'
                        : p != null
                        ? 'Playing · ${mss(p.elapsed)}'
                        : '15 s',
                    style: b.unavailable || loading
                        ? VText.inter(11, weight: 300)
                        : VText.doto(12, weight: 700),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Align(alignment: Alignment.centerRight, child: _Meta(m)),
            ],
          );
        },
      ),
    );
  }
}

/// How far through [length] playback is (0 when it isn't playing).
/// How far through [p] is, 0–1: of its real length once the player knows
/// it (a voice note's file), else of [length].
double _share(Playback? p, Duration length) {
  if (p == null) return 0;
  final total = p.total ?? length;
  if (total == Duration.zero) return 0;
  return (p.now(total).inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0);
}

/// The line of [song] being sung at [at], under a playing song clip; a
/// new one slides up and fades in over the last. Nothing when the song
/// has no synced lyrics (or they're still being found).
class _SungLine extends ConsumerWidget {
  const _SungLine({required this.song, required this.at});

  final Song song;
  final Duration at;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lyrics = ref.watch(lyricsProvider(song)).value;
    if (lyrics == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: LyricsView(lyrics, at: at, size: 13.5, align: TextAlign.left),
    );
  }
}

/// Rebuilds [builder] with the chat's playback while [id] is the one
/// playing (null otherwise), so only the playing bubble redraws as it goes:
/// every frame, so the progress glides between the player's few reports
/// a second ([Playback.now]).
class _Progress extends StatelessWidget {
  const _Progress(this.id, {required this.playing, required this.builder});

  final String id;
  final bool playing;
  final Widget Function(Playback? p) builder;

  @override
  Widget build(BuildContext context) {
    if (!playing) return builder(null);
    return Consumer(
      builder: (context, ref, _) {
        final p = ref.watch(playbackProvider);
        final mine = p?.id == id ? p : null;
        if (mine == null || mine.loading) return builder(mine);
        return _EveryFrame(builder: () => builder(mine));
      },
    );
  }
}

/// Builds [builder] again on every frame while it's on screen.
class _EveryFrame extends StatefulWidget {
  const _EveryFrame({required this.builder});

  final Widget Function() builder;

  @override
  State<_EveryFrame> createState() => _EveryFrameState();
}

class _EveryFrameState extends State<_EveryFrame>
    with SingleTickerProviderStateMixin {
  late final _ticker = createTicker((_) => setState(() {}))..start();

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder();
}

class _MemeContent extends StatelessWidget {
  const _MemeContent(this.m, this.meme);

  final Message m;
  final Meme meme;

  @override
  Widget build(BuildContext context) {
    const w = 190.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: w,
          height: w / meme.aspect,
          child: ArtBox(
            art: meme.art,
            url: meme.url,
            radius: BorderRadius.circular(16),
            child: OnMedia(
              child: Stack(
                children: [
                  Positioned(
                    left: 8,
                    top: 8,
                    child: VOutlined(
                      radius: 6,
                      color: VColors.white,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1,
                        ),
                        child: Text(
                          meme.tag,
                          style: VText.inter(10, weight: 600),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 2),
          child: SizedBox(
            width: w - 16,
            child: Row(
              children: [
                Text(meme.credit, style: VText.inter(11, weight: 300)),
                const Spacer(),
                _Meta(m),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// A sticker: no bubble, tilted, with its time in a small glass chip (S6).
class _StickerMessage extends StatelessWidget {
  const _StickerMessage(this.m, this.sticker);

  final Message m;
  final Sticker sticker;

  @override
  Widget build(BuildContext context) {
    final tilt = (m.id.hashCode % 9) - 4.0;
    return Column(
      crossAxisAlignment: m.fromMe
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.all(6),
          child: StickerView(sticker, size: 130, tilt: tilt),
        ),
        // A plain chip, no blur.
        DecoratedBox(
          decoration: BoxDecoration(
            color: VGlass.fill(context, VPalette.of(context).glassSheet),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            child: _Meta(m),
          ),
        ),
      ],
    );
  }
}

/// Moments, calls and system notes: centred pills (B10, B11, K5).
/// A moment in the chat, as a message from whoever sent it: on their side,
/// shaped like their bubbles and filled with the moment's colour, its
/// emoji, the word, and "Shruti sent a hug · 17:42".
/// One of theirs that's just arrived is live for a few seconds (see
/// [liveMomentProvider]): its emoji beats, and it carries the reply,
/// which folds away when it's done. It sits in the conversation like
/// any message, so nothing is interrupted.
class _MomentRow extends ConsumerWidget {
  const _MomentRow(this.m, this.partner);

  final Message m;
  final String partner;

  @override
  Widget build(BuildContext context, WidgetRef ref) => _MomentCard(
    m: m,
    partner: partner,
    live: !m.fromMe && ref.watch(liveMomentProvider)?.id == m.id,
  );
}

class _MomentCard extends ConsumerStatefulWidget {
  const _MomentCard({
    required this.m,
    required this.partner,
    required this.live,
  });

  final Message m;
  final String partner;

  /// Just arrived: beating, with the reply.
  final bool live;

  @override
  ConsumerState<_MomentCard> createState() => _MomentCardState();
}

class _MomentCardState extends ConsumerState<_MomentCard>
    with TickerProviderStateMixin {
  /// Just sent or just arrived: it pops in from its side, a little past
  /// full size and back. Older ones (scrolled back to) are simply there.
  late final _in = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 520),
    value: _fresh ? 0 : 1,
  )..forward();

  bool get _fresh =>
      widget.live ||
      DateTime.now().difference(widget.m.at) < const Duration(seconds: 3);

  /// The emoji's heartbeat, 1.4 s, while it's live (or just sent).
  late final _beat = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  VMoment get _moment => (widget.m.body as MomentBody).moment;

  @override
  void initState() {
    super.initState();
    if (widget.live) {
      _beat.repeat();
    } else if (_fresh) {
      // Yours, just sent: two beats, then still.
      _beat.repeat(count: 2);
    }
  }

  @override
  void didUpdateWidget(_MomentCard old) {
    super.didUpdateWidget(old);
    // Done: it finishes the beat it's on and rests.
    if (old.live && !widget.live && _beat.isAnimating) {
      _beat.forward().whenComplete(_beat.reset);
    }
  }

  @override
  void dispose() {
    _in.dispose();
    _beat.dispose();
    super.dispose();
  }

  void _close() => ref.read(liveMomentProvider.notifier).close();

  void _back() {
    final cd = ref.read(momentCooldownProvider.notifier);
    final reply = _moment.reply;
    if (cd.send(reply)) {
      unawaited(HapticFeedback.mediumImpact());
      _close();
    } else {
      // Still cooling down: a firm buzz says so (no toast).
      unawaited(HapticFeedback.heavyImpact());
    }
  }

  @override
  Widget build(BuildContext context) {
    final moment = _moment;
    final mine = widget.m.fromMe;
    final says = moment.row(fromMe: mine, partner: widget.partner);
    // The sender's bubble shape: the tail corner on their side.
    final shape = BorderRadius.only(
      topLeft: const Radius.circular(22),
      topRight: const Radius.circular(22),
      bottomRight: Radius.circular(mine ? 6 : 22),
      bottomLeft: Radius.circular(mine ? 22 : 6),
    );
    final pop = CurvedAnimation(parent: _in, curve: Curves.easeOutBack);
    final card = FadeTransition(
      opacity: CurvedAnimation(parent: _in, curve: const Interval(0, 0.5)),
      child: ScaleTransition(
        scale: Tween(begin: 0.6, end: 1.0).animate(pop),
        alignment: mine ? Alignment.bottomRight : Alignment.bottomLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 272),
          child: DecoratedBox(
            decoration: BoxDecoration(color: moment.color, borderRadius: shape),
            // Black ink reads on every moment's colour.
            child: VInkScope(
              ink: VColors.black,
              child: AnimatedSize(
                duration: const Duration(milliseconds: 320),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topLeft,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          AnimatedBuilder(
                            animation: _beat,
                            builder: (context, child) => Transform.scale(
                              scale: _beatScale(_beat.value),
                              child: child,
                            ),
                            child: Text(
                              moment.emoji,
                              style: const TextStyle(fontSize: 40, height: 1),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Flexible(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    moment.word,
                                    style: VText.doto(
                                      24,
                                      weight: 900,
                                      height: 1,
                                    ).copyWith(color: VColors.black),
                                  ),
                                ),
                                const SizedBox(height: 3),
                                // Who and what in Inter, the time in
                                // the dot-matrix face like every
                                // message's.
                                Text.rich(
                                  TextSpan(
                                    text: '$says · ',
                                    children: [
                                      TextSpan(
                                        text: hhmm(widget.m.at),
                                        style: VText.doto(13, weight: 700),
                                      ),
                                    ],
                                  ),
                                  style: VText.inter(13).copyWith(
                                    color: VColors.black.withValues(
                                      alpha: 0.65,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      // While it's live: the reply. (It folds away by
                      // itself when the moment is over.)
                      if (widget.live) ...[
                        const SizedBox(height: 14),
                        VPill(
                          moment.back,
                          fill: VFill.filled,
                          onTap: _back,
                          style: VText.inter(13, weight: 600),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 9,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return Semantics(
      liveRegion: widget.live,
      label: '$says · ${hhmm(widget.m.at)}',
      child: Align(
        alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
        child: card,
      ),
    );
  }
}

/// A heartbeat: 1 → 1.14 → 1 → 1.09 → 1, then rest (DESIGN.md).
double _beatScale(double t) {
  double ease(double a, double b, double x) =>
      a + (b - a) * Curves.easeInOut.transform(x.clamp(0.0, 1.0));
  if (t < 0.14) return ease(1, 1.14, t / 0.14);
  if (t < 0.28) return ease(1.14, 1, (t - 0.14) / 0.14);
  if (t < 0.42) return ease(1, 1.09, (t - 0.28) / 0.14);
  if (t < 0.70) return ease(1.09, 1, (t - 0.42) / 0.28);
  return 1;
}

class _Centred extends StatelessWidget {
  const _Centred(this.m, this.partner, this.actions);

  final Message m;
  final String partner;
  final BubbleActions actions;

  @override
  Widget build(BuildContext context) {
    final time = hhmm(m.at);
    switch (m.body) {
      case MomentBody():
        return _MomentRow(m, partner);
      case ReminderBody():
        return ReminderCard(m, partner: partner);
      case CallBody(:final video, :final outcome, :final length):
        final icon = video ? VIcon.video : VIcon.phone;
        final kind = video ? 'video call' : 'voice call';
        return switch (outcome) {
          CallOutcome.ringing || CallOutcome.live => SystemPill(
            radius: 16,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                VIconView(icon, size: 16),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(switch ((outcome, m.fromMe)) {
                    (CallOutcome.live, _) =>
                      '${video ? 'Video' : 'Voice'} call · on now · $time',
                    (_, true) => 'Calling $partner… · $time',
                    _ => '$partner is calling… · $time',
                  }),
                ),
              ],
            ),
          ),
          CallOutcome.answered => SystemPill(
            radius: 16,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                VIconView(icon, size: 16),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    '${video ? 'Video' : 'Voice'} call · ${length.inMinutes} min · $time',
                  ),
                ),
              ],
            ),
          ),
          CallOutcome.missed => SystemPill(
            dashed: true,
            radius: 16,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                VIconView(icon, size: 16),
                const SizedBox(width: 8),
                Flexible(child: Text('Missed $kind · $time')),
                const SizedBox(width: 8),
                VPill(
                  'Call back',
                  fill: VFill.filled,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  style: VText.inter(11, weight: 600),
                  onTap: () => actions.onCallBack?.call(m),
                ),
              ],
            ),
          ),
          CallOutcome.noAnswer => SystemPill(
            radius: 16,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 290),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      VIconView(icon, size: 16),
                      const SizedBox(width: 8),
                      Flexible(child: Text('You called · no answer · $time')),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    "$partner's August was closed. She'll see a missed call at "
                    'its next check.',
                    style: VText.secondary,
                  ),
                ],
              ),
            ),
          ),
        };
      case SystemBody(:final kind, :final text):
        return SystemPill(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (kind == SystemKind.doodle) ...[
                const VIconView(VIcon.doodle, size: 16),
                const SizedBox(width: 6),
              ],
              Flexible(child: Text(text, textAlign: TextAlign.center)),
            ],
          ),
        );
      default:
        return const SizedBox.shrink();
    }
  }
}

/// Drag a bubble right to reply (B12): the reply mark fills in, and a light
/// tick of haptics marks the point where letting go replies.
class _SwipeToReply extends StatefulWidget {
  const _SwipeToReply({required this.child, this.onReply});

  final Widget child;
  final VoidCallback? onReply;

  @override
  State<_SwipeToReply> createState() => _SwipeToReplyState();
}

class _SwipeToReplyState extends State<_SwipeToReply> {
  static const _reach = 60.0;
  double _dx = 0;
  bool _armed = false;

  @override
  Widget build(BuildContext context) {
    if (widget.onReply == null) return widget.child;
    final p = (_dx / _reach).clamp(0.0, 1.0);
    return GestureDetector(
      onHorizontalDragUpdate: (d) {
        setState(() => _dx = (_dx + d.delta.dx).clamp(0.0, _reach * 1.3));
        final armed = _dx >= _reach;
        if (armed && !_armed) HapticFeedback.lightImpact();
        _armed = armed;
      },
      onHorizontalDragEnd: (_) {
        if (_armed) widget.onReply!();
        setState(() {
          _dx = 0;
          _armed = false;
        });
      },
      child: Stack(
        alignment: Alignment.centerLeft,
        children: [
          Opacity(
            opacity: p,
            child: Padding(
              padding: const EdgeInsets.only(left: 2),
              child: VCircleButton(icon: VIcon.reply, size: 34, filled: p >= 1),
            ),
          ),
          Transform.translate(offset: Offset(_dx, 0), child: widget.child),
        ],
      ),
    );
  }
}

/// Every photo or video in [b] deleted (and there was one).
bool _gone(Body b) => switch (b) {
  PhotoBody(:final photos) => photos.isNotEmpty && photos.every((p) => p.gone),
  VideoBody(:final video) || RoundVideoBody(:final video) => video.gone,
  _ => false,
};

/// Where a deleted photo or video was: a quiet line saying so.
class _Deleted extends StatelessWidget {
  const _Deleted(this.m);

  final Message m;

  @override
  Widget build(BuildContext context) {
    final what = switch (m.body) {
      PhotoBody(:final photos) when photos.length > 1 => 'Photos deleted',
      PhotoBody() => 'Photo deleted',
      RoundVideoBody() => 'Round video deleted',
      _ => 'Video deleted',
    };
    final soft = DefaultTextStyle.of(context).style.color
        ?.withValues(alpha: 0.6);
    return IntrinsicWidth(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              VIconView(VIcon.trash, size: 16, color: soft),
              const SizedBox(width: 6),
              Text(
                what,
                style: VText.inter(
                  15,
                  height: 1.4,
                ).copyWith(fontStyle: FontStyle.italic, color: soft),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Align(alignment: Alignment.centerRight, child: _Meta(m)),
        ],
      ),
    );
  }
}
