import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/widgets/v_page.dart';
import '../core/icons/v_icons.dart';
import '../core/theme/v_text.dart';
import '../core/theme/v_tokens.dart';
import '../core/widgets/v_glass.dart';
import '../core/widgets/v_surface.dart';
import '../core/widgets/v_ink.dart';
import '../data/providers.dart';
import '../data/models.dart';
import '../features/calls/call_page.dart';
import '../net/push.dart' show Push;
import '../platform/native_push.dart';
import '../features/chat/reminder.dart';
import '../features/common/overlay.dart';
import '../features/onboarding/onboarding_pages.dart';
import '../features/moments/moment_copy.dart';
import '../features/settings/update.dart';
import '../net/updater.dart';
import 'message_banner.dart';

/// The three tabs with the floating glass pill over them, and Cariño's
/// progressive blur along the bottom edge (as Idris's shell).
///
/// Back on any tab goes to Chat. Back on Chat shows "Swipe back again to
/// exit"; a second back within [exitWindow] closes the app.
class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.shell});

  final StatefulNavigationShell shell;

  static const tabs = [
    VTabItem('Chat', VIcon.chat),
    VTabItem('Doodles', VIcon.doodle),
    VTabItem('Space', VIcon.space),
  ];

  static const exitWindow = Duration(seconds: 2);

  /// Height of the pill and its gap from the bottom (DESIGN.md › Layout).
  static const pillHeight = 62.0;
  static const pillBottom = 22.0;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  DateTime? _lastBack;
  bool _showExitHint = false;
  Timer? _hintTimer;

  @override
  void dispose() {
    _hintTimer?.cancel();
    super.dispose();
  }

  void _onBack() {
    final shell = widget.shell;
    if (shell.currentIndex != 0) {
      shell.goBranch(0);
      return;
    }
    final now = DateTime.now();
    if (_lastBack != null && now.difference(_lastBack!) < AppShell.exitWindow) {
      SystemNavigator.pop();
      return;
    }
    _lastBack = now;
    HapticFeedback.selectionClick();
    setState(() => _showExitHint = true);
    _hintTimer?.cancel();
    _hintTimer = Timer(AppShell.exitWindow, () {
      if (mounted) setState(() => _showExitHint = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final shell = widget.shell;
    // viewPadding: steady while the keyboard comes and goes.
    final bottom = MediaQuery.viewPaddingOf(context).bottom;
    const bar = AppShell.pillBottom + AppShell.pillHeight;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _onBack();
      },
      child: Stack(
        children: [
          Positioned.fill(
            child: _TabSwap(
              index: shell.currentIndex,
              child: VShellEdges(child: shell),
            ),
          ),
          // One blur along the top and one along the bottom, drawn here over
          // every tab and never part of a tab's transition (as Cariño): they
          // stay exactly as they are when tabs switch.
          const Positioned(
            left: 0,
            right: 0,
            top: 0,
            child: VStatusBarBlur(always: true),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: VEdgeBlur(edge: VEdge.bottom, solid: bottom + bar),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: bottom + bar + 12,
            child: IgnorePointer(
              child: Center(
                child: AnimatedOpacity(
                  opacity: _showExitHint ? 1 : 0,
                  duration: VMotion.standard,
                  curve: VMotion.curve,
                  child: VGlass(
                    radius: VRadius.pill,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      child: Text(
                        'Swipe back again to exit',
                        style: VText.inter(
                          13,
                          weight: 500,
                        ).copyWith(color: VInk.of(context)),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: bottom + AppShell.pillBottom,
            child: VQuiet(
              child: VTabBar(
                items: AppShell.tabs,
                index: shell.currentIndex,
                onTap: (i) {
                  // A field on the tab being left keeps no keyboard.
                  FocusManager.instance.primaryFocus?.unfocus();
                  shell.goBranch(i, initialLocation: i == shell.currentIndex);
                },
              ),
            ),
          ),
          // A call ringing opens the incoming call screen (K2).
          const _CallListener(),
          // A message while you're not looking at the chat: a banner.
          MessageBannerListener(
            onChat: () =>
                shell.currentIndex == 0 &&
                (ModalRoute.of(context)?.isCurrent ?? true),
          ),
          // Checks for a newer August, and says what's new after an update.
          const _UpdateListener(),
          // A hug, poke, kiss or miss-you arriving: its vibration. The
          // rest shows without getting in the way: emoji flying over the
          // chat, its row there opening as a card, or a banner elsewhere.
          const _MomentListener(),
          // Reminders: their notifications scheduled, and a card in the
          // chat when one comes due.
          const ReminderWatch(),
        ],
      ),
    );
  }
}

class _MomentListener extends ConsumerWidget {
  const _MomentListener();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(incomingMomentProvider, (_, arrival) {
      // On a call it flies over the call instead, quietly (K3).
      if (arrival == null || ref.read(inCallProvider)) return;
      unawaited(arrival.moment.buzz());
    });
    return const SizedBox.shrink();
  }
}

class _UpdateListener extends ConsumerStatefulWidget {
  const _UpdateListener();

  @override
  ConsumerState<_UpdateListener> createState() => _UpdateListenerState();
}

class _UpdateListenerState extends ConsumerState<_UpdateListener> {
  late final AppLifecycleListener _life = AppLifecycleListener(
    onResume: () => ref.read(updaterProvider.notifier).resumed(),
  );

  @override
  void initState() {
    super.initState();
    _life; // listening from now
    _ringing; // and from now
    // Reply or Mark as read on a notification, August running: as if from
    // the chat.
    _actions = NativePush.actions.stream.listen((a) {
      final messages = ref.read(messagesProvider.notifier);
      if (a.action == 'reply' && (a.text?.trim().isNotEmpty ?? false)) {
        messages.send(TextBody(a.text!.trim()));
      }
      ref.read(chatRepositoryProvider).markSeen();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      // Opened by Accept on the ringing notification: straight to the
      // call, answering.
      if (Push.takeAccepted() case final call?) {
        answerCall(
          context,
          ref,
          video: call.video,
          callId: call.id,
          accepted: true,
        );
      } else {
        _rang();
      }
      final whatsNew = await ref.read(updaterProvider.notifier).start();
      if (whatsNew != null && mounted) {
        await showWhatsNew(context, whatsNew);
      }
    });
  }

  StreamSubscription<({String action, String? text})>? _actions;

  /// Opened by a ringing call's notification: straight to the call
  /// screen, ringing (not the chat first).
  late final StreamSubscription<void> _ringing = Push.ringingIn.stream.listen(
    (_) => _rang(),
  );

  void _rang() {
    if (!mounted) return;
    if (Push.takeRang() case final call?) {
      unawaited(answerCall(context, ref, video: call.video, callId: call.id));
    }
  }

  @override
  void dispose() {
    unawaited(_actions?.cancel());
    unawaited(_ringing.cancel());
    _life.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

class _CallListener extends ConsumerWidget {
  const _CallListener();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(repairRequestProvider, (_, asked) async {
      if (!asked) return;
      ref.read(repairRequestProvider.notifier).set(false);
      final ok = await pushPage<bool>(
        context,
        (_) => const RepairRequestPage(),
      );
      final partner = ref.read(pairingProvider).partner.name;
      ref
          .read(messagesProvider.notifier)
          .send(
            SystemBody(
              SystemKind.paired,
              ok == true
                  ? "Paired with $partner's new phone"
                  : "You didn't approve a new phone",
            ),
          );
    });
    ref.listen(incomingCallProvider, (_, video) {
      if (video == null) return;
      ref.read(incomingCallProvider.notifier).clear();
      answerCall(context, ref, video: video);
    });
    return const SizedBox.shrink();
  }
}

/// Switching tabs: the new tab shows at once, under a soft copy of the
/// wallpaper that fades away (as Cariño's). The tab itself is never faded
/// or scaled, so the glass and blurs in it draw the same from the first
/// frame and nothing pops in at the end.
class _TabSwap extends StatefulWidget {
  const _TabSwap({required this.index, required this.child});

  final int index;
  final Widget child;

  @override
  State<_TabSwap> createState() => _TabSwapState();
}

class _TabSwapState extends State<_TabSwap>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
    value: 1,
  );

  @override
  void didUpdateWidget(_TabSwap old) {
    super.didUpdateWidget(old);
    if (old.index != widget.index) _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final soft = VVeilBackdrop.of(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        if (soft != null)
          IgnorePointer(
            child: AnimatedBuilder(
              animation: _c,
              child: RepaintBoundary(child: soft),
              builder: (context, child) {
                final left = 1 - Curves.easeOutCubic.transform(_c.value);
                if (left <= 0) return const SizedBox.shrink();
                return Opacity(opacity: left * 0.9, child: child);
              },
            ),
          ),
      ],
    );
  }
}
