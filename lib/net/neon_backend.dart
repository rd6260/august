import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/misc.dart' show Override;

import '../data/chat_theme.dart';
import '../data/models.dart';
import '../data/providers.dart';
import '../data/repositories.dart';
import '../data/session.dart';
import 'api.dart';
import 'auth.dart';
import 'config.dart';
import 'crypto.dart';
import 'local_store.dart';
import 'presence.dart';
import 'vault.dart';
import 'wire.dart';

/// August on Neon: the hidden account, this phone's keys, the API and the
/// conversation on disk. Opening needs no network, so August starts offline.
class NeonBackend {
  NeonBackend._(
    this.auth,
    this.api,
    this.identity,
    this.store,
    this.dir,
    this.vault,
    this._lock,
  );

  final Vault vault;

  /// The app lock as last saved: PIN, decoy PIN and the decoy's name.
  final ({String pin, String? decoy, String decoyName}) _lock;
  static const _kPin = 'lock.pin';
  static const _kDecoy = 'lock.decoy';
  static const _kDecoyName = 'lock.decoyName';

  final NeonAuth auth;
  final AugustApi api;
  final Identity identity;
  final LocalStore store;
  final Directory dir;
  Channel? _channel;

  /// Photos and wallpapers that came from the partner, decrypted.
  Directory get mediaDir => Directory('${dir.path}/media');

  /// This phone's push token (Firebase), when push is set up.
  Future<String?> Function()? pushToken;

  /// Set by the open chat: a push arrived, so look for mail now.
  void Function()? wake;

  /// Set by the open chat: the settings changed (sharing last seen).
  void Function()? settingsChanged;

  /// The phone's gallery and camera; null keeps the mock pages.
  MediaSource? media;

  /// The microphone and speaker for voice notes; null keeps them pretend.
  Voice? voice;

  /// Asks for the notification permission.
  Future<bool> Function() askNotifications = () async => true;

  /// Shows a notification for a message taken while August isn't on
  /// screen (its live socket still runs in the background).
  Future<void> Function(Map<String, dynamic> push)? notifyAway;

  /// Starts and stops the background check (once paired, and on unpair).
  Future<void> Function()? startChecking;
  Future<void> Function()? stopChecking;

  /// Real calls (WebRTC); null keeps them pretend.
  CallLink? calls;

  /// Call set-up from the partner, for the [calls] link.
  final callSignals = StreamController<CallEnvelope>.broadcast();

  /// Sends your name and picture to your person (sealed; the picture
  /// through storage).
  Future<void> shareProfile() async {
    if (!store.paired) return;
    try {
      String? blob;
      String? key;
      final photo = store.myPhoto;
      if (photo != null && File(photo).existsSync()) {
        final sealed = await Channel.sealBlob(await File(photo).readAsBytes());
        blob = await api.upload(sealed.bytes);
        key = sealed.key;
      }
      await post(
        MailKind.theme,
        ProfileEnvelope(name: store.myName, blob: blob, blobKey: key),
      );
    } on Object {
      // Sent again next time it changes, or on the next pairing.
    }
  }

  /// Seals [env] for the partner and leaves it on the server.
  Future<bool> post(MailKind kind, Envelope env) async {
    final ch = await channel();
    if (ch == null) return false;
    try {
      await api.send(
        NeonChatRepository.uuid(),
        kind,
        await ch.sealJson(env.toJson()),
      );
      return true;
    } on NetError {
      return false;
    }
  }

  /// Whether August is on screen, so a new message counts as seen.
  bool Function() isOpen = () =>
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  static Future<NeonBackend> open(
    NeonConfig config, {
    required Vault vault,
    required Directory dir,
    String label = 'p',
  }) async {
    final auth = NeonAuth(base: config.auth, vault: vault, label: label);
    return NeonBackend._(
      auth,
      AugustApi(base: config.api, auth: auth),
      await Identity.load(vault),
      await LocalStore.open(dir),
      dir,
      vault,
      (
        pin: await vault.read(_kPin) ?? '',
        decoy: await vault.read(_kDecoy),
        decoyName: await vault.read(_kDecoyName) ?? 'Neha',
      ),
    );
  }

  /// The sealed channel to the partner, once paired.
  Future<Channel?> channel() async {
    final p = store.partner;
    if (p == null) return null;
    return _channel ??= await identity.channelTo(p.pubkey);
  }

  /// Takes the server's word for who the partner is.
  Future<Pairing> adopt(Me me) async {
    final p = me.partner!;
    store
      ..partner = p
      ..since = me.since ?? DateTime.now()
      ..securityCode = await securityCode(identity.publicKey, p.pubkey);
    // The day you got together, if set here (before the invite): your
    // person gets it once the chat connects.
    if (store.together != null) store.togetherUnsent = true;
    if (me.member.name.isNotEmpty) store.myName = me.member.name;
    _channel = null;
    await store.flush();
    return pairing();
  }

  Pairing pairing() {
    final p = store.partner;
    return Pairing(
      me: Person(
        id: 'me',
        name: store.myName.isEmpty ? 'You' : store.myName,
        photo: store.myPhoto,
      ),
      partner: Person(
        id: p?.id ?? 'partner',
        name: p?.name ?? '',
        photo: store.partnerPhoto,
      ),
      since: store.since ?? DateTime.now(),
      securityCode: store.securityCode,
      presence: Presence.away,
    );
  }

  /// The overrides that put this backend under every screen.
  List<Override> overrides() {
    final pair = NeonPairRepository(this);
    return [
      onNeonProvider.overrideWithValue(true),
      pairRepositoryProvider.overrideWithValue(pair),
      chatRepositoryProvider.overrideWith((ref) {
        final repo = NeonChatRepository(this);
        ref.onDispose(repo.dispose);
        return repo;
      }),
      chatThemeProvider.overrideWith(() => _StoredTheme(store)),
      togetherProvider.overrideWith(() => _StoredTogether(store)),
      draftProvider.overrideWith(() => _StoredDraft(store)),
      doodleRepositoryProvider.overrideWithValue(_StoredDoodles(store)),
      stickerRepositoryProvider.overrideWithValue(_StoredStickers(store)),
      reactionRepositoryProvider.overrideWithValue(_StoredReactions(store)),
      mediaSourceProvider.overrideWithValue(media),
      voiceProvider.overrideWithValue(voice),
      callLinkProvider.overrideWithValue(calls),
      askNotificationsProvider.overrideWithValue(() => askNotifications()),
      settingsProvider.overrideWith(() => _StoredSettings(store, this)),
      sessionProvider.overrideWith(
        () => _StoredSession(
          vault,
          Session(
            paired: store.paired,
            // With a PIN saved, August opens locked (C13).
            locked: _lock.pin.isNotEmpty,
            pin: _lock.pin,
            decoyPin: _lock.decoy,
            decoyName: _lock.decoyName,
            name: store.myName,
          ),
        ),
      ),
    ];
  }
}

/// The shared theme, kept with the conversation.
class _StoredTheme extends ChatThemeNotifier {
  _StoredTheme(this._store);
  final LocalStore _store;

  @override
  ChatTheme build() => _store.theme;

  @override
  void set(ChatTheme theme) {
    super.set(theme);
    _store
      ..theme = theme
      ..changed();
  }
}

/// The composer's unsent text, kept with the conversation.
class _StoredDraft extends DraftNotifier {
  _StoredDraft(this._store);
  final LocalStore _store;

  @override
  String build() => _store.draft;

  @override
  void keep(String text) {
    _store
      ..draft = text
      ..changed();
  }
}

/// The day you got together, kept with the conversation.
class _StoredTogether extends TogetherNotifier {
  _StoredTogether(this._store);
  final LocalStore _store;

  @override
  DateTime? build() => _store.together;

  @override
  void keep(DateTime? day, {required bool sent}) {
    _store
      ..together = day
      ..togetherUnsent = !sent
      ..changed();
  }
}

/// The doodle boards, kept with the conversation (they start empty).
class _StoredDoodles implements DoodleRepository {
  _StoredDoodles(this._store);
  final LocalStore _store;

  @override
  List<Doodle> load() => _store.doodles;

  @override
  void save(List<Doodle> doodles) {
    _store
      ..doodles = doodles
      ..changed();
  }

  @override
  String? loadPinned() => _store.widgetDoodle;

  @override
  void savePinned(String? id) {
    _store
      ..widgetDoodle = id
      ..changed();
  }
}

/// The sticker library: yours, and the ones you saved from your person.
class _StoredReactions implements ReactionRepository {
  _StoredReactions(this._store);
  final LocalStore _store;

  @override
  List<String> load() => _store.recentReactions;

  @override
  void save(List<String> recent) {
    _store
      ..recentReactions = recent
      ..changed();
  }
}

class _StoredStickers implements StickerRepository {
  _StoredStickers(this._store);
  final LocalStore _store;

  @override
  List<StickerPack> load() =>
      _store.stickers ??
      const [
        StickerPack(
          id: 'ours',
          name: 'Ours',
          note: 'Made by you two',
          stickers: [],
        ),
        StickerPack(
          id: 'saved',
          name: 'Saved',
          note: 'From your person',
          stickers: [],
        ),
      ];

  @override
  void save(List<StickerPack> packs) {
    _store
      ..stickers = packs
      ..changed();
  }

  @override
  List<Sticker> loadRecent() => _store.recentStickers;

  @override
  void saveRecent(List<Sticker> recent) {
    _store
      ..recentStickers = recent
      ..changed();
  }
}

/// Local settings, kept with the conversation.
class _StoredSettings extends SettingsNotifier {
  _StoredSettings(this._store, this._backend);
  final LocalStore _store;
  final NeonBackend _backend;

  @override
  AppSettings build() => _store.settings;

  @override
  void update(AppSettings Function(AppSettings) f) {
    final before = state.shareLastSeen;
    super.update(f);
    _store
      ..settings = state
      ..changed();
    if (state.shareLastSeen != before) _onShare?.call();
  }

  /// The chat's: tells the server at once.
  void Function()? get _onShare => _backend.settingsChanged;
}

/// The session, with the app lock kept in the Keystore.
class _StoredSession extends SessionNotifier {
  _StoredSession(this._vault, this._start);
  final Vault _vault;
  final Session _start;

  @override
  Session build() => _start;

  void _save() {
    unawaited(_vault.write(NeonBackend._kPin, state.pin));
    unawaited(_vault.write(NeonBackend._kDecoy, state.decoyPin));
    unawaited(_vault.write(NeonBackend._kDecoyName, state.decoyName));
  }

  @override
  void setPin(String pin) {
    super.setPin(pin);
    _save();
  }

  @override
  void setDecoy(String pin, String name) {
    super.setDecoy(pin, name);
    _save();
  }

  @override
  void removeLock() {
    super.removeLock();
    _save();
  }
}

class NeonPairRepository implements PairRepository {
  NeonPairRepository(this.b);
  final NeonBackend b;

  @override
  Pairing load() => b.pairing();

  @override
  Future<void> setName(String name) async {
    b.store
      ..myName = name
      ..changed();
    await b.api.setMe(name: name, pubkey: b.identity.publicKey);
    await b.shareProfile();
  }

  Future<void> _register() =>
      b.api.setMe(name: b.store.myName, pubkey: b.identity.publicKey);

  @override
  Future<void> setPhoto(String? path) async {
    b.store
      ..myPhoto = path
      ..changed();
    await b.shareProfile();
  }

  @override
  Future<String> invite() async {
    await _register();
    return (await b.api.invite()).code;
  }

  @override
  Stream<Pairing> waitForPartner({required Duration mockAfter}) async* {
    final until = DateTime.now().add(const Duration(minutes: 10));
    while (DateTime.now().isBefore(until)) {
      try {
        final me = await b.api.me();
        if (me.paired) {
          final pairing = await b.adopt(me);
          unawaited(b.shareProfile());
          yield pairing;
          return;
        }
      } on NetError catch (e) {
        if (!e.offline) rethrow;
      }
      await Future<void>.delayed(const Duration(seconds: 2));
    }
    throw const NetError(408, 'nobody joined');
  }

  @override
  Future<Pairing?> join(String code) async {
    await _register();
    try {
      final pairing = await b.adopt(await b.api.join(code));
      unawaited(b.shareProfile());
      return pairing;
    } on NetError catch (e) {
      if (e.status == 404 || e.status == 400) return null;
      rethrow;
    }
  }

  @override
  Future<List<String>?> peek(String code) async {
    try {
      final them = await b.api.peek(code.toUpperCase());
      return await securityCode(b.identity.publicKey, them.pubkey);
    } on NetError catch (e) {
      if (e.status == 404 || e.status == 400) return null;
      rethrow;
    }
  }

  @override
  Future<void> unpair() async {
    await b.stopChecking?.call();
    await b.api.unpair();
    await b.store.clear();
  }
}

/// The conversation over Neon: sealed mail out through the API, in live
/// over Realtime, with a slow poll as a safety net (Realtime doesn't
/// promise every change).
class NeonChatRepository implements ChatRepository {
  NeonChatRepository(this.b) {
    b.wake = () => unawaited(_catchUp());
    b.settingsChanged = _sayWhere;
    _life = AppLifecycleListener(
      onStateChange: (s) {
        switch (s) {
          case AppLifecycleState.resumed:
            // Back on screen: what came in meanwhile has been seen now.
            unawaited(_markSeen());
            _sayWhere();
          // Gone from the screen (to the background, screen off, closed):
          // said the moment it happens. A notification shade or a system
          // dialog over August (inactive) still counts as here.
          case AppLifecycleState.hidden ||
              AppLifecycleState.paused ||
              AppLifecycleState.detached:
            _sayWhere();
            // Written now, not in a moment: August may be killed in the
            // background (the composer's draft, typed just before).
            unawaited(b.store.flush());
          case AppLifecycleState.inactive:
            break;
        }
      },
    );
    unawaited(_run());
  }

  late final AppLifecycleListener _life;

  /// The live socket, while it's up.
  Live? _socket;

  /// While August is on screen: "still here" every 5 s (their phone holds
  /// "online" 12 s past the last one).
  Timer? _beat;

  /// The partner's presence, from the server.
  late final _theirs = TheirPresence(_emit);

  bool get _onScreen =>
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  /// Tells the server whether August is on this phone's screen, and
  /// whether it shares that; on screen, beats every 5 s.
  void _sayWhere() {
    final share = b.store.settings.shareLastSeen;
    final here = _onScreen;
    _socket?.send({'type': here ? 'here' : 'gone', 'share': share});
    _beat?.cancel();
    _beat = here
        ? Timer.periodic(
            const Duration(seconds: 5),
            (_) => _socket?.send({'type': 'beat', 'share': share}),
          )
        : null;
  }

  final NeonBackend b;
  final _events = StreamController<ChatEvent>.broadcast();
  final _seen = <String>{};
  var _closed = false;
  var _online = true;
  StreamSubscription<LiveEvent>? _live;
  Timer? _poll;
  DateTime _typingSent = DateTime.fromMillisecondsSinceEpoch(0);
  String? _pushToken;

  static final _rnd = Random.secure();

  static String uuid() {
    final b = List<int>.generate(16, (_) => _rnd.nextInt(256));
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-'
        '${h.substring(16, 20)}-${h.substring(20)}';
  }

  @override
  List<Message> history() => _withDownloads(b.store.messages);

  @override
  Stream<ChatEvent> get events => _events.stream;

  void _emit(ChatEvent e) {
    if (!_events.isClosed) _events.add(e);
  }

  void _setOnline(bool v) {
    if (v == _online) return;
    _online = v;
    _emit(OnlineChanged(v));
  }

  /// Connects, catches up, then listens; backs off and retries on any drop.
  Future<void> _run() async {
    var wait = const Duration(seconds: 2);
    _poll = Timer.periodic(const Duration(seconds: 30), (_) => _catchUp());
    while (!_closed) {
      if (!b.store.paired) {
        await Future<void>.delayed(const Duration(seconds: 2));
        continue;
      }
      try {
        await _checkPairing();
        // Only when turned on (Settings › Notifications); one left
        // running from before it was a setting stops.
        unawaited(
          b.store.settings.backgroundCheck
              ? b.startChecking?.call()
              : b.stopChecking?.call(),
        );
        await _registerPush();
        await _catchUp();
        // Set before pairing (or offline since): to your person now.
        unawaited(_shareTogether());
        final done = Completer<void>();
        final live = await b.api.live();
        _socket = live;
        _setOnline(true);
        wait = const Duration(seconds: 2);
        _live = live.events.listen(
          (e) => switch (e) {
            LiveMail(:final mail) => unawaited(_handle([mail])),
            final LivePresence p => _theirs.update(p),
          },
          onDone: done.complete,
          onError: (Object _) => done.complete(),
          cancelOnError: true,
        );
        // Connected: where this phone is, straight away.
        _sayWhere();
        await done.future;
        _socket = null;
      } on Object {
        _setOnline(false);
      }
      if (_closed) break;
      await Future<void>.delayed(wait);
      wait = Duration(seconds: min(wait.inSeconds * 2, 30));
    }
  }

  /// Tells the server where to send wake-ups, when the token is new.
  Future<void> _registerPush() async {
    final token = await b.pushToken?.call();
    if (token == null || token == _pushToken) return;
    await b.api.setMe(fcm: token);
    _pushToken = token;
  }

  Future<void> _checkPairing() async {
    final me = await b.api.me();
    if (!me.paired && b.store.paired) {
      await b.stopChecking?.call();
      await b.store.clear();
      _emit(const Unpaired());
    }
  }

  Future<void> _catchUp() async {
    if (_closed || !b.store.paired) return;
    try {
      await _handle(await b.api.inbox());
      _setOnline(true);
      // On screen: what came in while away is seen now (even with no new
      // mail to handle).
      if (b.isOpen()) unawaited(_markSeen());
    } on NetError catch (e) {
      if (e.offline) _setOnline(false);
    }
  }

  /// Opens, applies and acks a batch of mail.
  Future<void> _handle(List<Mail> mail) async {
    final ch = await b.channel();
    if (ch == null || mail.isEmpty) return;
    final ack = <String>[];
    final delivered = <String>[];
    for (final m in mail) {
      ack.add(m.id);
      if (!_seen.add(m.id)) continue;
      final Envelope? env;
      try {
        env = Envelope.fromJson(await ch.openJson(m.body));
      } on Object {
        continue; // Not sealed by the partner: drop it.
      }
      switch (env) {
        case MessageEnvelope(message: final sent):
          // Had already, but for a call's row: the caller's, as it
          // ended, writes over ours from when it started.
          if (b.store.messages.any(
            (x) =>
                x.id == sent.id &&
                !(x.body is CallBody && sent.body is CallBody),
          )) {
            break;
          }
          final message = _arrived(sent);
          delivered.add(message.id);
          if (!b.isOpen()) {
            unawaited(
              b.notifyAway?.call({'kind': m.kind, 'body': m.body, 'id': m.id}),
            );
          }
          _emit(Incoming(message));
          _fetchMedia(message);
          if (message.body case MomentBody(:final moment)
              when DateTime.now().difference(message.at).inMinutes < 2) {
            _emit(MomentArrived(moment));
          }
        case ReceiptEnvelope(:final ids, :final state):
          for (final id in ids) {
            _emit(DeliveryUpdate(id, state));
          }
        case TypingEnvelope(:final on):
          if (DateTime.now().difference(m.at).inSeconds < 10) {
            _emit(TypingChanged(on));
          }
        case ReactEnvelope(:final id, :final emoji):
          _emit(ReactionChanged(id, emoji));
        case DoodleEnvelope(:final op):
          _emit(DoodleChanged(op));
        case ProfileEnvelope(:final name, :final blob, :final blobKey):
          // Taken (acked) only once its picture is here, else tried again.
          String? photo;
          if (blob != null && blobKey != null) {
            try {
              photo = await _download(blob, blobKey, 'partner-${uuid()}');
            } on NetError catch (e) {
              // Gone from storage: taken already, or too old. Let it go.
              if (e.status != 404) {
                _retry(m.id, ack);
                continue;
              }
            } on Object {
              _retry(m.id, ack);
              continue;
            }
          }
          b.store
            ..partnerPhoto = photo
            ..changed();
          if (name.isNotEmpty) b.store.partner = _renamed(name);
          _emit(PartnerChanged(name: name, photo: photo));
        case CallEnvelope():
          // An offer older than a minute rang out long ago.
          if (env.op == 'offer' &&
              DateTime.now().difference(m.at).inSeconds < 60) {
            b.callSignals.add(env);
            _emit(CallArrived(video: env.video));
          } else if (env.op != 'offer') {
            b.callSignals.add(env);
          }
        case ThemeEnvelope(:final theme, :final blob, :final blobKey):
          // Taken (acked) only once its photo is here, else tried again.
          if (!await _themeArrived(theme, blob, blobKey)) _retry(m.id, ack);
        case TogetherEnvelope(:final day):
          b.store
            ..together = day
            ..togetherUnsent = false
            ..changed();
          _emit(TogetherChanged(day));
        case null:
          break;
      }
    }
    if (delivered.isNotEmpty) {
      final open = b.isOpen();
      unawaited(
        _post(
          MailKind.receipt,
          ReceiptEnvelope(delivered, open ? Delivery.seen : Delivery.delivered),
        ),
      );
      // Not on screen: they're seen when August next is (below).
      if (!open) {
        b.store
          ..unseen = {...b.store.unseen, ...delivered}.toList()
          ..changed();
      }
    }
    // On screen with some still waiting (taken while away, or before this
    // run): seen now.
    if (b.isOpen()) unawaited(_markSeen());
    try {
      await b.api.ack(ack);
    } on NetError {
      // Acked next time; _seen keeps them from showing twice.
    }
  }

  Future<bool> _post(MailKind kind, Envelope env) => b.post(kind, env);

  /// Tells the partner their messages that were only "delivered" have been
  /// seen: August is on screen now. Kept for next time if it can't send.
  Future<void> _markSeen({bool anyway = false}) async {
    final ids = b.store.unseen;
    if (_closed || ids.isEmpty || !(anyway || b.isOpen())) return;
    b.store
      ..unseen = const []
      ..changed();
    if (!await _post(MailKind.receipt, ReceiptEnvelope(ids, Delivery.seen))) {
      b.store
        ..unseen = {...ids, ...b.store.unseen}.toList()
        ..changed();
    }
  }

  Member? _renamed(String name) {
    final p = b.store.partner;
    return p == null ? null : Member(id: p.id, name: name, pubkey: p.pubkey);
  }

  /// A message as this phone keeps it: system notes in the partner's
  /// words, and photos waiting to come down from storage.
  Message _arrived(Message m) {
    final name = b.store.partner?.name ?? 'Your person';
    Media waiting(Media x) => x.blob == null
        ? x
        : x.copyWith(transfer: Transfer.cloudDownloading, progress: 0);
    return m.copyWith(
      body: switch (m.body) {
        SystemBody(:final kind, :final text) when text.startsWith('You ') =>
          SystemBody(kind, '$name ${text.substring(4)}'),
        PhotoBody(:final photos, :final caption) => PhotoBody([
          for (final p in photos) waiting(p),
        ], caption: caption),
        VideoBody(:final video) => VideoBody(waiting(video)),
        RoundVideoBody(:final video) => RoundVideoBody(waiting(video)),
        // Their call that nobody picked up was a missed call here.
        CallBody(:final video, outcome: CallOutcome.noAnswer) => CallBody(
          video: video,
          outcome: CallOutcome.missed,
        ),
        final b => b,
      },
    );
  }

  /// Brings each sealed photo down, opens it, keeps it, then deletes the
  /// server's copy.
  void _fetchMedia(Message m) {
    final media = switch (m.body) {
      PhotoBody(:final photos) => photos,
      VideoBody(:final video) => [video],
      RoundVideoBody(:final video) => [video],
      _ => const <Media>[],
    };
    if (m.body case StickerBody(
      sticker: Sticker(:final blob?, :final blobKey?, :final id),
    )) {
      unawaited(() async {
        try {
          final path = await _download(blob, blobKey, 'sticker-$id');
          _emit(MediaReady(m.id, 'sticker', path));
        } on Object {
          // Left in storage: the next start tries again.
        }
      }());
    }
    if (m.body case VoiceBody(:final blob?, :final blobKey?)) {
      unawaited(() async {
        try {
          final path = await _download(blob, blobKey, '${m.id}.m4a');
          _emit(MediaReady(m.id, 'voice', path));
        } on Object {
          // Left in storage: the next start tries again.
        }
      }());
    }
    for (final x in media) {
      _fetchOne(m.id, x);
    }
  }

  /// Downloads under way, by message and media id: completing one stops
  /// that download.
  final _stops = <String, Completer<void>>{};

  /// Where a photo or video is kept while it comes down, so a cancelled
  /// or broken download carries on from there. Cleared with the cache.
  File _partial(String blob) => File(
    '${b.dir.path}/partial/${blob.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_')}',
  );

  /// Beside a partial file: it was cancelled, so it waits for a tap rather
  /// than carrying on by itself at the next start.
  File _pausedMark(String blob) => File('${_partial(blob).path}.paused');

  /// How much of [x] has come down so far, 0–1 (of its sealed size, about
  /// its own).
  double _partly(Media x) {
    final f = _partial(x.blob!);
    if (x.bytes <= 0 || !f.existsSync()) return 0;
    return (f.lengthSync() / x.bytes).clamp(0.0, 0.99);
  }

  /// Brings photo or video [x] of message [messageId] down, from where it
  /// got to before, telling the chat how far it is; stopped or failed, the
  /// chat shows it paused with what came kept.
  void _fetchOne(String messageId, Media x) {
    final blob = x.blob;
    final key = x.blobKey;
    if (blob == null || key == null) return;
    final id = '$messageId/${x.id}';
    if (_stops.containsKey(id)) return;
    final stop = Completer<void>();
    _stops[id] = stop;
    unawaited(() async {
      final part = _partial(blob);
      try {
        final mark = _pausedMark(blob);
        if (mark.existsSync()) mark.deleteSync();
        await b.api.downloadTo(
          blob,
          part,
          stop: stop.future,
          onProgress: _reporter(
            (p) => _emit(DownloadProgress(messageId, x.id, p)),
          ),
        );
        final plain = await Channel.openBlob(await part.readAsBytes(), key);
        await b.mediaDir.create(recursive: true);
        final file = File('${b.mediaDir.path}/${x.id}');
        await file.writeAsBytes(plain, flush: true);
        await part.delete();
        _emit(MediaReady(messageId, x.id, file.path));
        try {
          await b.api.deleteBlob(blob);
        } on NetError {
          // The month-old sweep gets it.
        }
      } on DownloadStopped {
        // Cancelled: kept, and left for a tap.
        try {
          _pausedMark(blob).createSync(recursive: true);
        } on Object {
          // Then it carries on by itself next start: no harm.
        }
        _emit(DownloadPaused(messageId, x.id, _partly(x)));
      } on Object {
        // Offline, or storage said no: paused, for a tap to try again.
        _emit(DownloadPaused(messageId, x.id, _partly(x)));
      } finally {
        _stops.remove(id);
      }
    }());
  }

  @override
  void download(String messageId, String mediaId) {
    final x = _mediaOf(messageId, mediaId);
    if (x != null) _fetchOne(messageId, x);
  }

  @override
  void cancelDownload(String messageId, String mediaId) {
    final stop = _stops['$messageId/$mediaId'];
    if (stop != null && !stop.isCompleted) stop.complete();
  }

  Media? _mediaOf(String messageId, String mediaId) {
    for (final m in b.store.messages) {
      if (m.id != messageId) continue;
      final all = switch (m.body) {
        PhotoBody(:final photos) => photos,
        VideoBody(:final video) => [video],
        RoundVideoBody(:final video) => [video],
        _ => const <Media>[],
      };
      for (final x in all) {
        if (x.id == mediaId) return x;
      }
    }
    return null;
  }

  /// The conversation as kept, with their photos and videos that never
  /// finished coming down: ones that were cancelled wait, paused, for a
  /// tap; the rest (August closed mid-way) carry on by themselves.
  List<Message> _withDownloads(List<Message> all) {
    final resume = <(String, Media)>[];
    Media state(String messageId, Media x) {
      if (x.path != null || x.blob == null || x.blobKey == null) return x;
      if (_pausedMark(x.blob!).existsSync()) {
        return x.copyWith(transfer: Transfer.cloud, progress: _partly(x));
      }
      resume.add((messageId, x));
      return x.copyWith(
        transfer: Transfer.cloudDownloading,
        progress: _partly(x),
      );
    }

    final out = [
      for (final m in all)
        if (m.fromMe)
          m
        else
          switch (m.body) {
            PhotoBody(:final photos, :final caption) => m.copyWith(
              body: PhotoBody([
                for (final p in photos) state(m.id, p),
              ], caption: caption),
            ),
            VideoBody(:final video) => m.copyWith(
              body: VideoBody(state(m.id, video)),
            ),
            RoundVideoBody(:final video) => m.copyWith(
              body: RoundVideoBody(state(m.id, video)),
            ),
            _ => m,
          },
    ];
    // After the chat has them, so its progress lands on them.
    if (resume.isNotEmpty) {
      scheduleMicrotask(() {
        for (final (id, x) in resume) {
          _fetchOne(id, x);
        }
      });
    }
    return out;
  }

  /// Progress as the chat hears it: at most every 1 % and every 100 ms,
  /// enough to look smooth without rebuilding the chat for every chunk.
  /// Holds at 99 % until the file is opened and kept.
  static void Function(int got, int total) _reporter(
    void Function(double p) emit,
  ) {
    var shown = -1.0;
    var at = DateTime(0);
    return (got, total) {
      if (total <= 0) return;
      final p = (got / total).clamp(0.0, 0.99);
      final now = DateTime.now();
      if (p - shown < 0.01 || now.difference(at).inMilliseconds < 100) {
        return;
      }
      shown = p;
      at = now;
      emit(p);
    };
  }

  Future<String> _download(String blob, String key, String name) async {
    final plain = await Channel.openBlob(await b.api.download(blob), key);
    await b.mediaDir.create(recursive: true);
    final file = File('${b.mediaDir.path}/$name');
    await file.writeAsBytes(plain, flush: true);
    try {
      await b.api.deleteBlob(blob);
    } on NetError {
      // The month-old sweep gets it.
    }
    return file.path;
  }

  /// Seals and uploads [m]'s file if it isn't in storage yet, telling the
  /// chat how far it has got (message [messageId]).
  Future<Media> _upload(String messageId, Media m) async {
    final path = m.path;
    if (m.blob != null || path == null) return m;
    // At most every 1 % and every 100 ms: enough to look smooth without
    // rebuilding the chat for every chunk.
    var shown = -1.0;
    var at = DateTime(0);
    void report(double p) {
      final now = DateTime.now();
      if (p < 1 &&
          (p - shown < 0.01 || now.difference(at).inMilliseconds < 100)) {
        return;
      }
      shown = p;
      at = now;
      _emit(UploadProgress(messageId, m.id, p));
    }

    report(0);
    try {
      final sealed = await Channel.sealBlob(await File(path).readAsBytes());
      final key = await b.api.upload(
        sealed.bytes,
        // The last bit is the server saying yes, so hold 99 % till then.
        onProgress: (sent, total) =>
            report(total == 0 ? 0 : (sent / total).clamp(0.0, 0.99)),
      );
      return m.copyWith(blob: key, blobKey: sealed.key);
    } finally {
      // Done or not: no ring left spinning (a failed send shows Retry).
      _emit(UploadProgress(messageId, m.id, 1));
    }
  }

  Future<Message> _withUploads(Message m) async => switch (m.body) {
    PhotoBody(:final photos, :final caption) => m.copyWith(
      body: PhotoBody([
        for (final p in photos) await _upload(m.id, p),
      ], caption: caption),
    ),
    VideoBody(:final video) => m.copyWith(
      body: VideoBody(await _upload(m.id, video)),
    ),
    RoundVideoBody(:final video) => m.copyWith(
      body: RoundVideoBody(await _upload(m.id, video)),
    ),
    StickerBody(:final sticker)
        when sticker.path != null && sticker.blob == null =>
      await () async {
        final sealed = await Channel.sealBlob(
          await File(sticker.path!).readAsBytes(),
        );
        final key = await b.api.upload(sealed.bytes);
        return m.copyWith(
          body: StickerBody(sticker.withFile(blob: key, blobKey: sealed.key)),
        );
      }(),
    VoiceBody(:final path, :final blob) when path != null && blob == null =>
      await () async {
        final sealed = await Channel.sealBlob(await File(path).readAsBytes());
        final key = await b.api.upload(sealed.bytes);
        return m.copyWith(
          body: (m.body as VoiceBody).copyWith(blob: key, blobKey: sealed.key),
        );
      }(),
    _ => m,
  };

  /// False when its photo couldn't come down (try again later).
  Future<bool> _themeArrived(ChatTheme t, String? blob, String? key) async {
    var theme = t;
    if (blob != null && key != null) {
      try {
        final path = await _download(blob, key, 'wall-${uuid()}');
        theme = t.copyWith(wallpaper: WallpaperRef.photo(path));
      } on NetError catch (e) {
        // Gone from storage (taken already, or too old): let it go.
        return e.status == 404;
      } on Object {
        return false;
      }
    } else if (t.wallpaper.photo != null) {
      return true; // a photo with nothing to fetch: nothing to apply
    }
    _emit(ThemeChanged(theme));
    return true;
  }

  /// Leaves mail [id] on the server to be handled again next time.
  void _retry(String id, List<String> ack) {
    ack.remove(id);
    _seen.remove(id);
  }

  @override
  void send(Message message) {
    final kind = switch (message.body) {
      MomentBody() => MailKind.moment,
      CallBody() => MailKind.call,
      _ => MailKind.msg,
    };
    unawaited(() async {
      var ok = false;
      try {
        ok = await _post(kind, MessageEnvelope(await _withUploads(message)));
      } on Object {
        ok = false;
      }
      _emit(DeliveryUpdate(message.id, ok ? Delivery.sent : Delivery.failed));
    }());
  }

  @override
  void shareDoodle(DoodleOp op) =>
      unawaited(_post(MailKind.doodle, DoodleEnvelope(op)));

  @override
  void shareTogether() => unawaited(_shareTogether());

  /// Sends the day you got together, if your person doesn't have it yet;
  /// left for the next connect if it can't go (not paired yet, offline).
  Future<void> _shareTogether() async {
    if (!b.store.togetherUnsent || !b.store.paired) return;
    try {
      // The coarse kind the server sees: shared settings, as the theme.
      if (await _post(MailKind.theme, TogetherEnvelope(b.store.together))) {
        b.store
          ..togetherUnsent = false
          ..changed();
      }
    } on Object {
      // Next time.
    }
  }

  @override
  void wakeWidget() => unawaited(b.api.wake().catchError((Object _) {}));

  @override
  void hasWidget(bool yes) =>
      unawaited(b.api.setMe(widget: yes).then((_) {}).catchError((_) {}));

  @override
  void shareTheme(ChatTheme theme) => unawaited(() async {
    final photo = theme.wallpaper.photo;
    if (photo == null) {
      await _post(MailKind.theme, ThemeEnvelope(theme));
      return;
    }
    if (photo.startsWith('mock:')) return; // Stand-in art isn't shareable.
    try {
      final sealed = await Channel.sealBlob(await File(photo).readAsBytes());
      final key = await b.api.upload(sealed.bytes);
      await _post(
        MailKind.theme,
        ThemeEnvelope(theme, blob: key, blobKey: sealed.key),
      );
    } on Object {
      // Offline: the theme stays here until it's applied again.
    }
  }());

  @override
  void react(String id, String? emoji) =>
      unawaited(_post(MailKind.receipt, ReactEnvelope(id, emoji)));

  @override
  void typing(bool on) {
    // At most one "typing" every 4 s; "stopped" always goes.
    final now = DateTime.now();
    if (on && now.difference(_typingSent).inSeconds < 4) return;
    _typingSent = on ? now : DateTime.fromMillisecondsSinceEpoch(0);
    unawaited(_post(MailKind.typing, TypingEnvelope(on)));
  }

  @override
  void store(List<Message> messages) {
    b.store
      ..messages = messages
      ..changed();
  }

  @override
  void markSeen() => unawaited(_markSeen(anyway: true));

  @override
  void dispose() {
    _closed = true;
    _life.dispose();
    _beat?.cancel();
    _theirs.dispose();
    // Leaving for good (unpaired, signed out): gone.
    _socket?.send({'type': 'gone', 'share': b.store.settings.shareLastSeen});
    unawaited(_socket?.close());
    b.wake = null;
    b.settingsChanged = null;
    _poll?.cancel();
    unawaited(_live?.cancel());
    unawaited(_events.close());
    unawaited(b.store.flush());
  }
}
