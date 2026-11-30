import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/icons/v_icons.dart';
import '../../core/theme/v_colors.dart';
import '../../core/theme/v_text.dart';
import '../../core/widgets/v_buttons.dart';
import '../../core/widgets/v_glass.dart';
import '../../core/widgets/v_surface.dart';
import '../../core/widgets/v_ink.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../common/choice_sheet.dart';
import '../common/rotation.dart';
import '../common/strokes.dart';
import '../common/toast.dart';
import '../stickers/sticker_maker.dart';
import 'doodle_sheets.dart';
import 'paper.dart';

/// The space every board is drawn in; it scales to fit the screen.
const boardSpace = Size(390, 700);

/// A pen's settings (C33).
class PenSettings {
  const PenSettings({
    this.size = 7,
    this.opacity = 1,
    this.smoothing = 0.6,
    this.pressure = true,
    this.nibAngle = 45,
  });

  final double size;
  final double opacity;

  /// 0–1: how much each new point is pulled towards the last.
  final double smoothing;
  final bool pressure;

  /// Calligraphy only, degrees.
  final int nibAngle;

  PenSettings copyWith({
    double? size,
    double? opacity,
    double? smoothing,
    bool? pressure,
    int? nibAngle,
  }) => PenSettings(
    size: size ?? this.size,
    opacity: opacity ?? this.opacity,
    smoothing: smoothing ?? this.smoothing,
    pressure: pressure ?? this.pressure,
    nibAngle: nibAngle ?? this.nibAngle,
  );
}

/// A shared board (C31): draw with the dock's nine tools (C32), undo and
/// redo, and see Shruti's cursor while she draws.
class BoardPage extends ConsumerStatefulWidget {
  const BoardPage({super.key, required this.id});

  final String id;

  @override
  ConsumerState<BoardPage> createState() => _BoardPageState();
}

class _BoardPageState extends ConsumerState<BoardPage> {
  var _tool = PenTool.brush;
  var _argb = 0xFFFF5C7A;
  final _recent = <int>[
    0xFFFF5C7A,
    0xFF5BC0EB,
    0xFFFFE066,
    0xFF3FA34D,
    0xFF9DB2FF,
  ];
  final _settings = <PenTool, PenSettings>{};

  late List<Stroke> _strokes = _doodle.strokes;

  /// Kept from the start, to say "left" after this page is gone.
  late final DoodlesNotifier _doodles = ref.read(doodlesProvider.notifier);

  @override
  void initState() {
    super.initState();
    // The partner's board list shows the live dot while this is open.
    _doodles.present(widget.id, here: true);
  }

  @override
  void dispose() {
    _doodles.present(widget.id, here: false);
    super.dispose();
  }

  final _undo = <List<Stroke>>[];
  final _redo = <List<Stroke>>[];

  /// The stroke being drawn, in board space.
  List<Offset>? _live;
  int _tick = 0;

  /// Lasso: the strokes picked, and while they're held, how they've been
  /// moved, pinched ([_zoom]) and turned ([_turn], radians) about their
  /// middle as they were taken hold of ([_pivot], board space).
  Set<int> _picked = {};
  Offset _drag = Offset.zero;
  double _zoom = 1;
  double _turn = 0;
  Offset _pivot = Offset.zero;

  /// The selection is held (one finger on it, or two anywhere).
  bool _holding = false;

  /// Two fingers with nothing to hold: no stroke, no dot, till they lift.
  bool _ignoring = false;

  /// Fingers down, and the pinch and turn as last seen, so each update adds
  /// only what changed (they start over when a finger comes or goes).
  int _fingers = 0;
  double _lastScale = 1;
  double _lastTurn = 0;

  bool get _moved => _drag != Offset.zero || _zoom != 1 || _turn != 0;

  /// [s] as the held selection has it: moved, pinched (its width or font
  /// size too) and turned (text by its own angle).
  Stroke _held(Stroke s) {
    final c = math.cos(_turn), sn = math.sin(_turn);
    Offset at(Offset p) {
      final v = (p - _pivot) * _zoom;
      return _pivot +
          Offset(v.dx * c - v.dy * sn, v.dx * sn + v.dy * c) +
          _drag;
    }

    return s.copyWith(
      points: [for (final p in s.points) at(p)],
      size: s.size * _zoom,
      angle: s.isText ? s.angle + _turn : null,
    );
  }

  /// The text tool: where the board was tapped, for the words to go.
  Offset? _textAt;

  Doodle get _doodle => ref
      .read(doodlesProvider)
      .firstWhere(
        (d) => d.id == widget.id,
        orElse: () => ref.read(doodlesProvider).first,
      );

  PenSettings _pen(PenTool t) =>
      _settings[t] ??
      switch (t) {
        PenTool.fineLiner => const PenSettings(size: 3),
        PenTool.marker => const PenSettings(size: 6),
        PenTool.pencil => const PenSettings(size: 3, opacity: 0.9),
        PenTool.calligraphy => const PenSettings(size: 9),
        PenTool.neon => const PenSettings(size: 4),
        PenTool.highlighter => const PenSettings(size: 20, opacity: 0.45),
        PenTool.eraser => const PenSettings(size: 18),
        // Text: its font size.
        PenTool.text => const PenSettings(size: 24),
        _ => const PenSettings(),
      };

  void _commit(List<Stroke> next) {
    _undo.add(_strokes);
    _redo.clear();
    setState(() => _strokes = next);
    ref.read(doodlesProvider.notifier).setStrokes(widget.id, next);
  }

  void _undoOne() {
    if (_undo.isEmpty) return;
    HapticFeedback.selectionClick();
    _redo.add(_strokes);
    setState(() {
      _strokes = _undo.removeLast();
      _picked = {};
    });
    ref.read(doodlesProvider.notifier).setStrokes(widget.id, _strokes);
  }

  void _redoOne() {
    if (_redo.isEmpty) return;
    HapticFeedback.selectionClick();
    _undo.add(_strokes);
    setState(() => _strokes = _redo.removeLast());
    ref.read(doodlesProvider.notifier).setStrokes(widget.id, _strokes);
  }

  // Board space <-> screen.

  double _scale(Size s) =>
      math.min(s.width / boardSpace.width, s.height / boardSpace.height);

  Offset _origin(Size s) {
    final k = _scale(s);
    return Offset(
      (s.width - boardSpace.width * k) / 2,
      (s.height - boardSpace.height * k) / 2,
    );
  }

  Offset _toBoard(Offset p, Size s) => (p - _origin(s)) / _scale(s);

  // Drawing.

  /// A finger (or two) comes down: the lasso's selection is taken hold of
  /// (one finger on it, two anywhere), or the pen starts.
  void _start(Offset p, int fingers, Size s) {
    if (_tool == PenTool.lasso &&
        _picked.isNotEmpty &&
        (fingers >= 2 || _inPicked(_toBoard(p, s)))) {
      _live = null;
      _pivot = _pickedBounds()!.center;
      _fingers = 0;
      setState(() {
        _holding = true;
        _drag = Offset.zero;
        _zoom = 1;
        _turn = 0;
      });
      return;
    }
    // Fingers never land at once: the first starts alone and the second
    // starts it all again. Two with nothing to hold do nothing.
    if (fingers >= 2) {
      setState(() {
        _ignoring = true;
        _live = null;
      });
      return;
    }
    _ignoring = false;
    _down(p, s);
  }

  void _update(ScaleUpdateDetails d, Size s) {
    if (_ignoring) return;
    if (_holding) {
      if (d.pointerCount != _fingers) {
        _fingers = d.pointerCount;
        _lastScale = d.scale;
        _lastTurn = d.rotation;
      }
      setState(() {
        _drag += d.focalPointDelta / _scale(s);
        if (d.pointerCount >= 2) {
          _zoom = (_zoom * d.scale / _lastScale).clamp(0.15, 10.0);
          _turn += d.rotation - _lastTurn;
          _lastScale = d.scale;
          _lastTurn = d.rotation;
        }
      });
      return;
    }
    // One finger draws; a second one resting on the page doesn't.
    if (d.pointerCount > 1) return;
    _move(d.localFocalPoint, s, d.focalPointDelta);
  }

  void _down(Offset p, Size s) {
    final b = _toBoard(p, s);
    if (_tool == PenTool.text) {
      _textAt = b;
      return;
    }
    // A new lasso loop leaves the selection till it's drawn (a second
    // finger may yet come down, to pinch it); a pen ends it.
    if (_picked.isNotEmpty && _tool != PenTool.lasso) {
      setState(() => _picked = {});
    }
    setState(() => _live = [b]);
  }

  void _move(Offset p, Size s, Offset delta) {
    if (_tool == PenTool.text) return;
    final live = _live;
    if (live == null) return;
    var b = _toBoard(p, s);
    // Smoothing: each point is pulled towards the last (an easy 1€-style
    // low-pass; Phase 4 tunes it on real devices).
    final k = _pen(_tool).smoothing * 0.7;
    if (live.isNotEmpty) b = Offset.lerp(b, live.last, k)!;
    if (live.isEmpty || (b - live.last).distance > 1.2) {
      live.add(b);
      setState(() => _tick++);
    }
  }

  void _up() {
    if (_tool == PenTool.text) {
      final at = _textAt;
      _textAt = null;
      if (at != null) unawaited(_addText(at));
      return;
    }
    if (_ignoring) {
      _ignoring = false;
      return;
    }
    if (_holding) {
      // Let go: moved, pinched and turned for good (one undo).
      if (_moved) {
        _commit([
          for (final (i, st) in _strokes.indexed)
            _picked.contains(i) ? _held(st) : st,
        ]);
      }
      setState(() {
        _holding = false;
        _drag = Offset.zero;
        _zoom = 1;
        _turn = 0;
      });
      return;
    }
    final live = _live;
    if (live == null) return;
    setState(() => _live = null);
    if (_tool == PenTool.lasso) {
      // Cut short (a second finger came down to pinch): the selection
      // stays as it was.
      var length = 0.0;
      for (var i = 1; i < live.length; i++) {
        length += (live[i] - live[i - 1]).distance;
      }
      if (_picked.isNotEmpty && length < 40) return;
      _select(live);
      return;
    }
    if (_tool == PenTool.eraser) {
      _erase(live);
      return;
    }
    final pen = _pen(_tool);
    _commit([
      ..._strokes,
      Stroke(
        tool: _tool,
        argb: _argb,
        size: pen.size,
        opacity: pen.opacity,
        points: List.of(live),
      ),
    ]);
  }

  /// The text tool: asks for the words, then puts them where the board was
  /// tapped, in the pen's colour and size.
  Future<void> _addText(Offset at) async {
    final c = TextEditingController();
    final words = await showVSheet<String>(
      context,
      title: 'Add text',
      builder: (context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          VTextField(
            controller: c,
            autofocus: true,
            maxLines: 3,
            placeholder: 'Write something',
          ),
          const SizedBox(height: 14),
          VButton.primary(
            'Add',
            onPressed: () => Navigator.of(context).pop(c.text),
          ),
        ],
      ),
    );
    c.dispose();
    final text = words?.trim() ?? '';
    if (text.isEmpty || !mounted) return;
    final pen = _pen(PenTool.text);
    _commit([
      ..._strokes,
      Stroke(
        tool: PenTool.text,
        argb: _argb,
        size: pen.size,
        opacity: pen.opacity,
        points: [at],
        text: text,
      ),
    ]);
  }

  Stroke _shift(Stroke s, Offset d) =>
      s.copyWith(points: [for (final p in s.points) p + d]);

  /// The eraser takes away every stroke it touches.
  void _erase(List<Offset> path) {
    final r = _pen(PenTool.eraser).size;
    bool touches(Stroke s) {
      // Text: anywhere on its words.
      if (s.isText) {
        final box = strokeBounds(s)!.inflate(r);
        return path.any(box.contains);
      }
      return s.points.any(
        (p) => path.any((q) => (p - q).distance < r + s.size / 2),
      );
    }

    final next = [
      for (final s in _strokes)
        if (!touches(s)) s,
    ];
    if (next.length != _strokes.length) {
      HapticFeedback.selectionClick();
      _commit(next);
    }
  }

  /// The lasso picks strokes whose points mostly fall inside it.
  void _select(List<Offset> loop) {
    if (loop.length < 3) return;
    final path = Path()..addPolygon(loop, true);
    final picked = <int>{};
    for (final (i, s) in _strokes.indexed) {
      // Text: picked when the loop takes in the middle of its words.
      if (s.isText) {
        if (path.contains(strokeBounds(s)!.center)) picked.add(i);
        continue;
      }
      final inside = s.points.where(path.contains).length;
      if (s.points.isNotEmpty && inside >= s.points.length * 0.6) picked.add(i);
    }
    if (picked.isNotEmpty) HapticFeedback.mediumImpact();
    setState(() => _picked = picked);
  }

  bool _inPicked(Offset b) {
    final r = _pickedBounds();
    return r != null && r.inflate(16).contains(b);
  }

  Rect? _pickedBounds() {
    Rect? r;
    for (final i in _picked) {
      final pr = strokeBounds(_moved ? _held(_strokes[i]) : _strokes[i]);
      if (pr == null) continue;
      r = r == null ? pr : r.expandToInclude(pr);
    }
    return r;
  }

  Future<void> _lassoAction(String a) async {
    final picked = [for (final i in _picked) _strokes[i]];
    switch (a) {
      case 'recolour':
        _commit([
          for (final (i, s) in _strokes.indexed)
            _picked.contains(i) ? s.copyWith(argb: _argb) : s,
        ]);
      case 'duplicate':
        _commit([
          ..._strokes,
          for (final s in picked) _shift(s, const Offset(24, 24)),
        ]);
      case 'sticker':
        await showDoodleStickerSheet(context, ref, picked);
      case 'delete':
        _commit([
          for (final (i, s) in _strokes.indexed)
            if (!_picked.contains(i)) s,
        ]);
        setState(() => _picked = {});
      case 'move':
        showToast(
          context,
          'Drag to move it; pinch and turn it with two fingers',
        );
    }
  }

  Future<void> _more() async {
    final a = await showChoiceSheet<String>(
      context,
      title: _doodle.name,
      choices: const [
        Choice('export', 'Save to gallery', icon: VIcon.download),
        Choice('send', 'Send as sticker', icon: VIcon.send),
        Choice(
          'clear',
          'Clear the board',
          icon: VIcon.trash,
          sub: 'For both of you',
        ),
      ],
    );
    if (!mounted || a == null) return;
    switch (a) {
      case 'export':
        showToast(context, 'Saved to your gallery');
      case 'send':
        ref
            .read(messagesProvider.notifier)
            .send(
              StickerBody(
                Sticker.doodle(
                  id: 'snap${DateTime.now().microsecondsSinceEpoch}',
                  strokes: normalise(_strokes),
                ),
              ),
            );
        showToast(context, 'Sent to ${ref.read(pairingProvider).partner.name}');
      case 'clear':
        _commit(const []);
    }
  }

  Future<void> _options() async {
    final next = await showToolOptions(
      context,
      tool: _tool,
      pen: _pen(_tool),
      argb: _argb,
    );
    if (next != null) setState(() => _settings[_tool] = next);
  }

  Future<void> _colour() async {
    final next = await showColourSheet(context, argb: _argb, recent: _recent);
    if (next == null) return;
    setState(() {
      _argb = next;
      _recent
        ..remove(next)
        ..insert(0, next);
      if (_recent.length > 6) _recent.removeLast();
    });
  }

  // The clean look (soft fills, no outlines), like the chat and Settings.
  @override
  Widget build(BuildContext context) => VQuiet(child: _build(context));

  Widget _build(BuildContext context) {
    // The partner's strokes arrive in the provider: draw them. (Ours are
    // the very list we set, so they're skipped.)
    ref.listen(
      doodlesProvider.select(
        (all) => all.where((d) => d.id == widget.id).firstOrNull?.strokes,
      ),
      (_, next) {
        if (next != null && !identical(next, _strokes)) {
          setState(() => _strokes = next);
        }
      },
    );
    final doodle = ref
        .watch(doodlesProvider)
        .firstWhere((d) => d.id == widget.id, orElse: () => _doodle);
    final partner = ref.watch(pairingProvider).partner.name;
    final pad = MediaQuery.paddingOf(context);
    final top = pad.top;
    final bottom = pad.bottom;
    // In landscape the dock stands down the left side; the board keeps its
    // shape so both phones see the same page.
    final wide = isLandscape(context);
    final pen = _pen(_tool);
    final live = _live;
    final shown = [
      for (final (i, s) in _strokes.indexed)
        _picked.contains(i) && _moved ? _held(s) : s,
      if (live != null && _tool != PenTool.eraser && _tool != PenTool.lasso)
        Stroke(
          tool: _tool,
          argb: _argb,
          size: pen.size,
          opacity: pen.opacity,
          points: live,
        ),
    ];
    // Where Shruti's pen is: the end of her last stroke.
    final partnerAt = doodle.partnerHere
        ? _strokes.where((s) => s.by == 'partner').lastOrNull?.points.lastOrNull
        : null;

    // The page you draw on is a card clear of the top bar and the dock (12
    // from each), so a stroke never starts on a button; it keeps the board's
    // shape inside, so both phones see the same page.
    final inset = EdgeInsets.fromLTRB(
      wide ? 10 + pad.left + 64 + 12 : 12,
      top + 8 + 40 + 12,
      12 + (wide ? pad.right : 0),
      wide ? bottom + 12 : bottom + 26 + 64 + 12,
    );

    return AllowRotation(
      child: ColoredBox(
        color: VInk.surfaceOf(context),
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Around the card: a faint tint, so its edge shows.
            ColoredBox(color: VInk.of(context).withValues(alpha: 0.07)),
            Positioned(
              left: inset.left,
              top: inset.top,
              right: inset.right,
              bottom: inset.bottom,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(24),
                child: ColoredBox(
                  color: VInk.surfaceOf(context),
                  child: LayoutBuilder(
                    builder: (context, box) {
                      final size = box.biggest;
                      final k = _scale(size);
                      final o = _origin(size);
                      final bounds = _pickedBounds();
                      return GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        // One finger draws (or drags a selection); two
                        // pinch and turn a selection.
                        onScaleStart: (d) =>
                            _start(d.localFocalPoint, d.pointerCount, size),
                        onScaleUpdate: (d) => _update(d, size),
                        onScaleEnd: (_) => _up(),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            PaperView(doodle.paper),
                            CustomPaint(
                              painter: StrokesPainter(
                                shown,
                                space: boardSpace,
                                repaintKey: _tick,
                              ),
                            ),
                            if (live != null &&
                                (_tool == PenTool.lasso ||
                                    _tool == PenTool.eraser))
                              CustomPaint(
                                painter: _Trace(
                                  live,
                                  k,
                                  o,
                                  VInk.of(context),
                                  dashed: _tool == PenTool.lasso,
                                ),
                              ),
                            if (bounds != null) ...[
                              Positioned.fromRect(
                                rect: Rect.fromLTRB(
                                  o.dx + bounds.left * k - 10,
                                  o.dy + bounds.top * k - 10,
                                  o.dx + bounds.right * k + 10,
                                  o.dy + bounds.bottom * k + 10,
                                ),
                                child: IgnorePointer(
                                  child: _SelectionBox(ink: VInk.of(context)),
                                ),
                              ),
                            ],
                            if (partnerAt != null)
                              Positioned(
                                left: o.dx + partnerAt.dx * k,
                                top: o.dy + partnerAt.dy * k,
                                child: IgnorePointer(
                                  child: _PartnerCursor(name: partner),
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
            // The top bar: back, name and who's here, undo, redo, more.
            Positioned(
              left: 14,
              right: 14,
              top: top + 8,
              child: Row(
                children: [
                  _GlassButton(
                    VIcon.back,
                    'Back',
                    () => Navigator.of(context).pop(),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          doodle.name,
                          style: VText.inter(15, weight: 600),
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          _picked.isNotEmpty
                              ? '${_picked.length} stroke${_picked.length == 1 ? '' : 's'} selected'
                              : doodle.partnerHere
                              ? '$partner is drawing'
                              : 'Shared with $partner',
                          style: VText.secondary,
                        ),
                      ],
                    ),
                  ),
                  Opacity(
                    opacity: _undo.isEmpty ? 0.35 : 1,
                    child: _GlassButton(VIcon.undo, 'Undo', _undoOne),
                  ),
                  const SizedBox(width: 8),
                  Opacity(
                    opacity: _redo.isEmpty ? 0.35 : 1,
                    child: _GlassButton(VIcon.redo, 'Redo', _redoOne),
                  ),
                  const SizedBox(width: 8),
                  _GlassButton(VIcon.more, 'More', _more),
                ],
              ),
            ),
            if (_picked.isNotEmpty && _tool == PenTool.lasso)
              Positioned(
                left: 0,
                right: 0,
                top: top + 150,
                child: Center(child: LassoBar(onAction: _lassoAction)),
              ),
            // The dock (C32).
            Positioned(
              left: 10 + pad.left,
              right: wide ? null : 10,
              top: wide ? top + 60 : null,
              bottom: wide ? bottom + 10 : bottom + 26,
              child: _Dock(
                vertical: wide,
                tool: _tool,
                argb: _argb,
                onTool: (t) {
                  HapticFeedback.selectionClick();
                  if (t == _tool && t != PenTool.lasso) {
                    _options();
                  } else {
                    setState(() {
                      _tool = t;
                      _picked = {};
                    });
                  }
                },
                onHold: (t) {
                  setState(() => _tool = t);
                  _options();
                },
                onColour: _colour,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GlassButton extends StatelessWidget {
  const _GlassButton(this.icon, this.label, this.onTap);

  final VIcon icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    child: VTappable(
      onTap: onTap,
      // The chat's clear glass: frosted, no outline.
      child: VClearGlass(
        radius: 20,
        child: SizedBox.square(
          dimension: 40,
          child: Center(
            child: VIconView(
              icon,
              size: 20,
              strokeWidth: icon == VIcon.more ? 2.5 : 1.5,
            ),
          ),
        ),
      ),
    ),
  );
}

/// The nine tools, then the colour (C32). The tool in hand lifts out of
/// the dock, filled.
class _Dock extends StatelessWidget {
  const _Dock({
    required this.tool,
    required this.argb,
    required this.onTool,
    required this.onHold,
    required this.onColour,
    this.vertical = false,
  });

  /// Down the side, in landscape.
  final bool vertical;

  final PenTool tool;
  final int argb;
  final void Function(PenTool t) onTool;
  final void Function(PenTool t) onHold;
  final VoidCallback onColour;

  static VIcon iconOf(PenTool t) => switch (t) {
    PenTool.fineLiner => VIcon.fineLiner,
    PenTool.marker => VIcon.marker,
    PenTool.brush => VIcon.brush,
    PenTool.pencil => VIcon.pencil,
    PenTool.calligraphy => VIcon.calligraphy,
    PenTool.neon => VIcon.neon,
    PenTool.highlighter => VIcon.highlighter,
    PenTool.text => VIcon.text,
    PenTool.eraser => VIcon.eraser,
    PenTool.lasso => VIcon.lasso,
  };

  @override
  Widget build(BuildContext context) {
    final ink = VInk.of(context);
    final paper = VInk.surfaceOf(context);
    final dir = vertical ? Axis.vertical : Axis.horizontal;
    // The chat's clear glass, as its plus menu: frosted, no outline; the
    // pen in hand lifts out of it, filled.
    return VClearGlass(
      radius: 32,
      child: SizedBox(
        height: vertical ? null : 64,
        width: vertical ? 64 : null,
        child: Flex(
          direction: dir,
          children: [
            const SizedBox.square(dimension: 6),
            for (final t in PenTool.values)
              Expanded(
                child: Semantics(
                  button: true,
                  selected: t == tool,
                  label: t.label,
                  child: GestureDetector(
                    onTap: () => onTool(t),
                    onLongPress: () => onHold(t),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      curve: Curves.easeOut,
                      height: vertical ? null : (t == tool ? 46 : 40),
                      width: vertical ? (t == tool ? 46 : 40) : null,
                      transform: vertical
                          ? Matrix4.translationValues(t == tool ? 8 : 0, 0, 0)
                          : Matrix4.translationValues(0, t == tool ? -8 : 0, 0),
                      decoration: BoxDecoration(
                        color: t == tool ? ink : null,
                        borderRadius: BorderRadius.circular(17),
                        boxShadow: t == tool
                            ? [BoxShadow(color: paper, spreadRadius: 3)]
                            : null,
                      ),
                      child: Center(
                        child: VIconView(
                          iconOf(t),
                          size: 21,
                          color: t == tool ? paper : ink,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            Container(
              width: vertical ? 30 : 1,
              height: vertical ? 1 : 30,
              color: ink.withValues(alpha: 0.15),
              margin: EdgeInsets.symmetric(
                horizontal: vertical ? 0 : 5,
                vertical: vertical ? 5 : 0,
              ),
            ),
            Semantics(
              button: true,
              label: 'Colour',
              child: GestureDetector(
                onTap: onColour,
                child: Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: VPenColors.of(argb),
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(color: paper, spreadRadius: 2),
                      BoxShadow(
                        color: ink.withValues(alpha: 0.3),
                        spreadRadius: 3,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox.square(dimension: 12),
          ],
        ),
      ),
    );
  }
}

/// The lasso or eraser path as it's drawn.
class _Trace extends CustomPainter {
  _Trace(this.points, this.k, this.o, this.ink, {required this.dashed});

  final List<Offset> points;
  final double k;
  final Offset o;
  final Color ink;
  final bool dashed;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = ink
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;
    final pts = [for (final p in points) o + p * k];
    for (var i = 0; i < pts.length - 1; i++) {
      if (dashed && i % 4 >= 2) continue;
      canvas.drawLine(pts[i], pts[i + 1], paint);
    }
  }

  @override
  bool shouldRepaint(_Trace old) => true;
}

/// A dashed frame with corner handles around a lasso selection.
class _SelectionBox extends StatelessWidget {
  const _SelectionBox({required this.ink});

  final Color ink;

  @override
  Widget build(BuildContext context) {
    final paper = VInk.surfaceOf(context);
    Widget handle() => Container(
      width: 12,
      height: 12,
      decoration: BoxDecoration(
        color: paper,
        border: Border.all(color: ink, width: 1.5),
        borderRadius: BorderRadius.circular(3),
      ),
    );
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(child: CustomPaint(painter: _DashRect(ink))),
        Positioned(left: -6, top: -6, child: handle()),
        Positioned(right: -6, top: -6, child: handle()),
        Positioned(left: -6, bottom: -6, child: handle()),
        Positioned(right: -6, bottom: -6, child: handle()),
      ],
    );
  }
}

class _DashRect extends CustomPainter {
  _DashRect(this.ink);

  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = ink
      ..strokeWidth = 1.5;
    void dash(Offset a, Offset b) {
      final len = (b - a).distance;
      final dir = (b - a) / len;
      for (var d = 0.0; d < len; d += 12) {
        canvas.drawLine(a + dir * d, a + dir * math.min(d + 6, len), p);
      }
    }

    dash(Offset.zero, Offset(size.width, 0));
    dash(Offset(size.width, 0), Offset(size.width, size.height));
    dash(Offset(size.width, size.height), Offset(0, size.height));
    dash(Offset(0, size.height), Offset.zero);
  }

  @override
  bool shouldRepaint(_DashRect old) => old.ink != ink;
}

/// Shruti's pen while she draws: a dot in her colour and her name.
class _PartnerCursor extends StatelessWidget {
  const _PartnerCursor({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    final ink = VInk.of(context);
    final paper = VInk.surfaceOf(context);
    return Transform.translate(
      offset: const Offset(-6, -6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(
              color: VPenColors.of(0xFF3FA34D),
              shape: BoxShape.circle,
              boxShadow: [BoxShadow(color: paper, spreadRadius: 3)],
            ),
          ),
          const SizedBox(height: 2),
          Container(
            margin: const EdgeInsets.only(left: 8),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: ink,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              name,
              style: VText.inter(10, weight: 600).copyWith(color: paper),
            ),
          ),
        ],
      ),
    );
  }
}
