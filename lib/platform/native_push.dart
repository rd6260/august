import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import '../core/theme/v_colors.dart';
import '../features/moments/moment_copy.dart' show MomentCopy;
import '../net/neon_backend.dart';
import '../net/push.dart';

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

  static Future<void> sync(NeonBackend b) async {
    if (!Platform.isAndroid) return;
    final p = b.store.partner;
    final preview = b.store.settings.showPreview;
    final photo = b.store.partnerPhoto;
    final said = '${p?.pubkey}|${p?.name}|$photo|$preview';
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
        'preview': preview,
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
