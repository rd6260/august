import 'dart:async';

import 'package:flutter/services.dart';

/// Android's side of a call (CallService.kt, MainActivity.kt): a
/// foreground service that keeps the microphone and camera going while
/// August is in the background, with an ongoing "on a call" notification
/// and its Hang up; and picture in picture, so a video call shrinks to a
/// window over the rest of the phone when you leave August.
abstract final class CallPlatform {
  static const _channel = MethodChannel('august/call');

  static final _pip = StreamController<bool>.broadcast();
  static final _hangUp = StreamController<void>.broadcast();
  static var _listening = false;

  static void _listen() {
    if (_listening) return;
    _listening = true;
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'pip':
          _pip.add(call.arguments as bool? ?? false);
        case 'hangUp':
          _hangUp.add(null);
      }
    });
  }

  /// August went into (true) or came out of picture in picture.
  static Stream<bool> get pip {
    _listen();
    return _pip.stream;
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

  /// Whether leaving August now shrinks it to picture in picture (on for
  /// a connected video call). [wide] is the window's shape, width over
  /// height.
  static Future<void> autoPip(bool on, {double wide = 1.5}) =>
      _call('autoPip', {'on': on, 'aspect': wide});
}
