import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/providers.dart';
import '../../platform/call_platform.dart';
import 'call_page.dart';

/// The call on now, over the whole app (not a page in it), so it lives on
/// while you go elsewhere: full screen, or shrunk (a video call to its
/// own window over everything, CallOverlay.kt) with the app usable around
/// it. Back, on the full call, shrinks it.
class CallHost extends ConsumerStatefulWidget {
  const CallHost({super.key, required this.router});

  final GoRouter router;

  @override
  ConsumerState<CallHost> createState() => _CallHostState();
}

class _CallHostState extends ConsumerState<CallHost> {
  ChildBackButtonDispatcher? _back;

  @override
  void initState() {
    super.initState();
    final root = widget.router.backButtonDispatcher;
    if (root is RootBackButtonDispatcher) {
      _back = root.createChildBackButtonDispatcher()..addCallback(_onBack);
    }
  }

  /// Back with the call full screen: shrink it, once the phone's unlocked
  /// if it's locked (while it rings in, back does nothing: answer or
  /// decline).
  Future<bool> _onBack() async {
    final session = ref.read(callSessionProvider);
    if (session == null || ref.read(callMinimizedProvider)) return false;
    unawaited(() async {
      if (!await CallPlatform.unlock() || !mounted) return;
      if (ref.read(callSessionProvider) != session) return;
      ref.read(callMinimizedProvider.notifier).set(true);
    }());
    return true;
  }

  @override
  void dispose() {
    _back?.removeCallback(_onBack);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(callSessionProvider);
    final minimized = ref.watch(callMinimizedProvider);
    // First in line for back while a call is on.
    if (session != null) _back?.takePriority();
    if (session == null) return const SizedBox.shrink();
    return CallPage(
      key: ObjectKey(session),
      callId: session.id,
      accepted: session.accepted,
      video: session.video,
      incoming: session.incoming,
      minimized: minimized,
      onClose: (row) {
        ref.read(callMinimizedProvider.notifier).set(false);
        ref.read(callSessionProvider.notifier).end(row);
      },
    );
  }
}
