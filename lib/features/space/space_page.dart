import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/router.dart';
import '../../core/icons/v_icons.dart';
import '../../core/theme/v_colors.dart';
import '../../core/theme/v_text.dart';
import '../../core/widgets/v_buttons.dart';
import '../../core/widgets/v_ink.dart';
import '../../core/theme/v_palette.dart';
import '../../core/widgets/v_glass.dart';
import '../../core/widgets/v_page.dart';
import '../../core/widgets/v_surface.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../chat/reminder.dart';
import '../common/art.dart';
import '../common/overlay.dart';
import '../common/skeleton.dart';
import '../common/video_frame.dart';
import '../media/media_viewer.dart';

/// Every photo and video in the chat, newest first.
List<ViewerItem> _sharedMedia(WidgetRef ref) {
  if (ref.watch(sessionProvider).decoy) return const [];
  final partner = ref.watch(pairingProvider).partner.name;
  return viewerItems(
    ref.watch(messagesProvider),
    partner: partner,
  ).reversed.toList();
}

/// Opens the viewer on [newest]'s item [i], swiping through all of them as
/// the chat's viewer does (oldest to newest).
void _view(BuildContext context, List<ViewerItem> newest, int i) =>
    pushPage<void>(
      context,
      (_) => MediaViewer(
        items: newest.reversed.toList(),
        start: newest.length - 1 - i,
        // A video starts playing as it opens.
        autoplay: true,
        // Back to the chat tab, everything over it closed, then to the
        // message.
        onReveal: (item) {
          final id = item.message?.id;
          if (id == null) return;
          // Taken first: the page this came from closes below.
          final router = GoRouter.of(context);
          final reveal = ProviderScope.containerOf(
            context,
            listen: false,
          ).read(revealMessageProvider.notifier);
          Navigator.of(context, rootNavigator: true).popUntil((r) => r.isFirst);
          router.go(Routes.chat);
          reveal.set(id);
        },
      ),
    );

/// Space (the third tab): what the two of you share. For now, your
/// reminders and the media from the chat; Settings is behind the button at the top. The title is
/// the usual dot-matrix one over the dimmed wallpaper; the button and the
/// cards take the chat's soft glassy look ([VQuiet]).
class SpacePage extends ConsumerWidget {
  const SpacePage({super.key});

  /// How many of the newest show on the card.
  static const recent = 8;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final media = _sharedMedia(ref);
    return VQuiet(
      child: VTabPage(
        title: 'Space',
        veil: true,
        trailing: Semantics(
          button: true,
          label: 'Settings',
          child: VCircleButton(
            icon: VIcon.settings,
            size: 40,
            onTap: () => context.push(Routes.settings),
          ),
        ),
        children: [
          const _RemindersCard(),
          _MediaCard(
            media: media,
            onAll: () => pushPage<void>(context, (_) => const AllMediaPage()),
            onOpen: (i) => _view(context, media, i),
          ),
        ],
      ),
    );
  }
}

/// The newest photos and videos, two rows of four; the header opens them
/// all.
class _MediaCard extends StatelessWidget {
  const _MediaCard({
    required this.media,
    required this.onAll,
    required this.onOpen,
  });

  final List<ViewerItem> media;
  final VoidCallback onAll;
  final void Function(int i) onOpen;

  @override
  Widget build(BuildContext context) {
    final ink = VInk.of(context);
    final shown = media.take(SpacePage.recent).toList();
    // A glass panel, like the chat's.
    return VGlass(
      radius: 22,
      tint: VPalette.of(context).glassCard,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              VTappable(
                onTap: media.isEmpty ? null : onAll,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 12, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text('Media in the chat', style: VText.rowTitle),
                      ),
                      if (media.isNotEmpty) ...[
                        Text(
                          media.length == 1
                              ? '1 photo or video'
                              : '${media.length} photos and videos',
                          style: VText.secondary.copyWith(
                            color: ink.withValues(alpha: 0.55),
                          ),
                        ),
                        const SizedBox(width: 4),
                        VIconView(
                          VIcon.chevron,
                          size: 18,
                          color: ink.withValues(alpha: 0.5),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              if (media.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  child: Text(
                    'Photos and videos you send each other show up here.',
                    style: VText.secondary.copyWith(
                      color: ink.withValues(alpha: 0.6),
                    ),
                  ),
                )
              else
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                  child: MediaGrid(items: shown, columns: 4, onOpen: onOpen),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// All the media from the chat, newest first, by month.
class AllMediaPage extends ConsumerWidget {
  const AllMediaPage({super.key});

  static const _months = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final media = _sharedMedia(ref);
    final ink = VInk.of(context);
    // Consecutive runs of the same month (the list is newest first).
    final months = <(String, int, int)>[];
    for (var i = 0; i < media.length; i++) {
      final at = media[i].at;
      final label = '${_months[at.month - 1]} ${at.year}';
      if (months.isEmpty || months.last.$1 != label) {
        months.add((label, i, i + 1));
      } else {
        months.last = (label, months.last.$2, i + 1);
      }
    }
    return VDetailPage(
      backLabel: 'Space',
      title: 'Media',
      children: [
        if (media.isEmpty)
          Text(
            'Photos and videos you send each other show up here.',
            style: VText.body.copyWith(color: ink.withValues(alpha: 0.6)),
          ),
        for (final (label, from, to) in months)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
                child: Text(
                  label.toUpperCase(),
                  style: VText.eyebrow.copyWith(
                    color: ink.withValues(alpha: 0.55),
                  ),
                ),
              ),
              MediaGrid(
                items: media.sublist(from, to),
                columns: 3,
                onOpen: (i) => _view(context, media, from + i),
              ),
            ],
          ),
      ],
    );
  }
}

/// Square thumbnails in [columns], a video marked with its length.
class MediaGrid extends StatelessWidget {
  const MediaGrid({
    super.key,
    required this.items,
    required this.columns,
    required this.onOpen,
  });

  final List<ViewerItem> items;
  final int columns;
  final void Function(int i) onOpen;

  @override
  Widget build(BuildContext context) => GridView.builder(
    padding: EdgeInsets.zero,
    shrinkWrap: true,
    physics: const NeverScrollableScrollPhysics(),
    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: columns,
      mainAxisSpacing: 4,
      crossAxisSpacing: 4,
    ),
    itemCount: items.length,
    itemBuilder: (context, i) => _Thumb(items[i], onTap: () => onOpen(i)),
  );
}

class _Thumb extends StatelessWidget {
  const _Thumb(this.item, {required this.onTap});

  final ViewerItem item;
  final VoidCallback onTap;

  static String _length(Duration d) =>
      '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final media = item.media;
    final length = media.duration;
    final path = media.path;
    const radius = BorderRadius.all(Radius.circular(10));
    // Not on the phone: waiting in the cloud (still), or on its way (the
    // sheen). On the phone: the picture fades in over the skeleton once
    // it's decoded, at the tile's size.
    final paused = path == null && media.transfer == Transfer.cloud;
    final ink = VInk.of(context);
    return Semantics(
      button: true,
      label: '${length == null ? 'Photo' : 'Video'} from ${item.from}',
      child: GestureDetector(
        onTap: onTap,
        child: LayoutBuilder(
          builder: (context, box) {
            final px = (box.maxWidth * MediaQuery.devicePixelRatioOf(context))
                .ceil();
            return Stack(
              fit: StackFit.expand,
              children: [
                Skeleton(
                  radius: radius,
                  loads: !paused,
                  child: path != null
                      ? null
                      : Center(
                          child: VIconView(
                            paused
                                ? VIcon.download
                                : length == null
                                ? VIcon.image
                                : VIcon.video,
                            size: 20,
                            color: ink.withValues(alpha: 0.3),
                          ),
                        ),
                ),
                if (path != null)
                  ClipRRect(
                    borderRadius: radius,
                    child: length == null
                        ? Image(
                            image: ResizeImage(
                              FileImage(File(path)),
                              width: px,
                            ),
                            fit: BoxFit.cover,
                            gaplessPlayback: true,
                            frameBuilder: (context, img, frame, sync) => sync
                                ? img
                                : AnimatedOpacity(
                                    opacity: frame == null ? 0 : 1,
                                    duration: const Duration(milliseconds: 220),
                                    curve: Curves.easeOut,
                                    child: img,
                                  ),
                            errorBuilder: (_, _, _) => const SizedBox.shrink(),
                          )
                        // A video's file isn't a picture: its first frame.
                        : VideoFrame(path),
                  ),
                if (length != null)
                  Positioned(
                    left: 6,
                    bottom: 5,
                    child: path == null
                        ? Text(
                            _length(length),
                            style: VText.chip.copyWith(
                              color: ink.withValues(alpha: 0.55),
                            ),
                          )
                        : OnMedia(
                            child: Row(
                              children: [
                                const VIconView(
                                  VIcon.play,
                                  size: 11,
                                  color: VColors.white,
                                ),
                                const SizedBox(width: 3),
                                Text(_length(length), style: VText.chip),
                              ],
                            ),
                          ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Your reminders (not the "now" cards each phone adds): those still to
/// come, soonest first, and those gone, latest first.
({List<Message> coming, List<Message> past}) _reminders(WidgetRef ref) {
  if (ref.watch(sessionProvider).decoy) {
    return (coming: const [], past: const []);
  }
  final now = DateTime.now();
  final all = [
    for (final m in ref.watch(messagesProvider))
      if (m.body case ReminderBody(due: false)) m,
  ];
  DateTime at(Message m) => (m.body as ReminderBody).at;
  return (
    coming: all.where((m) => at(m).isAfter(now)).toList()
      ..sort((a, b) => at(a).compareTo(at(b))),
    past: all.where((m) => !at(m).isAfter(now)).toList()
      ..sort((a, b) => at(b).compareTo(at(a))),
  );
}

/// Sets a new reminder from Space: the chat's sheet, sent into the chat.
Future<void> _newReminder(BuildContext context, WidgetRef ref) async {
  final body = await showReminderSheet(context);
  if (body != null) ref.read(messagesProvider.notifier).send(body);
}

/// The next few reminders still to come, and a new one; the header opens
/// them all.
class _RemindersCard extends ConsumerWidget {
  const _RemindersCard();

  /// How many of the soonest show on the card.
  static const shown = 3;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ink = VInk.of(context);
    final (:coming, :past) = _reminders(ref);
    final partner = ref.watch(pairingProvider).partner.name;
    final any = coming.isNotEmpty || past.isNotEmpty;
    return VGlass(
      radius: 22,
      tint: VPalette.of(context).glassCard,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          VTappable(
            onTap: any
                ? () => pushPage<void>(context, (_) => const AllRemindersPage())
                : null,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 12, 8),
              child: Row(
                children: [
                  Expanded(child: Text('Reminders', style: VText.rowTitle)),
                  if (any) ...[
                    Text(
                      coming.isEmpty
                          ? 'None coming up'
                          : '${coming.length} coming up',
                      style: VText.secondary.copyWith(
                        color: ink.withValues(alpha: 0.55),
                      ),
                    ),
                    const SizedBox(width: 4),
                    VIconView(
                      VIcon.chevron,
                      size: 18,
                      color: ink.withValues(alpha: 0.5),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (coming.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
              child: Text(
                'Nothing coming up. Set one for the two of you, and you '
                'both get reminded.',
                style: VText.secondary.copyWith(
                  color: ink.withValues(alpha: 0.6),
                ),
              ),
            )
          else
            for (final m in coming.take(shown))
              ReminderRow(m, partner: partner),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
            child: Align(
              alignment: Alignment.centerLeft,
              child: VPill(
                'New reminder',
                leading: const VIconView(VIcon.plus, size: 14),
                onTap: () => _newReminder(context, ref),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 7,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One reminder in a list: the bell, what, and when and who set it. A
/// past one is faded.
class ReminderRow extends StatelessWidget {
  const ReminderRow(this.m, {super.key, required this.partner});

  final Message m;
  final String partner;

  @override
  Widget build(BuildContext context) {
    final ink = VInk.of(context);
    final r = m.body as ReminderBody;
    final past = !r.at.isAfter(DateTime.now());
    return Opacity(
      opacity: past ? 0.5 : 1,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: VIconView(
                VIcon.bell,
                size: 18,
                color: ink.withValues(alpha: 0.75),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(r.title, style: VText.inter(15, weight: 500)),
                  const SizedBox(height: 2),
                  Text(
                    '${reminderWhen(r.at)} · set by '
                    '${m.fromMe ? 'you' : partner}',
                    style: VText.secondary.copyWith(
                      color: ink.withValues(alpha: 0.6),
                    ),
                  ),
                  if (r.note.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      r.note,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: VText.secondary.copyWith(
                        color: ink.withValues(alpha: 0.6),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// All your reminders: those still to come, then those gone.
class AllRemindersPage extends ConsumerWidget {
  const AllRemindersPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ink = VInk.of(context);
    final (:coming, :past) = _reminders(ref);
    final partner = ref.watch(pairingProvider).partner.name;
    Widget section(String label, List<Message> list) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
          child: Text(
            label.toUpperCase(),
            style: VText.eyebrow.copyWith(color: ink.withValues(alpha: 0.55)),
          ),
        ),
        VGlass(
          radius: 22,
          tint: VPalette.of(context).glassCard,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              children: [
                for (final m in list) ReminderRow(m, partner: partner),
              ],
            ),
          ),
        ),
      ],
    );
    return VQuiet(
      child: VDetailPage(
        backLabel: 'Space',
        title: 'Reminders',
        action: Semantics(
          button: true,
          label: 'New reminder',
          child: VCircleButton(
            icon: VIcon.plus,
            size: 40,
            onTap: () => _newReminder(context, ref),
          ),
        ),
        children: [
          if (coming.isEmpty && past.isEmpty)
            Text(
              'No reminders yet.',
              style: VText.body.copyWith(color: ink.withValues(alpha: 0.6)),
            ),
          if (coming.isNotEmpty) section('Coming up', coming),
          if (past.isNotEmpty) section('Past', past),
        ],
      ),
    );
  }
}
