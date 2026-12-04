import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

/// August's window on Android: "Hide in recent apps" (C36), and what the
/// app lock asks of it.
abstract final class SecureWindow {
  static const _channel = MethodChannel('august/window');

  /// "Hide in recent apps": FLAG_SECURE (blocks screenshots too).
  static Future<void> set(bool on) => _call('secure', on);

  /// The app lock is set ([on]): no picture of August in Recents, and
  /// covered in [paper] while away, so coming back shows the lock screen
  /// straight away rather than the chat first (see [uncover]).
  static Future<void> lock({required bool on, required Color paper}) =>
      _call('lock', {'on': on, 'color': paper.toARGB32()});

  /// Back on screen: takes the cover off once what's on screen now (the
  /// lock screen, or the chat within "Lock after") has been drawn.
  static Future<void> uncover() async {
    // This frame, then one more, so it's on the glass before the cover
    // comes off.
    await SchedulerBinding.instance.endOfFrame;
    await SchedulerBinding.instance.endOfFrame;
    await _call('uncover', null);
  }

  static Future<void> _call(String method, Object? args) async {
    try {
      await _channel.invokeMethod<void>(method, args);
    } on MissingPluginException {
      // Tests and other platforms: nothing to hide.
    } on PlatformException {
      // Not worth crashing over.
    }
  }
}
