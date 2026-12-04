import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/version.dart';
import '../../core/icons/v_icons.dart';
import '../../core/widgets/v_buttons.dart';
import '../../core/widgets/v_controls.dart';
import '../../core/widgets/v_glass.dart';
import '../../core/widgets/v_list.dart';
import '../../core/widgets/v_page.dart';
import '../../core/widgets/v_progress.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../platform/data_home.dart';
import '../../data/together.dart';
import '../../platform/together_widget.dart';
import '../common/together_picker.dart';
import '../common/avatar.dart';
import '../dev/dev_pages.dart';
import '../common/choice_sheet.dart';
import '../common/overlay.dart';
import '../common/parts.dart';
import '../common/toast.dart';
import '../lock/lock_pages.dart';
import '../stickers/sticker_maker.dart';
import 'photo_crop.dart';
import 'settings_pages.dart';
import 'update.dart';
import '../../net/updater.dart';
import '../doodles/doodles_page.dart' show showConfirm;

/// Settings (C36), from the gear on Us: you, your partner, chat,
/// notifications, privacy, stickers, storage and About.
class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  static String checkLine({required bool neon, DateTime? last}) {
    if (!neon) return 'Every 8 min · last 2 min ago';
    if (last == null) return 'Every 8 min · not yet';
    final m = DateTime.now().difference(last).inMinutes;
    return 'Every 8 min · last ${m < 1 ? 'just now' : '$m min ago'}';
  }

  /// Your name, your picture, or back to your initial.
  Future<void> _you(BuildContext context, WidgetRef ref) async {
    final hasPhoto = ref.read(pairingProvider).me.photo != null;
    final what = await showChoiceSheet<String>(
      context,
      title: 'You',
      choices: [
        const Choice('name', 'Change name', icon: VIcon.doodle),
        const Choice('photo', 'Choose a photo', icon: VIcon.image),
        if (hasPhoto)
          const Choice('initial', 'Use my initial', icon: VIcon.close),
      ],
    );
    if (what == null || !context.mounted) return;
    switch (what) {
      case 'name':
        await _rename(context, ref);
      case 'photo':
        final source = ref.read(mediaSourceProvider);
        if (source == null) return;
        // Picked, then fitted in the circle.
        final path = await pickProfilePhoto(context, source);
        if (path == null) return;
        _say(ref, SystemKind.photo, 'You changed your profile picture');
        ref.read(pairingProvider.notifier).setPhoto(path);
        unawaited(
          ref.read(pairRepositoryProvider).setPhoto(path).catchError((_) {}),
        );
      case 'initial':
        _say(ref, SystemKind.photo, 'You removed your profile picture');
        ref.read(pairingProvider.notifier).setPhoto(null);
        unawaited(
          ref.read(pairRepositoryProvider).setPhoto(null).catchError((_) {}),
        );
    }
  }

  /// In the chat, as a theme change is: "You changed …", by name on
  /// theirs. Sent before the change itself, so their phone still has your
  /// old name to say it with.
  static void _say(WidgetRef ref, SystemKind kind, String text) =>
      ref.read(messagesProvider.notifier).send(SystemBody(kind, text));

  Future<void> _rename(BuildContext context, WidgetRef ref) async {
    final c = TextEditingController(text: ref.read(pairingProvider).me.name);
    final name = await showVSheet<String>(
      context,
      title: 'Your name',
      builder: (context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          VTextField(
            controller: c,
            autofocus: true,
            onSubmitted: (v) => Navigator.of(context).pop(v),
          ),
          const SizedBox(height: 14),
          VButton.primary(
            'Save',
            onPressed: () => Navigator.of(context).pop(c.text),
          ),
        ],
      ),
    );
    c.dispose();
    final before = ref.read(pairingProvider).me.name;
    if (name != null && name.trim().isNotEmpty && name.trim() != before) {
      _say(ref, SystemKind.name, 'You changed your name to ${name.trim()}');
      ref.read(pairingProvider.notifier).rename(name.trim());
      unawaited(
        ref
            .read(pairRepositoryProvider)
            .setName(name.trim())
            .catchError((_) {}),
      );
    }
  }

  Future<void> _setPin(BuildContext context, WidgetRef ref) async {
    final pin = await pushPage<String>(
      context,
      (_) => const PinEntryPage(eyebrow: 'App lock', back: 'Privacy'),
    );
    if (pin != null) ref.read(sessionProvider.notifier).setPin(pin);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pairing = ref.watch(pairingProvider);
    final session = ref.watch(sessionProvider);
    final settings = ref.watch(settingsProvider);
    final storage = ref.watch(storageProvider);
    final cache = ref.watch(storageRepositoryProvider).cacheBytes;
    final s = ref.read(settingsProvider.notifier);
    final used = storage.fold<int>(0, (n, u) => n + u.bytes);
    final lock = session.pin.isNotEmpty;
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final since = pairing.since;
    final together = ref.watch(togetherSinceProvider);

    // Opened from Us's gear, over the tabs: back goes to Us.
    return VDetailPage(
      backLabel: 'Space',
      title: 'Settings',
      children: [
        VListGroup(
          dividerIndent: 72,
          children: [
            VListRow(
              leading: Avatar(pairing.me, size: 44, filled: true),
              title: pairing.me.name,
              subtitle: 'Your name and picture',
              onTap: () => _you(context, ref),
            ),
            VListRow(
              leading: Avatar(pairing.partner, size: 44),
              title: pairing.partner.name,
              subtitle:
                  'Paired since ${since.day} ${months[since.month - 1]} ${since.year}',
              onTap: () => pushPage<void>(context, (_) => const PartnerPage()),
            ),
          ],
        ),
        VListGroup(
          children: [
            // The same on both phones: either of you can change it.
            VListRow(
              title: 'Together since',
              value: togetherDate(together),
              subtitle: ref.watch(togetherProvider) == null
                  ? 'The day you paired · tap to change'
                  : togetherSpan(together),
              onTap: () => editTogether(context, ref),
            ),
            if (TogetherWidget.supported)
              const VListRow(
                title: 'Time together widget',
                subtitle: 'Your days together on the home screen',
                value: 'Add',
                onTap: TogetherWidget.add,
              ),
          ],
        ),
        VListGroup(
          label: 'Chat',
          children: [
            VListRow(
              title: 'Enter sends',
              trailing: VSwitch(
                value: settings.enterSends,
                onChanged: (v) => s.update((x) => x.copyWith(enterSends: v)),
              ),
            ),
            VListRow(
              title: 'Autoplay GIFs',
              trailing: VSwitch(
                value: settings.autoplayGifs,
                onChanged: (v) => s.update((x) => x.copyWith(autoplayGifs: v)),
              ),
            ),
            VListRow(
              title: 'Download media',
              value: settings.autoDownload.label,
              onTap: () async {
                final v = await showChoiceSheet<AutoDownload>(
                  context,
                  title: 'Download media',
                  selected: settings.autoDownload,
                  choices: [
                    for (final a in AutoDownload.values)
                      Choice(a, a.label, sub: a.note),
                  ],
                );
                if (v != null) s.update((x) => x.copyWith(autoDownload: v));
              },
            ),
            VListRow(
              title: 'Solid panels',
              subtitle: settings.solidPanels
                  ? 'Cards and the composer are solid'
                  : 'The wallpaper shows through cards',
              trailing: VSwitch(
                value: settings.solidPanels,
                onChanged: (v) => s.update((x) => x.copyWith(solidPanels: v)),
              ),
            ),
          ],
        ),
        VListGroup(
          label: 'Notifications',
          children: [
            VListRow(
              title: 'Pokes and messages',
              onTap: () =>
                  pushPage<void>(context, (_) => const NotificationsPage()),
            ),
            VListRow(
              title: 'Background check',
              subtitle: ref.watch(settingsProvider).backgroundCheck
                  ? checkLine(
                      neon: ref.watch(onNeonProvider),
                      last: ref.watch(backgroundCheckProvider).value,
                    )
                  : null,
              value: ref.watch(settingsProvider).backgroundCheck ? 'On' : 'Off',
              onTap: () =>
                  pushPage<void>(context, (_) => const NotificationsPage()),
            ),
          ],
        ),
        VListGroup(
          label: 'Privacy',
          children: [
            VListRow(
              title: 'App lock',
              trailing: VSwitch(
                value: lock,
                onChanged: (on) => on
                    ? _setPin(context, ref)
                    : ref.read(sessionProvider.notifier).removeLock(),
              ),
            ),
            if (lock) ...[
              VListRow(title: 'Change PIN', onTap: () => _setPin(context, ref)),
              VListRow(
                title: 'Decoy PIN',
                subtitle: session.decoyPin == null
                    ? 'Off'
                    : 'Opens an empty chat with ${session.decoyName}',
                value: session.decoyPin == null ? null : 'Set',
                onTap: () =>
                    pushPage<void>(context, (_) => const DecoyPinPage()),
              ),
              VListRow(
                title: 'Lock after',
                value: settings.lockAfter.label,
                onTap: () async {
                  final v = await showChoiceSheet<LockAfter>(
                    context,
                    title: 'Lock after',
                    selected: settings.lockAfter,
                    choices: [
                      for (final l in LockAfter.values) Choice(l, l.long),
                    ],
                  );
                  if (v != null) s.update((x) => x.copyWith(lockAfter: v));
                },
              ),
            ],
            VListRow(
              title: 'Share last seen',
              subtitle: 'Off: neither of you sees when the other is on August',
              trailing: VSwitch(
                value: settings.shareLastSeen,
                onChanged: (v) => s.update((x) => x.copyWith(shareLastSeen: v)),
              ),
            ),
            VListRow(
              title: 'Hide in recent apps',
              subtitle: lock
                  ? 'The app lock hides August there already; this also '
                        'blocks screenshots'
                  : 'Also blocks screenshots of August',
              trailing: VSwitch(
                value: settings.hideInRecents,
                onChanged: (v) => s.update((x) => x.copyWith(hideInRecents: v)),
              ),
            ),
          ],
        ),
        VListGroup(
          label: 'Storage',
          children: [
            VListRow(
              title: 'Media on this phone',
              value: bytes(used),
              onTap: () => pushPage<void>(context, (_) => const StoragePage()),
            ),
            VListRow(
              title: 'Your stickers',
              value:
                  '${ref.watch(stickersProvider).fold<int>(0, (n, p) => n + p.stickers.length)}',
              onTap: () =>
                  pushPage<void>(context, (_) => const StickerLibraryPage()),
            ),
            VListRow(
              title: 'Clear cache',
              subtitle: 'Meme and song previews',
              value: bytes(cache),
              chevron: false,
              onTap: () async {
                unawaited(HapticFeedback.selectionClick());
                final sure = await showConfirm(
                  context,
                  title: 'Clear the cache?',
                  body:
                      'Frees ${bytes(cache)} of meme and song previews. They '
                      'load again when needed; your chats and media stay.',
                  yes: 'Clear',
                );
                if (sure != true) return;
                await ref.read(storageRepositoryProvider).clearCache();
                if (context.mounted) showToast(context, 'Cache cleared');
              },
            ),
          ],
        ),
        // The dev flavor: which profile this is, and switching.
        if (isDev)
          VListGroup(
            label: 'Developer',
            children: [
              CurrentProfileName(
                builder: (context, name) => VListRow(
                  title: 'Profile',
                  subtitle: 'Its own pairing and chat, kept in phone storage',
                  value: name,
                  onTap: () =>
                      pushPage<void>(context, (_) => const ProfilesPage()),
                ),
              ),
            ],
          ),
        if (showsUpdate(ref.watch(updaterProvider))) const UpdateCard(),
        VListGroup(
          dividerIndent: 72,
          note: "Your chats live on your phones. The server only holds sealed messages until they're delivered.",
          children: [
            VListRow(
              leading: const AugustMark(size: 44),
              title: 'August',
              subtitle: 'Version $augustVersion · licences, developer',
              onTap: () => pushPage<void>(context, (_) => const AboutPage()),
            ),
            if (ref.watch(updaterProvider) is! UpdateUnsupported)
              const _CheckForUpdates(),
          ],
        ),
      ],
    );
  }
}

/// Settings › Check for updates: looks now, and says so when there's
/// nothing new.
class _CheckForUpdates extends ConsumerWidget {
  const _CheckForUpdates();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(updaterProvider);
    final checking = s is UpdateChecking;
    return VListRow(
      title: 'Check for updates',
      subtitle: switch (s) {
        UpdateChecking() => 'Checking GitHub…',
        UpdateUpToDate() => "You're on the latest",
        UpdateFailed(release: null, :final message) => message,
        _ when s.release != null => 'August ${s.release!.version} is out',
        _ => 'Updates come from GitHub, right here',
      },
      trailing: checking ? const VSpinner(size: 20) : null,
      chevron: false,
      onTap: checking
          ? null
          : () async {
              unawaited(HapticFeedback.selectionClick());
              final up = ref.read(updaterProvider.notifier);
              await up.check(manual: true);
              if (!context.mounted) return;
              final now = ref.read(updaterProvider);
              if (now.release != null) {
                await showUpdateSheet(context);
              } else if (now is UpdateUpToDate) {
                showToast(context, "You're on the latest August");
              }
            },
    );
  }
}
