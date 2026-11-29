import 'package:flutter/widgets.dart';

import '../../core/theme/v_palette.dart';
import '../../core/theme/v_text.dart';
import '../../core/widgets/v_buttons.dart';
import '../../core/widgets/v_glass.dart';
import '../../core/widgets/v_ink.dart';
import 'overlay.dart';

/// A question in the middle of the screen in the chat's clean glass:
/// [title] in dots, [body], then [no] and [yes]. True for [yes]; a tap
/// outside is [no].
Future<bool?> showGlassConfirm(
  BuildContext context, {
  required String title,
  required String body,
  required String yes,
  String no = 'Keep',
}) => showOverlayPage<bool>(
  context,
  (context) => GlassDialog(
    title: title,
    body: Text(body),
    no: no,
    yes: yes,
    onNo: () => Navigator.of(context).pop(false),
    onYes: () => Navigator.of(context).pop(true),
  ),
  fast: true,
);

/// The dialog itself, over a light dim: also used where there's no page to
/// push (over a call).
class GlassDialog extends StatelessWidget {
  const GlassDialog({
    super.key,
    required this.title,
    required this.body,
    required this.no,
    required this.yes,
    required this.onNo,
    required this.onYes,
  });

  final String title;

  /// Under the title, in the body text's style.
  final Widget body;
  final String no;
  final String yes;
  final VoidCallback onNo;
  final VoidCallback onYes;

  @override
  Widget build(BuildContext context) {
    final ink = VInk.of(context);
    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            onTap: onNo,
            // A light dim: what's behind stays there, blurred by the glass.
            child: ColoredBox(
              color: VPalette.of(context).popupScrim.withValues(alpha: 0.6),
            ),
          ),
        ),
        Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: VClearGlass(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(22, 24, 22, 20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(title, style: VText.doto(24, weight: 700)),
                      const SizedBox(height: 10),
                      DefaultTextStyle.merge(
                        style: VText.inter(
                          14,
                          weight: 400,
                        ).copyWith(color: ink.withValues(alpha: 0.75)),
                        child: body,
                      ),
                      const SizedBox(height: 22),
                      Row(
                        children: [
                          Expanded(
                            child: VButton.secondary(no, onPressed: onNo),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: VButton.primary(yes, onPressed: onYes),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
