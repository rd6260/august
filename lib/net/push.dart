import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart'
    hide Message, Person;
import 'package:flutter_local_notifications/flutter_local_notifications.dart'
    as notify
    show Message, Person;

import 'package:path_provider/path_provider.dart';

import '../core/theme/v_colors.dart';
import '../data/models.dart';
import '../features/moments/moment_copy.dart' show MomentCopy;
import 'api.dart' show MailKind;
import 'config.dart';
import 'crypto.dart';
import 'local_store.dart';
import 'neon_backend.dart';
import 'reminders.dart';
import 'vault.dart';
import 'widget_refresh.dart';
import '../platform/data_home.dart';
import '../platform/on_screen.dart';
import 'wire.dart';

/// What a notification says: who, what, whether it's a moment (the loud
/// channel), its colour ([tint], ARGB; a moment's own), and whether it's a
/// call's row (never hidden as content; "Hide calls" leaves it out).
typedef Notice = ({
  String title,
  String body,
  bool moment,
  int? tint,
  bool call,
});

/// Firebase Cloud Messaging: the API sends a data-only wake-up when mail
/// lands, and this turns it into a notification. The sealed envelope rides
/// along, so the notification can say what kind of thing arrived; the mail
/// stays on the server until August opens and takes it.
abstract final class Push {
  static final _local = FlutterLocalNotificationsPlugin();

  static const messages = AndroidNotificationChannel(
    'messages',
    'Messages',
    description: 'New messages from your person',
    importance: Importance.high,
  );

  static const moments = AndroidNotificationChannel(
    'moments',
    'Pokes and hugs',
    description: 'Pokes, hugs, kisses and miss-yous, as they come',
    importance: Importance.max,
  );

  /// Calls ringing in: loud, a ringtone, over the lock screen.
  static const calls = AndroidNotificationChannel(
    'calls',
    'Calls',
    description: 'When your person calls',
    importance: Importance.max,
    audioAttributesUsage: AudioAttributesUsage.notificationRingtone,
  );

  /// The ringing notification's id (one call rings at a time).
  static const ringId = 3;

  /// Accept or Decline on the ringing notification, in this app: which,
  /// and for which call. The call screen takes it.
  static final callChoices = StreamController<String>.broadcast();
  static String? _choice;

  /// Call [id] accepted on NativePush.kt's notification as it opened
  /// August: the call screen opens straight on it, answering (the shell
  /// takes it on its first frame).
  static ({String id, bool video})? _accepted;

  static void accepted(String id, {required bool video}) =>
      _accepted = (id: id, video: video);

  static ({String id, bool video})? takeAccepted() {
    final a = _accepted;
    _accepted = null;
    return a;
  }

  /// Call [id]'s ringing notification opened August (full screen over the
  /// lock screen, or tapped): the call screen opens on it at once,
  /// ringing, before its offer is in (the shell takes it, as it starts or
  /// from [ringingIn]).
  static ({String id, bool video})? _rang;
  static final ringingIn = StreamController<void>.broadcast();

  static void rang(String id, {required bool video}) {
    _rang = (id: id, video: video);
    ringingIn.add(null);
  }

  static ({String id, bool video})? takeRang() {
    final r = _rang;
    _rang = null;
    return r;
  }

  /// The choice made on the notification before the call screen was up
  /// (August opened by Accept), taken once.
  static String? takeCallChoice() {
    final c = _choice;
    _choice = null;
    return c;
  }

  static void _chose(NotificationResponse r) => choose(r.actionId);

  /// Accept or Decline, from the ringing notification: this app's
  /// (flutter_local_notifications) or NativePush.kt's (through
  /// CallPlatform).
  static void choose(String? id) {
    if (id != 'accept' && id != 'decline') return;
    _choice = id;
    callChoices.add(id!);
  }

  /// August opened from the notification's Accept: remember it.
  static Future<void> launchedFrom() async {
    try {
      final d = await _local.getNotificationAppLaunchDetails();
      final r = d?.notificationResponse;
      if (d?.didNotificationLaunchApp == true && r != null) _chose(r);
    } on Object {
      // Nothing launched it.
    }
  }

  /// The call ringing in [envelope]'s offer: a call notification with
  /// Decline and Accept, ringing until answered, declined, ended, or 45 s.
  static Future<void> ring({
    required String name,
    required bool video,
    required String callId,
  }) async {
    if (await OnScreen.now()) return;
    // Rung already, by NativePush.kt as the push landed (or by a push and
    // the live socket both).
    if (await _remember(key: 'call:$callId', text: '', call: true) == null) {
      return;
    }
    // August running: NativePush.kt rings, as for a push, with its own
    // ringing screen over the lock screen (RingActivity.kt).
    try {
      final rung = await _native.invokeMethod<bool>('ring', {
        'id': callId,
        'video': video,
      });
      if (rung == true) return;
    } on Object {
      // A background isolate, or not Android: rung here.
    }
    await _local.show(
      id: ringId,
      title: name,
      body: video ? 'Video call' : 'Voice call',
      // As MainActivity.kt reads it: "call:<v|a>:<id>".
      payload: 'call:${video ? 'v' : 'a'}:$callId',
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          calls.id,
          calls.name,
          channelDescription: calls.description,
          icon: 'ic_notification',
          importance: Importance.max,
          priority: Priority.max,
          category: AndroidNotificationCategory.call,
          fullScreenIntent: true,
          ongoing: true,
          autoCancel: false,
          timeoutAfter: 45000,
          audioAttributesUsage: AudioAttributesUsage.notificationRingtone,
          // Rings on until answered (FLAG_INSISTENT).
          additionalFlags: Int32List.fromList([4]),
          color: VColors.notifyAccent,
          actions: [
            const AndroidNotificationAction(
              'decline',
              'Decline',
              cancelNotification: true,
            ),
            const AndroidNotificationAction(
              'accept',
              'Accept',
              showsUserInterface: true,
              cancelNotification: true,
            ),
          ],
        ),
      ),
    );
  }

  /// The call stopped ringing (answered elsewhere, ended, declined).
  static Future<void> stopRinging() async {
    try {
      await _local.cancel(id: ringId);
    } on Object {
      // Not showing.
    }
    // And NativePush.kt's, with its ringing screen.
    try {
      await _native.invokeMethod<void>('stopRinging');
    } on Object {
      // Not there.
    }
  }

  /// MainActivity.kt's side of the push (NativePush.kt), August running.
  static const _native = MethodChannel('august/push');

  /// Sets up Firebase and the notification channels. [onWake] runs when a
  /// push arrives while August is open.
  static Future<void> init({required VoidCallback onWake}) async {
    // Local notifications first: they work even where Firebase can't
    // (the Linux desktop build).
    await ready();
    await Firebase.initializeApp();
    FirebaseMessaging.onBackgroundMessage(_background);
    FirebaseMessaging.onMessage.listen((_) => onWake());
  }

  /// Asks for the notification permission (Android 13+).
  static Future<bool> ask() async {
    try {
      final s = await FirebaseMessaging.instance.requestPermission();
      return s.authorizationStatus == AuthorizationStatus.authorized;
    } on Object {
      // No Firebase (the Linux desktop build): local notifications need
      // no permission there.
      return true;
    }
  }

  /// Whether Android lets August show notifications. Runtime permissions
  /// go with an uninstall, so a reinstall (the dev flavor's, which skips
  /// onboarding) starts without it.
  static Future<bool> allowed() async {
    try {
      final s = await FirebaseMessaging.instance.getNotificationSettings();
      return s.authorizationStatus == AuthorizationStatus.authorized;
    } on Object {
      return true; // No Firebase: nothing to allow.
    }
  }

  static const _window = MethodChannel('august/window');

  /// Opens August's notification settings (when Android won't ask again).
  static Future<void> openSettings() async {
    try {
      await _window.invokeMethod<void>('notificationSettings');
    } on Object {
      // Not on Android.
    }
  }

  static Future<String?> token() async {
    try {
      // The registration token still works with HTTP v1 `message.token`;
      // FID direct-send (register/onRegistered) is the newer path.
      // ignore: deprecated_member_use
      return await FirebaseMessaging.instance.getToken();
    } on Object {
      return null; // No Play services, or offline: the poll still works.
    }
  }

  static Stream<String> get tokenChanges =>
      // ignore: deprecated_member_use
      FirebaseMessaging.instance.onTokenRefresh;

  /// Sets up local notifications and their channels (any isolate).
  static Future<void> ready() async {
    await _local.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_notification'),
        linux: LinuxInitializationSettings(defaultActionName: 'Open August'),
      ),
      onDidReceiveNotificationResponse: _chose,
      onDidReceiveBackgroundNotificationResponse: _declineInBackground,
    );
    final android = _local
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    await android?.createNotificationChannel(messages);
    await android?.createNotificationChannel(moments);
    await android?.createNotificationChannel(calls);
    await android?.createNotificationChannel(Reminders.channel);
    // The background check's old, louder channel (it's "checking" now).
    await android?.deleteNotificationChannel(channelId: 'background');
  }

  /// What the notification says for a push; null shows nothing.
  /// [arrived] is told of a message from them in it (its receipt is the
  /// caller's to send).
  static Future<Notice?> describe(
    Map<String, dynamic> data, {
    required Vault vault,
    required LocalStore store,
    void Function(Message message)? arrived,
  }) async {
    final settings = store.settings;
    final n = await _describe(
      data,
      vault: vault,
      store: store,
      arrived: arrived,
    );
    // Notifications off (Settings › Notifications): none at all.
    if (n == null || !settings.notifications) return null;
    // A call's row: with "Hide calls", none; it isn't hidden as content.
    if (n.call) return settings.hideCalls ? null : n;
    // Hidden: who, what and what kind, all left out.
    if (settings.hideContent) return hidden;
    return n;
  }

  /// What a notification says with "Hide content" on, whatever came but a
  /// call (a poke too: its louder channel would give it away).
  static const Notice hidden = (
    title: 'August',
    body: 'New message',
    moment: false,
    tint: null,
    call: false,
  );

  static Future<Notice?> _describe(
    Map<String, dynamic> data, {
    required Vault vault,
    required LocalStore store,
    void Function(Message message)? arrived,
  }) async {
    final partner = store.partner;
    if (partner == null) return null;
    final name = partner.name.isEmpty ? 'Your person' : partner.name;
    final kind = data['kind'] as String?;
    final sealed = data['body'] as String?;
    Envelope? env;
    if (sealed != null) {
      try {
        final ch = await (await Identity.load(vault)).channelTo(partner.pubkey);
        env = Envelope.fromJson(await ch.openJson(sealed));
      } on Object {
        env = null; // Not from the partner: say nothing about it.
        return null;
      }
    }
    // A call: ringing in, or no longer.
    if (env case CallEnvelope(:final op, :final id, :final video)) {
      if (op == 'ring' || op == 'offer') {
        final sent = DateTime.tryParse(data['at'] as String? ?? '');
        final fresh =
            sent == null || DateTime.now().difference(sent).inSeconds < 45;
        final s = store.settings;
        if (fresh && s.notifications && !s.hideCalls) {
          await ring(name: name, video: video, callId: id);
        }
      } else {
        await stopRinging();
      }
      return null;
    }
    // Receipts, typing, doodle changes, the theme and the like are mail
    // too, but nothing a person needs a notification for.
    if (env != null && env is! MessageEnvelope) return null;
    if (env case MessageEnvelope(:final message)) {
      arrived?.call(message);
      // A reminder from them: this phone rings for it too, when it's due,
      // even if August isn't opened before then.
      if (message.body case final ReminderBody r when !r.due) {
        await Reminders.schedule(message.id, r, from: name);
      }
      return switch (message.body) {
        MomentBody(:final moment) => (
          title: name,
          body: '${moment.emoji} ${moment.row(fromMe: false, partner: name)}',
          moment: true,
          tint: moment.color.toARGB32(),
          call: false,
        ),
        ReminderBody(:final title) => (
          title: name,
          body: '⏰ Set a reminder: $title',
          moment: false,
          tint: null,
          call: false,
        ),
        CallBody(:final video) => (
          title: name,
          body: video ? 'Video call' : 'Voice call',
          moment: true,
          tint: null,
          call: true,
        ),
        // What it is: the text, "📷 Photo", "🎤 Voice note (0:12)" and so
        // on. NativePush.kt says the same.
        final body => (
          title: name,
          body: said(body, name: name),
          moment: false,
          tint: null,
          call: false,
        ),
      };
    }
    // Too big to ride in the push: said from the kind alone. (A call's
    // offer always is; its small "ring" rang for it.)
    return switch (kind) {
      'moment' => (
        title: name,
        body: 'Sent you something 💗',
        moment: true,
        tint: VMoment.hug.color.toARGB32(),
        call: false,
      ),
      'msg' => (
        title: name,
        body: 'New message',
        moment: false,
        tint: null,
        call: false,
      ),
      _ => null,
    };
  }

  /// A message from [name] as its notification says it. Kept the same as
  /// NativePush.kt's `said`.
  static String said(Body body, {required String name}) {
    String time(Duration? d) {
      if (d == null || d == Duration.zero) return '';
      final s = d.inSeconds;
      return ' (${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')})';
    }

    return switch (body) {
      TextBody(:final text) => text,
      PhotoBody(:final photos, :final caption) =>
        caption != null && caption.trim().isNotEmpty
            ? '📷 ${caption.trim()}'
            : photos.length > 1
            ? '📷 ${photos.length} photos'
            : '📷 Photo',
      VideoBody(:final video) => '🎥 Video${time(video.duration)}',
      RoundVideoBody(:final video) => '📹 Round video${time(video.duration)}',
      VoiceBody(:final length) => '🎤 Voice note${time(length)}',
      MusicBody(:final song) => '🎵 ${song.title} · ${song.artist}',
      MemeBody(:final meme) => switch (meme.kind) {
        MemeKind.gif => 'GIF',
        MemeKind.sticker => 'Sticker',
        MemeKind.clip => '🎬 Clip',
        MemeKind.meme => '🖼 Meme',
      },
      StickerBody() => 'Sticker',
      // Their "You changed the wallpaper" is theirs: by name here.
      SystemBody(:final text) =>
        text.startsWith('You ') ? '$name ${text.substring(4)}' : text,
      _ => 'New message',
    };
  }

  /// Shows [n] in the conversation style: the partner's picture and name
  /// over their message. Messages that arrive while August is closed stack
  /// in one notification (the last few, each once, by its mail [key]);
  /// opening August clears them ([clear]). Moments go on their own loud
  /// channel, in their colour.
  static Future<void> show(
    Notice n, {
    required int id,
    String? key,
    LocalStore? store,
  }) async {
    // August is open: the message is on screen already.
    if (await OnScreen.now()) return;
    final dir = await DataHome.dir();
    // Hidden: no picture, and not their messages stacked.
    final hide = n == hidden;
    final avatar = hide
        ? null
        : await avatarFor(n.title, store?.partnerPhoto, dir);
    final them = notify.Person(
      key: 'partner',
      name: n.title,
      important: true,
      icon: avatar == null ? null : BitmapFilePathAndroidIcon(avatar),
    );
    final StyleInformation style;
    // Already shown: by NativePush.kt as the push landed, or by a push and
    // the background check both finding it.
    final pending = await _remember(key: key, text: n.body, moment: n.moment);
    if (pending == null) return;
    if (n.moment || hide) {
      style = BigTextStyleInformation(n.body);
    } else {
      style = MessagingStyleInformation(
        const notify.Person(key: 'me', name: 'You'),
        groupConversation: false,
        messages: [for (final p in pending) notify.Message(p.text, p.at, them)],
      );
    }
    await _local.show(
      id: id,
      title: n.title,
      body: n.body,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          n.moment ? moments.id : messages.id,
          n.moment ? moments.name : messages.name,
          channelDescription: n.moment
              ? moments.description
              : messages.description,
          icon: 'ic_notification',
          importance: n.moment ? Importance.max : Importance.high,
          priority: Priority.high,
          category: n.moment
              ? AndroidNotificationCategory.social
              : AndroidNotificationCategory.message,
          color: n.tint == null ? VColors.notifyAccent : VPenColors.of(n.tint!),
          largeIcon: avatar == null ? null : FilePathAndroidBitmap(avatar),
          styleInformation: style,
          when: DateTime.now().millisecondsSinceEpoch,
          // One notification per kind: messages grow into a conversation.
          tag: n.moment ? 'moment' : 'messages',
        ),
      ),
    );
  }

  /// What's been shown since August was last open, shared with
  /// NativePush.kt (which writes it first, as a push lands): in the app's
  /// own files whatever the profile, so both find it.
  static Future<File> _pendingFile() async =>
      File('${(await getApplicationSupportDirectory()).path}/notified.json');

  /// Adds a message (or a moment) to the ones shown since August was last
  /// open, and returns the messages (the last few, oldest first), or null
  /// when [key] was shown already.
  static Future<List<({String text, DateTime at})>?> _remember({
    required String? key,
    required String text,
    bool moment = false,
    bool call = false,
  }) async {
    final f = await _pendingFile();
    var list = <Map<String, Object?>>[];
    try {
      if (f.existsSync()) {
        list = [
          for (final e in jsonDecode(await f.readAsString()) as List)
            (e as Map).cast<String, Object?>(),
        ];
      }
    } on Object {
      list = [];
    }
    if (key != null && list.any((e) => e['key'] == key)) return null;
    final now = DateTime.now();
    list = [
      ...list,
      {
        'key': key,
        'text': text,
        'at': now.toIso8601String(),
        'ms': now.millisecondsSinceEpoch,
        if (moment) 'moment': true,
        if (call) 'call': true,
      },
    ];
    if (list.length > 12) list = list.sublist(list.length - 12);
    try {
      await f.writeAsString(jsonEncode(list), flush: true);
    } on Object {
      // Can't write: it shows just this one.
    }
    final messages = [
      for (final e in list)
        if (e['moment'] != true && e['call'] != true)
          (
            text: e['text']! as String,
            at: switch (e['ms']) {
              final num ms => DateTime.fromMillisecondsSinceEpoch(ms.toInt()),
              _ => DateTime.tryParse(e['at'] as String? ?? '') ?? now,
            },
          ),
    ];
    return messages.length > 6
        ? messages.sublist(messages.length - 6)
        : messages;
  }

  /// The partner's picture for the notification: their photo, or their
  /// initial drawn as August does (Doto on a dark round), as a file.
  static Future<String?> avatarFor(
    String name,
    String? photo,
    Directory dir,
  ) async {
    if (photo != null && File(photo).existsSync()) return photo;
    final letter = name.isEmpty ? '?' : name.characters.first.toUpperCase();
    final f = File(
      '${dir.path}/notify-avatar-${letter.codeUnits.join('-')}.png',
    );
    if (f.existsSync()) return f.path;
    try {
      const size = 192.0;
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawCircle(
        const Offset(size / 2, size / 2),
        size / 2,
        Paint()..color = VColors.notifyAvatar,
      );
      final pb =
          ui.ParagraphBuilder(
              ui.ParagraphStyle(
                textAlign: TextAlign.center,
                fontFamily: 'Doto',
              ),
            )
            ..pushStyle(
              ui.TextStyle(
                color: VColors.white,
                fontSize: 104,
                fontFamily: 'Doto',
                fontWeight: FontWeight.w900,
              ),
            )
            ..addText(letter);
      final para = pb.build()
        ..layout(const ui.ParagraphConstraints(width: size));
      canvas.drawParagraph(para, Offset(0, (size - para.height) / 2));
      final image = await recorder.endRecording().toImage(
        size.toInt(),
        size.toInt(),
      );
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      await f.writeAsBytes(png!.buffer.asUint8List(), flush: true);
      return f.path;
    } on Object {
      return null; // Android's default look, then.
    }
  }

  /// Takes down August's notifications and forgets the stacked messages
  /// (August is open: they're being read).
  static Future<void> clear() async {
    try {
      await _local.cancelAll();
      final f = await _pendingFile();
      if (f.existsSync()) await f.delete();
    } on Object {
      // Nothing to clear.
    }
  }
}

/// A push while August is in the background or closed: its own isolate.
@pragma('vm:entry-point')
Future<void> _background(RemoteMessage message) async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp();
  final dir = await DataHome.dir();
  // The widget's doodle changed on the other phone: redraw it, quietly.
  if (message.data['kind'] == 'wake') {
    final config = NeonConfig.fromEnvironment;
    if (config == null) return;
    final b = await NeonBackend.open(
      config,
      vault: await DataHome.vault(),
      dir: dir,
    );
    try {
      await refreshWidgetInBackground(
        api: b.api,
        identity: b.identity,
        store: b.store,
        dir: dir,
      );
    } on Object {
      // Offline: the background check or the app will redraw it.
    } finally {
      await b.store.close();
    }
    return;
  }
  final mail = message.data['id'] as String?;
  final arrived = <String>[];
  try {
    await Push.ready();
    final store = await LocalStore.open(dir);
    try {
      final n = await Push.describe(
        message.data,
        vault: await DataHome.vault(),
        store: store,
        arrived: (m) => arrived.add(m.id),
      );
      if (n != null) {
        await Push.show(n, id: n.moment ? 2 : 1, key: mail, store: store);
      }
    } finally {
      await store.close();
    }
  } on Object catch (e) {
    // Couldn't open or show it: still say something came.
    debugPrint('push: $e');
    final kind = message.data['kind'];
    if (kind != 'msg' && kind != 'moment') return;
    // Nothing about them: the settings ("Hide content",
    // notifications off) couldn't be read either.
    try {
      await Push.show(Push.hidden, id: 1, key: mail);
    } on Object {
      return;
    }
  }
  await tellDelivered(arrived, dir: dir);
}

/// Tells the partner their messages [ids] reached this phone, though
/// August is closed: the push (or the background check) found them. The
/// mail stays on the server for August to take when it opens, and say
/// "seen" then.
Future<void> tellDelivered(
  List<String> ids, {
  required Directory dir,
  NeonBackend? backend,
}) async {
  if (ids.isEmpty) return;
  final config = NeonConfig.fromEnvironment;
  if (backend == null && config == null) return;
  final b =
      backend ??
      await NeonBackend.open(config!, vault: await DataHome.vault(), dir: dir);
  try {
    await b.post(MailKind.receipt, ReceiptEnvelope(ids, Delivery.delivered));
  } on Object {
    // Offline: August says so when it opens.
  } finally {
    if (backend == null) await b.store.close();
  }
}

/// Decline on the ringing notification, August not opened: tells the
/// caller, from its own isolate, and leaves a note so an August running
/// behind stops ringing too.
@pragma('vm:entry-point')
Future<void> _declineInBackground(NotificationResponse r) async {
  if (r.actionId != 'decline') return;
  // "call:<v|a>:<id>", as Push.ring sets it.
  final callId = r.payload?.startsWith('call:') == true
      ? r.payload!.split(':').skip(2).join(':')
      : null;
  if (callId == null) return;
  WidgetsFlutterBinding.ensureInitialized();
  await _decline(callId);
}

/// Decline on NativePush.kt's ringing notification, August closed: a
/// small engine of its own runs this, to tell the caller, then goes.
@pragma('vm:entry-point')
Future<void> declineCallMain(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    if (args.isNotEmpty) await _decline(args.first);
  } finally {
    await const MethodChannel('august/decline').invokeMethod<void>('done');
  }
}

Future<void> _decline(String callId) async {
  final dir = await DataHome.dir();
  try {
    await File('${dir.path}/$declinedFile').writeAsString(callId, flush: true);
  } on Object {
    // The caller's told all the same.
  }
  final config = NeonConfig.fromEnvironment;
  if (config == null) return;
  final b = await NeonBackend.open(
    config,
    vault: await DataHome.vault(),
    dir: dir,
  );
  try {
    await b.post(MailKind.call, CallEnvelope(op: 'decline', id: callId));
  } on Object {
    // Offline: it rings out on their side.
  } finally {
    await b.store.close();
  }
}

/// Written when a call is declined from its notification (any isolate).
const declinedFile = 'call-declined';
