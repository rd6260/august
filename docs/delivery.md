# Delivery

How a message gets from one phone to the other, whether August is open, in the background or closed.

## The mail lifecycle

```mermaid
sequenceDiagram
  participant S as Rohan's August
  participant API as api (Neon Function)
  participant DB as Postgres mailbox
  participant RT as Neon Realtime
  participant FCM as Firebase
  participant A as Shruti's August

  S->>S: seal envelope (XChaCha20-Poly1305)
  S->>API: POST /v1/mail {id, kind, body}
  API->>DB: insert (on conflict do nothing)
  API-->>FCM: data-only push (msg, moment, call)
  API-->>S: committed
  DB-->>RT: new row
  RT-->>API: change for Shruti
  API-->>A: WebSocket /v1/live {"type":"mail"…}
  A->>A: open, apply, save to august.db
  A->>API: POST /v1/mail/ack {ids}
  API->>DB: delete
  A->>API: POST /v1/mail (receipt: delivered / seen)
```

1. **Send:** the phone picks a UUID, seals the envelope and posts it. Posting the same id twice stores it once, so retries are safe.
2. **Store:** a single SQL statement inserts into `mailbox`, taking the couple and the recipient from the sender's membership, so a member can only ever write to their own partner.
3. **Wake:** for `msg`, `moment` and `call`, the API sends a data-only, high-priority FCM push. It carries the sealed body when it's under 3 KB. A token that FCM reports as unregistered is cleared.
4. **Deliver:** if the partner's August is connected, Realtime sees the new row and the API forwards it over the WebSocket.
5. **Apply and ack:** the phone opens a batch, applies it, saves it, then acks the ids, and the server deletes them. Anything left over 30 days is dropped too.
6. **Receipts:** the receiver sends `receipt` envelopes back: delivered when the mail lands, and seen when the chat is on screen.

## Envelope kinds

| Kind | Carries | Pushed |
| --- | --- | --- |
| `msg` | A message: text, media reference, sticker, song, meme, or a reaction or reply | ✓ |
| `receipt` | Delivered or seen, for a list of ids | |
| `typing` | Typing started or stopped | |
| `moment` | Poke, Hug, Kiss or Miss you | ✓ |
| `theme` | The shared wallpaper (last write wins) | |
| `doodle` | A board op: create, strokes, rename, delete or presence | |
| `call` | A call's offer, answer, decline and end, and the call's row in the chat | ✓ |
| `rtc` | Accepted by the server, but not used by this version | |

The server only sees the kind. Inside, `lib/net/wire.dart` defines the plaintext both phones agree on: `MessageEnvelope`, `ReceiptEnvelope`, `TypingEnvelope`, `ReactEnvelope`, `CallEnvelope`, `ProfileEnvelope`, `DoodleEnvelope` and `ThemeEnvelope`.

## The wire format

- **JSON inside the sealed box.** `fromMe` is never sent: the receiver flips it. Doodle strokes swap `me` and `partner` on arrival.
- **Local-only fields** (file paths, download state) are kept in `august.db` but stripped before sealing.
- **Forward compatibility:** an envelope type this version doesn't know decodes to `null` and is skipped, not crashed on.
- **Size:** the API rejects bodies over 256 KB. Anything big goes through storage as a sealed blob (see [Security](security.md#sealing-media)).

## While August is open

`NeonChatRepository` (`lib/net/neon_backend.dart`):

- **Live socket:** it connects to `/v1/live?token=<jwt>`, catches up with `GET /v1/mail`, then listens. When the socket drops it backs off (2 s, doubling up to 30 s) and reconnects.
- **Safety-net poll:** it catches up every 30 s too, because Realtime doesn't promise every change.
- **Push while open:** an FCM message calls `backend.wake`, which catches up at once.
- **Typing:** travels as mail. A "typing" lapses after 7 s unless renewed (the phone renews it every 4 s), so a lost "stopped" doesn't stick.
- **Presence ("online", "last seen"):** rides the live socket. The phone says `here` when August comes on screen, `gone` the moment it leaves (background, screen off, closed; a notification shade over it still counts as here), and beats every 5 s while on screen. The server keeps `here`/`seen_at` per member and pushes the partner's changes through Realtime (about 0.1–0.3 s). "Online" holds only 12 s past the last word, on the server and on the other phone, so a crash or lost signal turns into "last seen" within about 12 s. **Share last seen** (Settings › Privacy) off on either phone hides it for both; the server then only says `hidden`.
- **Seen:** while the chat is on screen, new messages are marked seen straight away.

## While August is in the background

The live socket keeps running for a while. When mail arrives, `notifyAway` turns it into a local notification with the same text a push would have shown.

## While August is closed

```mermaid
flowchart LR
  M[New mail] --> P{FCM push<br/>gets through?}
  P -- yes --> W[Background isolate:<br/>open envelope, notify]
  P -- no --> B[Background check<br/>every 8 min]
  B --> PEEK[GET /v1/mail<br/>peek only] --> W
  W --> O[August opens later:<br/>takes and acks the mail]
```

- **Push** (`lib/net/push.dart`): a background handler opens the sealed body with the vault's key, and shows the message text (or just "August · New message" with Settings › Notifications › Hide content on) or the moment on its own channel. It never acks.
- **The background check** (`lib/net/background_check.dart`): **off unless turned on** in Settings › Notifications, for phones where push doesn't get through (pushes are opened natively, so where Google's push service works it adds nothing). On, a quiet `flutter_foreground_task` service looks for mail **every 8 minutes**, chosen to keep Neon's compute within the free plan. It notifies about new mail but never takes it. Turning it on asks to skip battery optimisation so it runs on time; Settings shows when it last ran. Onboarding doesn't ask for it.
  - `--dart-define=AUGUST_CHECK_EVERY=<seconds>` shortens the interval for tests.
- **Taking the mail:** only the open app applies and acks, so nothing is lost if a notification is swiped away.
- **Only what a person would want to know notifies:** messages, moments and calls. Receipts, typing, doodle changes and the theme are mail too, but stay quiet.
- **Widget wake-ups** (`kind: "wake"`, data only, no body, kept for 2 minutes and collapsed): the doodle on the home screen widget changed on the other phone. The phone redraws its widget from the boards it has plus the doodle mail still waiting, which it only peeks at. See [Features › Home screen widget](features.md#home-screen-widget-android).

## Notification channels

| Channel | For |
| --- | --- |
| Messages (`messages`, high) | "New message", or a preview when you've turned them on |
| Pokes and hugs (`moments`, max) | Moments, and incoming calls while August is closed |
| Background check (`checking`, minimum importance) | The ongoing notification the foreground service needs: in the Silent section, no status bar icon, not on the lock screen; "Keeping in touch with Shruti · Checks every 8 min while August is closed · last 14:32". It replaced the louder `background` channel, which is deleted |
| Updates (Kotlin, `Updater.kt`) | "August updated to X", after an over-the-air install |

## Calls

```mermaid
sequenceDiagram
  participant C as Caller
  participant API as Mail
  participant R as Receiver
  C->>C: getUserMedia, createOffer, gather ICE (STUN)
  C->>API: call: offer (SDP + candidates)
  API-->>R: live socket / push
  R->>R: ring (only if August is reachable)
  R->>R: createAnswer, gather ICE
  R->>API: call: answer
  API-->>C: answer
  C<<->>R: DTLS-SRTP media, peer to peer
  C->>API: call: end
```

- Each SDP carries its ICE candidates, so a call needs just **two messages** to connect (no trickle ICE).
- Signalling is ordinary sealed mail, so it works over the same socket and push as everything else.
- **STUN only:** Google's public STUN servers, and no TURN, so some networks can't connect.
- **A call rings only while the partner's August can be reached.** Otherwise it shows as "no answer", and the partner sees a missed call at their next check (up to 8 minutes).
- The **caller** writes the call's row in the chat (done, missed, or no answer) for both phones.

Code: `lib/net/neon_calls.dart` (`NeonCalls`, flutter_webrtc) and `lib/features/calls/call_page.dart`.

## Pairing

```mermaid
sequenceDiagram
  participant N as New phone
  participant API
  participant O as Other phone
  N->>API: POST /v1/invites → K7Q2MX (10 min, single use)
  N->>N: show code and QR "august:K7Q2MX"
  O->>API: POST /v1/join {code}
  API->>API: couple both members
  API-->>N: partner joined
  N->>N: security code from both public keys
  O->>O: same security code
```

- **Codes** are six characters from `ABCDEFGHJKLMNPQRSTUVWXYZ23456789` (no 0/O or 1/I), live for 10 minutes, and work once.
- **QR** encodes `august:<CODE>` (`pairQr` and `codeFromQr` in `onboarding_pages.dart`). The scanner reads QR only, at 1280×720, and there's also **From a photo**.
- **Re-pair:** if the joiner is already paired, the code's creator takes the place of the joiner's old phone. The other phone first peeks at the code with `GET /v1/invites/:code`, so it can show the new security code before approving.
- **Unpair:** `POST /v1/unpair` removes both members from the couple. The partner's phone notices on its next contact and returns to onboarding.
