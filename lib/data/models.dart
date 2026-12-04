import 'dart:ui' show Offset;

import '../core/theme/v_colors.dart';

/// One of the two people in a pair.
class Person {
  const Person({required this.id, required this.name, this.photo});

  final String id;
  final String name;

  /// A local file path, or null for the initial in a circle.
  final String? photo;

  String get initial => name.isEmpty ? '?' : name[0].toUpperCase();

  Person copyWith({String? name, String? photo, bool clearPhoto = false}) =>
      Person(
        id: id,
        name: name ?? this.name,
        photo: clearPhoto ? null : photo ?? this.photo,
      );
}

/// Where the partner is right now (A8): on August's screen ([online]),
/// typing there, not there ([away], with [Pairing.lastSeen]), or [hidden]
/// (one of you doesn't share last seen).
enum Presence { online, typing, away, hidden }

/// The pairing: you, your person, and how you're connected.
class Pairing {
  const Pairing({
    required this.me,
    required this.partner,
    required this.since,
    required this.securityCode,
    this.presence = Presence.online,
    this.lastSeen,
    this.waitingOnServer = 0,
  });

  final Person me;
  final Person partner;
  final DateTime since;

  /// Twelve five-digit groups both phones show (C8, C37).
  final List<String> securityCode;
  final Presence presence;
  final DateTime? lastSeen;

  /// Messages sealed on the server for the partner (C37).
  final int waitingOnServer;

  Pairing copyWith({
    Person? me,
    Person? partner,
    Presence? presence,
    DateTime? lastSeen,
    bool clearLastSeen = false,
  }) => Pairing(
    me: me ?? this.me,
    partner: partner ?? this.partner,
    since: since,
    securityCode: securityCode,
    presence: presence ?? this.presence,
    lastSeen: clearLastSeen ? null : lastSeen ?? this.lastSeen,
    waitingOnServer: waitingOnServer,
  );
}

/// How far a sent message has got (B: pending, ✓, ✓✓, bold ✓✓, failed).
enum Delivery { pending, sent, delivered, seen, failed }

/// How a piece of media is reaching this phone (B4).
enum Transfer {
  /// On this phone.
  done,

  /// Coming straight from the partner's phone (P2P), with progress.
  direct,

  /// Waiting in the cloud: tap to download.
  cloud,

  /// Coming from the cloud, with progress.
  cloudDownloading,

  /// The partner's phone is offline and nothing is in the cloud yet.
  waiting,

  /// Yours, going up to the cloud, with progress.
  uploading,
}

/// A photo or video as the chat shows it. [art] picks the stand-in art until
/// real media arrives.
class Media {
  const Media({
    required this.id,
    required this.art,
    this.aspect = 1.4,
    this.bytes = 2400000,
    this.transfer = Transfer.done,
    this.progress = 0,
    this.duration,
    this.path,
    this.blob,
    this.blobKey,
    this.gone = false,
  });

  final String id;

  /// Deleted (by either of you): the message stays, saying so.
  final bool gone;

  /// Stand-in art, until (or instead of) a real file.
  final int art;

  /// The photo on this phone, once it's here.
  final String? path;

  /// Where the sealed copy waits in Neon storage, and its own key (both
  /// travel inside the sealed message).
  final String? blob;
  final String? blobKey;

  /// Width / height.
  final double aspect;
  final int bytes;
  final Transfer transfer;
  final double progress;

  /// For videos.
  final Duration? duration;

  Media copyWith({
    Transfer? transfer,
    double? progress,
    String? path,
    String? blob,
    String? blobKey,
    double? aspect,
    bool? gone,
  }) => Media(
    gone: gone ?? this.gone,
    id: id,
    art: art,
    aspect: aspect ?? this.aspect,
    bytes: bytes,
    transfer: transfer ?? this.transfer,
    progress: progress ?? this.progress,
    duration: duration,
    path: path ?? this.path,
    blob: blob ?? this.blob,
    blobKey: blobKey ?? this.blobKey,
  );
}

/// A song clip: the YouTube video and the 15 s window (B8).
class Song {
  const Song({
    required this.videoId,
    required this.title,
    required this.artist,
    required this.length,
    required this.art,
    this.thumb,
  });

  /// The cover on the web; [art] stands in until it loads (or on the mock).
  final String? thumb;

  final String videoId;
  final String title;
  final String artist;
  final Duration length;
  final int art;
}

/// Where a meme came from.
enum MemeSource { klipy, reddit }

enum MemeKind { gif, sticker, meme, clip }

/// One result in the meme picker (C26), or a sent meme (B9).
class Meme {
  const Meme({
    required this.id,
    required this.source,
    required this.kind,
    required this.art,
    this.aspect = 1.2,
    this.title = '',
    this.subreddit,
    this.url,
    this.thumb,
  });

  /// The picture (or GIF) on the web, and a smaller one for the picker.
  final String? url;
  final String? thumb;

  final String id;
  final MemeSource source;
  final MemeKind kind;
  final int art;
  final double aspect;
  final String title;
  final String? subreddit;

  String get credit => switch (source) {
    MemeSource.klipy => 'via KLIPY',
    MemeSource.reddit => 'r/${subreddit ?? 'memes'}',
  };

  String get tag => switch (kind) {
    MemeKind.gif => 'GIF',
    MemeKind.sticker => 'STICKER',
    MemeKind.meme => 'MEME',
    MemeKind.clip => 'CLIP',
  };
}

/// A stroke drawn on a doodle or a doodle sticker.
class Stroke {
  const Stroke({
    required this.tool,
    required this.argb,
    required this.points,
    this.size = 4,
    this.opacity = 1,
    this.by = 'me',
    this.text,
    this.angle = 0,
  });

  final PenTool tool;
  final int argb;
  final List<Offset> points;

  /// The pen's width; for text, its font size.
  final double size;
  final double opacity;

  /// Who drew it: 'me' or 'partner'.
  final String by;

  /// The text tool's words, set from [points]' first (its top-left); null
  /// for every other tool.
  final String? text;

  /// Text turned (radians) about its top-left: a lasso selection turned
  /// with two fingers. A pen's points carry their own turn.
  final double angle;

  bool get isText => tool == PenTool.text && (text?.isNotEmpty ?? false);

  /// The same stroke with some of it changed (moved, recoloured, scaled),
  /// its text and all.
  Stroke copyWith({
    List<Offset>? points,
    int? argb,
    double? size,
    String? by,
    double? angle,
  }) => Stroke(
    tool: tool,
    argb: argb ?? this.argb,
    points: points ?? this.points,
    size: size ?? this.size,
    opacity: opacity,
    by: by ?? this.by,
    text: text,
    angle: angle ?? this.angle,
  );
}

/// The doodle tools (C32), in the dock's order: nine pens and the text
/// tool.
enum PenTool {
  fineLiner('Fine liner'),
  marker('Marker'),
  brush('Brush'),
  pencil('Pencil'),
  calligraphy('Calligraphy'),
  neon('Neon'),
  highlighter('Highlighter'),
  text('Text'),
  eraser('Eraser'),
  lasso('Lasso');

  const PenTool(this.label);
  final String label;
}

/// A sticker: a cut-out photo or a doodle with a white outline.
class Sticker {
  const Sticker.photo({
    required this.id,
    required this.art,
    this.shape = 0,
    this.favourite = false,
    this.from = 'me',
    this.path,
    this.blob,
    this.blobKey,
  }) : strokes = const [];

  const Sticker.doodle({
    required this.id,
    required this.strokes,
    this.favourite = false,
    this.from = 'me',
  }) : art = 0,
       shape = 0,
       path = null,
       blob = null,
       blobKey = null;

  /// Photo stickers: the cut photo on this phone, and its sealed copy in
  /// storage (with that copy's key) while it travels.
  final String? path;
  final String? blob;
  final String? blobKey;

  final String id;

  /// Photo stickers: stand-in art and which blob shape it was cut to.
  final int art;
  final int shape;

  /// Doodle stickers: their strokes, in a 0–1 box.
  final List<Stroke> strokes;
  final bool favourite;
  final String from;

  bool get isDoodle => strokes.isNotEmpty;

  Sticker withFavourite(bool f) => isDoodle
      ? Sticker.doodle(id: id, strokes: strokes, favourite: f, from: from)
      : Sticker.photo(
          id: id,
          art: art,
          shape: shape,
          favourite: f,
          from: from,
          path: path,
          blob: blob,
          blobKey: blobKey,
        );

  /// A photo sticker with its file or sealed copy set.
  Sticker withFile({String? path, String? blob, String? blobKey}) =>
      Sticker.photo(
        id: id,
        art: art,
        shape: shape,
        favourite: favourite,
        from: from,
        path: path ?? this.path,
        blob: blob ?? this.blob,
        blobKey: blobKey ?? this.blobKey,
      );
}

/// A named set of stickers (S5).
class StickerPack {
  const StickerPack({
    required this.id,
    required this.name,
    required this.note,
    required this.stickers,
  });

  final String id;
  final String name;
  final String note;
  final List<Sticker> stickers;
}

/// What happened in a call row (K5). The row is in the chat from the
/// moment the call starts: [ringing], then [live] once it connects, and
/// written over in place with how it ended.
enum CallOutcome {
  answered,
  missed,
  noAnswer,
  ringing,
  live;

  /// Still going (ringing or on): not how it ended yet.
  bool get going => this == ringing || this == live;
}

/// A reaction on a message: the emoji and who reacted.
class Reaction {
  const Reaction(this.emoji, {this.mine = false, this.count = 1});

  final String emoji;
  final bool mine;
  final int count;
}

/// What a message is. One class per kind keeps each bubble's data typed.
sealed class Body {
  const Body();
}

class TextBody extends Body {
  const TextBody(this.text);
  final String text;

  /// Only emoji, so the bubble drops and the emoji grow (B1).
  bool get emojiOnly {
    final t = text.replaceAll(RegExp(r'\s'), '');
    if (t.isEmpty) return false;
    return t.runes.every((r) => r > 0x2000);
  }
}

class PhotoBody extends Body {
  const PhotoBody(this.photos, {this.caption});
  final List<Media> photos;
  final String? caption;
}

class VideoBody extends Body {
  const VideoBody(this.video);
  final Media video;
}

class RoundVideoBody extends Body {
  const RoundVideoBody(this.video, {this.playing = false});
  final Media video;
  final bool playing;
}

class VoiceBody extends Body {
  const VoiceBody({
    required this.length,
    required this.wave,
    this.played = false,
    this.position = Duration.zero,
    this.path,
    this.blob,
    this.blobKey,
  });

  /// The recording on this phone, once it's here.
  final String? path;

  /// Its sealed copy in Neon storage, and that copy's own key.
  final String? blob;
  final String? blobKey;

  VoiceBody copyWith({
    bool? played,
    String? path,
    String? blob,
    String? blobKey,
  }) => VoiceBody(
    length: length,
    wave: wave,
    played: played ?? this.played,
    position: position,
    path: path ?? this.path,
    blob: blob ?? this.blob,
    blobKey: blobKey ?? this.blobKey,
  );

  final Duration length;

  /// Bar heights, 0–1.
  final List<double> wave;
  final bool played;
  final Duration position;
}

class MusicBody extends Body {
  const MusicBody(this.song, {required this.start, this.unavailable = false});

  final Song song;
  final Duration start;
  final bool unavailable;

  Duration get end => start + const Duration(seconds: 15);
}

class MemeBody extends Body {
  const MemeBody(this.meme);
  final Meme meme;
}

class StickerBody extends Body {
  const StickerBody(this.sticker);
  final Sticker sticker;
}

class MomentBody extends Body {
  const MomentBody(this.moment);
  final VMoment moment;
}

class CallBody extends Body {
  const CallBody({
    required this.video,
    required this.outcome,
    this.length = Duration.zero,
  });

  final bool video;
  final CallOutcome outcome;
  final Duration length;
}

/// The kinds of system row in the chat (B11).
enum SystemKind { theme, wallpaper, paired, doodle, together, name, photo }

/// A reminder for both of you: [title], an optional [note], and when
/// ([at]). Sent, it's a card in the chat on both phones, and each phone
/// schedules its own notification for [at]. When it comes due, each phone
/// adds a [due] card of its own (never sent) at the bottom of the chat,
/// for the reminder [of].
class ReminderBody extends Body {
  const ReminderBody({
    required this.title,
    required this.at,
    this.note = '',
    this.due = false,
    this.of,
  });

  final String title;
  final String note;
  final DateTime at;
  final bool due;

  /// The reminder's message id, on a [due] card.
  final String? of;
}

class SystemBody extends Body {
  const SystemBody(this.kind, this.text);
  final SystemKind kind;
  final String text;
}

/// A system note your person's phone wrote ("You changed the theme to …"),
/// in this phone's words: by [name], and what's theirs as theirs ("You
/// changed your name to …" is "Rohan changed their name to …"). The push
/// handler (NativePush.kt) says it the same way.
String theirNote(String text, String name) {
  for (final verb in const ['changed', 'removed']) {
    final mine = 'You $verb your ';
    if (text.startsWith(mine)) {
      return '$name $verb their ${text.substring(mine.length)}';
    }
  }
  return text.startsWith('You ') ? '$name ${text.substring(4)}' : text;
}

/// A short summary of a message, for reply quotes (B2).
class Quote {
  const Quote({
    required this.fromMe,
    required this.text,
    this.art,
    this.music,
    this.id,
    this.sticker,
  });

  final bool fromMe;
  final String text;

  /// Thumbnail art for a quoted photo or sticker.
  final int? art;

  /// The quoted message was a song.
  final bool? music;

  /// The quoted message's id, to go back to it (null in replies made
  /// before quotes carried it).
  final String? id;

  /// The quoted sticker, for its thumbnail.
  final Sticker? sticker;
}

/// One message in the conversation.
class Message {
  const Message({
    required this.id,
    required this.fromMe,
    required this.at,
    required this.body,
    this.delivery = Delivery.seen,
    this.reply,
    this.reactions = const [],
    this.deliveredAt,
    this.seenAt,
  });

  final String id;
  final bool fromMe;
  final DateTime at;
  final Body body;
  final Delivery delivery;
  final Quote? reply;
  final List<Reaction> reactions;
  final DateTime? deliveredAt;
  final DateTime? seenAt;

  /// Moments, calls and system notes sit in the middle, not in a bubble.
  bool get centred =>
      body is MomentBody ||
      body is CallBody ||
      body is SystemBody ||
      body is ReminderBody;

  Message copyWith({
    Delivery? delivery,
    List<Reaction>? reactions,
    Body? body,
  }) => Message(
    id: id,
    fromMe: fromMe,
    at: at,
    body: body ?? this.body,
    delivery: delivery ?? this.delivery,
    reply: reply,
    reactions: reactions ?? this.reactions,
    deliveredAt: deliveredAt,
    seenAt: seenAt,
  );

  /// A quote of this message for a reply.
  Quote quote() => Quote(
    id: id,
    fromMe: fromMe,
    text: switch (body) {
      TextBody(:final text) => text,
      PhotoBody(:final photos) => photos.length > 1 ? 'Photos' : 'Photo',
      VideoBody() => 'Video',
      RoundVideoBody() => 'Round video',
      VoiceBody() => 'Voice note',
      MusicBody(:final song) => '${song.title} · ${song.artist}',
      MemeBody(:final meme) => meme.tag == 'GIF' ? 'GIF' : 'Meme',
      StickerBody() => 'Sticker',
      MomentBody(:final moment) => moment.label,
      CallBody(:final video) => video ? 'Video call' : 'Voice call',
      SystemBody(:final text) => text,
      ReminderBody(:final title) => 'Reminder: $title',
    },
    art: switch (body) {
      PhotoBody(:final photos) => photos.first.art,
      StickerBody(:final sticker) => sticker.art,
      _ => null,
    },
    music: body is MusicBody ? true : null,
    sticker: switch (body) {
      StickerBody(:final sticker) => sticker,
      _ => null,
    },
  );
}

/// The papers a doodle can be drawn on (C30).
enum Paper { plain, dotted, lined, wallpaper }

/// A shared doodle board (C29, C31).
class Doodle {
  const Doodle({
    required this.id,
    required this.name,
    required this.strokes,
    required this.editedBy,
    required this.editedAt,
    this.paper = Paper.dotted,
    this.partnerHere = false,
  });

  final String id;
  final String name;
  final List<Stroke> strokes;
  final String editedBy;
  final DateTime editedAt;
  final Paper paper;
  final bool partnerHere;

  Doodle copyWith({
    String? name,
    List<Stroke>? strokes,
    String? editedBy,
    DateTime? editedAt,
  }) => Doodle(
    id: id,
    name: name ?? this.name,
    strokes: strokes ?? this.strokes,
    editedBy: editedBy ?? this.editedBy,
    editedAt: editedAt ?? this.editedAt,
    paper: paper,
    partnerHere: partnerHere,
  );
}

/// One change to a shared doodle board, sent to (or from) the partner.
sealed class DoodleOp {
  const DoodleOp();
}

class DoodleCreated extends DoodleOp {
  const DoodleCreated(this.doodle);
  final Doodle doodle;
}

/// New strokes on the end of the board (the usual case).
class StrokesAdded extends DoodleOp {
  const StrokesAdded(this.id, this.strokes);
  final String id;
  final List<Stroke> strokes;
}

/// The whole board (after an undo, an erase or a lasso move).
class StrokesSet extends DoodleOp {
  const StrokesSet(this.id, this.strokes);
  final String id;
  final List<Stroke> strokes;
}

class DoodleRenamed extends DoodleOp {
  const DoodleRenamed(this.id, this.name);
  final String id;
  final String name;
}

class DoodleDeleted extends DoodleOp {
  const DoodleDeleted(this.id);
  final String id;
}

/// The board on both home screen widgets is now [id] (null: none). Either
/// of you can change it; the last pick wins. Older versions read it as a
/// presence change and ignore it.
class DoodlePinned extends DoodleOp {
  const DoodlePinned(this.id);
  final String? id;
}

/// The partner opened ([here]) or left the board [id] (the "live" dot).
class DoodlePresence extends DoodleOp {
  const DoodlePresence(this.id, this.here);
  final String id;
  final bool here;
}

/// [boards] after the partner's [op] (from [partner], at [at]). Pure, so the
/// open app and the background widget redraw agree. A pin leaves the boards
/// as they are.
List<Doodle> applyDoodleOp(
  List<Doodle> boards,
  DoodleOp op, {
  required String partner,
  DateTime? at,
}) {
  final when = at ?? DateTime.now();
  Doodle edited(Doodle d, List<Stroke> strokes) =>
      d.copyWith(strokes: strokes, editedBy: partner, editedAt: when);
  return switch (op) {
    DoodleCreated(:final doodle) when boards.any((d) => d.id == doodle.id) =>
      boards,
    DoodleCreated(:final doodle) => [
      Doodle(
        id: doodle.id,
        name: doodle.name,
        strokes: const [],
        editedBy: partner,
        editedAt: doodle.editedAt,
        paper: doodle.paper,
      ),
      ...boards,
    ],
    StrokesAdded(:final id, :final strokes) => [
      for (final d in boards)
        d.id == id ? edited(d, [...d.strokes, ...strokes]) : d,
    ],
    StrokesSet(:final id, :final strokes) => [
      for (final d in boards) d.id == id ? edited(d, strokes) : d,
    ],
    DoodleRenamed(:final id, :final name) => [
      for (final d in boards) d.id == id ? d.copyWith(name: name) : d,
    ],
    DoodleDeleted(:final id) => [
      for (final d in boards)
        if (d.id != id) d,
    ],
    DoodlePresence(:final id, :final here) => [
      for (final d in boards)
        d.id == id
            ? Doodle(
                id: d.id,
                name: d.name,
                strokes: d.strokes,
                editedBy: d.editedBy,
                editedAt: d.editedAt,
                paper: d.paper,
                partnerHere: here,
              )
            : d,
    ],
    DoodlePinned() => boards,
  };
}

/// What one kind of media uses on this phone (C38).
class StorageUse {
  const StorageUse(this.label, this.bytes);
  final String label;
  final int bytes;
}

/// How long the app waits in the background before locking (C36).
enum LockAfter {
  now('Immediately', Duration.zero),
  s30('30s', Duration(seconds: 30)),
  m1('1 min', Duration(minutes: 1)),
  m5('5 min', Duration(minutes: 5));

  const LockAfter(this.label, this.duration);

  /// Short, for the Settings row ("30s").
  final String label;
  final Duration duration;

  /// In full, for the menu that picks it.
  String get long => switch (this) {
    LockAfter.now => 'Right away',
    LockAfter.s30 => 'After 30 seconds',
    LockAfter.m1 => 'After 1 minute',
    LockAfter.m5 => 'After 5 minutes',
  };
}

/// When media download by themselves (C36).
enum AutoDownload {
  always('Always'),
  wifi('On Wi-Fi'),
  never('Never');

  const AutoDownload(this.label);
  final String label;

  /// What it means, under it in the menu.
  String get note => switch (this) {
    AutoDownload.always => 'Photos and videos come in by themselves',
    AutoDownload.wifi => 'By themselves on Wi-Fi; tap to get them otherwise',
    AutoDownload.never => 'Only when you tap them',
  };
}

/// Local, per-phone settings (C36, C39).
class AppSettings {
  const AppSettings({
    this.enterSends = false,
    this.autoplayGifs = true,
    this.autoDownload = AutoDownload.wifi,
    this.appLock = true,
    this.lockAfter = LockAfter.s30,
    this.hideInRecents = false,
    this.solidPanels = false,
    this.shareLastSeen = true,
    this.backgroundCheck = false,
    this.notifications = true,
    this.hideContent = false,
    this.hideCalls = false,
  });

  final bool enterSends;
  final bool autoplayGifs;
  final AutoDownload autoDownload;
  final bool appLock;
  final LockAfter lockAfter;
  final bool hideInRecents;

  /// Sheets, cards and the composer solid, not see-through.
  final bool solidPanels;

  /// Your person sees when you're on August, and when you last were. Off,
  /// neither of you sees the other's.
  final bool shareLastSeen;

  /// The background check (background_check.dart): every 8 min while
  /// August is closed, a look for mail a push didn't bring, with a quiet
  /// notification Android requires. Off unless turned on in Settings ›
  /// Notifications: pushes, opened natively, are enough where Google's
  /// push service works.
  final bool backgroundCheck;

  /// Notifications for messages, moments and calls (Settings ›
  /// Notifications). Off: none, from the push or the app; reminders you
  /// set still ring.
  final bool notifications;

  /// Every notification but a call's says only "August · New message":
  /// no name, picture, text or kind (a poke too).
  final bool hideContent;

  /// No ringing notification for a call (nor one for its row); in August,
  /// it still rings.
  final bool hideCalls;

  Map<String, Object?> toJson() => {
    'enterSends': enterSends,
    'autoplayGifs': autoplayGifs,
    'autoDownload': autoDownload.name,
    'appLock': appLock,
    'lockAfter': lockAfter.name,
    'hideInRecents': hideInRecents,
    'solidPanels': solidPanels,
    'shareLastSeen': shareLastSeen,
    'backgroundCheck': backgroundCheck,
    'notifications': notifications,
    'hideContent': hideContent,
    'hideCalls': hideCalls,
  };

  factory AppSettings.fromJson(Map<String, Object?> j) {
    const d = AppSettings();
    return AppSettings(
      enterSends: j['enterSends'] as bool? ?? d.enterSends,
      autoplayGifs: j['autoplayGifs'] as bool? ?? d.autoplayGifs,
      autoDownload:
          AutoDownload.values.asNameMap()[j['autoDownload']] ?? d.autoDownload,
      appLock: j['appLock'] as bool? ?? d.appLock,
      lockAfter: LockAfter.values.asNameMap()[j['lockAfter']] ?? d.lockAfter,
      hideInRecents: j['hideInRecents'] as bool? ?? d.hideInRecents,
      solidPanels: j['solidPanels'] as bool? ?? d.solidPanels,
      shareLastSeen: j['shareLastSeen'] as bool? ?? d.shareLastSeen,
      backgroundCheck: j['backgroundCheck'] as bool? ?? d.backgroundCheck,
      notifications: j['notifications'] as bool? ?? d.notifications,
      hideContent: j['hideContent'] as bool? ?? d.hideContent,
      hideCalls: j['hideCalls'] as bool? ?? d.hideCalls,
    );
  }

  AppSettings copyWith({
    bool? enterSends,
    bool? autoplayGifs,
    AutoDownload? autoDownload,
    bool? appLock,
    LockAfter? lockAfter,
    bool? hideInRecents,
    bool? solidPanels,
    bool? shareLastSeen,
    bool? backgroundCheck,
    bool? notifications,
    bool? hideContent,
    bool? hideCalls,
  }) => AppSettings(
    enterSends: enterSends ?? this.enterSends,
    autoplayGifs: autoplayGifs ?? this.autoplayGifs,
    autoDownload: autoDownload ?? this.autoDownload,
    appLock: appLock ?? this.appLock,
    lockAfter: lockAfter ?? this.lockAfter,
    hideInRecents: hideInRecents ?? this.hideInRecents,
    solidPanels: solidPanels ?? this.solidPanels,
    shareLastSeen: shareLastSeen ?? this.shareLastSeen,
    backgroundCheck: backgroundCheck ?? this.backgroundCheck,
    notifications: notifications ?? this.notifications,
    hideContent: hideContent ?? this.hideContent,
    hideCalls: hideCalls ?? this.hideCalls,
  );
}
