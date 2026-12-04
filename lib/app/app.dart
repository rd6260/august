import 'dart:async';
import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/calls/call_host.dart';

import 'package:go_router/go_router.dart';

import '../core/theme/v_theme.dart';
import '../core/widgets/v_glass.dart';
import '../data/providers.dart';
import '../features/crash_overlay.dart';
import '../features/lock/lock_pages.dart';
import '../features/onboarding/onboarding_pages.dart';
import '../platform/secure_window.dart';
import 'august_theme.dart';
import 'router.dart';
import '../platform/on_screen.dart';
import 'share_intake.dart';
import 'widget_sync.dart';

/// The app root: the shared theme's wallpaper, ink and glass apply
/// everywhere.
class AugustApp extends ConsumerStatefulWidget {
  const AugustApp({super.key, this.initialRoute, this.splash = false});

  /// Where to start (tests and previews); the chat otherwise.
  final String? initialRoute;

  /// Show the wordmark while starting (C1); on for a real start.
  final bool splash;

  @override
  ConsumerState<AugustApp> createState() => _AugustAppState();
}

class _AugustAppState extends ConsumerState<AugustApp> {
  /// Tells the router when pairing changes.
  final _paired = ValueNotifier(true);

  late final GoRouter _router = buildRouter(
    initial: widget.initialRoute ?? Routes.chat,
    refresh: _paired,
    paired: () => _paired.value,
  );

  late bool _splash = widget.splash;
  late final AppLifecycleListener _life;
  late final _widget = DoodleWidgetSync(ref, _router);
  late final _share = ShareIntake(ref, _router);
  DateTime? _left;

  @override
  void initState() {
    super.initState();
    _paired.value = ref.read(sessionProvider).paired;
    if (_splash) {
      Future<void>.delayed(const Duration(milliseconds: 900), () {
        if (mounted) setState(() => _splash = false);
      });
    }
    // "Hide in recent apps": now, and whenever it's switched.
    unawaited(SecureWindow.set(ref.read(settingsProvider).hideInRecents));
    ref.listenManual(
      settingsProvider.select((s) => s.hideInRecents),
      (_, on) => unawaited(SecureWindow.set(on)),
    );
    // The app lock: out of Recents, and covered while away (in the
    // theme's paper, behind the lock screen).
    void lockWindow() {
      final s = ref.read(sessionProvider);
      unawaited(
        SecureWindow.lock(
          on: s.paired && s.pin.isNotEmpty,
          paper: ref.read(chatThemeProvider).palette.paper,
        ),
      );
    }

    lockWindow();
    ref.listenManual(
      sessionProvider.select((s) => s.paired && s.pin.isNotEmpty),
      (_, _) => lockWindow(),
    );
    ref.listenManual(
      chatThemeProvider.select((t) => t.palette.paper),
      (_, _) => lockWindow(),
    );
    // Open: what the notifications said is on screen now.
    unawaited(ref.read(clearNotificationsProvider)());
    // The home screen widget follows the picked doodle.
    doodleWidgetSync = _widget;
    unawaited(_widget.start());
    // Photos and videos shared to August from other apps.
    if (Platform.isAndroid) unawaited(_share.start());
    // Leaving August for longer than "Lock after" locks it (C36).
    // On screen now (a push or the background check won't notify).
    OnScreen.shown();
    _life = AppLifecycleListener(
      onHide: () {
        _left = DateTime.now();
        unawaited(OnScreen.hidden());
      },
      onShow: () {
        OnScreen.shown();
        // A widget may have been added or removed meanwhile.
        unawaited(_widget.placed());
        // So may notifications have been allowed, in the phone's settings.
        ref.invalidate(notificationsAllowedProvider);
        unawaited(ref.read(clearNotificationsProvider)());
        final left = _left;
        _left = null;
        if (left != null &&
            DateTime.now().difference(left) >=
                ref.read(settingsProvider).lockAfter.duration) {
          ref.read(sessionProvider.notifier).lock();
        }
        // Covered while away (app lock set): off once this is drawn.
        unawaited(SecureWindow.uncover());
      },
    );
  }

  @override
  void dispose() {
    _widget.dispose();
    unawaited(OnScreen.hidden());
    _share.dispose();
    if (identical(doodleWidgetSync, _widget)) doodleWidgetSync = null;
    _life.dispose();
    _router.dispose();
    _paired.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = ref.watch(chatThemeProvider);
    final session = ref.watch(sessionProvider);
    _paired.value = session.paired;
    final locked = session.paired && session.locked && session.pin.isNotEmpty;
    return CupertinoApp.router(
      title: 'August',
      debugShowCheckedModeBanner: false,
      theme: VTheme.of(theme.palette),
      routerConfig: _router,
      builder: (context, child) => AugustTheme(
        theme: theme,
        child: VPanels(
          isSolid: ref.watch(settingsProvider.select((s) => s.solidPanels)),
          child: CrashOverlay(
            child: Stack(
              fit: StackFit.expand,
              children: [
                // Locked or starting, the app stays alive underneath but is
                // neither shown nor reachable.
                Offstage(
                  offstage: locked || _splash,
                  child: TickerMode(
                    enabled: !locked && !_splash,
                    child: child!,
                  ),
                ),
                if (_splash)
                  const SplashView()
                else if (locked)
                  const LockScreen(),
                // A call goes on over everything, wherever you are; over
                // the lock too: one ringing in is answered without the
                // PIN (shrunk, the lock's still there around it).
                CallHost(router: _router),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
