import 'dart:async';
import 'dart:io';

import 'package:just_audio/just_audio.dart';
import 'package:record/record.dart';

import '../data/providers.dart';
import 'neon_backend.dart';

/// Voice notes on the phone: AAC recordings in August's private storage,
/// played back with just_audio.
class PhoneVoice implements Voice {
  PhoneVoice(this.dir);

  final Directory dir;
  final _recorder = AudioRecorder();
  AudioPlayer? _player;
  StreamSubscription<PlayerState>? _state;
  StreamSubscription<Duration>? _position;
  void Function()? _onDone;

  @override
  Future<bool> start() async {
    if (!await _recorder.hasPermission()) return false;
    await dir.create(recursive: true);
    await _recorder.start(
      const RecordConfig(encoder: AudioEncoder.aacLc, bitRate: 64000),
      path: '${dir.path}/${NeonChatRepository.uuid()}.m4a',
    );
    return true;
  }

  // dBFS: about -60 is silence and 0 the loudest; mapped onto 0–1.
  @override
  Stream<double> get levels => _recorder
      .onAmplitudeChanged(const Duration(milliseconds: 100))
      .map((a) => ((a.current + 60) / 60).clamp(0.0, 1.0));

  @override
  Future<String?> stop() => _recorder.stop();

  @override
  Future<void> cancel() => _recorder.cancel();

  /// Which play is current: whatever an older one left running (a late
  /// stop, a position from the last play) is ignored.
  var _turn = 0;

  @override
  Future<void> play(
    String path, {
    Duration from = Duration.zero,
    void Function(Duration elapsed, Duration total)? onTick,
    void Function()? onDone,
  }) async {
    final turn = ++_turn;
    // The one before ends quietly (its own onDone, never this one's).
    final before = _onDone;
    _onDone = null;
    await _state?.cancel();
    await _position?.cancel();
    _state = null;
    _position = null;
    before?.call();
    final player = _player ??= AudioPlayer();
    await player.stop();
    if (turn != _turn) return;
    final total = await player.setFilePath(path) ?? Duration.zero;
    if (turn != _turn) return;
    if (from > Duration.zero) await player.seek(from);
    if (turn != _turn) return;
    _onDone = onDone;
    _state = player.playerStateStream.listen((s) {
      if (turn == _turn && s.processingState == ProcessingState.completed) {
        // The end, exactly: no jump from the last position to done.
        onTick?.call(total, total);
        _done();
      }
    });
    _position = player.positionStream.listen((p) {
      if (turn == _turn && player.playing) onTick?.call(p, total);
    });
    onTick?.call(from, total);
    unawaited(player.play());
  }

  @override
  Future<void> seek(Duration to) async => _player?.seek(to);

  void _done() {
    final f = _onDone;
    _onDone = null;
    f?.call();
  }

  @override
  Future<void> stopPlaying() async {
    // Taken now: a play started while this waits keeps its own.
    final turn = ++_turn;
    final f = _onDone;
    _onDone = null;
    final state = _state;
    final position = _position;
    _state = null;
    _position = null;
    await state?.cancel();
    await position?.cancel();
    if (turn == _turn) await _player?.stop();
    f?.call();
  }
}
