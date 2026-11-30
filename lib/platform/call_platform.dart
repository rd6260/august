import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../net/push.dart' show Push;

/// Android's side of a call (CallService.kt, MainActivity.kt): a
/// foreground service that keeps the microphone and camera going while
/// August is in the background, with an ongoing "on a call" notification
/// and its Hang up; and a minimised video call floating in its own
/// window over everything (CallOverlay.kt).
abstract final class CallPlatform {
  static const _channel = MethodChannel('august/call');

  static final _hangUp = StreamController<void>.broadcast();
  static final _floatTap = StreamController<void>.broadcast();
  static var _listening = false;

  static void _listen() {
    if (_listening) return;
    _listening = true;
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'hangUp':
          _hangUp.add(null);
        case 'floatTap':
          _floatTap.add(null);
        // Accept or Decline on NativePush.kt's ringing notification.
        case 'choice':
          Push.choose(call.arguments as String?);
        // The ringing notification itself opened August (full screen, or
        // tapped): the call screen, ringing.
        case 'ring':
          if (call.arguments case {'id': final String id, 'video': final v}) {
            Push.rang(id, video: v == true);
          }
      }
    });
  }

  /// August was opened by Accept on NativePush.kt's ringing notification
  /// (before Dart was listening): the call screen takes it.
  static Future<void> launchedFrom() async {
    _listen();
    try {
      final c = await _channel.invokeMethod<Object?>('takeChoice');
      if (c case {'choice': 'accept', 'id': final String id}) {
        Push.accepted(id, video: c['video'] == true);
      } else if (c case {'choice': 'ring', 'id': final String id}) {
        Push.rang(id, video: c['video'] == true);
      } else if (c case {'choice': final String choice}) {
        Push.choose(choice);
      }
    } on Object {
      // Not opened by a call.
    }
  }

  /// The notification's Hang up was tapped.
  static Stream<void> get hangUp {
    _listen();
    return _hangUp.stream;
  }

  static Future<void> _call(String method, [Object? args]) async {
    _listen();
    try {
      await _channel.invokeMethod<void>(method, args);
    } on Object {
      // Not on Android (tests, the desktop build): nothing to do.
    }
  }

  /// A call started (or turned to video): keep it alive in the background.
  static Future<void> started({required String name, required bool video}) =>
      _call('start', {'name': name, 'video': video});

  /// The call connected: the notification counts up from now.
  static Future<void> connected() => _call('connected');

  static Future<void> ended() => _call('stop');

  /// Shows August over the phone's lock screen (and wakes it): only while
  /// a call rings or goes on. Ended turns it off again.
  static Future<void> overLock(bool on) => _call('overLock', on);

  /// Leaving the call screen: the phone unlocks first if it's locked (the
  /// call shows over the lock screen; the rest of August doesn't). True
  /// once it is, or if it wasn't; false if it stayed locked.
  static Future<bool> unlock() async {
    // Not on Android: no lock screen to be over.
    if (!Platform.isAndroid) return true;
    _listen();
    try {
      return await _channel.invokeMethod<bool>('unlock') ?? true;
    } on Object {
      return true;
    }
  }

  /// A minimised video call floats in a window of its own over
  /// everything, August and other apps alike (CallOverlay.kt): allowed
  /// ("Display over other apps")?
  static Future<bool> canFloat() async {
    _listen();
    try {
      return await _channel.invokeMethod<bool>('canFloat') ?? false;
    } on Object catch (e) {
      debugPrint('CallFloat: canFloat failed: $e');
      return false;
    }
  }

  /// Opens the "Display over other apps" switch in Settings.
  static Future<void> askToFloat() => _call('askFloat');

  /// Calls need asking for "Display over other apps" and full screen
  /// notifications (Android; tests turn it on).
  static bool asksPermissions = Platform.isAndroid;

  /// A call ringing in may take the whole screen over the lock screen
  /// (RingActivity.kt): allowed (Android 14 lets it be switched off)?
  static Future<bool> canRingFullScreen() async {
    _listen();
    try {
      return await _channel.invokeMethod<bool>('canFullScreen') ?? true;
    } on Object {
      return true;
    }
  }

  /// Opens the full screen notifications switch in Settings.
  static Future<void> askToRingFullScreen() => _call('askFullScreen');

  /// Floats the call with its video tracks (flutter_webrtc ids): null
  /// when it's up, else why it isn't.
  static Future<String?> float({String? remote, String? local}) async {
    _listen();
    try {
      return await _channel.invokeMethod<String?>('float', {
        'remote': remote,
        'local': local,
      });
    } on Object catch (e) {
      return 'channel: $e';
    }
  }

  static Future<void> unfloat() => _call('unfloat');

  /// The floating call was tapped: August is coming to the front.
  static Stream<void> get floatTapped {
    _listen();
    return _floatTap.stream;
  }
}
