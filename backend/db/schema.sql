-- August: the server only knows who is paired with whom and holds sealed
-- mail until the other phone takes it. Every body is ciphertext.
-- Realtime reads `mailbox`, so it keeps a primary key and no RLS; the API
-- authorises every query itself (one API, no Data API).

create table if not exists couples (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now()
);

create table if not exists members (
  user_id text primary key,                 -- neon_auth user id (JWT sub)
  name text not null default '',
  pubkey text not null default '',          -- X25519, base64
  couple_id uuid references couples(id) on delete set null,
  joined_at timestamptz,
  created_at timestamptz not null default now()
);
create index if not exists members_couple on members(couple_id);
-- Firebase Cloud Messaging token: where to send the wake-up.
alter table members add column if not exists fcm_token text;
-- The phone has an August home screen widget: wake it to redraw (doodles).
alter table members add column if not exists widget boolean not null default false;
-- Presence: whether August is on this member's screen now (`here`), when
-- the server last heard so (`seen_at`: each "here" or 10 s heartbeat, and
-- the moment it left or its socket closed), which socket said so
-- (`here_conn`: a late close of an old socket doesn't undo a newer one), and
-- whether they share it (`share_seen`; off for either, neither sees it).
alter table members add column if not exists here boolean not null default false;
alter table members add column if not exists seen_at timestamptz;
alter table members add column if not exists here_conn text;
alter table members add column if not exists share_seen boolean not null default true;

create table if not exists invites (
  code text primary key,
  creator text not null references members(user_id) on delete cascade,
  expires_at timestamptz not null
);

create table if not exists mailbox (
  id uuid primary key,                      -- chosen by the sender
  couple_id uuid not null references couples(id) on delete cascade,
  sender text not null,
  recipient text not null,
  kind text not null,                       -- msg, receipt, typing, moment, theme, doodle, rtc
  body text not null,                       -- sealed box, base64
  created_at timestamptz not null default now()
);
create index if not exists mailbox_recipient on mailbox(recipient, created_at);
