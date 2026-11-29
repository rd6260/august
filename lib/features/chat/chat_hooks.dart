import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../core/icons/v_icons.dart';
import '../calls/call_page.dart';
import '../common/choice_sheet.dart';
import '../common/overlay.dart';
import '../common/toast.dart';
import '../media/attach_sheet.dart';
import '../media/media_pages.dart';
import '../media/media_viewer.dart';
import '../moments/poke_picker.dart';
import '../music/music_pages.dart';
import 'reminder.dart';
import '../stickers/sticker_maker.dart';
import '../stickers/tray.dart';

/// Where the chat hands off to the other features: attachments, stickers,
/// music, the media viewer and calls.
class ChatHooks {
  const ChatHooks();

  static ChatHooks of(BuildContext context) => const ChatHooks();

  /// The attach sheet (C17). Recent photos come back for the composer's
  /// strip; everything else goes out through [send] (the chat's, so it
  /// answers the message being replied to).
  Future<List<Media>?> attach(
    BuildContext context,
    WidgetRef ref, {
    required void Function(Body body) send,
  }) async {
    final choice = await showAttachSheet(
      context,
      recent: ref.read(mediaSourceProvider) == null,
    );
    if (choice == null || !context.mounted) return null;
    final partner = ref.read(pairingProvider).partner.name;
    switch (choice) {
      case AttachRecent(:final media):
        return media;
      case AttachTile(:final kind):
        switch (kind) {
          case AttachKind.gallery:
            final picked = await pickFromGallery(
              context,
              partner: partner,
              source: ref.read(mediaSourceProvider),
            );
            if (picked != null) {
              await sendPicked(send, picked, ref.read(mediaSourceProvider));
            }
          case AttachKind.camera:
            final shot = await takePhoto(
              context,
              partner: partner,
              source: ref.read(mediaSourceProvider),
            );
            if (shot != null) {
              await sendPicked(send, shot, ref.read(mediaSourceProvider));
            }
          case AttachKind.roundVideo:
            if (context.mounted) {
              showToast(
                context,
                'Tap the mic to switch to round video, then hold',
              );
            }
          case AttachKind.poke:
            final m = await showPokePicker(context, partner: partner);
            if (m != null) ref.read(momentCooldownProvider.notifier).send(m);
          case AttachKind.music:
            final body = await music(context);
            if (body != null) send(body);
          case AttachKind.meme:
            final body = await stickers(context, startOnMemes: true);
            if (body != null) send(body);
          case AttachKind.doodle:
            final body = await doodle(context, ref);
            if (body != null) send(body);
          case AttachKind.reminder:
            // For both of you: a card in the chat, and each phone rings.
            final body = await showReminderSheet(context);
            if (body != null) send(body);
        }
    }
    return null;
  }

  /// The gallery grid (C18), to add more photos to the strip.
  Future<List<Media>?> gallery(BuildContext context) =>
      pushPage<List<Media>>(context, (_) => const GalleryPage());

  /// The sticker, GIF and meme tray (S1, C26); returns what to send.
  Future<Body?> stickers(BuildContext context, {bool startOnMemes = false}) =>
      showTray(context, start: startOnMemes ? TrayTab.gifs : TrayTab.stickers);

  /// Music search and the 15 s picker (C27, C28).
  Future<Body?> music(BuildContext context) => pickSong(context);

  /// A doodle sent as a sticker: pick the board, send its snapshot.
  Future<Body?> doodle(BuildContext context, WidgetRef ref) async {
    final doodles = ref.read(doodlesProvider);
    final d = await showChoiceSheet<Doodle>(
      context,
      title: 'Send a doodle',
      choices: [for (final d in doodles) Choice(d, d.name, icon: VIcon.doodle)],
    );
    if (d == null) return null;
    return StickerBody(
      Sticker.doodle(
        id: 'snap${DateTime.now().microsecondsSinceEpoch}',
        strokes: normalise(d.strokes),
      ),
    );
  }

  /// The media viewer (C21) on [m]'s [index]th item.
  void openMedia(
    BuildContext context,
    WidgetRef ref,
    Message m,
    int index, {
    void Function(Message m)? onReply,
    void Function(Message m)? onReveal,
  }) {
    final partner = ref.read(pairingProvider).partner.name;
    final all = ref.read(messagesProvider);
    final items = viewerItems(all, partner: partner);
    final before = viewerItems(
      all.takeWhile((x) => x.id != m.id).toList(),
      partner: partner,
    ).length;
    pushPage<void>(
      context,
      (_) => MediaViewer(
        items: items,
        start: (before + index).clamp(0, items.length - 1),
        onDelete: (item) => ref.read(messagesProvider.notifier).deleteMedia({
          item.message!.id: [item.media.id],
        }),
        onReply: onReply == null
            ? null
            : (item) {
                if (item.message case final m?) onReply(m);
              },
        onReveal: onReveal == null
            ? null
            : (item) {
                if (item.message case final m?) onReveal(m);
              },
      ),
    );
  }

  /// Starts a call (K1).
  void call(BuildContext context, WidgetRef ref, {required bool video}) =>
      startCall(context, ref, video: video);
}

/// Sends what the preview handed back ([p]) with [send]: its photos as one
/// message (resized unless HD), each video on its own. From the gallery,
/// the camera and media shared to August alike.
Future<void> sendPicked(
  void Function(Body body) send,
  PickedMedia p,
  MediaSource? source,
) async {
  final caption = p.caption.isEmpty ? null : p.caption;
  final videos = p.media.where((m) => m.duration != null).toList();
  var photos = p.media.where((m) => m.duration == null).toList();
  // Not HD: resized to 2048 px before they go.
  if (!p.hd && source != null) {
    photos = [for (final m in photos) await source.standard(m)];
  }
  if (photos.isNotEmpty) send(PhotoBody(photos, caption: caption));
  for (final v in videos) {
    send(VideoBody(v));
  }
}
