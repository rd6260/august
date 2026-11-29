import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:video_player/video_player.dart';

/// A round video note's file in its circle: still on its first frame, and
/// playing (with sound) while [playing].
class RoundPlayer extends StatefulWidget {
  const RoundPlayer(
    this.path, {
    super.key,
    required this.playing,
    this.progress,
    this.onEnded,
  });

  final String path;
  final bool playing;

  /// Set to how far through it is (0–1) as it plays, for its ring.
  final ValueNotifier<double>? progress;

  /// It played to the end.
  final VoidCallback? onEnded;

  @override
  State<RoundPlayer> createState() => _RoundPlayerState();
}

class _RoundPlayerState extends State<RoundPlayer> {
  late final VideoPlayerController _c = VideoPlayerController.file(
    File(widget.path),
  );

  /// Told [RoundPlayer.onEnded] for this play already.
  var _ended = false;

  void _report() {
    final v = _c.value;
    if (!v.isInitialized || v.duration == Duration.zero) return;
    widget.progress?.value =
        (v.position.inMilliseconds / v.duration.inMilliseconds).clamp(0.0, 1.0);
    if (widget.playing &&
        !_ended &&
        v.position >= v.duration - const Duration(milliseconds: 80)) {
      _ended = true;
      widget.onEnded?.call();
    }
  }

  @override
  void initState() {
    super.initState();
    _c.addListener(_report);
    _c.initialize().then((_) {
      if (!mounted) return;
      setState(() {});
      if (widget.playing) _c.play();
    }, onError: (Object _) {});
  }

  @override
  void didUpdateWidget(RoundPlayer old) {
    super.didUpdateWidget(old);
    if (!_c.value.isInitialized || old.playing == widget.playing) return;
    if (widget.playing) {
      _ended = false;
      _c
        ..seekTo(Duration.zero)
        ..play();
    } else {
      // Back to its first frame, as it sits in the chat.
      _c
        ..pause()
        ..seekTo(Duration.zero);
    }
  }

  @override
  void dispose() {
    _c.removeListener(_report);
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_c.value.isInitialized) return const SizedBox.expand();
    return FittedBox(
      fit: BoxFit.cover,
      clipBehavior: Clip.hardEdge,
      child: SizedBox(
        width: _c.value.size.width,
        height: _c.value.size.height,
        child: VideoPlayer(_c),
      ),
    );
  }
}

/// A real video's first frame, filling its box (the bubble's poster). The
/// stand-in art shows until the file is on the phone.
class VideoFrame extends StatefulWidget {
  const VideoFrame(this.path, {super.key, this.onAspect});

  final String path;

  /// Told the video's real shape (width / height) once it's read.
  final ValueChanged<double>? onAspect;

  @override
  State<VideoFrame> createState() => _VideoFrameState();
}

class _VideoFrameState extends State<VideoFrame> {
  late final VideoPlayerController _c = VideoPlayerController.file(
    File(widget.path),
  );

  @override
  void initState() {
    super.initState();
    _c.initialize().then((_) async {
      // Some decoders (Android's, often) draw nothing until a frame is
      // asked for: seek to the start so the first frame shows.
      await _c.seekTo(Duration.zero);
      if (!mounted) return;
      setState(() {});
      final a = _c.value.aspectRatio;
      if (a > 0 && a.isFinite) widget.onAspect?.call(a);
    }, onError: (Object _) {});
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_c.value.isInitialized) return const SizedBox.expand();
    return SizedBox.expand(
      child: FittedBox(
        fit: BoxFit.cover,
        clipBehavior: Clip.hardEdge,
        child: SizedBox(
          width: _c.value.size.width,
          height: _c.value.size.height,
          child: VideoPlayer(_c),
        ),
      ),
    );
  }
}
