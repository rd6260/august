import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../core/icons/v_icons.dart';
import '../../core/theme/v_text.dart';
import '../../core/widgets/v_ink.dart';
import '../../data/models.dart';
import '../common/action_group.dart' show ActionRow;
import '../common/parts.dart';
import 'bubbles.dart';
import 'lit_menu.dart';

/// What was picked on the message actions overlay.
sealed class MessageAction {
  const MessageAction();
}

class ReactAction extends MessageAction {
  const ReactAction(this.emoji);
  final String emoji;
}

class ReplyAction extends MessageAction {
  const ReplyAction();
}

class CopyAction extends MessageAction {
  const CopyAction();
}

class SaveAction extends MessageAction {
  const SaveAction();
}

class DeleteAction extends MessageAction {
  const DeleteAction();
}

/// When [m] was sent and, for yours, delivered and seen: the quiet line
/// heading a message's (or sticker's) long-press menu.
String sentLine(Message m) => [
  'Sent ${hhmm(m.at)}',
  if (m.fromMe && m.delivery.index >= Delivery.delivered.index)
    'Delivered ${hhmm(m.deliveredAt ?? m.at)}',
  if (m.fromMe && m.delivery == Delivery.seen) 'Seen ${hhmm(m.seenAt ?? m.at)}',
].join(' · ');

/// Opens the long-press menu for [m] (B13) over the message itself: the
/// chat dims around it, and the reactions and actions pop in beside it.
/// [locate] finds the message on screen ([spotOf]).
Future<MessageAction?> showMessageActions(
  BuildContext context, {
  required Message m,
  required MessageSpot? Function() locate,
}) => pushLitMenu<MessageAction>(
  context,
  (_) => MessageActions(message: m, locate: locate),
);

class MessageActions extends StatelessWidget {
  const MessageActions({
    super.key,
    required this.message,
    required this.locate,
  });

  final Message message;
  final MessageSpot? Function() locate;

  /// Photos, videos and GIFs/memes can be saved to the phone; stickers
  /// stay in August (they're kept with Long-press › Keep in the tray).
  bool get _media => switch (message.body) {
    PhotoBody() || VideoBody() || RoundVideoBody() || MemeBody() => true,
    _ => false,
  };

  @override
  Widget build(BuildContext context) {
    void pick(MessageAction a) {
      HapticFeedback.selectionClick();
      Navigator.of(context).pop(a);
    }

    final m = message;
    final info = sentLine(m);

    return LitMenu(
      locate: locate,
      fromMe: m.fromMe,
      onReact: (e) => Navigator.of(context).pop(ReactAction(e)),
      header: Text(
        info,
        style: VText.secondary.copyWith(
          fontSize: 12,
          color: VInk.of(context).withValues(alpha: 0.55),
        ),
      ),
      rows: [
        ActionRow(VIcon.reply, 'Reply', () => pick(const ReplyAction())),
        if (m.body is TextBody)
          ActionRow(VIcon.copy, 'Copy', () => pick(const CopyAction())),
        if (_media)
          ActionRow(
            VIcon.download,
            'Save media',
            () => pick(const SaveAction()),
          ),
        ActionRow(
          VIcon.trash,
          'Delete for me',
          () => pick(const DeleteAction()),
        ),
      ],
    );
  }
}
