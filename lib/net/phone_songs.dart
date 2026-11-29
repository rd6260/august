import 'dart:async';

import 'package:just_audio/just_audio.dart';

import '../data/models.dart';
import '../data/providers.dart';
import '../data/repositories.dart';
import '../platform/youtube.dart';

/// Songs from YouTube (C27, C28): search, and 15 s clips played with
/// just_audio from the stream each phone finds for itself.
class YouTubeSongs implements MusicRepository, SongPlayer {
  final _player = AudioPlayer();
  final _streams = <String, Uri>{};
  StreamSubscription<PlayerState>? _state;
  StreamSubscription<Duration>? _position;
  void Function()? _onDone;

  @override
  Future<List<Song>> search(String query) async {
    if (query.trim().isEmpty) return const [];
    final found = await searchSongs(query.trim());
    return [
      for (final s in found.take(20))
        Song(
          videoId: s.id,
          title: s.title,
          artist: s.channel,
          length: s.length,
          art: s.id.codeUnits.fold(0, (a, b) => a + b) % 10,
          thumb: thumbnailUrl(s.id),
        ),
    ];
  }

  /// Which play is current: a stop or a load left over from an older one
  /// (the wave moved again) can't end or cut off the new one.
  var _turn = 0;

  @override
  Future<void> play(
    Song song,
    Duration start, {
    void Function(Duration elapsed)? onTick,
    void Function()? onDone,
  }) async {
    final turn = ++_turn;
    // The one before ends quietly, with its own onDone.
    final before = _onDone;
    _onDone = null;
    await _state?.cancel();
    await _position?.cancel();
    _state = null;
    _position = null;
    before?.call();
    await _player.stop();
    if (turn != _turn) return;
    _onDone = onDone;
    try {
      final url = _streams[song.videoId] ??= (await resolveAudio(song.videoId))
          .url;
      if (turn != _turn) return;
      _state = _player.playerStateStream.listen((s) {
        if (turn == _turn && s.processingState == ProcessingState.completed) {
          _done();
        }
      });
      // Load the whole stream and seek, rather than a clipping source:
      // some YouTube streams ignore the clip's start and play from 0:00.
      await _player.setAudioSource(
        AudioSource.uri(url),
        initialPosition: start,
      );
      if (turn != _turn) return;
      if ((_player.position - start).abs() > const Duration(seconds: 1)) {
        await _player.seek(start);
      }
      if (turn != _turn) return;
      final end = start + const Duration(seconds: 15);
      _position = _player.positionStream.listen((p) {
        if (turn != _turn) return;
        if (p >= end) {
          unawaited(stop());
        } else if (_player.playing &&
            _player.processingState == ProcessingState.ready) {
          // Sound is coming: past loading.
          onTick?.call(p - start < Duration.zero ? Duration.zero : p - start);
        }
      });
      unawaited(_player.play());
    } on Object {
      _streams.remove(song.videoId); // maybe expired: find it afresh next time
      if (turn == _turn) _done();
    }
  }

  void _done() {
    final f = _onDone;
    _onDone = null;
    f?.call();
  }

  /// A clip is playing (tests).
  bool get playing => _player.playing;

  @override
  Future<void> stop() async {
    // Taken now: a play started while this waits keeps its own.
    final turn = ++_turn;
    final f = _onDone;
    _onDone = null;
    final position = _position;
    final state = _state;
    _position = null;
    _state = null;
    await position?.cancel();
    await state?.cancel();
    if (turn == _turn) await _player.stop();
    f?.call();
  }
}
