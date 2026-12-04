import '../core/theme/v_colors.dart';
import 'chat_theme.dart';
import 'lyrics.dart';
import 'models.dart';

/// Every source of data the screens read. Phase 3 backs each with a mock
/// (`lib/mock/`); Phase 4 swaps in the real one without touching a widget.

abstract interface class PairRepository {
  Pairing load();

  /// Your name (and, for real, your public key) on the server.
  Future<void> setName(String name);

  /// Your picture (a file on this phone), or null for your initial. Your
  /// person gets it too.
  Future<void> setPhoto(String? path);

  /// A fresh invite code for your person to type or scan (C5).
  Future<String> invite();

  /// Gives the pairing once someone joins your code; cancel to stop
  /// waiting. [mockAfter] is how long the pretend partner takes; the real
  /// server ignores it.
  Stream<Pairing> waitForPartner({required Duration mockAfter});

  /// Joins their code (C6): the pairing, or null when it has expired.
  Future<Pairing?> join(String code);

  /// The security code the partner's new phone would have, from its code
  /// (C9); null when the code has expired.
  Future<List<String>?> peek(String code);

  /// Ends the pairing for both phones (C41).
  Future<void> unpair();
}

/// Something that happened on the other phone.
sealed class ChatEvent {
  const ChatEvent();
}

/// A new message from the partner.
class Incoming extends ChatEvent {
  const Incoming(this.message);
  final Message message;
}

/// A sent message moved along (✓ → ✓✓ → seen).
class DeliveryUpdate extends ChatEvent {
  const DeliveryUpdate(this.id, this.delivery);
  final String id;
  final Delivery delivery;
}

/// The partner came onto August's screen or left it ([here]; [lastSeen]:
/// when they were last there, if known), or [hidden]: one of you doesn't
/// share last seen.
class PresenceChanged extends ChatEvent {
  const PresenceChanged({
    required this.here,
    this.lastSeen,
    this.hidden = false,
  });
  final bool here;
  final DateTime? lastSeen;
  final bool hidden;
}

/// The partner started or stopped typing.
class TypingChanged extends ChatEvent {
  const TypingChanged(this.typing);
  final bool typing;
}

/// A hug, poke, kiss or miss-you arrived while the app is open (C25).
class MomentArrived extends ChatEvent {
  const MomentArrived(this.moment);
  final VMoment moment;
}

/// The partner is calling (K2).
class CallArrived extends ChatEvent {
  const CallArrived({required this.video});
  final bool video;
}

/// The partner reacted to message [id]; null took it back.
class ReactionChanged extends ChatEvent {
  const ReactionChanged(this.id, this.emoji);
  final String id;
  final String? emoji;
}

/// A photo in message [messageId] is now on this phone at [path].
class MediaReady extends ChatEvent {
  const MediaReady(this.messageId, this.mediaId, this.path);
  final String messageId;
  final String mediaId;
  final String path;
}

/// Their photo or video [mediaId] in message [messageId] is coming down
/// from storage: [progress] runs 0–1 (the file itself arrives as
/// [MediaReady]).
class DownloadProgress extends ChatEvent {
  const DownloadProgress(this.messageId, this.mediaId, this.progress);
  final String messageId;
  final String mediaId;
  final double progress;
}

/// Their photo or video [mediaId] in message [messageId] stopped coming
/// down (cancelled, or it failed): [progress] of it is kept, and a tap
/// carries on from there.
class DownloadPaused extends ChatEvent {
  const DownloadPaused(this.messageId, this.mediaId, this.progress);
  final String messageId;
  final String mediaId;
  final double progress;
}

/// Your photo or video [mediaId] in message [messageId] is going up:
/// [progress] runs 0–1, and 1 means it's in storage.
class UploadProgress extends ChatEvent {
  const UploadProgress(this.messageId, this.mediaId, this.progress);
  final String messageId;
  final String mediaId;
  final double progress;
}

/// The partner changed a doodle board.
class DoodleChanged extends ChatEvent {
  const DoodleChanged(this.op);
  final DoodleOp op;
}

/// The partner changed their name or picture.
class PartnerChanged extends ChatEvent {
  const PartnerChanged({required this.name, this.photo});
  final String name;
  final String? photo;
}

/// The partner applied a new shared theme (C22).
class ThemeChanged extends ChatEvent {
  const ThemeChanged(this.theme);
  final ChatTheme theme;
}

/// The partner set the day you got together (null: back to the day you
/// paired).
class TogetherChanged extends ChatEvent {
  const TogetherChanged(this.day);
  final DateTime? day;
}

/// The server came or went (C44's banner).
class OnlineChanged extends ChatEvent {
  const OnlineChanged(this.online);
  final bool online;
}

/// The partner unpaired from their phone.
class Unpaired extends ChatEvent {
  const Unpaired();
}

/// The partner has a new phone and asks to be approved (C9).
class RepairRequested extends ChatEvent {
  const RepairRequested();
}

abstract interface class ChatRepository {
  List<Message> history();

  /// What the other phone does, as it happens.
  Stream<ChatEvent> get events;

  /// Hands a message to the outbox.
  void send(Message message);

  /// Your reaction on [id] is now [emoji] (null took it back).
  void react(String id, String? emoji);

  /// You started or stopped typing.
  void typing(bool on);

  /// You applied [theme] for both of you.
  void shareTheme(ChatTheme theme);

  /// You changed a doodle board.
  void shareDoodle(DoodleOp op);

  /// The day you got together changed here: send it to your person, now
  /// or once you're paired (it's set before the pair invite).
  void shareTogether();

  /// The widget's doodle changed here: wake the partner's phone to redraw
  /// its widget (it bunches calls itself).
  void wakeWidget();

  /// Tells the server whether this phone has a home screen widget, so it
  /// only wakes phones that do.
  void hasWidget(bool yes);

  /// The conversation changed; keep it on this phone.
  void store(List<Message> messages);

  /// Brings their photo or video [mediaId] in [messageId] down, carrying
  /// on from whatever of it came before.
  void download(String messageId, String mediaId);

  /// Stops it, keeping what has come so far.
  void cancelDownload(String messageId, String mediaId);

  /// Tells your person their messages here are seen, though August isn't
  /// on screen ("Mark as read" on a notification).
  void markSeen();

  void dispose();
}

/// The emoji reacted with lately, newest first.
abstract interface class ReactionRepository {
  List<String> load();
  void save(List<String> recent);
}

abstract interface class DoodleRepository {
  List<Doodle> load();

  /// The boards changed; keep them on this phone.
  void save(List<Doodle> doodles);

  /// The board on the home screen widget, or null.
  String? loadPinned();

  void savePinned(String? id);
}

abstract interface class StickerRepository {
  List<StickerPack> load();

  /// The library changed; keep it on this phone.
  void save(List<StickerPack> packs);

  /// Stickers sent lately, newest first (the tray's Recent).
  List<Sticker> loadRecent();

  void saveRecent(List<Sticker> recent);
}

abstract interface class MemeRepository {
  /// Trending when [query] is empty. [kind] null means everything.
  Future<List<Meme>> search(String query, MemeSource source, MemeKind? kind);
}

abstract interface class MusicRepository {
  Future<List<Song>> search(String query);
}

/// Synced lyrics for a song, when there are any.
abstract interface class LyricsRepository {
  Future<Lyrics?> find(Song song);
}

abstract interface class StorageRepository {
  List<StorageUse> load();

  /// Meme and song previews.
  int get cacheBytes;

  /// Deletes what one kind of media ([label]) keeps on this phone.
  Future<void> clear(String label);

  /// Empties the cache of meme and song previews.
  Future<void> clearCache();
}
