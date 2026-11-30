import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';

import '../core/theme/v_colors.dart';
import '../data/models.dart';
import '../features/moments/moment_copy.dart' show MomentCopy;
import '../net/api.dart' show MailKind;
import '../net/config.dart';
import '../net/neon_backend.dart';
import '../net/push.dart';
import '../net/wire.dart';
import 'data_home.dart';

/// What the native push handler (NativePush.kt) needs to open and show a
/// message the moment its push lands, with no Flutter to start: the key
/// of the sealed channel to your person, and how its notifications look
/// (their name and picture, whether to show the text, each moment's line
/// and colour). Kept there behind the Android Keystore. Sent whenever any
/// of it changes; forgotten when you unpair.
abstract final class NativePush {
  static const _channel = MethodChannel('august/push');

  /// What was last sent (no key in it), so an unchanged store sends nothing.
  static String? _sent;

  /// Reply or Mark as read on a message's notification, with August
  /// running: the app does it as if from the chat (the shell listens).
  static final actions =
      StreamController<({String action, String? text})>.broadcast();

  /// Hears NativePush.kt's notification actions (August running).
  static void listen() => _channel.setMethodCallHandler((call) async {
    if (call.method != 'action') return;
    final a = (call.arguments as Map).cast<String, Object?>();
    actions.add((action: a['action']! as String, text: a['text'] as String?));
  });

  static Future<void> sync(NeonBackend b) async {
    if (!Platform.isAndroid) return;
    final p = b.store.partner;
    final settings = b.store.settings;
    final photo = b.store.partnerPhoto;
    final said =
        '${p?.pubkey}|${p?.name}|$photo|'
        '${settings.notifications}|${settings.hideContent}|'
        '${settings.hideCalls}';
    if (said == _sent) return;
    _sent = said;
    try {
      if (p == null) {
        await _channel.invokeMethod<void>('forget');
        return;
      }
      final name = p.name.isEmpty ? 'Your person' : p.name;
      final channel = await b.identity.channelTo(p.pubkey);
      await _channel.invokeMethod<void>('profile', {
        'key': base64Encode(await channel.keyBytes()),
        'name': name,
        // Notifications off: none; content hidden: "August · New
        // message" only (not a call); calls hidden: no ring.
        'notify': settings.notifications,
        'hide': settings.hideContent,
        'hideCalls': settings.hideCalls,
        'avatar': await Push.avatarFor(name, photo, b.dir),
        'moments': {
          for (final m in VMoment.values)
            m.name: {
              // As Push.describe words them.
              'text': '${m.emoji} ${m.row(fromMe: false, partner: name)}',
              'color': VPenColors.of(m.color.toARGB32()).toARGB32(),
            },
        },
      });
    } on Object {
      _sent = null; // tried again on the next save
    }
  }
}

/// Reply or Mark as read on a message's notification with August closed: a
/// small engine of NotifyAction.kt's runs this, then goes. A reply is sent
/// and kept in the chat (where their waiting messages slot in before it
/// when August opens); either way, the messages in the notification are
/// seen.
@pragma('vm:entry-point')
Future<void> notifyActionMain(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    final config = NeonConfig.fromEnvironment;
    if (config != null && args.isNotEmpty) {
      await _act(config, args.first, args.length > 1 ? args[1] : null);
    }
  } on Object catch (e) {
    debugPrint('notification action: $e');
  } finally {
    await const MethodChannel('august/notify').invokeMethod<void>('done');
  }
}

Future<void> _act(NeonConfig config, String action, String? text) async {
  // The messages in the notification (NativePush.kt keeps their ids).
  final seen = <String>[];
  try {
    final f = File(
      '${(await getApplicationSupportDirectory()).path}/notified.json',
    );
    if (f.existsSync()) {
      for (final e in jsonDecode(await f.readAsString()) as List) {
        if ((e as Map)['msg'] case final String id) seen.add(id);
      }
      await f.delete();
    }
  } on Object {
    // None to say seen.
  }
  final b = await NeonBackend.open(
    config,
    vault: await DataHome.vault(),
    dir: await DataHome.dir(),
  );
  try {
    final reply = text?.trim() ?? '';
    if (action == 'reply' && reply.isNotEmpty) {
      final m = Message(
        id: 'out${DateTime.now().microsecondsSinceEpoch}-n',
        fromMe: true,
        at: DateTime.now(),
        body: TextBody(reply),
        delivery: Delivery.pending,
      );
      final sent = await b.post(MailKind.msg, MessageEnvelope(m));
      b.store.messages = [
        ...b.store.messages,
        m.copyWith(delivery: sent ? Delivery.sent : Delivery.failed),
      ];
      await b.store.flush();
    }
    if (seen.isNotEmpty) {
      await b.post(MailKind.receipt, ReceiptEnvelope(seen, Delivery.seen));
    }
  } finally {
    await b.store.close();
  }
}
