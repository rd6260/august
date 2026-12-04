import 'dart:io';

import 'package:flutter/widgets.dart';

import '../../core/icons/v_icons.dart';
import '../../core/theme/v_colors.dart';
import '../../core/theme/v_text.dart';
import '../../core/widgets/v_buttons.dart';
import '../../core/widgets/v_ink.dart';
import '../../core/widgets/v_surface.dart';
import '../../data/models.dart';
import 'overlay.dart';
import 'rotation.dart';

/// [person]'s picture on this phone, or null when it's their initial.
String? photoOf(Person person) {
  final photo = person.photo;
  if (photo == null || photo.startsWith('mock:')) return null;
  return File(photo).existsSync() ? photo : null;
}

/// Opens [person]'s picture full screen, if they have one.
void openPersonPhoto(BuildContext context, Person person) {
  final path = photoOf(person);
  if (path == null) return;
  pushPage<void>(context, (_) => PersonPhotoPage(person: person, path: path));
}

/// Someone's picture full screen, as the media viewer shows a photo: on
/// black, pinch or double-tap to zoom, a tap hides the header, and back
/// or a swipe down closes it.
class PersonPhotoPage extends StatefulWidget {
  const PersonPhotoPage({super.key, required this.person, required this.path});

  final Person person;
  final String path;

  @override
  State<PersonPhotoPage> createState() => _PersonPhotoPageState();
}

class _PersonPhotoPageState extends State<PersonPhotoPage> {
  final _zoom = TransformationController();
  bool _zoomed = false;
  bool _chrome = true;
  TapDownDetails? _doubleTapAt;

  /// How far it's been dragged down to close.
  double _drag = 0;

  void _onZoom() {
    final zoomed = _zoom.value.getMaxScaleOnAxis() > 1.01;
    if (zoomed != _zoomed) setState(() => _zoomed = zoomed);
  }

  /// Double-tap: 2.5× where you tapped, or back to fit.
  void _doubleTap() {
    if (_zoomed) {
      _zoom.value = Matrix4.identity();
      _onZoom();
      return;
    }
    final at = _doubleTapAt?.localPosition ?? Offset.zero;
    const k = 2.5;
    _zoom.value = Matrix4.identity()
      ..translateByDouble(-at.dx * (k - 1), -at.dy * (k - 1), 0, 1)
      ..scaleByDouble(k, k, 1, 1);
    _onZoom();
  }

  @override
  void dispose() {
    _zoom.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fade = (1 - _drag.abs() / 400).clamp(0.0, 1.0);
    return AllowRotation(
      child: VQuiet(
        child: VInkScope(
          ink: VColors.white,
          child: ColoredBox(
            color: VColors.black.withValues(alpha: fade),
            child: Stack(
              fit: StackFit.expand,
              children: [
                GestureDetector(
                  onTap: () => setState(() => _chrome = !_chrome),
                  onDoubleTapDown: (d) => _doubleTapAt = d,
                  onDoubleTap: _doubleTap,
                  // Zoomed, a drag moves the picture instead.
                  onVerticalDragUpdate: _zoomed
                      ? null
                      : (d) => setState(() => _drag += d.delta.dy),
                  onVerticalDragEnd: _zoomed
                      ? null
                      : (d) {
                          if (_drag.abs() > 120 ||
                              d.velocity.pixelsPerSecond.dy.abs() > 900) {
                            Navigator.of(context).pop();
                          } else {
                            setState(() => _drag = 0);
                          }
                        },
                  child: Transform.translate(
                    offset: Offset(0, _drag),
                    child: InteractiveViewer(
                      transformationController: _zoom,
                      minScale: 1,
                      maxScale: 5,
                      panEnabled: _zoomed,
                      onInteractionUpdate: (_) => _onZoom(),
                      onInteractionEnd: (_) => _onZoom(),
                      child: Center(
                        child: Image.file(
                          File(widget.path),
                          fit: BoxFit.contain,
                          semanticLabel: '${widget.person.name}’s picture',
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  child: IgnorePointer(
                    ignoring: !_chrome,
                    child: AnimatedOpacity(
                      opacity: _chrome && _drag == 0 ? 1 : 0,
                      duration: const Duration(milliseconds: 200),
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
                            child: Row(
                              children: [
                                Semantics(
                                  button: true,
                                  label: 'Back',
                                  child: VCircleButton(
                                    icon: VIcon.back,
                                    size: 44,
                                    onTap: () => Navigator.of(context).pop(),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    widget.person.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: VText.inter(15, weight: 600),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
