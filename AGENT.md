# AGENT.md: working on August

August is a private chat app for two people: Flutter (Cupertino only) with Riverpod and go_router, a Neon backend in `backend/`, Android first, with a Linux desktop build. This file is the short operational guide for a new session. The longer docs it points to are accurate and worth reading when a task touches their area.

| Doc | Read it for |
| --- | --- |
| `docs/development.md` | Tools, mock vs real mode, flavors, phone and Linux builds, conventions, test suites |
| `docs/releases.md` | Versioning, the release workflow, over-the-air updates |
| `docs/architecture.md`, `docs/delivery.md`, `docs/security.md` | How messages, media and keys move |
| `backend/README.md` | Neon setup, deploy, schema |
| `mockdata.md` | What the mock partner does, and stand-in values still drawn into widgets |

## The everyday loop

```bash
flutter analyze                 # info notes only (see below); no warnings or errors
flutter test                    # ~356 tests, about 40 s; CI runs exactly this
git checkout -- linux/flutter pubspec.lock   # after any flutter command, see "Local churn"
```

- **Mock mode** (no `env.json`): every repository is a mock and the partner is "Shruti". She types and then replies **about 4 s after you send** (later on a slow machine), sends moments back, and answers calls.
- **Real mode:** `flutter run --flavor dev --dart-define-from-file=env.json` on Android. On Linux, leave out `--flavor`. `env.json` is git-ignored; `env.example.json` shows its shape.
- **The user runs the app on their own phone** (dev flavor) and on Linux, and reports back with crash text or screenshots. Agents verify with tests and renders (below), not on a device.

## Local churn: never commit it

- **Flutter versions differ.** This machine has **Flutter 3.50.0**; CI pins **3.47.9** (`.github/workflows/release.yml`).
- **`pub get` rewrites files.** Every `flutter` command that runs it (test, run, build, analyze) rewrites `pubspec.lock` (test-only `meta` and `test_api` bumps) and reorders `linux/flutter/generated_plugin_registrant.cc` and `generated_plugins.cmake`.
- **Revert them** with `git checkout -- linux/flutter pubspec.lock` before committing. The user notices them in `git status`.
- **`android/build/`** is build output, untracked. Leave it alone.
- **Analyzer notes:** `flutter analyze` shows about 20 info notes, all "`package:flutter/cupertino.dart` is deprecated" (it's deprecated in the newer local SDK). They're expected. Anything else is new and must be fixed. Analysis excludes `test_peek/`, `android/` and `linux/`.

## Conventions that tests enforce or the user expects

- **No Material:** never import `package:flutter/material.dart`.
- **Colours only via `VColors`:** `test/design/no_banned_colors_test.dart` fails on any `Color(…)` outside `lib/core/theme/v_colors.dart`. Use `withValues(alpha:)` on `VColors`, `VInk.of(context)` or `VPalette.of(context)` colours.
- **Text via `VText`:** Doto for titles and numbers, Inter for the rest.
- **Lists:** `GridView` and `ListView` need `padding: EdgeInsets.zero`.
- **The "clean look":** the redesigns this project keeps asking for. Wrap a screen in `VQuiet` (`lib/core/widgets/v_surface.dart`), and ink outlines (`VOutlined`, circle buttons, avatars) and `VGlass` borders become soft fills. Keep an outline only where it carries meaning, such as a selection ring, a failed message's dashes, or a crop frame (`quietable: false`).
- **Muted secondary text:** use the theme's ink at 0.5–0.6 alpha.
- **Check both themes:** every screen on a dark (`night`) and a light (`paper`) wallpaper.
- **Pages have no Scaffold:** pushed pages don't move up for the keyboard. Pad with `MediaQuery.viewInsetsOf(context).bottom` yourself; see `MediaPreview` and `chat_page.dart`'s `_Lift`.
- **Comments say why**, in plain sentences.
- **User decisions to remember:**
  - Assume everyone runs the latest app version; no compatibility shims for old clients.
  - The prod flavor must stay private and secure. The dev flavor storing data in plain phone storage is fine.

## Seeing what you built: renders

There's no device, so renders replace screenshots. `test_peek/` is **git-ignored scratch** for throwaway "peek" tests. Write a test that pumps `AugustApp`, opens the screen, and calls `matchesGoldenFile('out/<name>.png')`. Then:

```bash
flutter test test_peek/<file>_test.dart --update-goldens   # writes test_peek/out/*.png
```

- **Setup:** pick the wallpaper with `c.read(chatThemeProvider.notifier).set(ChatTheme(wallpaper: WallpaperRef.builtin('night' | 'paper')))`, and unlock first with `sessionProvider` `copyWith(locked: false)`.
- **Phone size:** `t.view.physicalSize = Size(1170, 2532)` with `devicePixelRatio = 3`.
- **Viewing:** downscale and place side by side with Python and PIL (`Image.open(...).resize((390, …))`), then look at the PNG.
- **Render limits:** they don't draw `Image.asset` or file images (blank), or colour emoji (monochrome). That isn't a bug.

## Writing widget tests (traps hit in this project)

- **Semantics:** `find.bySemanticsLabel` needs `t.ensureSemantics()` first. Build such finders lazily, inside the test, never at the top of `main`.
- **Wrong spot on CI:** on Flutter **3.47** (CI), tapping a `find.bySemanticsLabel` finder can land at the **centre of the screen**, not on the widget. Locally (3.50) it works, so the test passes here and fails in CI. For anything you tap, find the widget itself: `find.byWidgetPredicate((w) => w is Semantics && (w.properties.label?.endsWith('…') ?? false))`, or `find.descendant(of: …, matching: find.text(…))`.
- **Don't wait a fixed time for async UI:** the mock's reply time varies. Pump in a loop until the widget appears (with a cap), then let animations settle before tapping. A banner tapped mid-slide is still above the screen, and the tap misses.
- **Real file I/O:** it doesn't complete inside a widget test's fake clock. Wrap it in `t.runAsync(...)`, and pump in a loop alternating `runAsync(Future.delayed(50 ms))` with `t.pump()`. See the profiles test in `test/profiles_test.dart`.
- **Nested fades:** `AnimatedOpacity` lookups can hit `VTappable`'s own press fade. Multiply every `AnimatedOpacity` ancestor's opacity rather than taking `.first`.
- **The same screen in a loop:** pumping the same `StatefulWidget` type again reuses its state. Give each round a `ValueKey`.
- **Recording what's sent:** override `chatRepositoryProvider` with a `MockChatRepository` subclass. See `_Recording` in `test/doodle_menu_test.dart`.
- **Moments:** an arriving one is live for **10 s** (`LiveMoment.length`): its card in the chat carries the reply and Close, and its emoji keep flying until it folds, then a few seconds more as the last land. Tests wait with `settle(tester, …)` rather than a fixed pump.

## Reproducing a CI-only test failure

CI's Flutter is older than this machine's, so a test can pass here and fail there. To check against CI's version:

```bash
S=<scratchpad>
git clone -q --depth 1 -b 3.47.9 https://github.com/flutter/flutter.git $S/flutter-3.47.9
git worktree add --detach $S/aug HEAD
cd $S/aug && $S/flutter-3.47.9/bin/flutter test            # or one file
git worktree remove --force $S/aug                          # when done
```

- **Read a failed run:** `gh run list -L 5` and `gh run view <id> --log-failed | grep -E "❌|##\[error\]"`.
- **Ignore false alarms:** test names like `update_ui_test.dart: night: failed` contain the word "failed" but are passing tests.

## Versioning and releasing

**Every push to `main` builds and publishes a release**, so pushing is outward-facing. **Only commit or push when the user asks.** They say "commit", or "commit and push"; when they ask for several features "one by one", commit each separately.

### Bumping the version

**Bump the version before any push meant to release.** CI fails at "Check the version went up" if the arm64 versionCode isn't above the latest release's, and that is what happened on 2026-11-28, when 0.34.2 was already released. The version lives in three places, and `test/version_test.dart` checks that they agree:

| File | What |
| --- | --- |
| `pubspec.yaml` | `version: X.Y.Z+N` (name + build number) |
| `lib/app/version.dart` | `augustVersion = 'X.Y.Z'` |
| `test/settings_test.dart` | `'Version X.Y.Z · licences, developer'` (twice) |

- **versionCode:** 2000 + N for arm64, through `--split-per-abi`. Never drop that flag.
- **Check what's out:** `gh release list -L 3` shows the latest release (tag `vX.Y.Z-<sha>`).

### Commit messages

A sentence-case subject ending in the version, like `Fix X (0.34.2)`, then a body saying what changed and why. End with the attribution line the session's instructions give. Subjects since the last release become the update's "What's new" (the version suffix is stripped).

### What CI does (`.github/workflows/release.yml`)

1. Checks out the repo and sets up Java 17 and **Flutter 3.47.9**.
2. Decodes the keystore from secrets.
3. Runs `flutter test`; any failure stops the release.
4. Writes `env.json` from secrets.
5. Fetches Gradle through mirrors and lowers Gradle's memory to fit the runner.
6. Builds the **prod flavor, arm64 only**, as `August-<version>.apk`.
7. Checks the APK isn't signed with the debug key.
8. Writes `update.json` (URL, SHA-256, size, versionCode, notes).
9. Checks the version went up.
10. Writes the release notes: a "What's new" list of the commits since the last release, then the commit.
11. Publishes the GitHub release.

Runs take about 8 minutes.

### After a push

Watch it with `gh run watch <id> --exit-status`, or run that in the background. Report whether it published.

### Releasing from this machine

**Only when the user explicitly asks for a local release.** This publishes to every installed phone, so never choose it yourself to save time, and never cancel a CI run unless the user asks. CI takes about 8 minutes; the user may cancel it and ask for the release to be built here instead. A local build takes about 2½ minutes. This is how 0.34.3 was released on 2026-11-28. It follows CI's steps exactly, and **skips none of its checks**.

1. **Bump, test, commit and push** (see above). The tag must point at a commit GitHub has. The push starts CI: cancel that run with `gh run cancel <id>` (or the user already has), so it can't publish the same tag too.
2. **Build** the signed prod APK. The signing variables live in `~/.android/august-release.env` (never print them), and `env.json` holds the backend URLs:

   ```bash
   . ~/.android/august-release.env
   flutter build apk --release --split-per-abi --flavor prod --target-platform android-arm64 \
     --dart-define-from-file=env.json
   ```

   Output: `build/app/outputs/flutter-apk/app-arm64-v8a-prod-release.apk`. Revert `linux/flutter` and `pubspec.lock` afterwards.
3. **Stage the files** in a scratch folder as `August-<version>.apk`.
4. **Check the signer:** `apksigner verify --print-certs` must not mention "Android Debug". The SDK is at `~/.local/src/Android/Sdk`; use the newest `build-tools/*/apksigner` and `aapt2`.
5. **Write `update.json`** with the same script as the workflow's "Write the update manifest" step (copy its Python), with `TAG=v<version>-<short sha>`, `REPO=rd6260/august`, and the APK path pointing at the scratch folder.
   - **Run `git fetch --tags` first.** Otherwise `git describe --tags --abbrev=0 --match 'v*' HEAD^` finds an older tag, and "What's new" lists too many commits.
6. **Check the version went up:** the new versionCode must be above the one in `https://github.com/rd6260/august/releases/latest/download/update.json`.
7. **Write the notes** as the workflow's "Write the release notes" step does: `## What's new`, a bullet per commit subject since the last release (newest first, version suffix stripped, no repeats), then the commit line and the APK line below.
8. **Publish:**

   ```bash
   gh release create v<version>-<short sha> --target "$(git rev-parse <short sha>)" \
     --title "August <version>" --latest \
     --notes-file <scratch>/release-notes.md \
     <scratch>/August-<version>.apk <scratch>/update.json
   ```

   `--target` needs the **full** SHA; a short one fails with "Release.target_commitish is invalid".
9. **Verify:** the APK URL answers 200 with the right size, and `releases/latest/download/update.json` returns the new version. That link can serve the old file for a few seconds after publishing; add `?x=<random>` to skip the cache.

Tell the user the APK was built with local Flutter (3.50), not CI's 3.47.9.

### How phones update

`lib/net/updater.dart` checks `update.json` at launch and on resume, **at most every 6 hours** (`Updater.every`). Settings › Check for updates checks immediately. The dev flavor never self-updates.

## Pending clean-ups

Code that exists only for a one-time step and must go in a **later** release. Do these when preparing that release, and delete each line here once done.

- **In the release after 0.36.0 (0.37.0):** drop the `moose.json` → drift import. 0.36.0 moves the on-phone store from `moose.json` into `august.db` (drift); every phone that installs 0.36.0 imports once and keeps `moose.json.pre-drift` as a backup. Then remove:
  - `LocalStore._importJson` and its call in `LocalStore.open` (`lib/net/local_store.dart`), and the `'importing'` row it uses;
  - the `moose.json` fallback in `Profiles._partnerIn` and the `moose.json` checks in `Profiles.moveInPrivateData` (`lib/platform/data_home.dart`);
  - the `from moose.json` test group in `test/net/store_test.dart` and the `moose.json` profile test in `test/profiles_test.dart`;
  - add a one-line delete of any leftover `moose.json.pre-drift` in `LocalStore.open` (remove that line too, a release later).
  - Search `TODO(0.37.0)` to find them all.

## Flavors, devices, data

- **One app ID, two flavors:** `com.rd6260.august` is shared by **prod** ("August": private storage, Keystore secrets, self-updates; what CI ships) and **dev** ("August Dev": local builds), so only one is installed at a time.
- **Dev data:**
  - Lives in `/storage/emulated/0/August/profiles/<id>/`, so it survives a reinstall. It needs "All files access".
  - `August/current.json` names the profile in use.
  - **Profiles:** in Settings › Profiles, a tap switches (restarting the app) and a long-press opens Switch or Delete.
- **Linux:**
  - Data is in `~/.local/share/com.rd6260.august/`.
  - Media plays through media_kit (libmpv). `linux/runner/CMakeLists.txt` links `libgcc_s` first, so LuaJIT inside libmpv doesn't bind to Flutter's `_Unwind_*` symbols and segfault. Keep it.
  - Push, the background check and self-update don't exist on Linux.
- **Several engines (isolates) on Android:** the app itself, the FCM background handler, the flutter_foreground_task background check, and home_widget's background worker. They share state only through files.
  - **`lib/platform/on_screen.dart`:** a cross-isolate "August is on screen" flag file, fresh for 25 s. Notifications check it, so none show while the app is open. In-app, `lib/app/message_banner.dart` shows a banner when you're not on the chat.
  - **The home screen widget** is drawn in home_widget's background engine (`august://redraw`), not the app's. The app's GPU readback came out sheared into bands on some phones.
- **Backend:**
  - Neon: a Hono API Function, Postgres, Realtime, an S3 bucket, and Managed Auth.
  - Firebase FCM data-only pushes. The service-account key `backend/firebase-sa.json` is git-ignored.
  - Deploy with `cd backend && npm run deploy`; details in `backend/README.md`. App changes rarely need it.

## Where things live (the parts touched most)

| Area | Files |
| --- | --- |
| App shell, routes, listeners (calls, moments, banner, updates) | `lib/app/shell.dart`, `router.dart`, `app.dart` |
| Shared theme and wallpaper | `lib/app/august_theme.dart`, `lib/features/common/wallpaper.dart` |
| Chat | `lib/features/chat/` (`chat_page.dart`, `bubbles.dart`, `composer.dart`, `chat_hooks.dart`, `message_actions.dart`, `theme_sheet.dart`) |
| Reactions row (messages and stickers) | `lib/features/common/reaction_bar.dart` |
| Stickers | `lib/features/stickers/` (`tray.dart`, `sticker_menu.dart`, `sticker_maker.dart` has `normalise`) |
| Media (attach, gallery, preview, camera, viewer) | `lib/features/media/` |
| Doodles and the home widget | `lib/features/doodles/`, `lib/platform/doodle_widget.dart`, `lib/net/widget_refresh.dart` |
| Reminders (+ menu › Reminder; cards, notifications) | `lib/features/chat/reminder.dart`, `lib/net/reminders.dart` |
| Moments (poke, hug, …) | `lib/features/moments/` (`moment_copy.dart`, `moment_flight.dart`, `poke_picker.dart`); the card is `_MomentRow` in `lib/features/chat/bubbles.dart`; `VMoment` in `lib/core/theme/v_colors.dart` |
| Space (third tab: the chat's media; its settings button opens Settings) | `lib/features/space/space_page.dart` |
| Settings, About, dev pages | `lib/features/settings/`, `lib/features/dev/dev_pages.dart` |
| State | `lib/data/providers.dart`, `lib/data/models.dart` |
| On-phone store (drift: `august.db`) | `lib/net/local_store.dart`, `lib/net/db/august_db.dart` (+ generated `august_db.g.dart`: after changing tables, `dart run build_runner build --delete-conflicting-outputs`, and commit the `.g.dart`) |
| Network, wire format, push, updater | `lib/net/` |
| Mock data and repositories | `lib/mock/` |
| Design widgets | `lib/core/widgets/` (`VGlass`, `VQuiet`/`VOutlined`, `VSlider`, `VSegmented`, `VListRow`, `VPill`, `VCircleButton`, …) |
