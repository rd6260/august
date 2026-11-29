import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/icons/v_icons.dart';
import '../../core/theme/v_colors.dart';
import '../../core/theme/v_palette.dart';
import '../../core/theme/v_text.dart';
import '../../core/widgets/v_buttons.dart';
import '../../core/widgets/v_glass.dart';
import '../../core/widgets/v_ink.dart';
import '../../core/widgets/v_page.dart';
import '../../core/widgets/v_progress.dart';
import '../../core/widgets/v_surface.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../common/art.dart';
import '../common/overlay.dart';
import '../common/parts.dart';
import '../common/lyrics_view.dart';
import '../common/skeleton.dart';
import '../stickers/tray.dart';

/// Music: search YouTube (C27), then pick 15 seconds (C28). Returns the
/// clip to send.
Future<Body?> pickSong(BuildContext context) =>
    pushPage<Body>(context, (_) => const MusicSearchPage());

class MusicSearchPage extends ConsumerStatefulWidget {
  const MusicSearchPage({super.key});

  @override
  ConsumerState<MusicSearchPage> createState() => _MusicSearchPageState();
}

class _MusicSearchPageState extends ConsumerState<MusicSearchPage> {
  final _search = TextEditingController();
  var _query = '';
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _changed(String q) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), () {
      if (mounted) setState(() => _query = q);
    });
  }

  Future<void> _open(Song s) async {
    final clip = await pushPage<Body>(context, (_) => RangePickerPage(song: s));
    if (clip != null && mounted) Navigator.of(context).pop(clip);
  }

  @override
  Widget build(BuildContext context) {
    final results = _query.trim().isEmpty
        ? null
        : ref.watch(songSearchProvider(_query));
    // The chat's look: a glass back button, a soft search pill, and the
    // results on a glass card, over the dimmed wallpaper.
    return VQuiet(
      child: Stack(
        fit: StackFit.expand,
        children: [
          const VVeil(),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _Header(
                    title: 'Music',
                    onBack: () => Navigator.of(context).pop(),
                  ),
                  const SizedBox(height: 16),
                  SearchPill(
                    controller: _search,
                    placeholder: 'Search songs',
                    autofocus: true,
                    quiet: true,
                    onChanged: _changed,
                  ),
                  const SizedBox(height: 14),
                  Expanded(
                    child: results == null
                        ? const _Hint(
                            icon: VIcon.music,
                            title: 'Find a song',
                            body:
                                'Search YouTube, then pick 15 seconds of it '
                                'to send.',
                          )
                        : results.when(
                            loading: () => const _Card(
                              children: [
                                _SkeletonRow(),
                                _SkeletonRow(),
                                _SkeletonRow(),
                              ],
                            ),
                            error: (_, _) => const _Hint(
                              icon: VIcon.warning,
                              title: "YouTube isn't answering",
                              body: 'Check the connection and try again.',
                            ),
                            data: (songs) => songs.isEmpty
                                ? _Hint(
                                    icon: VIcon.search,
                                    title: 'Nothing for "$_query"',
                                    body:
                                        'Check the spelling, or try fewer '
                                        'words.',
                                  )
                                : ListView(
                                    padding: const EdgeInsets.only(bottom: 24),
                                    children: [
                                      _Card(
                                        children: [
                                          for (final s in songs)
                                            _SongRow(s, onTap: () => _open(s)),
                                        ],
                                      ),
                                      const SizedBox(height: 10),
                                      Padding(
                                        padding: const EdgeInsets.only(left: 6),
                                        child: Text(
                                          "From YouTube. You'll pick 15 "
                                          'seconds next.',
                                          style: VText.secondary,
                                        ),
                                      ),
                                    ],
                                  ),
                          ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A page's top: the glass back button, then its title in the dot face.
class _Header extends StatelessWidget {
  const _Header({required this.title, required this.onBack, this.sub});

  final String title;
  final String? sub;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Semantics(
        button: true,
        label: 'Back',
        child: VCircleButton(icon: VIcon.back, size: 44, onTap: onBack),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: VText.doto(sub == null ? 28 : 22, weight: 700),
            ),
            if (sub case final s?)
              Text(
                s,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: VText.secondary,
              ),
          ],
        ),
      ),
    ],
  );
}

/// The chat's glass card, holding rows with faint lines between them.
class _Card extends StatelessWidget {
  const _Card({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final ink = VInk.of(context);
    return Align(
      alignment: Alignment.topCenter,
      child: VGlass(
        radius: 22,
        tint: VPalette.of(context).glassCard,
        border: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (i, c) in children.indexed) ...[
              if (i > 0)
                Padding(
                  padding: const EdgeInsets.only(left: 76),
                  child: SizedBox(
                    height: 0.5,
                    width: double.infinity,
                    child: ColoredBox(color: ink.withValues(alpha: 0.12)),
                  ),
                ),
              c,
            ],
          ],
        ),
      ),
    );
  }
}

/// Nothing to list yet (or nothing found): an icon and a line or two, on
/// a glass card.
class _Hint extends StatelessWidget {
  const _Hint({required this.icon, required this.title, required this.body});

  final VIcon icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final ink = VInk.of(context);
    return Align(
      alignment: Alignment.topCenter,
      child: VGlass(
        radius: 22,
        tint: VPalette.of(context).glassCard,
        border: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 22, 20, 22),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: ink.withValues(alpha: 0.08),
                ),
                child: Center(child: VIconView(icon, size: 22)),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(title, style: VText.rowTitle),
                    const SizedBox(height: 2),
                    Text(body, style: VText.secondary),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SongRow extends StatelessWidget {
  const _SongRow(this.s, {required this.onTap});

  final Song s;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: '${s.title} by ${s.artist}',
    child: VTappable(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 16, 10),
        child: Row(
          children: [
            ArtBox(
              art: s.art,
              url: s.thumb,
              width: 52,
              height: 52,
              radius: BorderRadius.circular(12),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    s.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: VText.inter(15, weight: 600),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    s.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: VText.secondary,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Text(mss(s.length), style: VText.doto(14, weight: 700)),
          ],
        ),
      ),
    ),
  );
}

/// A song row still loading: the same shape, in skeletons.
class _SkeletonRow extends StatelessWidget {
  const _SkeletonRow();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.fromLTRB(12, 10, 16, 10),
    child: Row(
      children: [
        SizedBox.square(
          dimension: 52,
          child: Skeleton(radius: BorderRadius.all(Radius.circular(12))),
        ),
        SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FractionallySizedBox(
                widthFactor: 0.7,
                child: SizedBox(
                  height: 12,
                  child: Skeleton(radius: BorderRadius.all(Radius.circular(6))),
                ),
              ),
              SizedBox(height: 8),
              FractionallySizedBox(
                widthFactor: 0.4,
                child: SizedBox(
                  height: 10,
                  child: Skeleton(radius: BorderRadius.all(Radius.circular(5))),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// C28: drag the waveform under a 15 s window, preview, send.
class RangePickerPage extends ConsumerStatefulWidget {
  const RangePickerPage({super.key, required this.song});

  final Song song;

  @override
  ConsumerState<RangePickerPage> createState() => _RangePickerPageState();
}

class _RangePickerPageState extends ConsumerState<RangePickerPage> {
  static const _clip = Duration(seconds: 15);

  /// Pixels per second of song.
  static const _pps = 13.0;

  late final _scroll = ScrollController(initialScrollOffset: 41 * _pps);
  Duration _start = const Duration(seconds: 41);
  bool _playing = false;

  /// Finding and loading the song before any sound.
  bool _loading = false;

  /// How far into the clip the preview is.
  Duration _elapsed = Duration.zero;
  Timer? _stop;

  /// Two bars a second.
  late final List<double> _wave = () {
    final r = math.Random(widget.song.videoId.hashCode);
    final halves = widget.song.length.inSeconds * 2;
    return [
      for (var i = 0; i < halves; i++)
        0.15 +
            0.85 *
                (0.5 + 0.5 * math.sin(i / 14)) *
                (0.4 + 0.6 * r.nextDouble()),
    ];
  }();

  @override
  void initState() {
    super.initState();
    // Opened on a song: it plays straight away, from the chosen start.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_playing) _preview();
    });
    _scroll.addListener(() {
      final last = math.max(0, widget.song.length.inSeconds - _clip.inSeconds);
      final s = (_scroll.offset / _pps).round().clamp(0, last).toInt();
      if (s != _start.inSeconds) {
        HapticFeedback.selectionClick();
        // A new start: the preview playing the old one stops.
        if (_playing) _preview();
        setState(() => _start = Duration(seconds: s));
      }
    });
  }

  /// The wave came to rest: the 15 s now chosen preview by themselves
  /// (once the song is known to play here).
  /// Snapping into place: the scroll that causes ends too, and is
  /// ignored.
  var _snapping = false;

  void _settled() {
    if (!mounted || _snapping) return;
    // After this frame, not inside the scroll's own notice (a jump there
    // doesn't take, and only notifies again).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      // Snapped to the whole second it shows (a few pixels at most), so
      // the window's edge, the first lit bar and the start time all
      // agree; then it plays.
      final exact = _start.inSeconds * _pps;
      if ((_scroll.offset - exact).abs() > 0.5) {
        _snapping = true;
        _scroll.jumpTo(exact);
        _snapping = false;
      }
      if (!_playing) _preview();
    });
  }

  @override
  void dispose() {
    _stop?.cancel();
    if (_playing) unawaited(_player?.stop());
    _scroll.dispose();
    super.dispose();
  }

  late final SongPlayer? _player = ref.read(songPlayerProvider);

  void _preview() {
    _stop?.cancel();
    final player = _player;
    final on = !_playing;
    setState(() {
      _playing = on;
      _loading = on;
      _elapsed = Duration.zero;
    });
    void done() {
      _stop?.cancel();
      if (mounted) {
        setState(() {
          _playing = false;
          _loading = false;
          _elapsed = Duration.zero;
        });
      }
    }

    void tick(Duration e) {
      if (mounted && _playing) {
        setState(() {
          _loading = false;
          _elapsed = e;
        });
      }
    }

    if (player != null) {
      // The real clip, from YouTube.
      if (!on) {
        unawaited(player.stop());
        return;
      }
      unawaited(player.play(widget.song, _start, onTick: tick, onDone: done));
      return;
    }
    if (!on) return;
    // The mock: a short load, then a clock.
    _stop = Timer.periodic(const Duration(milliseconds: 100), (t) {
      final e = Duration(milliseconds: (t.tick - 8) * 100);
      if (e >= _clip) {
        done();
      } else if (!e.isNegative) {
        tick(e);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final partner = ref.watch(pairingProvider).partner.name;
    final lyrics = ref.watch(lyricsProvider(widget.song)).value;
    final width = MediaQuery.sizeOf(context).width - 32; // the card's
    return VQuiet(
      child: Stack(
        fit: StackFit.expand,
        children: [
          const VVeil(),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
              child: Column(
                children: [
                  _Header(
                    title: widget.song.title,
                    sub: widget.song.artist,
                    onBack: () => Navigator.of(context).pop(),
                  ),
                  const Spacer(),
                  // The cover, lifted a little off the page; smaller when
                  // there are lyrics to show under it.
                  DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(28),
                      boxShadow: [
                        BoxShadow(
                          color: VColors.black.withValues(alpha: 0.35),
                          blurRadius: 30,
                          offset: const Offset(0, 12),
                        ),
                      ],
                    ),
                    child: ArtBox(
                      art: widget.song.art,
                      url: widget.song.thumb,
                      width: lyrics == null ? 220 : 150,
                      height: lyrics == null ? 220 : 150,
                      radius: BorderRadius.circular(lyrics == null ? 28 : 22),
                    ),
                  ),
                  // The words at the chosen 15 s, moving with the preview.
                  if (lyrics != null) ...[
                    const SizedBox(height: 22),
                    SizedBox(
                      height: 52,
                      child: LyricsView(
                        lyrics,
                        at: _playing && !_loading ? _start + _elapsed : _start,
                      ),
                    ),
                  ],
                  const Spacer(),
                  // The 15 s, chosen on a glass card.
                  _RangeCard(
                    wave: _wave,
                    scroll: _scroll,
                    start: _start,
                    clip: _clip,
                    pps: _pps,
                    width: width,
                    played: _playing && !_loading
                        ? (_elapsed.inMilliseconds / _clip.inMilliseconds)
                              .clamp(0.0, 1.0)
                        : null,
                    status: _loading
                        ? 'Loading the song…'
                        : _playing
                        ? 'Previewing · ${mss(_elapsed)} / 0:15'
                        : 'Drag the wave to choose',
                    onSettled: _settled,
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Semantics(
                        button: true,
                        label: _playing ? 'Stop preview' : 'Play preview',
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            VCircleButton(
                              icon: _playing ? VIcon.pause : VIcon.play,
                              size: 54,
                              onTap: _preview,
                            ),
                            if (_loading)
                              const IgnorePointer(
                                child: VSpinner(size: 54, strokeWidth: 2.5),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: VButton.primary(
                          'Send to $partner',
                          onPressed: () =>
                              Navigator.of(context)
                                  .pop(MusicBody(widget.song, start: _start)),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The 15 s chooser: the chosen range as its heading, then the song's
/// wave scrolling under a fixed window with grips on its edges (outside
/// it, the wave is faint), and a line of status. Previewing, the bars in
/// the window fill in as the clip plays.
class _RangeCard extends StatelessWidget {
  const _RangeCard({
    required this.wave,
    required this.scroll,
    required this.start,
    required this.clip,
    required this.pps,
    required this.width,
    required this.played,
    required this.status,
    required this.onSettled,
  });

  /// Two bars a second.
  final List<double> wave;
  final ScrollController scroll;
  final Duration start;
  final Duration clip;

  /// Pixels per second.
  final double pps;

  /// The card's width.
  final double width;

  /// How far the preview is through the window, 0–1 (null: not playing).
  final double? played;
  final String status;
  final VoidCallback onSettled;

  @override
  Widget build(BuildContext context) {
    final ink = VInk.of(context);
    final window = clip.inSeconds * pps;
    final side = (width - window) / 2;
    return VGlass(
      radius: 24,
      tint: VPalette.of(context).glassCard,
      border: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Column(
          children: [
            // The range, in the dot face.
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  '${mss(start)} – ${mss(start + clip)}',
                  style: VText.doto(18, weight: 700),
                ),
                const SizedBox(width: 8),
                Text('15 s', style: VText.secondary),
              ],
            ),
            const SizedBox(height: 14),
            SizedBox(
              height: 64,
              child: Stack(
                children: [
                  // The bars drawn solid, then shaded by where they are: faint
                  // outside the window, bright inside it; previewing, bright
                  // up to how far it's got (a smooth edge, between bars and
                  // all) and dimmer past it.
                  TweenAnimationBuilder<double>(
                    tween: Tween(end: played ?? 1),
                    duration: Duration(milliseconds: played == null ? 0 : 260),
                    builder: (context, p, child) => ShaderMask(
                      blendMode: BlendMode.dstIn,
                      shaderCallback: (r) {
                        final a = side / r.width;
                        final b = (side + window * p) / r.width;
                        final c = (side + window) / r.width;
                        final faint = ink.withValues(alpha: 0.22);
                        final lit = ink.withValues(alpha: 0.95);
                        final waiting = ink.withValues(alpha: 0.42);
                        return LinearGradient(
                          colors: [
                            faint,
                            faint,
                            lit,
                            lit,
                            waiting,
                            waiting,
                            faint,
                            faint,
                          ],
                          stops: [0, a, a, b, b, c, c, 1],
                        ).createShader(r);
                      },
                      child: child,
                    ),
                    child: NotificationListener<ScrollEndNotification>(
                      // Let go and it settles: the new 15 s play by
                      // themselves.
                      onNotification: (_) {
                        onSettled();
                        return false;
                      },
                      child: ListView.builder(
                        controller: scroll,
                        scrollDirection: Axis.horizontal,
                        padding: EdgeInsets.symmetric(horizontal: side),
                        itemCount: wave.length,
                        // Half a second a bar, at the window's scale.
                        itemExtent: pps / 2,
                        itemBuilder: (context, i) => Center(
                          child: Container(
                            width: 3,
                            height: 6 + wave[i] * 46,
                            decoration: BoxDecoration(
                              color: ink,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  // The window: a soft frame, grips on its edges.
                  Positioned(
                    left: side - 6,
                    width: window + 12,
                    top: 0,
                    bottom: 0,
                    child: IgnorePointer(
                      child: Stack(
                        children: [
                          Positioned.fill(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: ink.withValues(alpha: 0.06),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: ink.withValues(alpha: 0.5),
                                  width: 1.5,
                                ),
                              ),
                            ),
                          ),
                          for (final a in [
                            Alignment.centerLeft,
                            Alignment.centerRight,
                          ])
                            Align(
                              alignment: a,
                              child: Container(
                                width: 4,
                                height: 22,
                                decoration: BoxDecoration(
                                  color: ink,
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Text(status, style: VText.secondary),
          ],
        ),
      ),
    );
  }
}
