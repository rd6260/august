import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:video_player/video_player.dart';
import 'package:flutter/widgets.dart';

import '../../core/icons/v_icons.dart';
import '../../core/theme/v_colors.dart';
import '../../core/theme/v_text.dart';
import '../../core/widgets/v_buttons.dart';
import '../../core/widgets/v_ink.dart';
import '../../core/widgets/v_progress.dart';
import '../../core/widgets/v_surface.dart';
import '../../data/models.dart';
import '../common/drop_menu.dart';
import '../common/video_frame.dart';
import '../common/parts.dart';
import '../common/rotation.dart';
import '../common/toast.dart';
import '../common/glass_dialog.dart';

/// One item the viewer can show, with who sent it and when.
class ViewerItem {
  const ViewerItem({
    required this.media,
    required this.from,
    required this.at,
    this.message,
  });

  final Media media;
  final String from;
  final DateTime at;

  /// The message it came in, for Reply.
  final Message? message;

  bool get video => media.duration != null;
}

/// Every photo and video in [messages], oldest first.
List<ViewerItem> viewerItems(
  List<Message> messages, {
  required String partner,
}) => [
  for (final m in messages)
    ...switch (m.body) {
          PhotoBody(:final photos) => photos,
          VideoBody(:final video) => [video],
          RoundVideoBody(:final video) => [video],
          _ => const <Media>[],
        }
        .where((media) => !media.gone)
        .map(
          (media) => ViewerItem(
            media: media,
            from: m.fromMe ? 'You' : partner,
            at: m.at,
            message: m,
          ),
        ),
];

/// The media viewer (C21): full screen on the page colour, swipe between
/// every photo and video in the chat, pinch to zoom, a video's seek bar,
/// and a ⋯ menu: Show in chat, Reply, Save, Share, Delete.
class MediaViewer extends StatefulWidget {
  const MediaViewer({
    super.key,
    required this.items,
    required this.start,
    this.onReply,
    this.onReveal,
    this.onDelete,
    this.autoplay = false,
  });

  /// Delete: the photo or video goes from this phone (its message
  /// stays, saying so).
  final void Function(ViewerItem item)? onDelete;

  final List<ViewerItem> items;
  final int start;

  /// Each video plays as it comes on screen: the one it opens on, and
  /// any swiped to (from Space).
  final bool autoplay;
  final void Function(ViewerItem item)? onReply;

  /// Show in chat: the viewer closes and the chat goes to the message.
  final void Function(ViewerItem item)? onReveal;

  @override
  State<MediaViewer> createState() => _MediaViewerState();
}

class _MediaViewerState extends State<MediaViewer> {
  /// What's left to swipe through (Delete takes one out).
  late final _items = [...widget.items];
  late final _page = PageController(initialPage: widget.start);
  late int _at = widget.start;
  bool _playing = false;
  double _position = 0;
  Timer? _clock;

  /// The real video on screen, when its file is on the phone.
  VideoPlayerController? _video;

  /// Each video's real shape, by media id, once read from its file: what
  /// it's shown at, so nothing is stretched (the shape kept with the
  /// message can be wrong, a round video's especially).
  final _aspects = <String, double>{};

  double _aspectOf(int i) {
    final it = _items[i];
    final v = _video;
    if (i == _at && v != null && v.value.isInitialized) {
      final a = v.value.aspectRatio;
      if (a > 0 && a.isFinite) return a;
    }
    return _aspects[it.media.id] ?? it.media.aspect;
  }

  @override
  void initState() {
    super.initState();
    _zoom.addListener(_onZoom);
    if (widget.autoplay && _items[widget.start].video) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_playing) unawaited(_toggle());
      });
    }
  }

  @override
  void dispose() {
    _zoom.dispose();
    _clock?.cancel();
    _video?.dispose();
    _page.dispose();
    super.dispose();
  }

  void _dropVideo() {
    final v = _video;
    _video = null;
    unawaited(v?.dispose());
  }

  /// The player for the video on screen, made (and loaded) the first time
  /// it's wanted. Null when it can't play here.
  Future<VideoPlayerController?> _player(String path) async {
    final had = _video;
    if (had != null) return had;
    final v = _video = VideoPlayerController.file(File(path));
    try {
      await v.initialize();
    } on Object {
      if (_video == v) _video = null;
      unawaited(v.dispose());
      if (mounted) showToast(context, "This video can't play here");
      return null;
    }
    v.addListener(() {
      if (!mounted || _video != v) return;
      final d = v.value.duration.inMilliseconds;
      final ended = d > 0 && v.value.position.inMilliseconds >= d - 50;
      setState(() {
        _playing = v.value.isPlaying && !ended;
        _position = d == 0 ? 0 : v.value.position.inMilliseconds / d;
        if (ended) _position = 1;
      });
    });
    return v;
  }

  /// Where a drag on the seek bar is, while it's held: shown instead of
  /// the player's own position, which lags behind the seeks.
  double? _drag;
  DateTime _seekedAt = DateTime(0);

  /// Moves the video on screen to [f] (0–1) of the way through.
  Future<void> _seek(double f, {bool done = true}) async {
    final item = _items[_at];
    f = f.clamp(0.0, 1.0);
    setState(() => _drag = done ? null : f);
    final path = item.media.path;
    if (path == null) {
      // The mock's clock.
      setState(() => _position = f);
      return;
    }
    // While dragging, at most every 80 ms: the player can't keep up with
    // every pointer move.
    final now = DateTime.now();
    if (!done && now.difference(_seekedAt).inMilliseconds < 80) return;
    _seekedAt = now;
    final v = await _player(path);
    if (v == null || !mounted) return;
    await v.seekTo(v.value.duration * f);
    if (mounted && done) setState(() => _position = f);
  }

  Future<void> _toggle() async {
    final item = _items[_at];
    _clock?.cancel();
    final path = item.media.path;
    if (path != null) {
      final v = await _player(path);
      if (v == null) return;
      if (v.value.isPlaying) {
        await v.pause();
      } else {
        if (v.value.position >= v.value.duration) await v.seekTo(Duration.zero);
        await v.play();
      }
      return;
    }
    if (_playing) {
      setState(() => _playing = false);
      return;
    }
    final total = item.media.duration!.inMilliseconds;
    setState(() => _playing = true);
    _clock = Timer.periodic(const Duration(milliseconds: 100), (_) {
      setState(() {
        _position += 100 / total;
        if (_position >= 1) {
          _position = 0;
          _playing = false;
          _clock?.cancel();
        }
      });
    });
  }

  String _when(DateTime t) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final d = DateTime(t.year, t.month, t.day);
    final day = d == today
        ? 'Today'
        : today.difference(d).inDays == 1
        ? 'Yesterday'
        : '${t.day}/${t.month}';
    return '$day, ${hhmm(t)}';
  }

  Future<void> _menu(Rect anchor) async {
    final item = _items[_at];
    final pick = await showDropMenu<String>(
      context,
      anchor: anchor,
      // Lifted off the black and the video under it: a dark grey, nearly
      // solid, so the rows read over a busy frame.
      tint: Color.alphaBlend(
        VColors.white.withValues(alpha: 0.14),
        VColors.black,
      ).withValues(alpha: 0.95),
      items: [
        if (widget.onReveal != null && item.message != null)
          const DropItem('reveal', 'Show in chat', VIcon.chat),
        if (widget.onReply != null && item.message != null)
          const DropItem('reply', 'Reply', VIcon.reply),
        const DropItem('save', 'Save', VIcon.download),
        const DropItem('share', 'Share', VIcon.share),
        if (widget.onDelete != null && item.message != null)
          const DropItem('delete', 'Delete', VIcon.trash),
      ],
    );
    if (!mounted || pick == null) return;
    switch (pick) {
      case 'reveal':
        Navigator.of(context).pop();
        widget.onReveal?.call(item);
      case 'reply':
        Navigator.of(context).pop();
        widget.onReply?.call(item);
      case 'save':
        unawaited(_save(item));
      case 'share':
        unawaited(_share(item));
      case 'delete':
        unawaited(_delete(item));
    }
  }

  Future<void> _delete(ViewerItem item) async {
    final yes = await showGlassConfirm(
      context,
      title: item.video ? 'Delete video?' : 'Delete photo?',
      body:
          'It goes from this phone. The message stays in the chat, saying '
          'it was deleted; your person’s copy stays on theirs.',
      yes: 'Delete',
    );
    if (yes != true || !mounted) return;
    widget.onDelete?.call(item);
    unawaited(HapticFeedback.mediumImpact());
    if (_items.length == 1) {
      Navigator.of(context).pop();
      return;
    }
    // The next one along takes its place (the one before, at the end).
    _clock?.cancel();
    _zoom.value = Matrix4.identity();
    _dropVideo();
    final i = _items.indexOf(item);
    setState(() {
      _items.removeAt(i);
      _at = _at.clamp(0, _items.length - 1);
      _playing = false;
      _position = 0;
    });
    if (_page.hasClients) _page.jumpToPage(_at);
  }

  Widget _header(ViewerItem item) => Row(
    children: [
      VCircleButton(
        icon: VIcon.back,
        size: 44,
        onTap: () => Navigator.of(context).pop(),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(item.from, style: VText.inter(15, weight: 600)),
            Text(
              '${_when(item.at)} · ${_at + 1} of ${_items.length}',
              style: VText.secondary,
            ),
          ],
        ),
      ),
      Builder(
        builder: (b) => Semantics(
          label: 'More',
          child: VCircleButton(
            icon: VIcon.more,
            size: 44,
            onTap: () => unawaited(_menu(rectOf(b))),
          ),
        ),
      ),
    ],
  );

  /// The header and actions: a tap on the picture hides them, and another
  /// brings them back.
  bool _chrome = true;

  /// The photo on screen is zoomed: swiping to the next waits, so a drag
  /// moves the photo instead.
  bool _zoomed = false;
  final _zoom = TransformationController();
  TapDownDetails? _doubleTapAt;

  void _onZoom() {
    final zoomed = _zoom.value.getMaxScaleOnAxis() > 1.01;
    if (zoomed != _zoomed) setState(() => _zoomed = zoomed);
  }

  /// How far it's been dragged to close.
  double _pull = 0;

  void _dragEnd(DragEndDetails d) {
    if (_pull.abs() > 120 || d.velocity.pixelsPerSecond.dy.abs() > 900) {
      Navigator.of(context).pop();
    } else {
      setState(() => _pull = 0);
    }
  }

  /// Double-tap: 2.5× where you tapped, or back to fit.
  void _doubleTap() {
    if (_zoomed) {
      _zoom.value = Matrix4.identity();
      return;
    }
    final at = _doubleTapAt?.localPosition ?? Offset.zero;
    const k = 2.5;
    _zoom.value = Matrix4.identity()
      ..translateByDouble(-at.dx * (k - 1), -at.dy * (k - 1), 0, 1)
      ..scaleByDouble(k, k, 1, 1);
  }

  Widget _pages() => PageView.builder(
    controller: _page,
    physics: _zoomed
        ? const NeverScrollableScrollPhysics()
        : const PageScrollPhysics(),
    itemCount: _items.length,
    onPageChanged: (i) {
      _clock?.cancel();
      _zoom.value = Matrix4.identity();
      _dropVideo();
      setState(() {
        _at = i;
        _playing = false;
        _position = 0;
      });
      if (widget.autoplay && _items[i].video) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _at == i && !_playing) unawaited(_toggle());
        });
      }
    },
    itemBuilder: (context, i) {
      final it = _items[i];
      return GestureDetector(
        onTap: () => setState(() => _chrome = !_chrome),
        // Photos only: a double-tap listener makes every tap wait to rule
        // one out, which would hold up a video's play and pause.
        onDoubleTapDown: it.video ? null : (d) => _doubleTapAt = d,
        onDoubleTap: i == _at && !it.video ? _doubleTap : null,
        // Down (or up) and let go: closed. Zoomed, a drag moves the photo.
        onVerticalDragUpdate: _zoomed
            ? null
            : (d) => setState(() => _pull += d.delta.dy),
        onVerticalDragEnd: _zoomed ? null : _dragEnd,
        onVerticalDragCancel: () => setState(() => _pull = 0),
        child: InteractiveViewer(
          // Only the photo on screen zooms (one controller).
          transformationController: i == _at ? _zoom : null,
          minScale: 1,
          maxScale: 5,
          panEnabled: _zoomed,
          onInteractionUpdate: (_) => _onZoom(),
          onInteractionEnd: (_) => _onZoom(),
          child: Center(
            child: AspectRatio(
              aspectRatio: it.video ? _aspectOf(i) : it.media.aspect,
              child: _Still(
                path: it.video ? null : it.media.path,
                child: it.video
                    ? Stack(
                        fit: StackFit.expand,
                        children: [
                          if (i == _at && _video?.value.isInitialized == true)
                            VideoPlayer(_video!)
                          else if (it.media.path case final path?)
                            VideoFrame(
                              path,
                              onAspect: (a) {
                                if (_aspects[it.media.id] != a) {
                                  setState(() => _aspects[it.media.id] = a);
                                }
                              },
                            ),
                          Center(
                            // Hidden while it plays: a tap there brings the
                            // controls back instead of pausing.
                            child: IgnorePointer(
                              ignoring: _playing && i == _at && !_chrome,
                              child: Semantics(
                                button: true,
                                label: _playing && i == _at ? 'Pause' : 'Play',
                                child: VTappable(
                                  onTap: _toggle,
                                  // Playing: pause, shown with the rest of
                                  // the controls (a tap on the video brings
                                  // them back).
                                  child: AnimatedOpacity(
                                    duration: const Duration(milliseconds: 200),
                                    opacity: _playing && i == _at && !_chrome
                                        ? 0
                                        : 1,
                                    child: Container(
                                      width: 68,
                                      height: 68,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: VColors.black.withValues(
                                          alpha: 0.45,
                                        ),
                                      ),
                                      child: Center(
                                        child: VIconView(
                                          _playing && i == _at
                                              ? VIcon.pause
                                              : VIcon.play,
                                          size: 28,
                                          color: VColors.white,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      )
                    : null,
              ),
            ),
          ),
        ),
      );
    },
  );

  /// The video's time and seek bar: drag along it, or tap a point, to go
  /// there.
  Widget _scrubber(ViewerItem item) {
    final total = item.media.duration ?? Duration.zero;
    final at = _drag ?? _position;
    return Row(
      children: [
        Text(mss(total * at), style: VText.doto(13)),
        const SizedBox(width: 10),
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) {
              double f(Offset p) => p.dx / box.maxWidth;
              return Semantics(
                slider: true,
                label: 'Seek',
                value: '${(at * 100).round()}%',
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapUp: (d) => unawaited(_seek(f(d.localPosition))),
                  onHorizontalDragStart: (d) =>
                      unawaited(_seek(f(d.localPosition), done: false)),
                  onHorizontalDragUpdate: (d) =>
                      unawaited(_seek(f(d.localPosition), done: false)),
                  onHorizontalDragEnd: (_) =>
                      unawaited(_seek(_drag ?? _position)),
                  child: SizedBox(
                    height: 32,
                    child: Stack(
                      alignment: Alignment.centerLeft,
                      children: [
                        // The rest of it, faint, so the bar reads as a
                        // track to drag along.
                        Container(
                          height: _drag != null ? 6 : 4,
                          decoration: BoxDecoration(
                            color: VColors.white.withValues(alpha: 0.25),
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                        VBar(value: at, height: _drag != null ? 6 : 4),
                        Positioned(
                          left: (box.maxWidth * at - 7).clamp(
                            0.0,
                            box.maxWidth - 14,
                          ),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 120),
                            width: 14,
                            height: 14,
                            transform: Matrix4.diagonal3Values(
                              _drag != null ? 1.3 : 1,
                              _drag != null ? 1.3 : 1,
                              1,
                            ),
                            transformAlignment: Alignment.center,
                            decoration: const BoxDecoration(
                              shape: BoxShape.circle,
                              color: VColors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(width: 10),
        Text(mss(total), style: VText.doto(13)),
      ],
    );
  }

  /// Into the phone's gallery (Pictures/August, Movies/August); on the
  /// desktop, into Downloads.
  Future<void> _save(ViewerItem item) async {
    if (item.media.path == null) {
      showToast(context, "It isn't on this phone yet");
      return;
    }
    unawaited(HapticFeedback.selectionClick());
    final ok = await saveMedia([item]);
    if (mounted) showToast(context, ok ? 'Saved' : "Couldn't save it");
  }

  Future<void> _share(ViewerItem item) async {
    if (item.media.path == null) {
      showToast(context, "It isn't on this phone yet");
      return;
    }
    unawaited(HapticFeedback.selectionClick());
    await shareMedia([item]);
  }

  @override
  Widget build(BuildContext context) {
    final item = _items[_at];
    const fade = Duration(milliseconds: 200);
    // Full screen on black, whatever the theme: the picture edge to edge,
    // the header and actions floating over it on soft shades. Turning the
    // phone keeps the same layout.
    final top = Positioned(
      left: 0,
      right: 0,
      top: 0,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              VColors.black.withValues(alpha: 0.55),
              VColors.black.withValues(alpha: 0),
            ],
          ),
        ),
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
            child: _header(item),
          ),
        ),
      ),
    );
    final bottom = Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.bottomCenter,
            end: Alignment.topCenter,
            colors: [
              VColors.black.withValues(alpha: 0.55),
              VColors.black.withValues(alpha: 0),
            ],
          ),
        ),
        child: SafeArea(
          top: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 28, 16, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [if (item.video) _scrubber(item)],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    Widget chrome(Positioned p) => Positioned(
      left: p.left,
      right: p.right,
      top: p.top,
      bottom: p.bottom,
      child: IgnorePointer(
        ignoring: !_chrome,
        child: AnimatedOpacity(
          opacity: _chrome && _pull == 0 ? 1 : 0,
          duration: fade,
          child: p.child,
        ),
      ),
    );
    return AllowRotation(
      child: VQuiet(
        child: VInkScope(
          ink: VColors.white,
          child: ColoredBox(
            // Fades as it's dragged away, the chat showing through.
            color: VColors.black.withValues(
              alpha: (1 - _pull.abs() / 400).clamp(0.0, 1.0),
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                Transform.translate(offset: Offset(0, _pull), child: _pages()),
                chrome(top),
                // Only a video has anything down here: its seek bar.
                if (item.video) chrome(bottom),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A copy of [item]'s file named for what it is (files are kept without
/// an extension), for the gallery or another app.
Future<File> _named(ViewerItem item) async {
  final path = item.media.path!;
  final ext = item.video ? 'mp4' : _imageExt(path);
  return File(path).copy(
    '${(await getTemporaryDirectory()).path}/august-${item.media.id}.$ext',
  );
}

/// The image's real type from its first bytes.
String _imageExt(String path) {
  final head = File(path).openSync()..setPositionSync(0);
  final b = head.readSync(12);
  head.closeSync();
  if (b.length >= 3 && b[0] == 0xFF && b[1] == 0xD8) return 'jpeg';
  if (b.length >= 4 && b[0] == 0x89 && b[1] == 0x50) return 'png';
  if (b.length >= 12 && b[8] == 0x57 && b[9] == 0x45) return 'webp';
  if (b.length >= 3 && b[0] == 0x47 && b[1] == 0x49) return 'gif';
  return 'jpeg';
}

/// Saves [items] that are on this phone to the gallery (an "August"
/// album; Downloads on a computer). False if any couldn't be.
Future<bool> saveMedia(List<ViewerItem> items) async {
  try {
    if (Platform.isAndroid && !await Gal.hasPermission(toAlbum: true)) {
      await Gal.requestPermission(toAlbum: true);
    }
    for (final item in items) {
      if (item.media.path == null) continue;
      final named = await _named(item);
      if (Platform.isAndroid) {
        item.video
            ? await Gal.putVideo(named.path, album: 'August')
            : await Gal.putImage(named.path, album: 'August');
      } else {
        final dir =
            await getDownloadsDirectory() ??
            await getApplicationDocumentsDirectory();
        await named.copy('${dir.path}/${named.uri.pathSegments.last}');
      }
    }
    return true;
  } on Object {
    return false;
  }
}

/// Opens the share sheet with [items] that are on this phone.
Future<void> shareMedia(List<ViewerItem> items) async {
  final files = [
    for (final item in items)
      if (item.media.path != null)
        XFile(
          (await _named(item)).path,
          mimeType: item.video
              ? 'video/mp4'
              : 'image/${_imageExt(item.media.path!)}',
        ),
  ];
  if (files.isEmpty) return;
  await SharePlus.instance.share(ShareParams(files: files));
}

/// A photo at full size on the black, with nothing standing in for it:
/// the copy the chat already decoded shows at once (sharp enough at a
/// glance), and the full one fades in over it. A video's [child] sits on
/// top.
class _Still extends StatelessWidget {
  const _Still({this.path, this.child});

  final String? path;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final p = path;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (p != null) ...[
          Image(
            image: ResizeImage(FileImage(File(p)), width: 1080),
            fit: BoxFit.cover,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          ),
          Image(
            image: FileImage(File(p)),
            fit: BoxFit.cover,
            gaplessPlayback: true,
            frameBuilder: (context, img, frame, sync) => sync
                ? img
                : AnimatedOpacity(
                    opacity: frame == null ? 0 : 1,
                    duration: const Duration(milliseconds: 180),
                    curve: Curves.easeOut,
                    child: img,
                  ),
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          ),
        ],
        ?child,
      ],
    );
  }
}
