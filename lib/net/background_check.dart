import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_foreground_task/flutter_foreground_task.dart';

import 'api.dart';
import 'config.dart';
import 'local_store.dart';
import 'neon_backend.dart';
import 'push.dart';
import '../core/theme/v_colors.dart';
import '../platform/data_home.dart';
import 'widget_refresh.dart';

/// The background check: a quiet foreground service that looks for sealed
/// mail every 8 minutes while August is closed, so a message still makes a
/// notification when Firebase can't wake the phone. It only peeks; August
/// takes the mail (and acks it) when it opens.
abstract final class BackgroundCheck {
  /// Every 8 minutes (the user's choice: it keeps Neon's compute within
  /// the free plan). `--dart-define=AUGUST_CHECK_EVERY=<seconds>` shortens
  /// it for tests.
  static const every = Duration(
    seconds: int.fromEnvironment('AUGUST_CHECK_EVERY', defaultValue: 480),
  );

  static const _file = 'background-check.json';

  /// The ongoing notification Android requires while the check runs: as
  /// quiet as Android allows (the Silent section; no status bar icon, no
  /// sound, not on the lock screen). A new channel, since an app can't
  /// lower an existing one; [Push.ready] removes the old "background".
  static const channel = 'checking';

  static void init() => FlutterForegroundTask.init(
    androidNotificationOptions: AndroidNotificationOptions(
      channelId: channel,
      channelName: 'Background check',
      channelDescription: 'Quietly looks for messages while August is closed',
      channelImportance: NotificationChannelImportance.MIN,
      priority: NotificationPriority.MIN,
      visibility: NotificationVisibility.VISIBILITY_SECRET,
      onlyAlertOnce: true,
    ),
    iosNotificationOptions: const IOSNotificationOptions(),
    foregroundTaskOptions: ForegroundTaskOptions(
      eventAction: ForegroundTaskEventAction.repeat(every.inMilliseconds),
      allowWakeLock: true,
      autoRunOnBoot: true,
    ),
  );

  static Future<bool> get running => FlutterForegroundTask.isRunningService;

  /// Asks Android not to optimise August's battery (so the check runs on
  /// time), then starts the check when paired. True when allowed.
  static Future<bool> keepGoing({required bool paired}) async {
    var ok = await FlutterForegroundTask.isIgnoringBatteryOptimizations;
    if (!ok) {
      ok = await FlutterForegroundTask.requestIgnoreBatteryOptimization();
    }
    if (paired) await start();
    return ok;
  }

  /// August's bubble, from the manifest's meta-data.
  static const icon = NotificationIcon(
    metaDataName: 'com.rd6260.august.CHECK_ICON',
    backgroundColor: VColors.notifyAccent,
  );

  static String get _every =>
      every.inMinutes > 0 ? '${every.inMinutes} min' : '${every.inSeconds} s';

  /// "Checks every 8 min while August is closed", and when it last did.
  static String line([DateTime? last]) {
    final at = last == null
        ? ''
        : ' · last ${last.hour.toString().padLeft(2, '0')}:'
              '${last.minute.toString().padLeft(2, '0')}';
    return 'Checks every $_every while August is closed$at';
  }

  static Future<void> start() async {
    if (await running) return;
    await FlutterForegroundTask.startService(
      serviceId: 600,
      serviceTypes: [ForegroundServiceTypes.remoteMessaging],
      notificationTitle: 'Keeping in touch',
      notificationText: line(),
      notificationIcon: icon,
      callback: backgroundCheckMain,
    );
  }

  static Future<void> stop() => FlutterForegroundTask.stopService();

  /// When the last check ran, from any isolate.
  static Future<DateTime?> lastCheck() async {
    try {
      final f = File('${(await DataHome.dir()).path}/$_file');
      if (!f.existsSync()) return null;
      final j = jsonDecode(await f.readAsString()) as Map;
      return DateTime.tryParse(j['at'] as String? ?? '');
    } on Object {
      return null;
    }
  }
}

@pragma('vm:entry-point')
void backgroundCheckMain() => FlutterForegroundTask.setTaskHandler(_Check());

class _Check extends TaskHandler {
  NeonBackend? _b;
  final _told = <String>{};
  var _busy = false;

  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {
    final config = NeonConfig.fromEnvironment;
    if (config == null) return;
    await Push.ready();
    _b = await NeonBackend.open(
      config,
      vault: await DataHome.vault(),
      dir: await DataHome.dir(),
    );
    await _check();
  }

  @override
  void onRepeatEvent(DateTime timestamp) => unawaited(_check());

  Future<void> _check() async {
    final b = _b;
    if (b == null || _busy) return;
    _busy = true;
    try {
      // The app may have written since: read its store afresh (and close
      // it after: this runs every few minutes).
      final store = await LocalStore.open(b.dir);
      try {
        if (!store.paired) return;
        final List<Mail> mail;
        try {
          mail = await b.api.inbox();
        } on Object {
          return; // offline: next time
        }
        final arrived = <String>[];
        for (final m in mail) {
          if (!_told.add(m.id)) continue;
          final n = await Push.describe(
            {'kind': m.kind, 'body': m.body, 'at': m.at.toIso8601String()},
            vault: b.vault,
            store: store,
            arrived: (message) => arrived.add(message.id),
          );
          if (n != null) {
            await Push.show(n, id: n.moment ? 2 : 1, key: m.id, store: store);
          }
        }
        // They show as delivered on the other phone.
        await tellDelivered(arrived, dir: b.dir, backend: b);
        // Doodle changes waiting: the home screen widget catches up (a
        // safety net for a wake push that didn't get through).
        if (mail.any((m) => m.kind == 'doodle')) {
          try {
            await refreshWidgetInBackground(
              api: b.api,
              identity: b.identity,
              store: store,
              dir: b.dir,
              mail: mail,
            );
          } on Object {
            // Next time.
          }
        }
        final at = DateTime.now();
        await File('${b.dir.path}/${BackgroundCheck._file}')
            .writeAsString(jsonEncode({'at': at.toIso8601String()}));
        final partner = store.partner?.name ?? '';
        await FlutterForegroundTask.updateService(
          notificationTitle: partner.isEmpty
              ? 'Keeping in touch'
              : 'Keeping in touch with $partner',
          notificationText: BackgroundCheck.line(at),
          notificationIcon: BackgroundCheck.icon,
        );
      } finally {
        await store.close();
      }
    } finally {
      _busy = false;
    }
  }

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {}
}
