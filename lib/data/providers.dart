import 'dart:async';
import 'dart:io' show File;

import 'package:flutter/widgets.dart' show Widget;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme/v_colors.dart';
import '../mock/mock_data.dart';
import '../mock/mock_repositories.dart';
import 'chat_theme.dart';
import 'lyrics.dart';
import 'models.dart';
import 'repositories.dart';
import 'session.dart';

// Repositories: mocks for now (see mockdata.md).

final pairRepositoryProvider = Provider<PairRepository>(
  (ref) => MockPairRepository(),
);

final chatRepositoryProvider = Provider<ChatRepository>((ref) {
  final repo = MockChatRepository();
  ref.onDispose(repo.dispose);
  return repo;
});

final doodleRepositoryProvider = Provider<DoodleRepository>(
  (ref) => MockDoodleRepository(),
);

final stickerRepositoryProvider = Provider<StickerRepository>(
  (ref) => MockStickerRepository(),
);

final reactionRepositoryProvider = Provider<ReactionRepository>(
  (ref) => MockReactionRepository(),
);

final memeRepositoryProvider = Provider<MemeRepository>(
  (ref) => MockMemeRepository(),
);

final lyricsRepositoryProvider = Provider<LyricsRepository>(
  (ref) => MockLyricsRepository(),
);

/// A song's synced lyrics (null when there are none), fetched once.
final lyricsProvider = FutureProvider.family<Lyrics?, Song>(
  (ref, s) => ref.read(lyricsRepositoryProvider).find(s),
);

final musicRepositoryProvider = Provider<MusicRepository>(
  (ref) => MockMusicRepository(),
);

final storageRepositoryProvider = Provider<StorageRepository>(
  (ref) => MockStorageRepository(),
);

/// The phone's own photos and camera. Null on the mock, where the gallery
/// (C18) and camera (C20) pages show stand-in art.
abstract interface class MediaSource {
  /// Photos picked from the phone's gallery (empty when cancelled).
  Future<List<Media>> gallery();

  /// A photo from the camera, or null.
  Future<Media?> camera();

  /// The photo resized to send (not HD); videos and anything that can't
  /// be resized come back as they are.
  Future<Media> standard(Media m);
}

final mediaSourceProvider = Provider<MediaSource?>((ref) => null);

/// The microphone and speaker for voice notes. Null on the mock, where
/// recording is pretend and playback is a timer.
abstract interface class Voice {
  /// Starts recording; false when the microphone isn't allowed.
  Future<bool> start();

  /// 0–1 loudness while recording, about ten times a second.
  Stream<double> get levels;

  /// Stops and returns the recording's file.
  Future<String?> stop();

  /// Stops and throws the recording away.
  Future<void> cancel();

  /// Plays [path] from [from]; [onTick] gives how far in it is, and how
  /// long it really is, while it plays, and [onDone] runs when it ends or
  /// is stopped (never for a play that another has replaced).
  Future<void> play(
    String path, {
    Duration from = Duration.zero,
    void Function(Duration elapsed, Duration total)? onTick,
    void Function()? onDone,
  });

  /// Moves the playing note to [to].
  Future<void> seek(Duration to);

  Future<void> stopPlaying();
}

final voiceProvider = Provider<Voice?>((ref) => null);

/// Plays a song's 15 s clip from YouTube. Null on the mock, where a timer
/// stands in.
abstract interface class SongPlayer {
  /// Plays [song] from [start] for 15 s. [onTick] gives how far into the
  /// clip it is, from when sound starts (before that it is still finding
  /// and loading the stream); [onDone] runs when it stops.
  Future<void> play(
    Song song,
    Duration start, {
    void Function(Duration elapsed)? onTick,
    void Function()? onDone,
  });

  Future<void> stop();
}

final songPlayerProvider = Provider<SongPlayer?>((ref) => null);

/// What is playing in the chat (a voice note or a song clip): which
/// message, whether it is still loading, and how far in it is.
class Playback {
  const Playback(
    this.id, {
    this.loading = false,
    this.elapsed = Duration.zero,
    this.total,
    this.at,
  });

  final String id;
  final bool loading;
  final Duration elapsed;

  /// How long it really is (a voice note's file), once known.
  final Duration? total;

  /// When [elapsed] was true: between ticks it has gone on by the time
  /// since ([now]).
  final DateTime? at;

  /// How far in it is now, carried on from the last tick (players report
  /// a few times a second; this moves every frame), never past [total].
  Duration now([Duration? cap]) {
    // Carried on at most a little past the last tick: if the sound stalls
    // (starting, buffering), so does the bar, rather than running ahead
    // and being pulled back.
    final since = at == null || loading
        ? Duration.zero
        : _min(DateTime.now().difference(at!), _ahead);
    final e = elapsed + since;
    final end = total ?? cap;
    return end != null && e > end ? end : e;
  }

  static const _ahead = Duration(milliseconds: 350);
  static Duration _min(Duration a, Duration b) => a < b ? a : b;
}

final playbackProvider = NotifierProvider<PlaybackNotifier, Playback?>(
  PlaybackNotifier.new,
);

class PlaybackNotifier extends Notifier<Playback?> {
  @override
  Playback? build() => null;

  void start(String id, {bool loading = false}) =>
      state = Playback(id, loading: loading);

  /// [id] is [elapsed] in, of [total] when that's known (the file's real
  /// length). Stamped with now, so the bubble can move smoothly between
  /// ticks.
  void tick(String id, Duration elapsed, {Duration? total, bool seek = false}) {
    final was = state;
    if (was?.id != id) return;
    // Never a small step back (a player's report lagging what's drawn):
    // only a seek moves it backwards.
    final drawn = was!.now(total ?? was.total);
    final back = drawn - elapsed;
    final keep =
        !seek &&
        back > Duration.zero &&
        back < const Duration(milliseconds: 600);
    // Kept: as it was (its own stamp, so a stalled sound holds the bar
    // at most a moment past its last real report).
    state = keep
        ? Playback(
            id,
            elapsed: was.elapsed,
            total: total ?? was.total,
            at: was.at,
          )
        : Playback(
            id,
            elapsed: elapsed,
            total: total ?? was.total,
            at: DateTime.now(),
          );
  }

  void stop(String id) {
    if (state?.id == id) state = null;
  }
}

/// The front camera for round video notes. Null on the mock, where the
/// circle shows stand-in art.
abstract interface class RoundCamera {
  /// Opens the camera and starts recording; its preview, or null.
  Future<Widget?> open();

  /// Stops recording; the video's file.
  Future<String?> stop();

  /// Stops and throws the recording away.
  Future<void> close();

  /// Switches between the front and back camera, still recording.
  Future<void> flip();
}

final roundCameraProvider = Provider<RoundCamera?>((ref) => null);

/// How a call is going. [reconnecting]: connected, then the network went
/// (a blip, Wi-Fi to mobile data): it's still on, finding its way back.
enum CallPhase { ringing, connecting, connected, reconnecting, ended }

/// Why a call ended.
enum CallEnd { hungUp, theyHungUp, declined, noAnswer, failed }

class CallUpdate {
  const CallUpdate(this.phase, [this.why]);
  final CallPhase phase;
  final CallEnd? why;
}

/// A real call, phone to phone (K1–K4). Null on the mock, where the
/// partner picks up on a timer.
abstract interface class CallLink {
  Stream<CallUpdate> get updates;

  /// Calls the partner; [id] names the call, and its row in the chat.
  Future<void> dial({required bool video, required String id});

  /// The call on now or ringing in, if any.
  String? get callId;

  /// Call [id] rings in, its offer still on the way (August opened by
  /// its notification): Decline declines it, and its caller hanging up
  /// ends it, before the offer's in.
  void expect(String id);

  /// Picks up the call that's ringing.
  Future<void> answer();

  /// Ends the call, declines it, or stops ringing.
  Future<void> hangUp();

  void mute(bool on);
  void cameraOff(bool off);
  Future<void> flip();
  void speaker(bool on);

  /// Where the call can be heard: the earpiece, the speaker, a headset,
  /// Bluetooth (whichever are there now).
  Future<List<AudioOut>> outputs();

  /// Plays the call through [id] (one of [outputs]).
  Future<void> output(String id);

  /// The partner's video and ours, once there are any. Ours is mirrored
  /// for the front camera, as a mirror would show it.
  Widget? remoteView();
  Widget? localView({bool mirror = true});

  /// The two video tracks' ids, for the floating call window to draw
  /// (CallOverlay.kt); null when there's none.
  ({String? remote, String? local})? videoTracks();
}

/// Somewhere a call can play: its id and what to call it.
class AudioOut {
  const AudioOut(this.id, this.label);

  final String id;
  final String label;

  /// The kind, from WebRTC's id: earpiece, speaker, bluetooth, headset.
  String get kind => switch (id) {
    'earpiece' => 'earpiece',
    'speaker' => 'speaker',
    'bluetooth' => 'bluetooth',
    _ => 'headset',
  };

  /// What it's called on the button.
  String get name => switch (kind) {
    'earpiece' => 'Phone',
    'speaker' => 'Speaker',
    'bluetooth' =>
      label.isEmpty || label.toLowerCase() == 'bluetooth' ? 'Bluetooth' : label,
    _ => 'Headphones',
  };
}

/// The call going on now (or ringing), wherever you are in the app: it
/// fills the screen, or shrinks to an island while you do other things.
class CallSession {
  CallSession({
    required this.id,
    required this.video,
    required this.incoming,
    this.accepted = false,
  }) : done = Completer<CallBody?>();

  /// Ringing in, accepted on the notification already.
  final bool accepted;

  /// The call's id, and its row's in the chat.
  final String id;
  final bool video;
  final bool incoming;

  /// Completes with the call's row when it ends.
  final Completer<CallBody?> done;
}

final callSessionProvider = NotifierProvider<CallSessions, CallSession?>(
  CallSessions.new,
);

class CallSessions extends Notifier<CallSession?> {
  @override
  CallSession? build() => null;

  /// Starts one; null when a call is on already.
  CallSession? start({
    required String id,
    required bool video,
    required bool incoming,
    bool accepted = false,
  }) {
    if (state != null) return null;
    return state = CallSession(
      id: id,
      video: video,
      incoming: incoming,
      accepted: accepted,
    );
  }

  /// It ended, with its row (null: nothing to write).
  void end(CallBody? row) {
    final s = state;
    if (s == null) return;
    state = null;
    if (!s.done.isCompleted) s.done.complete(row);
  }
}

/// The call is shrunk to its island (true) or fills the screen.
final callMinimizedProvider = NotifierProvider<CallMinimized, bool>(
  CallMinimized.new,
);

class CallMinimized extends Notifier<bool> {
  @override
  bool build() => false;

  void set(bool v) => state = v;
}

final callLinkProvider = Provider<CallLink?>((ref) => null);

/// Asks for the notification permission; true when granted. Always yes
/// on the mock.
final askNotificationsProvider = Provider<Future<bool> Function()>(
  (ref) =>
      () async => true,
);

/// Turns the background check on (asking Android not to optimise
/// August's battery, so it runs on time; true when allowed) or off.
/// Always yes on the mock.
final keepCheckingProvider = Provider<Future<bool> Function(bool on)>(
  (ref) =>
      (on) async => true,
);

/// When the background check last ran (Neon), or null.
final backgroundCheckProvider = FutureProvider<DateTime?>((ref) async => null);

/// Whether notifications may show (Android's permission); true off Neon.
final notificationsAllowedProvider = FutureProvider<bool>((ref) async => true);

/// Redraws the home screen widget from the open app. Null: draw it here
/// (the mock, which saves nothing for a background engine to read). On
/// Neon: save, then have the background engine draw it (DoodleWidget
/// .redrawInBackground).
final widgetRedrawProvider = Provider<Future<void> Function()?>((ref) => null);

/// Turns photos and videos shared to August (copied files, with their
/// type) into media to send. Null where they can't be kept (the mock).
final sharedMediaProvider =
    Provider<Future<List<Media>> Function(List<({String path, String mime})>)?>(
      (ref) => null,
    );

/// Takes down August's notifications (it's open: they're being read).
final clearNotificationsProvider = Provider<Future<void> Function()>(
  (ref) => () async {},
);

/// Opens the phone's notification settings for August.
final notificationSettingsProvider = Provider<Future<void> Function()>(
  (ref) => () async {},
);

/// True when August runs on Neon, false on the mock partner.
final onNeonProvider = Provider<bool>((ref) => false);

// The shared theme.

final chatThemeProvider = NotifierProvider<ChatThemeNotifier, ChatTheme>(
  ChatThemeNotifier.new,
);

class ChatThemeNotifier extends Notifier<ChatTheme> {
  @override
  ChatTheme build() => const ChatTheme();

  void set(ChatTheme theme) => state = theme;
}

// Time together.

/// The day you two got together, set by either of you (asked when making
/// the pair invite, changed in Settings) and the same on both phones; null
/// when nobody has said, and the day you paired counts instead
/// ([togetherSinceProvider]).
final togetherProvider = NotifierProvider<TogetherNotifier, DateTime?>(
  TogetherNotifier.new,
);

class TogetherNotifier extends Notifier<DateTime?> {
  @override
  DateTime? build() => null;

  /// You set it here (null: back to the day you paired): kept, and sent to
  /// your person (now, or once you're paired).
  void set(DateTime? day) {
    state = _day(day);
    keep(state, sent: false);
    ref.read(chatRepositoryProvider).shareTogether();
  }

  /// Your person set it.
  void applyRemote(DateTime? day) {
    state = _day(day);
    keep(state, sent: true);
  }

  /// Keeps [day] on this phone; [sent] once your person has it (Neon).
  void keep(DateTime? day, {required bool sent}) {}

  static DateTime? _day(DateTime? d) =>
      d == null ? null : DateTime(d.year, d.month, d.day);
}

/// The day time together counts from: the one you set, or the day you
/// paired.
final togetherSinceProvider = Provider<DateTime>(
  (ref) =>
      ref.watch(togetherProvider) ??
      ref.watch(pairingProvider.select((p) => p.since)),
);

/// What's typed in the chat's composer and not sent yet: still there
/// after a reconnect, or August closed and opened again. Cleared by
/// sending it (or deleting the text).
final draftProvider = NotifierProvider<DraftNotifier, String>(
  DraftNotifier.new,
);

class DraftNotifier extends Notifier<String> {
  @override
  String build() => '';

  void set(String text) {
    if (text == state) return;
    state = text;
    keep(text);
  }

  /// Keeps [text] on this phone (Neon).
  void keep(String text) {}
}

// Session: pairing, lock and decoy.

final sessionProvider = NotifierProvider<SessionNotifier, Session>(
  SessionNotifier.new,
);

class SessionNotifier extends Notifier<Session> {
  @override
  Session build() => const Session(
    pin: MockData.pin,
    decoyPin: MockData.decoyPin,
    decoyName: MockData.decoyName,
  );

  void set(Session s) => state = s;

  /// Tries a PIN on the lock screen.
  Unlock unlock(String pin, {DateTime? now}) {
    final t = now ?? DateTime.now();
    final until = state.waitUntil;
    if (until != null && t.isBefore(until)) return Unlock.waiting;
    if (pin == state.pin) {
      state = state.copyWith(
        locked: false,
        decoy: false,
        wrongTries: 0,
        clearWait: true,
      );
      return Unlock.opened;
    }
    if (state.decoyPin != null && pin == state.decoyPin) {
      state = state.copyWith(
        locked: false,
        decoy: true,
        wrongTries: 0,
        clearWait: true,
      );
      return Unlock.decoy;
    }
    final tries = state.wrongTries + 1;
    state = tries >= Session.maxTries
        ? state.copyWith(wrongTries: 0, waitUntil: t.add(Session.wait))
        : state.copyWith(wrongTries: tries, clearWait: true);
    return Unlock.wrong;
  }

  void lock() {
    if (state.pin.isEmpty) return;
    state = state.copyWith(locked: true, decoy: false);
  }

  void setPin(String pin) => state = state.copyWith(pin: pin, locked: false);

  void setDecoy(String pin, String name) =>
      state = state.copyWith(decoyPin: pin, decoyName: name);

  void removeLock() => state = state.copyWith(
    pin: '',
    clearDecoyPin: true,
    locked: false,
    decoy: false,
  );

  void setName(String name) => state = state.copyWith(name: name);

  void pair() => state = state.copyWith(paired: true, locked: false);

  void unpair() => state = state.copyWith(paired: false, locked: false);
}

// The pairing and the partner's presence.

final pairingProvider = NotifierProvider<PairingNotifier, Pairing>(
  PairingNotifier.new,
);

class PairingNotifier extends Notifier<Pairing> {
  @override
  Pairing build() => ref.read(pairRepositoryProvider).load();

  void set(Pairing p) => state = p;

  // What makes up [Pairing.presence]: typing shows over the rest.
  late bool _here = state.presence == Presence.online;
  bool _hidden = false;
  bool _typing = false;
  Timer? _typingEnds;

  void _show() => state = state.copyWith(
    presence: _typing
        ? Presence.typing
        : _hidden
        ? Presence.hidden
        : _here
        ? Presence.online
        : Presence.away,
  );

  /// They came onto August's screen or left it ([lastSeen]: when they were
  /// last there), or [hidden]: one of you doesn't share last seen.
  void seen({required bool here, DateTime? lastSeen, bool hidden = false}) {
    _here = here;
    _hidden = hidden;
    state = hidden
        ? state.copyWith(clearLastSeen: true)
        : state.copyWith(lastSeen: lastSeen);
    _show();
  }

  /// They started or stopped typing. A "typing" lasts 7 s unless renewed
  /// (they renew it every 4 s), so a lost "stopped" doesn't stick.
  void typing(bool on) {
    _typingEnds?.cancel();
    _typing = on;
    if (on) {
      _typingEnds = Timer(const Duration(seconds: 7), () => typing(false));
    }
    _show();
  }

  void rename(String name) =>
      state = state.copyWith(me: state.me.copyWith(name: name));

  /// Your picture, or null for your initial.
  void setPhoto(String? path) => state = state.copyWith(
    me: state.me.copyWith(photo: path, clearPhoto: path == null),
  );
}

// The conversation.

final messagesProvider = NotifierProvider<MessagesNotifier, List<Message>>(
  MessagesNotifier.new,
);

class MessagesNotifier extends Notifier<List<Message>> {
  StreamSubscription<ChatEvent>? _sub;
  var _n = 0;

  @override
  List<Message> build() {
    final repo = ref.watch(chatRepositoryProvider);
    _sub = repo.events.listen(_on);
    ref.onDispose(() => _sub?.cancel());
    listenSelf((_, next) => repo.store(next));
    return [for (final m in repo.history()) _settled(m)];
  }

  /// [message] from them, added in its place: after everything, unless
  /// messages of mine came after it (a reply from a notification, sent
  /// while theirs still waited on the server); then before those.
  static List<Message> _placed(List<Message> state, Message message) {
    var i = state.length;
    while (i > 0 &&
        state[i - 1].fromMe &&
        state[i - 1].at.isAfter(message.at)) {
      i--;
    }
    return [...state.sublist(0, i), message, ...state.sublist(i)];
  }

  /// A call row left going by an August that closed mid-call: it's over.
  static Message _settled(Message m) => switch (m.body) {
    CallBody(:final video, :final outcome) when outcome.going => m.copyWith(
      body: CallBody(
        video: video,
        outcome: outcome == CallOutcome.live
            ? CallOutcome.answered
            : m.fromMe
            ? CallOutcome.noAnswer
            : CallOutcome.missed,
      ),
    ),
    _ => m,
  };

  void _on(ChatEvent e) {
    switch (e) {
      case Incoming(:final message):
        // A call's row, here already from when it started: written over
        // in place.
        state = state.any((m) => m.id == message.id)
            ? [for (final m in state) m.id == message.id ? message : m]
            : _placed(state, message);
        // A moment from them, just sent: its row opens as a card. One
        // caught up on later (from history, or after a long sleep) doesn't.
        if (message.body is MomentBody &&
            !message.fromMe &&
            DateTime.now().difference(message.at) <
                const Duration(minutes: 2)) {
          ref.read(liveMomentProvider.notifier).open(message.id);
        }
      case DeliveryUpdate(:final id, :final delivery):
        state = [
          for (final m in state)
            // Seen stays seen: "delivered" can come late (a closed
            // August's push says so, then the opened one says seen).
            m.id == id &&
                    !(m.delivery == Delivery.seen &&
                        delivery == Delivery.delivered)
                ? m.copyWith(delivery: delivery)
                : m,
        ];
      case TypingChanged(:final typing):
        ref.read(pairingProvider.notifier).typing(typing);
      case PresenceChanged(:final here, :final lastSeen, :final hidden):
        ref
            .read(pairingProvider.notifier)
            .seen(here: here, lastSeen: lastSeen, hidden: hidden);
      case MomentArrived(:final moment):
        ref.read(incomingMomentProvider.notifier).show(moment);
      case CallArrived(:final video):
        ref.read(incomingCallProvider.notifier).ring(video: video);
      case RepairRequested():
        ref.read(repairRequestProvider.notifier).set(true);
      case ReactionChanged(:final id, :final emoji):
        state = [
          for (final m in state)
            m.id == id ? m.copyWith(reactions: _theirs(m.reactions, emoji)) : m,
        ];
      case MediaReady(:final messageId, :final mediaId, :final path):
        state = [
          for (final m in state)
            if (m.id == messageId) _withFile(m, mediaId, path) else m,
        ];
      case UploadProgress(:final messageId, :final mediaId, :final progress):
        state = [
          for (final m in state)
            if (m.id == messageId)
              _withMedia(
                m,
                mediaId,
                (x) => x.copyWith(
                  transfer: progress >= 1 ? Transfer.done : Transfer.uploading,
                  progress: progress.clamp(0.0, 1.0),
                ),
              )
            else
              m,
        ];
      case DownloadProgress(:final messageId, :final mediaId, :final progress):
        state = [
          for (final m in state)
            if (m.id == messageId)
              _withMedia(
                m,
                mediaId,
                // Already here (MediaReady came first), or cancelled while
                // this was on its way: left as it is.
                (x) => x.transfer != Transfer.cloudDownloading
                    ? x
                    : x.copyWith(
                        // All of it, with no file to show (the mock).
                        transfer: progress >= 1
                            ? Transfer.done
                            : Transfer.cloudDownloading,
                        progress: progress.clamp(0.0, 1.0),
                      ),
              )
            else
              m,
        ];
      case DownloadPaused(:final messageId, :final mediaId, :final progress):
        state = [
          for (final m in state)
            if (m.id == messageId)
              _withMedia(
                m,
                mediaId,
                (x) => x.transfer == Transfer.done
                    ? x
                    : x.copyWith(
                        transfer: Transfer.cloud,
                        progress: progress.clamp(0.0, 1.0),
                      ),
              )
            else
              m,
        ];
      case DoodleChanged(:final op):
        ref.read(doodlesProvider.notifier).applyRemote(op);
      case PartnerChanged(:final name, :final photo):
        final p = ref.read(pairingProvider);
        ref
            .read(pairingProvider.notifier)
            .set(
              p.copyWith(
                partner: p.partner.copyWith(
                  name: name,
                  photo: photo,
                  clearPhoto: photo == null,
                ),
              ),
            );
      case ThemeChanged(:final theme):
        ref.read(chatThemeProvider.notifier).set(theme);
      case TogetherChanged(:final day):
        ref.read(togetherProvider.notifier).applyRemote(day);
      case OnlineChanged(:final online):
        ref.read(onlineProvider.notifier).set(online);
      case Unpaired():
        ref.read(sessionProvider.notifier).unpair();
    }
  }

  /// [m] with its photo or video [mediaId] changed by [change].
  static Message _withMedia(
    Message m,
    String mediaId,
    Media Function(Media) change,
  ) {
    Media one(Media x) => x.id == mediaId ? change(x) : x;
    return m.copyWith(
      body: switch (m.body) {
        PhotoBody(:final photos, :final caption) => PhotoBody([
          for (final p in photos) one(p),
        ], caption: caption),
        VideoBody(:final video) => VideoBody(one(video)),
        RoundVideoBody(:final video) => RoundVideoBody(one(video)),
        final b => b,
      },
    );
  }

  static Message _withFile(Message m, String mediaId, String path) {
    Media done(Media x) => x.id == mediaId
        ? x.copyWith(path: path, transfer: Transfer.done, progress: 1)
        : x;
    return m.copyWith(
      body: switch (m.body) {
        PhotoBody(:final photos, :final caption) => PhotoBody([
          for (final p in photos) done(p),
        ], caption: caption),
        VideoBody(:final video) => VideoBody(done(video)),
        RoundVideoBody(:final video) => RoundVideoBody(done(video)),
        final VoiceBody v when mediaId == 'voice' => v.copyWith(path: path),
        StickerBody(:final sticker) when mediaId == 'sticker' => StickerBody(
          sticker.withFile(path: path),
        ),
        final b => b,
      },
    );
  }

  /// The partner's reaction is now [emoji]: theirs is whatever isn't mine.
  static List<Reaction> _theirs(List<Reaction> rs, String? emoji) {
    final out = <Reaction>[];
    for (final r in rs) {
      if (r.mine && r.count > 1) {
        out.add(Reaction(r.emoji, mine: true));
      } else if (r.mine) {
        out.add(r);
      }
    }
    if (emoji == null) return out;
    final i = out.indexWhere((r) => r.emoji == emoji);
    if (i >= 0) {
      out[i] = Reaction(emoji, mine: true, count: 2);
    } else {
      out.add(Reaction(emoji));
    }
    return out;
  }

  /// Sends a message of [body], optionally replying to [reply].
  Message send(Body body, {Quote? reply}) {
    final m = Message(
      id: 'out${DateTime.now().microsecondsSinceEpoch}-${_n++}',
      fromMe: true,
      at: DateTime.now(),
      body: body,
      delivery: Delivery.pending,
      reply: reply,
    );
    state = [...state, m];
    ref.read(chatRepositoryProvider).send(m);
    return m;
  }

  /// The row of call [id], in the chat from the moment it starts, now
  /// [body]: added the first time, written over in place after (where it
  /// started, whatever came since). Once it has ended (here, or by your
  /// person's row for it arriving first), it stays as it is.
  /// [send] sends it to your person as it is now.
  void callRow(
    String id,
    CallBody body, {
    required bool fromMe,
    bool send = false,
  }) {
    final had = state.where((m) => m.id == id).firstOrNull;
    if (had case Message(body: CallBody(:final outcome)) when !outcome.going) {
      return;
    }
    final m = had == null
        ? Message(
            id: id,
            fromMe: fromMe,
            at: DateTime.now(),
            body: body,
            delivery: Delivery.pending,
          )
        : had.copyWith(body: body, delivery: send ? Delivery.pending : null);
    state = had == null
        ? [...state, m]
        : [for (final x in state) x.id == id ? m : x];
    if (send) ref.read(chatRepositoryProvider).send(m);
  }

  /// Deletes photos and videos ([media] ids, by message id) from this
  /// phone: their files go, each message stays and says so. Your
  /// person's copies are theirs to keep.
  void deleteMedia(Map<String, List<String>> media) {
    for (final MapEntry(key: id, value: ids) in media.entries) {
      _remove(id, ids);
    }
  }

  void _remove(String id, List<String> ids) {
    final paths = <String>[];
    state = [
      for (final m in state)
        if (m.id != id)
          m
        else
          ids.fold(
            m,
            (m, mediaId) => _withMedia(m, mediaId, (x) {
              if (x.path case final p?) paths.add(p);
              return Media(
                id: x.id,
                art: x.art,
                aspect: x.aspect,
                bytes: x.bytes,
                duration: x.duration,
                gone: true,
              );
            }),
          ),
    ];
    for (final p in paths) {
      File(p).delete().ignore();
    }
  }

  /// Your reaction: tapping the same one again takes it back.
  void react(String id, String emoji) {
    state = [
      for (final m in state)
        if (m.id != id)
          m
        else
          m.copyWith(reactions: _toggle(m.reactions, emoji)),
    ];
    final mine = state
        .firstWhere((m) => m.id == id)
        .reactions
        .where((r) => r.mine)
        .firstOrNull;
    ref.read(chatRepositoryProvider).react(id, mine?.emoji);
  }

  static List<Reaction> _toggle(List<Reaction> rs, String emoji) {
    final mine = rs.where((r) => r.mine).firstOrNull;
    final out = <Reaction>[];
    for (final r in rs) {
      if (r.mine) {
        if (r.count > 1) out.add(Reaction(r.emoji, count: r.count - 1));
        continue;
      }
      out.add(r);
    }
    if (mine?.emoji == emoji) return out;
    final i = out.indexWhere((r) => r.emoji == emoji);
    if (i >= 0) {
      out[i] = Reaction(emoji, mine: true, count: out[i].count + 1);
    } else {
      out.add(Reaction(emoji, mine: true));
    }
    return out;
  }

  void delete(String id) => state = [
    for (final m in state)
      if (m.id != id) m,
  ];

  /// A note on this phone only, never sent: a reminder come due. Once
  /// ([m]'s id is already here: nothing).
  void addLocal(Message m) {
    if (state.any((x) => x.id == m.id)) return;
    state = [...state, m];
  }

  /// Brings their photo or video [mediaId] in [messageId] down, from
  /// where it stopped.
  void download(String messageId, String mediaId) {
    _setTransfer(messageId, mediaId, Transfer.cloudDownloading);
    ref.read(chatRepositoryProvider).download(messageId, mediaId);
  }

  /// Stops bringing it down; what came is kept for next time.
  void cancelDownload(String messageId, String mediaId) {
    _setTransfer(messageId, mediaId, Transfer.cloud);
    ref.read(chatRepositoryProvider).cancelDownload(messageId, mediaId);
  }

  void _setTransfer(String messageId, String mediaId, Transfer t) => state = [
    for (final m in state)
      if (m.id == messageId)
        _withMedia(
          m,
          mediaId,
          (x) => x.transfer == Transfer.done ? x : x.copyWith(transfer: t),
        )
      else
        m,
  ];

  void retry(String id) {
    final m = state.firstWhere((m) => m.id == id);
    state = [
      for (final x in state)
        x.id == id ? x.copyWith(delivery: Delivery.pending) : x,
    ];
    ref.read(chatRepositoryProvider).send(m);
  }

  /// Marks a voice note as played.
  void played(String id) => state = [
    for (final m in state)
      if (m.id == id && m.body is VoiceBody)
        m.copyWith(body: (m.body as VoiceBody).copyWith(played: true))
      else
        m,
  ];
}

// Moments: one arriving, its card in the chat, and each kind's cooldown.

/// A moment that just arrived, for its buzz and the emoji flying over the
/// chat (or over a call). [n] counts arrivals, so a second poke right
/// after the first is news too.
typedef MomentArrival = ({VMoment moment, int n});

final incomingMomentProvider = NotifierProvider<IncomingMoment, MomentArrival?>(
  IncomingMoment.new,
);

class IncomingMoment extends Notifier<MomentArrival?> {
  var _n = 0;

  @override
  MomentArrival? build() => null;

  void show(VMoment m) => state = (moment: m, n: _n++);

  void dismiss() => state = null;
}

/// The partner's moment whose row in the chat is open as a card (with
/// its reply and Close), and until when: [LiveMoment.length] from when it
/// arrived, then it folds back into its row. Nothing covers the screen.
final liveMomentProvider =
    NotifierProvider<LiveMoment, ({String id, DateTime until})?>(
      LiveMoment.new,
    );

class LiveMoment extends Notifier<({String id, DateTime until})?> {
  static const length = Duration(seconds: 10);
  Timer? _timer;

  @override
  ({String id, DateTime until})? build() {
    ref.onDispose(() => _timer?.cancel());
    return null;
  }

  void open(String id) {
    _timer?.cancel();
    state = (id: id, until: DateTime.now().add(length));
    _timer = Timer(length, close);
  }

  void close() {
    _timer?.cancel();
    _timer = null;
    state = null;
  }
}

/// The partner's new phone is waiting for approval (C9).
final repairRequestProvider = NotifierProvider<RepairRequest, bool>(
  RepairRequest.new,
);

class RepairRequest extends Notifier<bool> {
  @override
  bool build() => false;

  void set(bool v) => state = v;
}

/// A call is on screen: moments fly over it instead of the chat (K3).
final inCallProvider = NotifierProvider<InCall, bool>(InCall.new);

class InCall extends Notifier<bool> {
  @override
  bool build() => false;

  /// (After the app's gone, as a call's page closes with it: nothing.)
  void set(bool v) {
    if (ref.mounted) state = v;
  }
}

/// A call ringing now (K2): true for video, false for voice.
final incomingCallProvider = NotifierProvider<IncomingCall, bool?>(
  IncomingCall.new,
);

class IncomingCall extends Notifier<bool?> {
  @override
  bool? build() => null;

  void ring({required bool video}) => state = video;

  void clear() => state = null;
}

/// When each moment can next be sent: one of each every 10 s (C24).
final momentCooldownProvider =
    NotifierProvider<MomentCooldown, Map<VMoment, DateTime>>(
      MomentCooldown.new,
    );

class MomentCooldown extends Notifier<Map<VMoment, DateTime>> {
  static const cooldown = Duration(seconds: 10);

  @override
  Map<VMoment, DateTime> build() => const {};

  Duration left(VMoment m, {DateTime? now}) {
    final until = state[m];
    if (until == null) return Duration.zero;
    final d = until.difference(now ?? DateTime.now());
    return d.isNegative ? Duration.zero : d;
  }

  /// Sends [m] if it's off cooldown; true when it went.
  bool send(VMoment m) {
    if (left(m) > Duration.zero) return false;
    state = {...state, m: DateTime.now().add(cooldown)};
    ref.read(messagesProvider.notifier).send(MomentBody(m));
    return true;
  }
}

// Doodles.

final doodlesProvider = NotifierProvider<DoodlesNotifier, List<Doodle>>(
  DoodlesNotifier.new,
);

class DoodlesNotifier extends Notifier<List<Doodle>> {
  @override
  List<Doodle> build() {
    final repo = ref.read(doodleRepositoryProvider);
    listenSelf((_, next) => repo.save(next));
    return repo.load();
  }

  void _share(DoodleOp op) => ref.read(chatRepositoryProvider).shareDoodle(op);

  /// A change from the partner's phone.
  void applyRemote(DoodleOp op) {
    if (op case DoodlePinned(:final id)) {
      ref.read(widgetDoodleProvider.notifier).applyRemote(id);
      return;
    }
    state = applyDoodleOp(
      state,
      op,
      partner: ref.read(pairingProvider).partner.name,
    );
  }

  /// You opened ([here]) or left board [id]: the partner sees the live dot.
  void present(String id, {required bool here}) =>
      _share(DoodlePresence(id, here));

  Doodle create(String name, Paper paper) {
    final d = Doodle(
      id: 'd${DateTime.now().microsecondsSinceEpoch}',
      name: name.trim().isEmpty ? 'Untitled' : name.trim(),
      strokes: const [],
      editedBy: 'You',
      editedAt: DateTime.now(),
      paper: paper,
    );
    state = [d, ...state];
    _share(DoodleCreated(d));
    return d;
  }

  /// A copy of board [id] ("[name] copy", same paper and drawing), first
  /// in the list, for both of you. It goes to the partner as a new board,
  /// then its strokes.
  Doodle? duplicate(String id) {
    final from = state.where((d) => d.id == id).firstOrNull;
    if (from == null) return null;
    final d = Doodle(
      id: 'd${DateTime.now().microsecondsSinceEpoch}',
      name: '${from.name} copy',
      strokes: from.strokes,
      editedBy: 'You',
      editedAt: DateTime.now(),
      paper: from.paper,
    );
    state = [d, ...state];
    _share(DoodleCreated(d));
    if (d.strokes.isNotEmpty) _share(StrokesSet(d.id, d.strokes));
    return d;
  }

  /// The home screen widget shows [id]: wake the partner's to redraw.
  void _touched(String id) =>
      ref.read(widgetDoodleProvider.notifier).touched(id);

  void setStrokes(String id, List<Stroke> strokes) {
    final before = state.where((d) => d.id == id).firstOrNull?.strokes;
    state = [
      for (final d in state)
        d.id == id
            ? d.copyWith(
                strokes: strokes,
                editedBy: 'You',
                editedAt: DateTime.now(),
              )
            : d,
    ];
    // Strokes added on the end go as just those; anything else (undo,
    // erase, a lasso move) sends the whole board.
    final appended =
        before != null &&
        strokes.length > before.length &&
        Iterable<int>.generate(before.length)
            .every((i) => identical(strokes[i], before[i]));
    _share(
      appended
          ? StrokesAdded(id, strokes.sublist(before.length))
          : StrokesSet(id, strokes),
    );
    _touched(id);
  }

  void rename(String id, String name) {
    state = [for (final d in state) d.id == id ? d.copyWith(name: name) : d];
    _share(DoodleRenamed(id, name));
    _touched(id);
  }

  void delete(String id) {
    state = [
      for (final d in state)
        if (d.id != id) d,
    ];
    _share(DoodleDeleted(id));
    _touched(id);
  }
}

// The home screen widget.

/// The doodle both home screen widgets show (C29), or null. Either of you
/// picks it; the pick syncs, and the last one wins.
final widgetDoodleProvider = NotifierProvider<WidgetDoodleNotifier, String?>(
  WidgetDoodleNotifier.new,
);

class WidgetDoodleNotifier extends Notifier<String?> {
  /// Wakes are bunched: one 3 s after drawing pauses, and at least one every
  /// 15 s while it goes on, so the partner's widget keeps up without a push
  /// per stroke.
  static const pause = Duration(seconds: 3);
  static const atMost = Duration(seconds: 15);

  Timer? _wake;
  DateTime? _first;

  /// The time, for the bunching (tests move it along with their timers).
  static DateTime Function() now = DateTime.now;

  @override
  String? build() {
    final repo = ref.read(doodleRepositoryProvider);
    listenSelf((_, next) => repo.savePinned(next));
    ref.onDispose(() => _wake?.cancel());
    return repo.loadPinned();
  }

  /// Puts [id] on both widgets (null takes it off).
  void pin(String? id) {
    state = id;
    ref.read(chatRepositoryProvider).shareDoodle(DoodlePinned(id));
    _bunch();
  }

  void applyRemote(String? id) => state = id;

  /// Board [id] changed on this phone.
  void touched(String id) {
    if (id == state) _bunch();
  }

  void _bunch() {
    final at = now();
    final first = _first ??= at;
    final left = atMost - at.difference(first);
    _wake?.cancel();
    _wake = Timer(
      left < pause ? (left.isNegative ? Duration.zero : left) : pause,
      () {
        _first = null;
        ref.read(chatRepositoryProvider).wakeWidget();
      },
    );
  }
}

// Stickers.

/// Stickers sent lately, newest first, from any tab of the tray (a pack,
/// one just made, or WhatsApp's): the tray's Recent.
final recentStickersProvider =
    NotifierProvider<RecentStickersNotifier, List<Sticker>>(
      RecentStickersNotifier.new,
    );

class RecentStickersNotifier extends Notifier<List<Sticker>> {
  static const keep = 24;

  @override
  List<Sticker> build() {
    final repo = ref.read(stickerRepositoryProvider);
    listenSelf((_, next) => repo.saveRecent(next));
    return repo.loadRecent();
  }

  /// [s] was just sent: first, once.
  void used(Sticker s) =>
      state = [s, ...state.where((x) => x.id != s.id)].take(keep).toList();

  void forget(String id) => state = [
    for (final s in state)
      if (s.id != id) s,
  ];
}

/// The emoji you reacted with lately, newest first: the quick bar shows
/// the first six (topped up with [quickReactions]), the emoji sheet all.
final recentReactionsProvider =
    NotifierProvider<RecentReactionsNotifier, List<String>>(
      RecentReactionsNotifier.new,
    );

class RecentReactionsNotifier extends Notifier<List<String>> {
  static const keep = 24;

  @override
  List<String> build() {
    final repo = ref.read(reactionRepositoryProvider);
    listenSelf((_, next) => repo.save(next));
    return repo.load();
  }

  /// [e] was just reacted with: first, once.
  void used(String e) =>
      state = [e, ...state.where((x) => x != e)].take(keep).toList();
}

/// The six quick reactions before you've used any (B3).
const quickReactions = ['❤️', '😂', '🥺', '😮', '🔥', '👍'];

/// More favourites, after your latest and the six, so the quick bar has
/// plenty to scroll through before the full sheet.
const moreReactions = [
  '🥰', '😍', '😘', '😭', '🙏', '👏', '💯', '✨', '🎉', '😢', //
  '😡', '🤔', '😴', '🤗', '💕', '🫶', '😎', '🙈', '👀', '💀',
];

/// The quick bar, in order: your latest, then the six, then
/// [moreReactions], each once.
List<String> quickRow(List<String> recent) =>
    {...recent, ...quickReactions, ...moreReactions}.toList();

/// A message to show in the chat (Show in chat, from a media viewer
/// elsewhere): the chat goes to it when it next builds, then clears this.
final revealMessageProvider = NotifierProvider<RevealMessage, String?>(
  RevealMessage.new,
);

class RevealMessage extends Notifier<String?> {
  @override
  String? build() => null;

  void set(String? id) => state = id;
}

final stickersProvider = NotifierProvider<StickersNotifier, List<StickerPack>>(
  StickersNotifier.new,
);

class StickersNotifier extends Notifier<List<StickerPack>> {
  @override
  List<StickerPack> build() {
    final repo = ref.read(stickerRepositoryProvider);
    listenSelf((_, next) => repo.save(next));
    return repo.load();
  }

  List<Sticker> get favourites => [
    for (final p in state)
      for (final s in p.stickers)
        if (s.favourite) s,
  ];

  void toggleFavourite(String id) => state = [
    for (final p in state)
      StickerPack(
        id: p.id,
        name: p.name,
        note: p.note,
        stickers: [
          for (final s in p.stickers)
            s.id == id ? s.withFavourite(!s.favourite) : s,
        ],
      ),
  ];

  /// Adds [sticker] to the pack [packId] (made here, or saved from Shruti).
  void add(String packId, Sticker sticker) => state = [
    for (final p in state)
      p.id == packId
          ? StickerPack(
              id: p.id,
              name: p.name,
              note: p.note,
              stickers: [sticker, ...p.stickers],
            )
          : p,
  ];

  void remove(String id) => state = [
    for (final p in state)
      StickerPack(
        id: p.id,
        name: p.name,
        note: p.note,
        stickers: [
          for (final s in p.stickers)
            if (s.id != id) s,
        ],
      ),
  ];
}

// Searches.

typedef MemeQuery = ({String query, MemeSource source, MemeKind? kind});

final memeSearchProvider = FutureProvider.autoDispose
    .family<List<Meme>, MemeQuery>(
      (ref, q) =>
          ref.read(memeRepositoryProvider).search(q.query, q.source, q.kind),
    );

final songSearchProvider = FutureProvider.autoDispose
    .family<List<Song>, String>(
      (ref, q) => ref.read(musicRepositoryProvider).search(q),
    );

/// Whether this phone can reach the server (C44's banner). Always online
/// in the mock.
final onlineProvider = NotifierProvider<OnlineNotifier, bool>(
  OnlineNotifier.new,
);

class OnlineNotifier extends Notifier<bool> {
  @override
  bool build() => true;

  void set(bool v) => state = v;
}

// Settings and storage.

final settingsProvider = NotifierProvider<SettingsNotifier, AppSettings>(
  SettingsNotifier.new,
);

class SettingsNotifier extends Notifier<AppSettings> {
  @override
  AppSettings build() => const AppSettings();

  void update(AppSettings Function(AppSettings) f) => state = f(state);
}

final storageProvider = NotifierProvider<StorageNotifier, List<StorageUse>>(
  StorageNotifier.new,
);

class StorageNotifier extends Notifier<List<StorageUse>> {
  @override
  List<StorageUse> build() => ref.read(storageRepositoryProvider).load();

  void clear(String label) {
    unawaited(ref.read(storageRepositoryProvider).clear(label));
    state = [
      for (final s in state) s.label == label ? StorageUse(label, 0) : s,
    ];
  }
}
