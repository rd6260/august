# Features

What August does, how each part behaves, and where it lives in the code. Every screen in both inks is in the [gallery](gallery.md). Codes like C15 refer to [`design/SCREENS.md`](../design/SCREENS.md).

- [Pairing](#pairing)
- [Chat](#chat)
- [Media](#media)
- [Songs](#songs)
- [Memes and GIFs](#memes-and-gifs)
- [Moments](#moments)
- [Stickers](#stickers)
- [Doodles](#doodles)
- [Calls](#calls)
- [Shared theme](#shared-theme)
- [App lock and decoy](#app-lock-and-decoy)
- [Settings](#settings)
- [Updates](#updates)
- [Crash reports](#crash-reports)

---

## Pairing

<img src="renders/welcome_night.webp" width="24%" alt="Welcome"> <img src="renders/pair_night.webp" width="24%" alt="Pair with your person"> <img src="renders/join_paper.webp" width="24%" alt="Enter their code"> <img src="renders/paired_paper.webp" width="24%" alt="Paired">

1. **Welcome:** Start, or I have a code.
2. **Your name:** your name, and an initial or a photo for your picture.
3. **Notifications:** asks for notifications, so messages, pokes and calls reach you with August closed. (The background check isn't asked for: it's off unless turned on in Settings.)
4. **Pair:** one phone shows a six-character code and its QR, with Share and Copy, a "Waiting for your person" loader and a 10-minute countdown. The other phone types the code, scans the QR, or picks a photo of it.
5. **Paired:** both names joined by a heart line, and the twelve-group **security code** to compare.

**Re-pair** (a new or lost phone): the new phone makes a code. The other phone opens Settings › Partner › Their new phone, types it, checks the new security code, and approves. Until then the new phone waits on C10.

Code: `features/onboarding/` (`onboarding_pages.dart`, `pair_card.dart`, `step_page.dart`). Protocol: [Delivery › Pairing](delivery.md#pairing).

## Chat

<img src="renders/chat_night.webp" width="24%" alt="Chat, night"> <img src="renders/chat_paper.webp" width="24%" alt="Chat, paper"> <img src="renders/chat_up1400_night.webp" width="24%" alt="Photos, a video and a song"> <img src="renders/actions_night.webp" width="24%" alt="Message actions">

**Header:** avatar, name, presence or typing, voice call, video call, and poke (long-press for the picker). Presence says "online" (and the avatar's dot shows) only while their August is on screen; the moment it isn't, "last seen 14:32" ("yesterday 22:10", "Fri 22:10", then the date), its numbers in the dot font. With **Share last seen** off on either phone (Settings › Privacy), nothing shows. How it works: [Delivery › Presence](delivery.md).

**Bubbles** (`features/chat/bubbles.dart`):

| Type | Notes |
| --- | --- |
| Text | Links underlined. Emoji-only messages drop the bubble and grow |
| Reply | A quote header with the quoted text, a media thumb or the song title. Tap it to go back to the quoted message: the chat scrolls it to the middle and lights a band across the chat behind it for a moment |
| Reactions | Six quick emoji and more, shown as chips |
| Photo | Single or a 2–4 grid with "+n". While it downloads: a ring that spins until the first bytes come, then fills with them, and "From the cloud · 1.2 of 2.4 MB". Videos and round videos show the same ring |
| Video | Thumbnail from the first frame, duration and play |
| Round video | A circle with a ring just outside it. A tap plays it right there in the chat, with sound: it grows to most of the width, the ring fills as it plays, and it shrinks back when it ends (or on another tap). One plays at a time |
| Voice | Play/pause, the real waveform filling as it plays, and the time counting up |
| Song | Thumbnail, title (scrolls when long), artist and the 15-second range; loading, then live progress |
| Meme / GIF | Autoplay, with a "via KLIPY" or "r/sub" caption |
| Sticker | No bubble: a white outline, a few degrees of tilt and a time chip |
| Moment | A centred row in the moment's colour |
| Call | Done, missed with Call back, or no answer |
| System | Date dividers, Unread, theme changes, Paired, New doodle |

**Ticks:** a clock while sending, ✓ sent, ✓✓ delivered, bold ✓✓ seen, and a dashed bubble with Retry if it failed.

**Gestures:** swipe a bubble to reply. Long-press for reactions, Reply, Copy, Save media, Info (sent, delivered, seen) and Delete for me. Long-press the wallpaper for the theme. A jump-to-bottom button shows the unread count.

**Composer** (`composer.dart`): + attach, the text field, stickers, then mic or send. Hold the mic to record a voice note (slide to cancel, lock for hands-free). Replying shows a quote bar. Settings › Enter sends turns Return into send.

## Media

<img src="renders/attach_night.webp" width="24%" alt="Attach sheet"> <img src="renders/gallery_paper.webp" width="24%" alt="Gallery picker"> <img src="renders/camera_night.webp" width="24%" alt="Camera"> <img src="renders/viewer_night.webp" width="24%" alt="Media viewer">

- **Attach sheet:** Gallery, Camera, Round video, Music, Meme, Doodle and Poke.
- **Photos and videos** come from the gallery (`image_picker`) or the camera, with a preview and caption before sending. Photos are compressed (`flutter_image_compress`).
- **Round video notes:** recorded with the front camera into a circle, with a limit, a swap camera button and cancel. Android only (`net/phone_round.dart`).
- **Voice notes:** AAC through `record`, with the waveform sampled while recording; played with `just_audio`.
- **Viewer:** full screen with zoom and swipe between items, the sender and time, and a video's seek bar (drag it, or tap a point). Everything else is behind **⋯** at the top right: **Show in chat** (the viewer closes and the chat goes to the message and lights it; from Space it switches to the chat tab first), Reply, Save (`gal`) and Share (`share_plus`). It turns to landscape.
- **Downloads:** their photos and videos come down with a ring (spinning until the first bytes, then filling). The **×** in it stops the download and keeps what came (in `partial/`, cleared with the cache); the photo then shows how much is kept, and a tap carries on from there with a Range request. One that fails is paused the same way. Closed mid-way, August carries on by itself at the next start, unless you'd stopped it.
- **Sending:** every file is sealed with its own key and goes through storage. While it goes up, photos and videos show a ring and "Sending · 12.9 of 18.4 MB", and a round video's outer ring fills with the percentage in the middle. The upload has no overall deadline: it only gives up if nothing moves for 30 seconds. See [Security › Sealing media](security.md#sealing-media).

<img src="renders/uploading_night.webp" width="24%" alt="A video and a round video going up"> <img src="renders/uploading_paper.webp" width="24%" alt="The same, paper">
- **Auto-download:** Always, on Wi-Fi, or never (Settings › Download media).
- **Share to August (Android):** August is in other apps' share sheets for photos and videos, one or several. They're copied in (the sender's links don't last), August opens the chat with the usual preview (caption, HD), and Send sends them as the gallery's would; behind the app lock, the preview waits until it's unlocked. Code: `ShareIntake.kt`, `app/share_intake.dart`.

Code: `features/media/`, `net/phone_media.dart`, `phone_voice.dart`, `phone_round.dart`.

## Songs

<img src="renders/music_night.webp" width="24%" alt="Song search"> <img src="renders/range_night.webp" width="24%" alt="Range picker"> <img src="renders/range_paper.webp" width="24%" alt="Range picker, paper">

- **Search** YouTube with `youtube_explode_dart`: thumbnail, title, channel and duration.
- **Pick 15 seconds** on a scrolling wave, with a preview that plays the window and a playhead crossing it.
- **Send:** only the video id and the range travel. Each phone finds the audio stream itself, with **NewPipe Extractor first** (through `platform/youtube.dart` and `YouTubeChannel.kt`, as in Idris), falling back to youtube_explode.
- **Audio:** the audio-only stream closest to 128 kbps (`platform/quality.dart`; Best, High and Low exist in code but aren't offered in Settings yet).
- The range picker's wave is still made up, because YouTube gives no waveform (see [`mockdata.md`](../mockdata.md)).

## Memes and GIFs

<img src="renders/gifs_night.webp" width="24%" alt="GIFs"> <img src="renders/gifs_paper.webp" width="24%" alt="GIFs, paper">

- **Reddit** memes through meme-api.com, with no key: subreddit chips such as r/wholesomememes.
- **KLIPY** GIFs, stickers, memes and clips when `AUGUST_KLIPY_KEY` is set: Trending and search.
- A sent meme carries its link, and the other phone loads it from the source.

Code: `net/web_memes.dart`, `features/stickers/tray.dart` (the GIFs and Memes tabs).

## Moments

<img src="renders/pokepicker_night.webp" width="24%" alt="Poke picker"> <img src="renders/moment_card_night.webp" width="24%" alt="A moment card, night"> <img src="renders/moment_card_paper.webp" width="24%" alt="A moment card, paper">

| Moment | Emoji | Colour | Haptic |
| --- | --- | --- | --- |
| Poke | 👉 | `#FF9E8F` | Two quick taps |
| Hug | 🫂 | `#FF8FA3` | One long swell that fades |
| Kiss | 💋 | `#FF5C7A` | Short, short, flutter |
| Miss you | 🥺 | `#F790B8` | Slow heartbeat |
| Angry poke | 😤 | `#FF6B6B` | Three hard jabs |
| Broken heart | 💔 | `#E58AA6` | One strong beat, then it falls apart |

- **Send:** tap the poke button for a Poke, or long-press it for the picker. Each moment has a **10-second cooldown**, shown faded with its seconds left.
- **In the chat:** a moment is a message from whoever sent it, for both of you: on the sender's side (no avatar), shaped like their bubbles and filled with the moment's colour, with its emoji, the word in Doto, and "Shruti sent a hug · 17:42". The colours are one warm rose family, each a little apart.
- **Arriving:** nothing covers the screen or takes the keyboard. The phone plays the moment's haptic, and for **10 s** her moment is live: it pops in from her side, the emoji beats like a heart, and it carries the reply ("Hug back"). All the while a stream of its emoji and hearts (about 90 in all) flies up through the conversation, taking no touches. When the 10 s are up, or it's answered, the reply folds away and the last emoji finish rising; the moment stays in the chat as it is. The reply sends the same moment back, except a broken heart is answered with a hug, and an angry poke with a kiss ("Send a kiss").
- **Elsewhere in the app:** on another tab, or with a page over the chat, a banner says it ("🫂 Shruti sent a hug"). On a call, the emoji fly over the call instead.
- **Closed app:** a heads-up notification on the "Pokes and hugs" channel.

Code: `features/moments/` (`moment_copy.dart`, `moment_flight.dart`, `poke_picker.dart`), the card in `features/chat/bubbles.dart` (`_MomentRow`), and `liveMomentProvider`.

## Stickers

<img src="renders/tray_night.webp" width="24%" alt="Sticker tray"> <img src="renders/photosticker_night.webp" width="24%" alt="Sticker from a photo"> <img src="renders/doodlesticker_night.webp" width="24%" alt="Sticker from a doodle"> <img src="renders/library_paper.webp" width="24%" alt="Sticker library">

- **Tray:** a Stickers / GIFs / Memes switch, search, pack tabs (Recent, Favourites, each pack, + make) over one scrolling page of four-column grids, each collection under its heading in Doto. A tab scrolls to its section; scrolling lights the tab of the section you're in. Long-press to favourite or remove. Soft filled controls, no outlines (like Settings); on GIFs and Memes, kind chips with a compact KLIPY / Reddit switch on their right.
- **WhatsApp (Android):** a **WhatsApp** button on the right of the pack tabs shows the stickers WhatsApp keeps on the phone (`Android/media/com.whatsapp/WhatsApp/Media/WhatsApp Stickers`), newest first, read live. Android only lets August read that folder after it's picked once in the folder picker (it opens there; the access is kept). Tap to send (it's copied into August as a cut-out, animated ones included); long-press to keep it in your stickers. Code: `platform/whatsapp_stickers.dart`, `WhatsAppStickers.kt`.
- **From a photo:** ML Kit subject segmentation cuts the subject out automatically (`cutout.dart`; Android only). Then Erase, Restore, Text and Outline. Photo cut-outs get a thin white ring with nothing white under the subject.
- **From a doodle:** draw it, or lasso part of a board and choose Sticker. Doodle stickers are kept as strokes and **drawn exactly as drawn**, with no white rim.
- **Long-press any sticker** (in the tray, Recent, WhatsApp, or the chat): one menu with a big look at it and where it's from. **Add to favourites** is how you keep a sticker: one from elsewhere (your partner's, WhatsApp's) is kept in a hidden "Saved" pack and shows in Favourites; **Remove from favourites** lets it go again. One you made stays in **Ours** either way, and can be deleted. Recent adds **Remove from recent**; the chat adds **Reply** and **Delete for me**. Code: `stickers/sticker_menu.dart`.
- **Collections:** **Favourites** (the ones you keep), **Ours** (every sticker sent in the chat by either of you, newest first, plus any you've made and not sent), and two automatic ones: **Recent** (the last 24 you sent) and **WhatsApp**.
- **Library** (Settings › Your stickers): the count and size, and the packs. It starts with an empty "Ours" and "Saved".

Code: `features/stickers/` (`tray.dart`, `sticker_maker.dart`, `cutout.dart`), `features/common/sticker_view.dart`.

## Doodles

<img src="renders/gallery_doodles_night.webp" width="24%" alt="Doodle gallery"> <img src="renders/board_night.webp" width="24%" alt="A board"> <img src="renders/tooloptions_night.webp" width="24%" alt="Tool options"> <img src="renders/colour_night.webp" width="24%" alt="Colour">

- **Gallery:** board cards with a thumbnail, name, who edited last and when, and a **live dot** when your partner has it open. Long-press to put it on the home screen, rename, delete or send to the chat. The board on the home screen has a small house in its corner.
- **New doodle:** a name, and a plain, dotted or lined background, or the chat wallpaper.
- **Board:** pan and zoom, your partner's live cursor, undo and redo, and more (export, send to chat, clear). It turns to landscape.
- **Ten tools:** fine liner, marker, brush, pencil, calligraphy, neon, highlighter, **text**, eraser and lasso.
- **Text:** pick T, tap the board, type and Add: the words go where you tapped, in the colour and size picked (long-press T for size and opacity). Synced like any stroke; the lasso moves, recolours or deletes them, and the eraser takes them away.
- **Board:** a rounded card clear of the top bar and the dock; the clean look throughout (soft buttons, dock and sheets, no outlines).
- **Tool options:** size with a live stroke preview, opacity, smoothing, pressure, and the nib angle for calligraphy.
- **Colour:** a wheel with brightness, recent colours, presets and hex.
- **Lasso:** move, recolour, duplicate, delete, or make a sticker.
- **Sync:** each change is a sealed `doodle` envelope: create, strokes added, the whole board after an undo, erase or lasso, rename, delete, presence, and the home screen pick.

Code: `features/doodles/` (`doodles_page.dart`, `board_page.dart`, `doodle_sheets.dart`, `paper.dart`), `features/common/strokes.dart`.

### Home screen widget (Android)

One doodle you both picked, on both home screens, changing as either of you draws.

- **Pick:** long-press a board › **Show on home screen** (or **Remove from home screen**). The pick syncs, so both widgets show the same board, and either of you can change it at any time. Without a widget yet, August offers to add one (the launcher's own "Add widget"); otherwise add **Our doodle** from the widget list.
- **Look:** the board's paper fills the widget and the drawing is fitted to the middle, with a caption such as "Shruti · 14:32" (a clock time, since the widget only redraws when the doodle changes). Resizable; tapping it opens the board. With nothing picked, it says how to pick one.
- **Staying current:** while August is open, it redraws within a second of a change. When the other phone's doodle changes, it asks the server for a silent wake-up, bunched: one 3 s after drawing pauses, and at least one every 15 s while it goes on. The woken phone peeks at the waiting doodle changes (it doesn't take them, like a notification), applies them to a copy of the board and redraws. The background check also redraws it every 8 minutes if a wake-up didn't get through.
- **Only phones with a widget are woken:** each phone tells the server whether it has one (`PUT /v1/me {"widget": …}`), and older versions never do, so they never get a wake-up they'd show as "New message".

Code: `platform/doodle_widget.dart` (drawing it, and the bridge through `home_widget`), `app/widget_sync.dart` (while open), `net/widget_refresh.dart` (in the background), `android/…/DoodleWidget.kt` and `res/layout/doodle_widget.xml`.

## Reminders

Set from the **+** menu (Reminder): a title, an optional note, and when (quick picks "In an hour", "Tonight 21:00", "Tomorrow 09:00", or the date and time wheel). It's for both of you:

- **In the chat:** one quiet line, like the chat's other notes: "🔔 Reminder set: Tomorrow 09:00". A tap opens it into the full card, in the missed calls' manner (the bell, "Reminder · Tomorrow 09:00", the title, the note, and who set it); another tap folds it back.
- **When it's due:** each phone rings on its own, with August closed too. Every reminder still to come is scheduled with Android's exact alarms (`USE_EXACT_ALARM`; `SCHEDULE_EXACT_ALARM` on Android 12 and older), again on every launch, and again after a restart. The notification is on its own **Reminders** channel at the top importance: heads-up, on the lock screen, "⏰ Book the train" with the note in full. The partner's phone schedules it as the reminder arrives, from the push handler if August is closed.
- **And in the chat again:** each phone adds a "Reminder · now" card at the bottom (the same full card, open from the start, never sent), at the time or the next time August opens.
- Deleting a reminder takes its notification back.

Code: `features/chat/reminder.dart` (the sheet, the card, `ReminderWatch`), `net/reminders.dart` (the notifications).

## Calls

<img src="renders/calling_night.webp" width="24%" alt="Calling"> <img src="renders/incoming_night.webp" width="24%" alt="Incoming"> <img src="renders/voicecall_night.webp" width="24%" alt="Voice call"> <img src="renders/videocall_night.webp" width="24%" alt="Video call">

- **Voice and video**, peer to peer over WebRTC (flutter_webrtc), set up with sealed offer and answer messages.
- **Calling:** pulsing rings, Ringing…, then Mute, End and Speaker.
- **Incoming:** "direct and encrypted", Reply with a message, Decline and Accept.
- **Voice call:** a timer in Doto, signal bars, and Mute, Speaker, Video, **Send a hug**, End and Chat.
- **Video call:** your partner full screen, you in a corner, and a control bar (flip, mute, camera off, end). It's always dark and turns to landscape.
- **Limits:** STUN only, with no TURN. It only rings while your partner's August can be reached; otherwise it's "no answer", and they see a missed call. See [Delivery › Calls](delivery.md#calls).

## Shared theme

<img src="renders/theme_night.webp" width="24%" alt="Theme sheet, night"> <img src="renders/theme_paper.webp" width="24%" alt="Theme sheet, paper">

- **Eight palettes:** night (the default), dune, moss, fog, ember and black take white ink; paper and white take black ink.
- **Your photos:** add a photo wallpaper, then set dim (0–100 %) and blur. The ink follows the photo's brightness, and you can flip it.
- **Glass:** how strong the see-through panels are.
- **Apply for both:** the theme is sent sealed (a photo through storage), last change wins, and a system row records it.

Code: `features/chat/theme_sheet.dart`, `features/common/wallpaper.dart`, `app/august_theme.dart`, `core/theme/v_palette.dart`.

## App lock and decoy

<img src="renders/setpin_night.webp" width="24%" alt="Choose a PIN"> <img src="renders/decoy_night.webp" width="24%" alt="Decoy PIN"> <img src="renders/lock_night.webp" width="24%" alt="Lock screen">

- **PIN:** set and confirm. August locks at launch and after a chosen time in the background. Five wrong tries mean a 30-second wait, and a wrong PIN shakes.
- **Decoy PIN:** opens an empty chat with a made-up name ("Neha" by default). Every action there is inert.
- **Hide in recent apps:** `FLAG_SECURE`.

Code: `features/lock/lock_pages.dart`, `features/common/keypad.dart`, `data/session.dart`.

## Space

The third tab (four tiles), for what the two of you share: reminders, then media. "Space" in Doto over the dimmed wallpaper, with a round settings button at the top right in the chat's soft glassy style (like its call buttons); its cards are glass. It will hold more; for now:

- **Reminders:** the next three still to come, soonest first (the title, when, who set it, the note), how many are coming up, and "New reminder" (the chat's sheet, sent into the chat). The header opens **Reminders**: those coming up, then the past ones, faded, with + for a new one.
- **Media in the chat:** a card with the eight newest photos and videos (a video marked with its length) and how many there are. A photo opens the viewer, swiping through them all; the card's header opens **Media**, everything from the chat by month, newest first, three across.
- **Settings** is behind the settings button (two sliders) at the top right, opened over the tabs; back returns to Space.

Code: `features/space/space_page.dart`.

## Settings

Opened from the settings button on Space.

<img src="renders/settings_night.webp" width="24%" alt="Settings"> <img src="renders/partner_night.webp" width="24%" alt="Partner"> <img src="renders/storage_night.webp" width="24%" alt="Storage"> <img src="renders/about_night.webp" width="24%" alt="About">

| Section | Has |
| --- | --- |
| You | Name and picture, sent sealed to your partner |
| Partner | Paired since, last seen (Online, a time, or Not shared), the security code, Their new phone (re-pair), messages waiting on the server, Unpair |
| Chat | Enter sends, Autoplay GIFs, Download media |
| Look | Solid panels (cards and composer solid instead of see-through) |
| Notifications | Message previews, per-moment sounds, and the background check: off unless turned on here, with when it last ran |
| Privacy | App lock, Change PIN, Decoy PIN, Lock after, Hide in recent apps |
| Stickers | Your sticker library |
| Storage | Space by kind (photos, videos, round, voice, doodles, wallpapers), clear per kind, and Clear cache (meme and song previews) |
| About | Check for updates (Android), then the mark, version, licences (Doto, Inter, NewPipe Extractor, youtube_explode_dart, OkHttp, flutter_webrtc and more), the developer, and "See a test crash report" |

**Unpair** (C41): it says what gets deleted, asks you to type UNPAIR, and has an option to also delete the history on this phone.

Code: `features/settings/` (`settings_page.dart`, `settings_pages.dart`, `update.dart`).

## Updates

On Android, August checks the latest GitHub release's `update.json` at launch, on resume every 6 hours, and from Settings › Check for updates. When a newer build is out:

1. A card in Chat (it can be closed for that version) and a row in Settings open the update sheet.
2. **Update** downloads the APK with progress, resuming if it's interrupted.
3. August checks the **size, SHA-256, signer and versionCode** before installing.
4. **Install** uses a PackageInstaller session. The first time, Android asks to allow installing unknown apps; after that it skips its own confirm screen.
5. Afterwards there's a quiet "August updated" notification, and "What's new" once on the next launch.

Google Play Protect may still ask you to scan each new APK. Details are in [Releases › Over-the-air updates](releases.md#over-the-air-updates).

## Crash reports

<img src="renders/crash_night.webp" width="24%" alt="Crash report, night"> <img src="renders/crash_paper.webp" width="24%" alt="Crash report, paper">

Uncaught errors (Dart, and native crashes from the last run) open a **"Something broke"** overlay with the full report: version, device, what, where and the stack. You can copy it, save it to Downloads, or go back to August. Settings › About › See a test crash report shows one on purpose.

Code: `features/crash_overlay.dart`, `platform/crash_log.dart`, `CrashFiles.kt`.
