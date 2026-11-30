import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../core/theme/v_text.dart';
import '../../core/widgets/v_ink.dart';
import '../../data/models.dart';
import '../../platform/call_platform.dart';
import '../common/glass_dialog.dart';
import '../common/overlay.dart';

/// What a call needs from Android, asked for in this order: the call
/// floating over other apps when you leave August ("Display over other
/// apps"), then a call ringing in on the whole screen over the lock screen
/// (full screen notifications).
enum CallNeed { float, fullScreen }

/// Those not allowed now. Full screen isn't needed when calls don't ring
/// here ("Hide calls", or notifications off).
Future<List<CallNeed>> missingCallNeeds(AppSettings settings) async {
  if (!CallPlatform.asksPermissions) return const [];
  return [
    if (!await CallPlatform.canFloat()) CallNeed.float,
    if (settings.notifications &&
        !settings.hideCalls &&
        !await CallPlatform.canRingFullScreen())
      CallNeed.fullScreen,
  ];
}

/// Opens [need]'s switch in Settings, and waits till August's back (or,
/// if Settings didn't open, a moment).
Future<void> openCallNeed(CallNeed need) async {
  final back = Completer<void>();
  var left = false;
  final life = AppLifecycleListener(
    onHide: () => left = true,
    onResume: () {
      if (!back.isCompleted) back.complete();
    },
  );
  await switch (need) {
    CallNeed.float => CallPlatform.askToFloat(),
    CallNeed.fullScreen => CallPlatform.askToRingFullScreen(),
  };
  unawaited(
    Future<void>.delayed(const Duration(seconds: 2), () {
      if (!left && !back.isCompleted) back.complete();
    }),
  );
  await back.future;
  life.dispose();
}

/// Before dialing: each one missing, asked for in turn (Settings, then
/// back), and then the call goes ahead whatever was chosen.
Future<void> askCallNeeds(BuildContext context, AppSettings settings) async {
  for (final need in await missingCallNeeds(settings)) {
    if (!context.mounted) return;
    final open = await showOverlayPage<bool>(
      context,
      (context) => CallNeedAsk(
        need,
        then: 'Come back here: the call starts then.',
        onOpen: () => Navigator.of(context).pop(true),
        onLater: () => Navigator.of(context).pop(false),
      ),
      fast: true,
    );
    if (open == true) await openCallNeed(need);
  }
}

/// Why [need] is wanted, and how to turn it on, in the chat's clear glass.
class CallNeedAsk extends StatelessWidget {
  const CallNeedAsk(
    this.need, {
    super.key,
    required this.then,
    required this.onOpen,
    required this.onLater,
  });

  final CallNeed need;

  /// The last step: what happens once back in August.
  final String then;
  final VoidCallback onOpen;
  final VoidCallback onLater;

  @override
  Widget build(BuildContext context) {
    final ink = VInk.of(context);
    final (title, why, turnOn) = switch (need) {
      CallNeed.float => (
        'Keep the call outside August',
        'For a call to stay on screen when you leave August, floating over '
            'your other apps, August needs "Display over other apps".',
        'Turn on "Allow display over other apps".',
      ),
      CallNeed.fullScreen => (
        'Ring over the lock screen',
        'For a call to ring on your whole screen while the phone is locked, '
            'as a phone call does, August needs "Full screen notifications".',
        'Turn on "Allow full screen notifications".',
      ),
    };
    final steps = [
      'Tap Open settings.',
      "Find August, if there's a list.",
      turnOn,
      then,
    ];
    return GlassDialog(
      title: title,
      no: 'Not now',
      yes: 'Open settings',
      onNo: onLater,
      onYes: onOpen,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(why),
          const SizedBox(height: 16),
          for (final (i, step) in steps.indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                children: [
                  // Numbered like the plus menu's tiles: soft circles.
                  Container(
                    width: 26,
                    height: 26,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: ink.withValues(alpha: 0.1),
                    ),
                    child: Text(
                      '${i + 1}',
                      style: VText.doto(13, weight: 700).copyWith(color: ink),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: Text(step)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
