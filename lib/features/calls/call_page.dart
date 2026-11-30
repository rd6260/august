import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/icons/v_icons.dart';
import '../../core/theme/v_colors.dart';
import '../../core/theme/v_text.dart';
import '../../core/widgets/v_buttons.dart';
import '../../core/widgets/v_glass.dart';
import '../../core/widgets/v_ink.dart';
import '../../core/widgets/v_page.dart';
import '../../core/widgets/v_surface.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../common/art.dart';
import '../common/avatar.dart';
import '../common/glass_dialog.dart';
import '../common/parts.dart';
import '../common/rotation.dart';
import '../../net/push.dart' show Push, declinedFile;
import '../../platform/call_platform.dart';
import '../../platform/data_home.dart';
import '../moments/moment_flight.dart';

/// [answering]: Accept was tapped on the ringing notification, and it's
/// connecting (no ringing stage first).
enum CallStage { calling, incoming, answering, connected }

/// Starts a call to the partner (K1). Its row is in the chat from now,
/// and says how it went when it ends (K5).
Future<void> startCall(
  BuildContext context,
  WidgetRef ref, {
  required bool video,
}) => _run(context, ref, video: video, incoming: false);

/// The partner is calling (K2). [accepted]: Accept on the ringing
/// notification opened August for call [callId]: it answers straight away.
Future<void> answerCall(
  BuildContext context,
  WidgetRef ref, {
  required bool video,
  String? callId,
  bool accepted = false,
}) => _run(
  context,
  ref,
  video: video,
  incoming: true,
  callId: callId,
  accepted: accepted,
);

Future<void> _run(
  BuildContext context,
  WidgetRef ref, {
  required bool video,
  required bool incoming,
  String? callId,
  bool accepted = false,
}) async {
  // Read through the app's container: the page that started the call may
  // be gone by the time it ends.
  final c = ProviderScope.containerOf(context, listen: false);
  // Ringing in on Neon, the call (and its row) has the caller's id, so
  // the row they send at the end lands on this one.
  final id =
      callId ??
      (incoming ? c.read(callLinkProvider)?.callId : null) ??
      'call${DateTime.now().microsecondsSinceEpoch}';
  final session = c
      .read(callSessionProvider.notifier)
      .start(id: id, video: video, incoming: incoming, accepted: accepted);
  if (session == null) {
    // One at a time: back to the call that's on.
    c.read(callMinimizedProvider.notifier).set(false);
    return;
  }
  c.read(callMinimizedProvider.notifier).set(false);
  c
      .read(messagesProvider.notifier)
      .callRow(
        id,
        CallBody(video: video, outcome: CallOutcome.ringing),
        fromMe: !incoming,
      );
  final row = await session.done.future;
  final messages = c.read(messagesProvider.notifier);
  if (row == null) return messages.delete(id);
  // On Neon the caller's phone sends the call's row for both of you.
  messages.callRow(
    id,
    row,
    fromMe: !incoming,
    send: !(incoming && c.read(onNeonProvider)),
  );
}

class CallPage extends ConsumerStatefulWidget {
  const CallPage({
    super.key,
    required this.video,
    this.incoming = false,
    this.accepted = false,
    this.callId,
    this.answersAfter = const Duration(seconds: 3),
    this.onClose,
    this.minimized = false,
  });

  final bool video;
  final bool incoming;

  /// Ringing in, and already accepted on the notification: it answers at
  /// once, with no ringing stage.
  final bool accepted;

  /// The call's id, and its row's in the chat (hosted: CallHost). Null:
  /// no row to keep going.
  final String? callId;

  /// Hosted over the app (CallHost): the call ended with this row. Null:
  /// a page of its own, popped with it.
  final void Function(CallBody? row)? onClose;

  /// Shrunk to its island, the app usable around it.
  final bool minimized;

  /// How long the mock partner takes to pick up.
  final Duration answersAfter;

  @override
  ConsumerState<CallPage> createState() => _CallPageState();
}

class _CallPageState extends ConsumerState<CallPage>
    with SingleTickerProviderStateMixin {
  late CallStage _stage = widget.incoming
      ? (widget.accepted ? CallStage.answering : CallStage.incoming)
      : CallStage.calling;
  late bool _video = widget.video;
  bool _muted = false;
  bool _cameraOff = false;

  /// Where it's heard (an [AudioOut] id); the speaker for video, the
  /// earpiece otherwise, until picked.
  late String _out = widget.video ? 'speaker' : 'earpiece';
  List<AudioOut> _outs = const [];

  /// The output list, or the moments, open over the controls.
  bool _picking = false;
  bool _moments = false;
  StreamSubscription<void>? _notifiedHangUp;
  StreamSubscription<String>? _notifiedChoice;
  Timer? _ringsOut;
  late final AppLifecycleListener _life = AppLifecycleListener(
    onResume: _declinedElsewhere,
  );

  /// Picks up the call ringing in.
  void _accept() {
    unawaited(Push.stopRinging());
    final link = _link;
    if (link == null) {
      _connect();
    } else {
      unawaited(link.answer());
    }
  }

  /// Accept or Decline on the ringing notification.
  void _chosen(String choice) {
    if (!mounted || _stage != CallStage.incoming) return;
    choice == 'accept' ? _accept() : _end();
  }

  /// Declined from the notification while August ran behind: stop
  /// ringing here too.
  Future<void> _declinedElsewhere() async {
    if (_stage != CallStage.incoming) return;
    try {
      final f = File('${(await DataHome.dir()).path}/$declinedFile');
      if (!f.existsSync()) return;
      await f.delete();
      if (mounted && _stage == CallStage.incoming) {
        _close(CallBody(video: _video, outcome: CallOutcome.missed));
      }
    } on Object {
      // No note: still ringing.
    }
  }

  bool _front = true;

  /// A video call's controls (and name, time) are showing: a tap on the
  /// video hides them, another brings them back.
  bool _chrome = true;
  Duration _length = Duration.zero;
  Timer? _clock;
  Timer? _answer;

  late final _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  )..repeat();

  /// The real call, on Neon; null runs the mock's timer.
  late final CallLink? _link = ref.read(callLinkProvider);
  StreamSubscription<CallUpdate>? _updates;
  bool _done = false;

  void _onUpdate(CallUpdate u) {
    if (!mounted) return;
    switch (u.phase) {
      case CallPhase.connected:
        if (_stage != CallStage.connected) _connect();
      case CallPhase.ended:
        _finish(u.why);
      case CallPhase.ringing || CallPhase.connecting:
        setState(() {});
    }
  }

  /// Closes the page with the call's row (K5).
  void _finish(CallEnd? why) {
    if (_done) return;
    _done = true;
    final outcome = _stage == CallStage.connected
        ? CallOutcome.answered
        : widget.incoming
        ? CallOutcome.missed
        : CallOutcome.noAnswer;
    _close(CallBody(video: _video, outcome: outcome, length: _length));
  }

  /// Leaves the call screen with [row] (hosted: the session ends).
  void _close(CallBody? row) {
    final close = widget.onClose;
    if (close != null) {
      _done = true;
      close(row);
      return;
    }
    Navigator.of(context).pop(row);
  }

  /// Shrinks the call, August around it: the phone unlocks first if it's
  /// locked (the call shows over the lock screen; the chat doesn't).
  Future<void> _minimize() async {
    if (widget.onClose == null) return;
    unawaited(HapticFeedback.selectionClick());
    if (!await CallPlatform.unlock() || !mounted) return;
    setState(() {
      _picking = false;
      _moments = false;
    });
    ref.read(callMinimizedProvider.notifier).set(true);
  }

  @override
  void didUpdateWidget(CallPage old) {
    super.didUpdateWidget(old);
    // Over the lock screen only full screen: shrunk, August around it
    // isn't for the lock screen.
    if (widget.minimized != old.minimized) {
      unawaited(CallPlatform.overLock(!widget.minimized));
    }
  }

  /// A connected video call, on Neon: it can float (CallOverlay.kt).
  bool get _videoOn => _video && _stage == CallStage.connected && _link != null;

  /// "Display over other apps" is on for August, so a minimised video
  /// call floats in its own window over everything (Telegram's way), in
  /// August and out of it, where you left it. Off: the island in August,
  /// and the ongoing notification out of it.
  bool _canFloat = false;

  /// The floating window is up (or on its way).
  bool _floating = false;

  /// It wouldn't come up this time it was minimised (why's in the log):
  /// the island till it's opened again, then another try.
  bool _floatFailed = false;

  /// Floating is off: the note saying why it's wanted, and how to turn
  /// it on, is up ([_FloatAsk]); and it's been up once this call.
  bool _floatAsk = false;
  bool _floatAsked = false;

  Future<void> _checkFloat() async {
    final can = await CallPlatform.canFloat();
    if (!mounted || can == _canFloat) return;
    setState(() => _canFloat = can);
  }

  /// Floats the call while it's minimised, or takes the window down.
  /// [minimized]: what it's about to be, before a frame says so.
  void _syncFloat({bool? minimized}) {
    final min = minimized ?? widget.minimized;
    if (!min) _floatFailed = false;
    final want = min && _videoOn && _canFloat && !_floatFailed;
    if (want == _floating) return;
    setState(() => _floating = want);
    if (!want) {
      unawaited(CallPlatform.unfloat());
      return;
    }
    final tracks = _link!.videoTracks();
    unawaited(
      CallPlatform.float(remote: tracks?.remote, local: tracks?.local).then((
        why,
      ) {
        if (why == null || !mounted) return;
        // Can't after all (not a question of permission): the island.
        debugPrint('Floating call window: $why');
        setState(() {
          _floating = false;
          _floatFailed = true;
        });
      }),
    );
  }

  /// A video call with floating off, as it connects (every call) or is
  /// minimised: the note on turning it on, once a call. The island
  /// meanwhile.
  Future<void> _offerFloat() async {
    if (!_videoOn || _canFloat || _floatAsked) return;
    // Asked fresh: it may have been turned on since.
    if (await CallPlatform.canFloat()) {
      if (mounted) setState(() => _canFloat = true);
      return;
    }
    if (_floatAsked || !mounted) return;
    setState(() {
      _floatAsked = true;
      _floatAsk = true;
    });
  }

  /// From the note: to Settings (checked again on the way back).
  void _openFloatSettings() {
    setState(() => _floatAsk = false);
    unawaited(CallPlatform.askToFloat());
  }

  /// Leaving August with the video call full screen: it floats, as if
  /// minimised, and stays so when you come back.
  void _leaving() {
    if (!_videoOn || !_canFloat || _floating) return;
    if (!widget.minimized) {
      ref.read(callMinimizedProvider.notifier).set(true);
    }
    // Another try, even if it wouldn't come up in August just now; and
    // now: behind, August draws no frames to get there by.
    _floatFailed = false;
    _syncFloat(minimized: true);
  }

  late final AppLifecycleListener _away = AppLifecycleListener(
    onHide: _leaving,
    onResume: () => unawaited(_checkFloat()),
  );
  StreamSubscription<void>? _floatTaps;

  Future<void> _loadOutputs() async {
    final link = _link;
    final outs = link == null
        ? const [AudioOut('earpiece', ''), AudioOut('speaker', '')]
        : await link.outputs();
    if (!mounted) return;
    setState(() => _outs = outs);
  }

  /// Plays the call through [o].
  void _pick(AudioOut o) {
    HapticFeedback.selectionClick();
    setState(() {
      _out = o.id;
      _picking = false;
    });
    final link = _link;
    if (link != null) unawaited(link.output(o.id));
  }

  /// Opens the outputs, or with just the phone and the speaker, swaps.
  Future<void> _outputTap() async {
    await _loadOutputs();
    if (!mounted) return;
    if (_outs.length <= 2) {
      final other = _outs.firstWhere(
        (o) => o.id != _out,
        orElse: () => const AudioOut('speaker', ''),
      );
      _pick(other);
      return;
    }
    setState(() {
      _moments = false;
      _picking = !_picking;
    });
  }

  AudioOut get _current =>
      _outs.firstWhere((o) => o.id == _out, orElse: () => AudioOut(_out, ''));

  static VIcon _outIcon(AudioOut o) => switch (o.kind) {
    'speaker' => VIcon.speaker,
    'bluetooth' => VIcon.bluetooth,
    'headset' => VIcon.headphones,
    _ => VIcon.phone,
  };

  /// Sends [m] over the call (if it's off cooldown) and flies it here.
  void _send(VMoment m) {
    setState(() => _moments = false);
    if (ref.read(momentCooldownProvider.notifier).send(m)) {
      _fly(m);
    } else {
      HapticFeedback.heavyImpact();
    }
  }

  /// A moment flying over the call now.
  MomentArrival? _flight;
  late final InCall _inCall = ref.read(inCallProvider.notifier);

  /// Flies [m] over the call; each flight is its own, even the same moment
  /// twice running.
  void _fly(VMoment m) => setState(() => _flight = (moment: m, n: _flights++));
  var _flights = 0;

  @override
  void initState() {
    super.initState();
    Future.microtask(() => _inCall.set(true));
    _notifiedHangUp = CallPlatform.hangUp.listen((_) {
      if (mounted) _end();
    });
    _away; // listening from now
    unawaited(_checkFloat());
    _floatTaps = CallPlatform.floatTapped.listen((_) {
      if (mounted) ref.read(callMinimizedProvider.notifier).set(false);
    });
    final name = ref.read(pairingProvider).partner.name;
    if (widget.incoming) {
      // Ringing over the lock screen, waking it.
      unawaited(CallPlatform.overLock(true));
      _life; // listening from now
      // A note from an earlier call's Decline isn't about this one.
      unawaited(() async {
        try {
          final f = File('${(await DataHome.dir()).path}/$declinedFile');
          if (f.existsSync()) await f.delete();
        } on Object {
          // None.
        }
      }());
      if (widget.accepted) {
        // Answered on the notification: picks up now.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _accept();
        });
      } else {
        _notifiedChoice = Push.callChoices.stream.listen(_chosen);
        // August opened by the notification's Accept (or Decline).
        final early = Push.takeCallChoice();
        if (early != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) => _chosen(early));
        }
        // Unanswered, it rings out as theirs does.
        _ringsOut = Timer(const Duration(seconds: 45), () {
          if (mounted && _stage == CallStage.incoming) {
            _close(CallBody(video: _video, outcome: CallOutcome.missed));
          }
        });
      }
    } else {
      unawaited(CallPlatform.started(name: name, video: widget.video));
    }
    unawaited(_loadOutputs());
    final link = _link;
    if (link != null) {
      _updates = link.updates.listen(_onUpdate);
      // Opened by its notification: the offer may not be in yet.
      if (widget.callId case final id? when widget.incoming) link.expect(id);
      if (!widget.incoming) {
        unawaited(
          link.dial(
            video: widget.video,
            id: widget.callId ?? 'call${DateTime.now().microsecondsSinceEpoch}',
          ),
        );
      }
      return;
    }
    if (!widget.incoming) {
      final away = ref.read(pairingProvider).presence == Presence.away;
      _answer = Timer(widget.answersAfter, () {
        if (!mounted) return;
        if (away) {
          // Her August is closed: nobody picks up (K5).
          _close(CallBody(video: _video, outcome: CallOutcome.noAnswer));
        } else {
          _connect();
        }
      });
    }
  }

  @override
  void dispose() {
    final inCall = _inCall;
    Future.microtask(() => inCall.set(false));
    unawaited(_updates?.cancel());
    unawaited(_notifiedHangUp?.cancel());
    unawaited(_notifiedChoice?.cancel());
    unawaited(_floatTaps?.cancel());
    _away.dispose();
    if (_floating) unawaited(CallPlatform.unfloat());
    _ringsOut?.cancel();
    if (widget.incoming) _life.dispose();
    unawaited(Push.stopRinging());
    unawaited(CallPlatform.ended());
    // Leaving the page any other way still ends the call.
    if (!_done) unawaited(_link?.hangUp());
    _clock?.cancel();
    _answer?.cancel();
    _pulse.dispose();
    super.dispose();
  }

  void _connect() {
    HapticFeedback.mediumImpact();
    if (widget.incoming) {
      unawaited(
        CallPlatform.started(
          name: ref.read(pairingProvider).partner.name,
          video: _video,
        ),
      );
    }
    unawaited(CallPlatform.connected());
    // Whatever's plugged in or paired plays the call.
    unawaited(
      _loadOutputs().then((_) {
        final worn = _outs.where(
          (o) => o.kind == 'bluetooth' || o.kind == 'headset',
        );
        if (mounted && worn.isNotEmpty) _pick(worn.first);
      }),
    );
    setState(() => _stage = CallStage.connected);
    unawaited(_offerFloat());
    if (widget.callId case final id?) {
      ref
          .read(messagesProvider.notifier)
          .callRow(
            id,
            CallBody(video: _video, outcome: CallOutcome.live),
            fromMe: !widget.incoming,
          );
    }
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _length += const Duration(seconds: 1));
    });
  }

  void _end() {
    HapticFeedback.mediumImpact();
    final link = _link;
    if (link != null) {
      // The link reports "ended", which closes the page with its row.
      unawaited(link.hangUp());
      return;
    }
    _close(
      CallBody(
        video: _video,
        outcome: _stage == CallStage.connected
            ? CallOutcome.answered
            : CallOutcome.missed,
        length: _length,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // A hug (or any moment) from them during the call flies over it.
    ref.listen(incomingMomentProvider, (_, arrival) {
      if (arrival != null) _fly(arrival.moment);
    });
    ref.listen(callMinimizedProvider, (_, on) {
      if (on) unawaited(_offerFloat());
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncFloat();
    });
    final flight = _flight;
    final partner = ref.watch(pairingProvider).partner;
    // The chat's clean look throughout: outlines become soft fills.
    return VQuiet(
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (widget.minimized && _floating)
            // In its own window over everything (CallOverlay.kt).
            const SizedBox.shrink()
          else if (widget.minimized)
            _Island(
              video: _video && _stage == CallStage.connected,
              partner: partner,
              length: _stage == CallStage.connected ? _length : null,
              remote: _link?.remoteView(),
              local: _cameraOff ? null : _link?.localView(mirror: _front),
              onOpen: () {
                HapticFeedback.selectionClick();
                ref.read(callMinimizedProvider.notifier).set(false);
              },
              onEnd: _end,
            )
          else
            _body(context),
          if (flight != null)
            Positioned.fill(
              child: IgnorePointer(
                child: MomentFlight(
                  key: ValueKey(flight),
                  moment: flight.moment,
                  onDone: () {
                    if (mounted) setState(() => _flight = null);
                  },
                ),
              ),
            ),
          if (_floatAsk)
            _FloatAsk(
              onOpen: _openFloatSettings,
              onLater: () => setState(() => _floatAsk = false),
            ),
        ],
      ),
    );
  }

  /// The shrink button, top left (hosted calls only, not while ringing
  /// in).
  Widget _shrinkButton() => Semantics(
    button: true,
    label: 'Minimize call',
    child: VCircleButton(icon: VIcon.shrink, size: 44, onTap: _minimize),
  );

  /// Over the controls: where the call plays, picked from a list.
  Widget _outputsPanel() => VClearGlass(
    tint: _overVideo,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final o in _outs)
            Semantics(
              button: true,
              selected: o.id == _out,
              label: o.name,
              excludeSemantics: true,
              child: VTappable(
                onTap: () => _pick(o),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      VIconView(_outIcon(o), size: 20),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(
                          o.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: VText.inter(15, weight: 500),
                        ),
                      ),
                      if (o.id == _out) const VIconView(VIcon.check, size: 18),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );

  /// Over the controls: a moment to send.
  Widget _momentsStrip() => VClearGlass(
    radius: 999,
    tint: _overVideo,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final m in VMoment.values)
            Semantics(
              button: true,
              label: 'Send ${m.label}',
              excludeSemantics: true,
              child: VTappable(
                onTap: () => _send(m),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 4,
                  ),
                  child: Text(m.emoji, style: const TextStyle(fontSize: 30)),
                ),
              ),
            ),
        ],
      ),
    ),
  );

  /// Glass over a video is dark (the video is); over the wallpaper, the
  /// surface's.
  Color? get _overVideo => _stage == CallStage.connected && _video
      ? VColors.black.withValues(alpha: 0.35)
      : null;

  /// The open panel (outputs or moments), floating above [bottom].
  Widget? _panel(double bottom) {
    if (!_picking && !_moments) return null;
    return Positioned(
      left: 16,
      right: 16,
      bottom: bottom,
      child: Center(child: _picking ? _outputsPanel() : _momentsStrip()),
    );
  }

  Widget _body(BuildContext context) {
    final partner = ref.watch(pairingProvider).partner;
    if (_stage == CallStage.connected && _video) {
      // Video turns with the phone (landscape where it helps).
      final panel = _panel(MediaQuery.paddingOf(context).bottom + 130);
      return AllowRotation(
        child: _VideoCall(
          partner: partner,
          length: _length,
          muted: _muted,
          cameraOff: _cameraOff,
          front: _front,
          output: _outIcon(_current),
          outputLabel: _current.name,
          onOutput: () => unawaited(_outputTap()),
          onMoment: () => setState(() {
            _picking = false;
            _moments = !_moments;
          }),
          onShrink: widget.onClose == null ? null : _minimize,
          panel: panel,
          remote: _link?.remoteView(),
          local: _cameraOff ? null : _link?.localView(mirror: _front),
          onFlip: () {
            setState(() => _front = !_front);
            unawaited(_link?.flip());
          },
          onMute: () {
            setState(() => _muted = !_muted);
            _link?.mute(_muted);
          },
          onCamera: () {
            setState(() => _cameraOff = !_cameraOff);
            _link?.cameraOff(_cameraOff);
          },
          onEnd: _end,
          chrome: _chrome,
          onToggle: () => setState(() {
            _chrome = !_chrome;
            if (!_chrome) {
              _picking = false;
              _moments = false;
            }
          }),
        ),
      );
    }
    final panel = _panel(MediaQuery.paddingOf(context).bottom + 270);
    return Stack(
      fit: StackFit.expand,
      children: [
        const VVeil(),
        if (widget.onClose != null && _stage != CallStage.incoming)
          Positioned(
            left: 16,
            top: MediaQuery.paddingOf(context).top + 8,
            child: _shrinkButton(),
          ),
        SafeArea(
          child: Column(
            children: [
              const SizedBox(height: 64),
              switch (_stage) {
                CallStage.calling => _calling(partner),
                CallStage.incoming => _incoming(partner),
                CallStage.answering => _answering(partner),
                CallStage.connected => _voice(partner),
              },
              const Spacer(),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                child: VClearGlass(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 22, 16, 18),
                    child: switch (_stage) {
                      CallStage.calling => Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          _Control(
                            VIcon.micOff,
                            _muted ? 'Muted' : 'Mute',
                            on: _muted,
                            onTap: () {
                              setState(() => _muted = !_muted);
                              _link?.mute(_muted);
                            },
                          ),
                          const SizedBox(width: 34),
                          _Control(
                            VIcon.phone,
                            'End',
                            on: true,
                            end: true,
                            onTap: _end,
                          ),
                          const SizedBox(width: 34),
                          _Control(
                            _outIcon(_current),
                            _current.name,
                            on: _out != 'earpiece',
                            onTap: () => unawaited(_outputTap()),
                          ),
                        ],
                      ),
                      CallStage.incoming => Row(
                        mainAxisAlignment: MainAxisAlignment.spaceAround,
                        children: [
                          _Control(
                            VIcon.phone,
                            'Decline',
                            size: 72,
                            end: true,
                            onTap: _end,
                          ),
                          _Control(
                            _video ? VIcon.video : VIcon.phone,
                            'Accept',
                            size: 72,
                            on: true,
                            onTap: _accept,
                          ),
                        ],
                      ),
                      CallStage.answering || CallStage.connected => _grid(),
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
        ?panel,
      ],
    );
  }

  Widget _rings(Widget child, {bool dashed = false}) => SizedBox.square(
    dimension: 220,
    child: Stack(
      alignment: Alignment.center,
      children: [
        for (final offset in [0.0, 0.5])
          AnimatedBuilder(
            animation: _pulse,
            builder: (context, c) {
              final t = (_pulse.value + offset) % 1;
              return Opacity(
                opacity: (0.9 * (1 - t)).clamp(0.0, 1.0),
                child: Transform.scale(scale: 0.7 + 0.6 * t, child: c),
              );
            },
            child: VOutlined(
              radius: 110,
              outline: dashed ? VOutline.dashed : VOutline.solid,
              color: VInk.of(context).withValues(alpha: 0.35),
              quietable: false,
              child: const SizedBox.expand(),
            ),
          ),
        child,
      ],
    ),
  );

  TextStyle get _eyebrow =>
      VText.eyebrow.copyWith(color: VInk.of(context).withValues(alpha: 0.6));

  Widget _calling(Person p) => Column(
    children: [
      Text(_video ? 'VIDEO CALL' : 'VOICE CALL', style: _eyebrow),
      const SizedBox(height: 10),
      _rings(Avatar(p, size: 130), dashed: true),
      const SizedBox(height: 10),
      Text(p.name, style: VText.doto(44, weight: 900, height: 1)),
      const SizedBox(height: 10),
      Text('Ringing…', style: _quiet(15)),
    ],
  );

  TextStyle _quiet(double size) =>
      VText.inter(size)
          .copyWith(color: VInk.of(context).withValues(alpha: 0.7));

  Widget _incoming(Person p) => Column(
    children: [
      Text(
        '${_video ? 'VIDEO' : 'VOICE'} CALL · DIRECT AND ENCRYPTED',
        style: _eyebrow,
      ),
      const SizedBox(height: 10),
      _rings(Avatar(p, size: 130, filled: true)),
      const SizedBox(height: 10),
      Text(p.name, style: VText.doto(44, weight: 900, height: 1)),
      const SizedBox(height: 10),
      Text('is calling you', style: _quiet(15)),
      const SizedBox(height: 16),
      VPill(
        'Reply with a message',
        style: VText.inter(13, weight: 500),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        onTap: () =>
            _close(CallBody(video: _video, outcome: CallOutcome.missed)),
      ),
    ],
  );

  /// Answered on the notification, connecting: the call as it will be,
  /// with "Connecting…" where the time goes.
  Widget _answering(Person p) => Column(
    children: [
      const SizedBox(height: 10),
      Avatar(p, size: 110),
      const SizedBox(height: 16),
      Text(p.name, style: VText.doto(36, weight: 900, height: 1)),
      const SizedBox(height: 18),
      SizedBox(
        height: 52,
        child: Center(child: Text('Connecting…', style: _quiet(17))),
      ),
      const SizedBox(height: 10),
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const VIconView(VIcon.lock, size: 15),
          const SizedBox(width: 6),
          Text('Direct, phone to phone · encrypted', style: _quiet(13)),
        ],
      ),
    ],
  );

  Widget _voice(Person p) => Column(
    children: [
      const SizedBox(height: 10),
      Avatar(p, size: 110),
      const SizedBox(height: 16),
      Text(p.name, style: VText.doto(36, weight: 900, height: 1)),
      const SizedBox(height: 18),
      Text(mss(_length), style: VText.doto(52, weight: 900, height: 1)),
      const SizedBox(height: 10),
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const VIconView(VIcon.lock, size: 15),
          const SizedBox(width: 6),
          Text('Direct, phone to phone · encrypted', style: _quiet(13)),
        ],
      ),
      const SizedBox(height: 12),
      const _Signal(level: 3),
    ],
  );

  Widget _grid() {
    const hug = VMoment.hug;
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
            _Control(
              VIcon.micOff,
              _muted ? 'Muted' : 'Mute',
              on: _muted,
              onTap: () {
                setState(() => _muted = !_muted);
                _link?.mute(_muted);
              },
            ),
            _Control(
              _outIcon(_current),
              _current.name,
              on: _out != 'earpiece',
              onTap: () => unawaited(_outputTap()),
            ),
            _Control(
              VIcon.video,
              'Video',
              onTap: () => setState(() => _video = true),
            ),
          ],
        ),
        const SizedBox(height: 22),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
            _Control(
              VIcon.hug,
              'Moments',
              tint: hug.color,
              emoji: hug.emoji,
              onTap: () => setState(() {
                _picking = false;
                _moments = !_moments;
              }),
            ),
            _Control(VIcon.phone, 'End', on: true, end: true, onTap: _end),
            // To the chat, the call carrying on in its island.
            _Control(
              VIcon.chat,
              'Chat',
              onTap: widget.onClose == null ? _end : _minimize,
            ),
          ],
        ),
      ],
    );
  }
}

/// A round call control with its label under it.
class _Control extends StatelessWidget {
  const _Control(
    this.icon,
    this.label, {
    required this.onTap,
    this.on = false,
    this.end = false,
    this.size = 64,
    this.tint,
    this.emoji,
  });

  final VIcon icon;
  final String label;
  final VoidCallback onTap;

  /// Filled with ink.
  final bool on;

  /// The hang-up handset, turned down.
  final bool end;
  final double size;
  final Color? tint;
  final String? emoji;

  @override
  Widget build(BuildContext context) {
    final ink = VInk.of(context);
    final paper = VInk.surfaceOf(context);
    Widget glyph = emoji != null
        ? Text(emoji!, style: const TextStyle(fontSize: 26, height: 1))
        : VIconView(icon, size: 24, color: on ? paper : ink);
    if (end) glyph = Transform.rotate(angle: 2.36, child: glyph);
    // The chat's plus menu: soft circles, no outlines; on is ink.
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: VTappable(
        onTap: onTap,
        child: Column(
          children: [
            SizedBox.square(
              dimension: size,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: tint ?? (on ? ink : ink.withValues(alpha: 0.1)),
                ),
                child: Center(child: glyph),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              label,
              style: VText.inter(
                12,
                weight: 500,
              ).copyWith(color: ink.withValues(alpha: 0.8)),
            ),
          ],
        ),
      ),
    );
  }
}

/// A round button on the video's dark glass: a soft white circle, or
/// white when [on].
class _Soft extends StatelessWidget {
  const _Soft({
    required this.icon,
    required this.size,
    required this.onTap,
    this.on = false,
  });

  final VIcon icon;
  final double size;
  final VoidCallback onTap;
  final bool on;

  @override
  Widget build(BuildContext context) {
    final ink = VInk.of(context);
    return VTappable(
      onTap: onTap,
      child: SizedBox.square(
        dimension: size,
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: on ? ink : ink.withValues(alpha: 0.14),
          ),
          child: Center(
            child: VIconView(
              icon,
              size: size / 2,
              color: on ? VColors.onColor(ink) : ink,
            ),
          ),
        ),
      ),
    );
  }
}

/// Connection strength: four bars, the last outlined when weaker.
class _Signal extends StatelessWidget {
  const _Signal({required this.level});

  final int level;

  @override
  Widget build(BuildContext context) {
    final ink = VInk.of(context);
    return Semantics(
      label: 'Connection $level of 4',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 0; i < 4; i++) ...[
            if (i > 0) const SizedBox(width: 3),
            Container(
              width: 4,
              height: 6.0 + i * 5.5,
              decoration: BoxDecoration(
                color: i < level ? ink : null,
                border: i < level ? null : Border.all(color: ink),
                borderRadius: BorderRadius.circular(1),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// K4: always dark, it's video. Her picture fills the screen (stand-in art
/// until WebRTC arrives in Phase 4), yours sits top right.
class _VideoCall extends StatelessWidget {
  const _VideoCall({
    required this.partner,
    required this.length,
    required this.muted,
    required this.cameraOff,
    required this.front,
    required this.onFlip,
    required this.onMute,
    required this.onCamera,
    required this.onEnd,
    required this.output,
    required this.outputLabel,
    required this.onOutput,
    required this.onMoment,
    required this.chrome,
    required this.onToggle,
    this.onShrink,
    this.panel,
    this.remote,
    this.local,
  });

  /// Where it's heard: its icon and name, and a tap to change it.
  final VIcon output;
  final String outputLabel;
  final VoidCallback onOutput;
  final VoidCallback onMoment;

  /// Shrinks the call to its island (hosted calls).
  final VoidCallback? onShrink;

  /// The controls, name and time are showing; a tap on the video
  /// toggles them.
  final bool chrome;
  final VoidCallback onToggle;

  /// The outputs or the moments, open over the controls.
  final Widget? panel;

  /// The live pictures on a real call; stand-in art otherwise.
  final Widget? remote;
  final Widget? local;
  final Person partner;
  final Duration length;
  final bool muted;
  final bool cameraOff;
  final bool front;
  final VoidCallback onFlip;
  final VoidCallback onMute;
  final VoidCallback onCamera;
  final VoidCallback onEnd;

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    final top = pad.top;
    final bottom = pad.bottom;
    // In landscape the controls stand in a column down the right side.
    final wide = isLandscape(context);
    // Faded out (and not tappable) while hidden.
    Widget shown(Widget child) => IgnorePointer(
      ignoring: !chrome,
      child: AnimatedOpacity(
        opacity: chrome ? 1 : 0,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
        child: child,
      ),
    );
    const b = 46.0;
    final buttons = <Widget>[
      Semantics(
        button: true,
        label: 'Flip camera',
        child: _Soft(icon: VIcon.swapCamera, size: b, onTap: onFlip),
      ),
      Semantics(
        button: true,
        label: muted ? 'Unmute' : 'Mute',
        child: _Soft(icon: VIcon.micOff, size: b, on: muted, onTap: onMute),
      ),
      Semantics(
        button: true,
        label: outputLabel,
        child: _Soft(icon: output, size: b, onTap: onOutput),
      ),
      Semantics(
        button: true,
        label: cameraOff ? 'Camera on' : 'Camera off',
        child: _Soft(
          icon: VIcon.video,
          size: b,
          on: cameraOff,
          onTap: onCamera,
        ),
      ),
      Semantics(
        button: true,
        label: 'Moments',
        excludeSemantics: true,
        child: VTappable(
          onTap: onMoment,
          child: Container(
            width: b,
            height: b,
            decoration: BoxDecoration(
              color: VMoment.hug.color,
              shape: BoxShape.circle,
            ),
            child: Center(
              child: Text(
                VMoment.hug.emoji,
                style: const TextStyle(fontSize: 22, height: 1),
              ),
            ),
          ),
        ),
      ),
      Semantics(
        button: true,
        label: 'End call',
        child: VTappable(
          onTap: onEnd,
          child: Container(
            width: b,
            height: b,
            decoration: const BoxDecoration(
              color: VColors.white,
              shape: BoxShape.circle,
            ),
            child: Center(
              child: Transform.rotate(
                angle: 2.36,
                child: const VIconView(
                  VIcon.phone,
                  size: 24,
                  color: VColors.black,
                ),
              ),
            ),
          ),
        ),
      ),
    ];
    return VInkScope(
      ink: VColors.white,
      child: ColoredBox(
        color: VColors.black,
        child: Stack(
          fit: StackFit.expand,
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onToggle,
              child:
                  remote ??
                  const ArtBox(
                    art: 0,
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                  ),
            ),
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: top + 110,
              child: shown(
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        VColors.black.withValues(alpha: 0.55),
                        VColors.transparent,
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 14,
              top: top + 12,
              child: shown(
                VClearGlass(
                  radius: 999,
                  tint: VColors.black.withValues(alpha: 0.3),
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      onShrink == null ? 16 : 5,
                      5,
                      18,
                      5,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (onShrink case final shrink?) ...[
                          Semantics(
                            button: true,
                            label: 'Minimize call',
                            child: _Soft(
                              icon: VIcon.shrink,
                              size: 38,
                              onTap: shrink,
                            ),
                          ),
                          const SizedBox(width: 10),
                        ],
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              partner.name,
                              style: VText.doto(17, weight: 700, height: 1.1),
                            ),
                            Text(
                              mss(length),
                              style: VText.doto(13).copyWith(
                                color: VColors.white.withValues(alpha: 0.75),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              right: wide ? 112 + pad.right : 16,
              top: top + 12,
              width: wide ? 150 : 104,
              height: wide ? 104 : 150,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: [
                    BoxShadow(
                      color: VColors.black.withValues(alpha: 0.25),
                      blurRadius: 24,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: cameraOff
                      ? const ColoredBox(
                          color: VColors.black,
                          child: Center(
                            child: VIconView(VIcon.video, size: 22),
                          ),
                        )
                      : local ?? ArtBox(art: front ? 4 : 5),
                ),
              ),
            ),
            Positioned(
              left: wide ? null : 14,
              right: wide ? 14 + pad.right : 14,
              top: wide ? 16 : null,
              bottom: wide ? 16 : bottom + 30,
              width: wide ? 76 : null,
              child: shown(
                VClearGlass(
                  radius: 42,
                  tint: VColors.black.withValues(alpha: 0.35),
                  child: SizedBox(
                    height: wide ? null : 76,
                    child: Padding(
                      padding: wide
                          ? const EdgeInsets.symmetric(vertical: 10)
                          : const EdgeInsets.symmetric(horizontal: 12),
                      child: Flex(
                        direction: wide ? Axis.vertical : Axis.horizontal,
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: buttons,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            ?panel,
          ],
        ),
      ),
    );
  }
}

/// Floating is off: why a video call wants it (to stay on screen, over
/// other apps, when you leave August), and how to turn it on. Over the
/// call itself, not a page of the app's: the call is over the app.
class _FloatAsk extends StatelessWidget {
  const _FloatAsk({required this.onOpen, required this.onLater});

  final VoidCallback onOpen;
  final VoidCallback onLater;

  static const _steps = [
    'Tap Open settings.',
    'Find August, if there\'s a list.',
    'Turn on "Allow display over other apps".',
    'Come back here: the call is where you left it.',
  ];

  @override
  Widget build(BuildContext context) {
    final ink = VInk.of(context);
    return GlassDialog(
      title: 'Keep the call outside August',
      no: 'Not now',
      yes: 'Open settings',
      onNo: onLater,
      onYes: onOpen,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'For the video call to stay on screen when you leave August, '
            'floating over your other apps, August needs "Display over '
            'other apps".',
          ),
          const SizedBox(height: 16),
          for (final (i, step) in _steps.indexed)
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

/// The two of you side by side: them on the left, you on the right.
class _TwoUp extends StatelessWidget {
  const _TwoUp({required this.remote, required this.local});

  final Widget? remote;
  final Widget? local;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Expanded(
        child: ClipRect(
          child:
              remote ??
              const ArtBox(
                art: 0,
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
        ),
      ),
      const SizedBox(width: 2),
      Expanded(
        child: ClipRect(
          child:
              local ??
              const ColoredBox(
                color: VColors.black,
                child: Center(
                  child: VIconView(VIcon.video, size: 18, color: VColors.white),
                ),
              ),
        ),
      ),
    ],
  );
}

/// The call shrunk, the app usable around it: a card you can drag to any
/// side. A voice call shows who and how long, and an end button; a video
/// call floats in its own window instead (CallOverlay.kt), and only
/// shows the two of you here when it can't: no buttons, pinch it bigger
/// or smaller. A tap opens the call again.
class _Island extends StatefulWidget {
  const _Island({
    required this.video,
    required this.partner,
    required this.onOpen,
    required this.onEnd,
    this.length,
    this.remote,
    this.local,
  });

  final bool video;
  final Person partner;
  final Duration? length;
  final Widget? remote;
  final Widget? local;
  final VoidCallback onOpen;
  final VoidCallback onEnd;

  @override
  State<_Island> createState() => _IslandState();
}

class _IslandState extends State<_Island> {
  /// Where it sits, from the top left; null until it's first moved.
  Offset? _at;
  bool _dragging = false;

  /// A video call's size, pinched (1: as it starts).
  double _scale = 1;
  double _scaleAtStart = 1;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final pad = MediaQuery.paddingOf(context);
    final w = widget.video ? 216.0 * _scale : 196.0;
    final h = widget.video ? 136.0 * _scale : 60.0;
    final minY = pad.top + 8;
    final maxY = size.height - pad.bottom - h - 100;
    // To start: the right side, a quarter of the way down, over what's
    // being read rather than the controls at the top and bottom.
    final at = _at ?? Offset(size.width - w - 12, size.height * 0.24);
    return AnimatedPositioned(
      duration: _dragging ? Duration.zero : const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      left: at.dx,
      top: at.dy.clamp(minY, maxY < minY ? minY : maxY),
      width: w,
      height: h,
      child: GestureDetector(
        onTap: widget.onOpen,
        // One finger drags; two pinch a video call bigger or smaller,
        // about its middle.
        onScaleStart: (_) => setState(() {
          _dragging = true;
          _at = at;
          _scaleAtStart = _scale;
        }),
        onScaleUpdate: (d) => setState(() {
          if (widget.video && d.pointerCount > 1) {
            final next = (_scaleAtStart * d.scale).clamp(0.6, 1.8);
            final grow = Offset(
              216.0 * (next - _scale),
              136.0 * (next - _scale),
            );
            _scale = next;
            _at = _at! - grow / 2;
          } else {
            _at = _at! + d.focalPointDelta;
          }
        }),
        onScaleEnd: (_) => setState(() {
          _dragging = false;
          // To the nearer side.
          final left = _at!.dx + w / 2 < size.width / 2;
          _at = Offset(
            left ? 12 : size.width - w - 12,
            _at!.dy.clamp(minY, maxY < minY ? minY : maxY),
          );
        }),
        child: Semantics(
          button: true,
          label: 'Back to the call',
          child: widget.video ? _video() : _voice(context),
        ),
      ),
    );
  }

  Widget _endButton(double size) => Semantics(
    button: true,
    label: 'End',
    child: VTappable(
      onTap: widget.onEnd,
      child: Container(
        width: size,
        height: size,
        decoration: const BoxDecoration(
          color: VColors.white,
          shape: BoxShape.circle,
        ),
        child: Center(
          child: Transform.rotate(
            angle: 2.36,
            child: VIconView(
              VIcon.phone,
              size: size * 0.5,
              color: VColors.black,
            ),
          ),
        ),
      ),
    ),
  );

  Widget _video() => DecoratedBox(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(20),
      boxShadow: [
        BoxShadow(
          color: VColors.black.withValues(alpha: 0.35),
          blurRadius: 18,
          offset: const Offset(0, 6),
        ),
      ],
    ),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: ColoredBox(
        color: VColors.black,
        child: _TwoUp(remote: widget.remote, local: widget.local),
      ),
    ),
  );

  Widget _voice(BuildContext context) {
    final length = widget.length;
    return VClearGlass(
      radius: 30,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
        child: Row(
          children: [
            ExcludeSemantics(child: Avatar(widget.partner, size: 44)),
            const SizedBox(width: 10),
            Expanded(
              child: ExcludeSemantics(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.partner.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: VText.inter(13, weight: 600),
                    ),
                    Text(
                      length == null ? 'Ringing…' : mss(length),
                      style: length == null
                          ? VText.inter(12)
                          : VText.doto(14, weight: 700),
                    ),
                  ],
                ),
              ),
            ),
            _endButton(40),
          ],
        ),
      ),
    );
  }
}
