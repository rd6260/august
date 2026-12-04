import 'dart:async';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../data/providers.dart';
import 'api.dart';
import 'neon_backend.dart';
import 'wire.dart';

/// Calls phone to phone over WebRTC (K1–K4). Set-up travels as sealed
/// mail: the caller's offer rings the other phone, the answer connects,
/// and either side can decline or end. Each SDP waits for its ICE
/// candidates first, so two messages are enough to connect. Only public
/// STUN is used (no TURN server), so some networks can't connect.
///
/// A call that loses its connection (a blip, Wi-Fi to mobile data) isn't
/// over: it says "Connecting…" and the caller offers an ICE restart (new
/// candidates, for the network there is now) every few seconds, the other
/// phone answering each, until it's back or [holdFor] has gone by.
class NeonCalls implements CallLink {
  NeonCalls(this.b) {
    _signals = b.callSignals.stream.listen(_on);
  }

  final NeonBackend b;
  late final StreamSubscription<CallEnvelope> _signals;
  final _updates = StreamController<CallUpdate>.broadcast();

  static const _ice = {
    'iceServers': [
      {
        'urls': [
          'stun:stun.l.google.com:19302',
          'stun:stun1.l.google.com:19302',
        ],
      },
    ],
    'sdpSemantics': 'unified-plan',
  };

  /// How long a call rings before it's "no answer".
  static const ringFor = Duration(seconds: 45);

  /// How long a call that lost its connection keeps trying to get back.
  static const holdFor = Duration(seconds: 60);

  /// Between tries at reconnecting.
  static const retryEvery = Duration(seconds: 8);

  RTCPeerConnection? _pc;
  MediaStream? _local;
  final local = RTCVideoRenderer();
  final remote = RTCVideoRenderer();
  bool _renderers = false;

  String? _id;
  bool _video = false;
  CallEnvelope? _ringing;

  /// Ringing in by its notification, the offer not in yet ([expect]).
  String? _expected;
  Timer? _ringOut;
  bool _connected = false;

  /// We rang: we make the offers, a reconnect's too.
  bool _caller = false;

  /// Connected, then lost: finding the way back.
  bool _reconnecting = false;
  Timer? _giveUp;
  Timer? _retry;
  Timer? _nudge;

  /// Our last try at reconnecting (the caller's is its 'reoffer').
  int _try = 0;

  /// The other phone's: the newest 'reoffer' in, and the last answered.
  int _offered = 0;
  int _answered = 0;
  Future<void> _reanswers = Future.value();

  @override
  Stream<CallUpdate> get updates => _updates.stream;

  /// The partner's video has frames (tests).
  bool get receivingVideo => remote.videoWidth > 0;

  void _say(CallUpdate u) {
    if (!_updates.isClosed) _updates.add(u);
  }

  Future<void> _ensureRenderers() async {
    if (_renderers) return;
    await local.initialize();
    await remote.initialize();
    _renderers = true;
  }

  Future<RTCPeerConnection> _open({required bool video}) async {
    await _ensureRenderers();
    final pc = await createPeerConnection(_ice);
    // Ask for 720p at 30 fps: with no size, Android cameras start small,
    // and the picture on the other end was unwatchable.
    final stream = await navigator.mediaDevices.getUserMedia({
      'audio': {
        'echoCancellation': true,
        'noiseSuppression': true,
        'autoGainControl': true,
      },
      'video': video
          ? {
              'facingMode': 'user',
              'width': {'ideal': 1280},
              'height': {'ideal': 720},
              'frameRate': {'ideal': 30},
              'mandatory': {
                'minWidth': '640',
                'minHeight': '480',
                'minFrameRate': '24',
              },
            }
          : false,
    });
    _local = stream;
    local.srcObject = video ? stream : null;
    for (final t in stream.getTracks()) {
      final sender = await pc.addTrack(t, stream);
      if (t.kind == 'video') await _sharpen(sender);
    }
    pc.onTrack = (e) {
      if (e.streams.isNotEmpty) remote.srcObject = e.streams.first;
    };
    pc.onConnectionState = (s) {
      if (_pc != pc) return;
      switch (s) {
        case RTCPeerConnectionState.RTCPeerConnectionStateConnected:
          final back = _reconnecting;
          _back();
          if (!back) {
            _connected = true;
            // Again now it's negotiated: some encoders ignore it before.
            unawaited(() async {
              for (final s in await pc.getSenders()) {
                if (s.track?.kind == 'video') await _sharpen(s);
              }
            }());
            _ringOut?.cancel();
          }
          _say(const CallUpdate(CallPhase.connected));
        // Often a blip that mends itself; if not, it's restarted.
        case RTCPeerConnectionState.RTCPeerConnectionStateDisconnected
            when _connected:
          _lost();
        case RTCPeerConnectionState.RTCPeerConnectionStateFailed:
          if (_connected) {
            _lost(now: true);
          } else {
            unawaited(_close(CallEnd.failed, tell: true));
          }
        default:
          break;
      }
    };
    _pc = pc;
    return pc;
  }

  /// Up to 2.5 Mbps and 30 fps for our video, and when the network is
  /// tight, frames go before sharpness (WebRTC's defaults keep it small).
  Future<void> _sharpen(RTCRtpSender sender) async {
    try {
      final p = sender.parameters;
      final encodings = p.encodings;
      if (encodings == null || encodings.isEmpty) {
        p.encodings = [RTCRtpEncoding(maxBitrate: 2500000, maxFramerate: 30)];
      } else {
        for (final e in encodings) {
          e
            ..maxBitrate = 2500000
            ..maxFramerate = 30;
        }
      }
      p.degradationPreference = RTCDegradationPreference.MAINTAIN_RESOLUTION;
      await sender.setParameters(p);
    } on Object {
      // Not every platform takes these; the defaults still work.
    }
  }

  /// Sets the local description with [describe], then gives it once its
  /// candidates are in (or after 4 s). Listening from before it's set: a
  /// restart's gathering starts over, and the state from the last one
  /// still says "complete".
  Future<RTCSessionDescription> _gathered(
    RTCPeerConnection pc,
    Future<void> Function() describe,
  ) async {
    final done = Completer<void>();
    pc.onIceGatheringState = (s) {
      if (s == RTCIceGatheringState.RTCIceGatheringStateComplete &&
          !done.isCompleted) {
        done.complete();
      }
    };
    await describe();
    await done.future.timeout(const Duration(seconds: 4), onTimeout: () {});
    return (await pc.getLocalDescription())!;
  }

  /// The connection's gone mid-call: "Connecting…", and tries to get it
  /// back, [now] or in a moment (a blip often mends itself), till
  /// [holdFor] is up.
  void _lost({bool now = false}) {
    if (_pc == null) return;
    if (!_reconnecting) {
      _reconnecting = true;
      _say(const CallUpdate(CallPhase.reconnecting));
      _giveUp = Timer(holdFor, () {
        // Over here at once; telling them may wait on the network.
        final id = _id;
        unawaited(_close(CallEnd.failed));
        if (id != null) {
          unawaited(b.post(MailKind.call, CallEnvelope(op: 'end', id: id)));
        }
      });
      // The set-up's mail may be slow over a live socket that's finding
      // its own way back: look in the inbox as well.
      _nudge = Timer.periodic(
        const Duration(seconds: 2),
        (_) => b.wake?.call(),
      );
    }
    _retry?.cancel();
    _retry = Timer(
      now ? Duration.zero : const Duration(seconds: 2),
      () => unawaited(_tryAgain()),
    );
  }

  /// Connected again (or ended): no more tries.
  void _back() {
    _reconnecting = false;
    _giveUp?.cancel();
    _retry?.cancel();
    _nudge?.cancel();
  }

  /// One try at reconnecting, every [retryEvery] till it's back: the
  /// caller offers an ICE restart; the other phone asks it to.
  Future<void> _tryAgain() async {
    final pc = _pc;
    final id = _id;
    if (pc == null || id == null || !_reconnecting) return;
    final n = ++_try;
    // The next one's set now: a post can hang (up to 30 s) on a network
    // that's gone, and shouldn't hold it up once there's one again.
    _retry = Timer(retryEvery, () => unawaited(_tryAgain()));
    if (_caller) {
      await _reoffer(pc, id, n);
    } else {
      try {
        await b.post(MailKind.call, CallEnvelope(op: 'reconnect', id: id));
      } on Object {
        // The next try.
      }
    }
  }

  /// The caller's ICE restart, try [n]: an offer with fresh candidates.
  Future<void> _reoffer(RTCPeerConnection pc, String id, int n) async {
    try {
      await pc.restartIce();
      final offer = await _gathered(
        pc,
        () async => pc.setLocalDescription(await pc.createOffer()),
      );
      if (n != _try || _pc != pc) return;
      await b.post(
        MailKind.call,
        CallEnvelope(
          op: 'reoffer',
          id: id,
          video: _video,
          sdp: offer.sdp,
          sdpType: offer.type,
          n: n,
        ),
      );
    } on Object {
      // The next try.
    }
  }

  /// The other phone: answers the caller's restart [e], the newest only.
  Future<void> _reanswer(CallEnvelope e) async {
    final pc = _pc;
    final n = e.n ?? 0;
    if (pc == null || e.id != _id || n < _offered || n <= _answered) return;
    _answered = n;
    try {
      await pc.setRemoteDescription(
        RTCSessionDescription(e.sdp, e.sdpType ?? 'offer'),
      );
      final answer = await _gathered(
        pc,
        () async => pc.setLocalDescription(await pc.createAnswer()),
      );
      if (_pc != pc) return;
      await b.post(
        MailKind.call,
        CallEnvelope(
          op: 'reanswer',
          id: e.id,
          video: _video,
          sdp: answer.sdp,
          sdpType: answer.type,
          n: n,
        ),
      );
    } on Object {
      // The caller tries again.
    }
  }

  @override
  String? get callId => _id ?? _ringing?.id;

  @override
  void expect(String id) {
    if (_id == null && _ringing == null) _expected = id;
  }

  @override
  Future<void> dial({required bool video, required String id}) async {
    _id = id;
    _video = video;
    _caller = true;
    _connected = false;
    _say(const CallUpdate(CallPhase.ringing));
    // Rings the other phone now: small enough to ride in its push (the
    // offer, with its SDP and candidates, is too big to), and before the
    // candidates are gathered.
    unawaited(
      b.post(MailKind.call, CallEnvelope(op: 'ring', id: id, video: video)),
    );
    try {
      final pc = await _open(video: video);
      final offer = await _gathered(
        pc,
        () async => pc.setLocalDescription(await pc.createOffer()),
      );
      final sent = await b.post(
        MailKind.call,
        CallEnvelope(
          op: 'offer',
          id: _id!,
          video: video,
          sdp: offer.sdp,
          sdpType: offer.type,
        ),
      );
      if (!sent) return await _close(CallEnd.failed);
      _ringOut = Timer(ringFor, () => unawaited(_close(CallEnd.noAnswer)));
    } on Object {
      await _close(CallEnd.failed);
    }
  }

  @override
  Future<void> answer() async {
    // Accepted on the notification as August opened: the offer may still
    // be on its way (the push only rang; the inbox brings the offer).
    if (_ringing == null) {
      _say(const CallUpdate(CallPhase.connecting));
      try {
        await b.callSignals.stream
            .firstWhere((e) => e.op == 'offer')
            .timeout(const Duration(seconds: 20));
        // _on keeps it as _ringing, first in line.
        await Future<void>.delayed(Duration.zero);
      } on Object {
        // Never came.
      }
    }
    final offer = _ringing;
    if (offer == null) return _close(CallEnd.failed);
    _ringing = null;
    _id = offer.id;
    _video = offer.video;
    _caller = false;
    _say(const CallUpdate(CallPhase.connecting));
    try {
      final pc = await _open(video: offer.video);
      await pc.setRemoteDescription(
        RTCSessionDescription(offer.sdp, offer.sdpType ?? 'offer'),
      );
      final answer = await _gathered(
        pc,
        () async => pc.setLocalDescription(await pc.createAnswer()),
      );
      await b.post(
        MailKind.call,
        CallEnvelope(
          op: 'answer',
          id: offer.id,
          video: offer.video,
          sdp: answer.sdp,
          sdpType: answer.type,
        ),
      );
    } on Object {
      await _close(CallEnd.failed, tell: true);
    }
  }

  Future<void> _on(CallEnvelope e) async {
    switch (e.op) {
      case 'offer':
        // Ringing here; CallArrived opens the incoming call page.
        _ringing = e;
        _expected = null;
      case 'answer' when e.id == _id && _pc != null:
        _say(const CallUpdate(CallPhase.connecting));
        await _pc!.setRemoteDescription(
          RTCSessionDescription(e.sdp, e.sdpType ?? 'answer'),
        );
      // Reconnecting (see [_lost]).
      case 'reoffer' when e.id == _id && _pc != null && !_caller:
        _offered = max(_offered, e.n ?? 0);
        _reanswers = _reanswers.then((_) => _reanswer(e));
      case 'reanswer' when e.id == _id && _pc != null && _caller && e.n == _try:
        try {
          await _pc!.setRemoteDescription(
            RTCSessionDescription(e.sdp, e.sdpType ?? 'answer'),
          );
        } on Object {
          // The next try.
        }
      // The other phone lost us; we may not have noticed yet.
      case 'reconnect' when e.id == _id && _pc != null && _caller:
        if (!_reconnecting) {
          final pc = _pc!;
          unawaited(_reoffer(pc, e.id, ++_try));
        }
      case 'decline' when e.id == _id:
        await _close(CallEnd.declined);
      case 'end' when e.id == _id || e.id == _ringing?.id || e.id == _expected:
        _ringing = null;
        _expected = null;
        await _close(CallEnd.theyHungUp);
    }
  }

  @override
  Future<void> hangUp() async {
    final ringing = _ringing?.id ?? (_id == null ? _expected : null);
    if (ringing != null) {
      _ringing = null;
      _expected = null;
      await b.post(MailKind.call, CallEnvelope(op: 'decline', id: ringing));
      return _close(CallEnd.declined);
    }
    await _close(CallEnd.hungUp, tell: true);
  }

  Future<void> _close(CallEnd why, {bool tell = false}) async {
    final id = _id;
    if (tell && id != null) {
      await b.post(MailKind.call, CallEnvelope(op: 'end', id: id));
    }
    _ringOut?.cancel();
    _back();
    _try = _offered = _answered = 0;
    _id = null;
    _expected = null;
    final pc = _pc;
    _pc = null;
    for (final t in _local?.getTracks() ?? const <MediaStreamTrack>[]) {
      await t.stop();
    }
    await _local?.dispose();
    _local = null;
    if (_renderers) {
      local.srcObject = null;
      remote.srcObject = null;
    }
    await pc?.close();
    _connected = false;
    _say(CallUpdate(CallPhase.ended, why));
  }

  @override
  void mute(bool on) {
    for (final t in _local?.getAudioTracks() ?? const <MediaStreamTrack>[]) {
      t.enabled = !on;
    }
  }

  @override
  void cameraOff(bool off) {
    for (final t in _local?.getVideoTracks() ?? const <MediaStreamTrack>[]) {
      t.enabled = !off;
    }
  }

  @override
  Future<void> flip() async {
    final tracks = _local?.getVideoTracks() ?? const <MediaStreamTrack>[];
    if (tracks.isNotEmpty) await Helper.switchCamera(tracks.first);
  }

  @override
  void speaker(bool on) => unawaited(Helper.setSpeakerphoneOn(on));

  @override
  Future<List<AudioOut>> outputs() async {
    try {
      final seen = <String>{};
      return [
        for (final d in await Helper.audiooutputs)
          if (seen.add(d.deviceId)) AudioOut(d.deviceId, d.label),
      ];
    } on Object {
      return const [AudioOut('earpiece', ''), AudioOut('speaker', '')];
    }
  }

  @override
  Future<void> output(String id) async {
    try {
      await Helper.selectAudioOutput(id);
    } on Object {
      // Older Androids: the speaker switch is all there is.
      await Helper.setSpeakerphoneOn(id == 'speaker');
    }
  }

  @override
  Widget? remoteView() => _connected && _video
      ? RTCVideoView(
          remote,
          objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
        )
      : null;

  @override
  Widget? localView({bool mirror = true}) => _video && _local != null
      ? RTCVideoView(
          local,
          mirror: mirror,
          objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
        )
      : null;

  @override
  ({String? remote, String? local})? videoTracks() {
    if (!_video) return null;
    final them = remote.srcObject?.getVideoTracks().firstOrNull?.id;
    final me = _local?.getVideoTracks().firstOrNull?.id;
    if (them == null && me == null) return null;
    return (remote: them, local: me);
  }

  Future<void> dispose() async {
    await _signals.cancel();
    await _updates.close();
    if (_renderers) {
      await local.dispose();
      await remote.dispose();
    }
  }
}
