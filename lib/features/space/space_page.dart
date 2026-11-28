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
import '../../data/providers.dart';
import '../common/art.dart';
import '../common/overlay.dart';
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
      ),
    );

/// Space (the third tab): what the two of you share. For now, the media
/// from the chat; Settings is behind the button at the top. The title is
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
    const radius = BorderRadius.all(Radius.circular(10));
    return Semantics(
      button: true,
      label: '${length == null ? 'Photo' : 'Video'} from ${item.from}',
      child: GestureDetector(
        onTap: onTap,
        child: ArtBox(
          art: media.art,
          // A video's file isn't a picture: its first frame stands in.
          path: length == null ? media.path : null,
          radius: radius,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (length != null && media.path != null)
                ClipRRect(borderRadius: radius, child: VideoFrame(media.path!)),
              if (length != null)
                Positioned(
                  left: 6,
                  bottom: 5,
                  child: OnMedia(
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
          ),
        ),
      ),
    );
  }
}
