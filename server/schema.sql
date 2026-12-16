CREATE EXTENSION IF NOT EXISTS pgcrypto;

CREATE SEQUENCE IF NOT EXISTS tx_seq;

CREATE TABLE IF NOT EXISTS users (
  id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  email         text UNIQUE NOT NULL,
  password_hash text NOT NULL,
  password_salt text NOT NULL,
  created_at    timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS sessions (
  token      text PRIMARY KEY,
  user_id    uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  created_at timestamptz NOT NULL DEFAULT now(),
  expires_at timestamptz NOT NULL
);

CREATE INDEX IF NOT EXISTS sessions_by_user ON sessions (user_id);

CREATE TABLE IF NOT EXISTS tx (
  id         text PRIMARY KEY,
  type       text   NOT NULL CHECK (type IN ('income','expense','withdrawal','transfer')),
  amount     bigint NOT NULL CHECK (amount >= 0),
  fee        bigint NOT NULL CHECK (fee >= 0),
  balance    bigint,
  party      text   NOT NULL,
  category   text   NOT NULL,
  time       bigint NOT NULL,
  updated_at bigint NOT NULL,
  seq        bigint NOT NULL,
  user_id    uuid REFERENCES users(id)
);

ALTER TABLE tx ADD COLUMN IF NOT EXISTS user_id uuid REFERENCES users(id);

CREATE INDEX IF NOT EXISTS tx_by_seq ON tx (seq);
CREATE INDEX IF NOT EXISTS tx_by_user_seq ON tx (user_id, seq);

-- Elevate Together · Partners (Phase 2)
CREATE TABLE IF NOT EXISTS partnership (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  inviter_id      uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  invitee_id      uuid REFERENCES users(id) ON DELETE SET NULL,
  invite_email    text,
  invite_code     text NOT NULL UNIQUE,
  sharing_level   smallint NOT NULL DEFAULT 0 CHECK (sharing_level BETWEEN 0 AND 2),
  status          text NOT NULL DEFAULT 'pending'
                  CHECK (status IN ('pending','active','paused','ended','declined')),
  created_at      timestamptz NOT NULL DEFAULT now(),
  expires_at      timestamptz NOT NULL,
  accepted_at     timestamptz
);

CREATE INDEX IF NOT EXISTS partnership_by_inviter ON partnership (inviter_id);
CREATE INDEX IF NOT EXISTS partnership_by_invitee ON partnership (invitee_id);
CREATE INDEX IF NOT EXISTS partnership_by_code ON partnership (invite_code);

CREATE TABLE IF NOT EXISTS partner_consent (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  partnership_id  uuid NOT NULL REFERENCES partnership(id) ON DELETE CASCADE,
  user_id         uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  level           smallint NOT NULL CHECK (level BETWEEN 0 AND 2),
  consent_version text NOT NULL,
  accepted_at     timestamptz NOT NULL DEFAULT now(),
  revoked_at      timestamptz,
  UNIQUE (partnership_id, user_id)
);

CREATE TABLE IF NOT EXISTS partner_snapshot (
  partnership_id  uuid NOT NULL REFERENCES partnership(id) ON DELETE CASCADE,
  user_id         uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  payload_json    jsonb NOT NULL DEFAULT '{}',
  updated_at      timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (partnership_id, user_id)
);

CREATE TABLE IF NOT EXISTS partner_reaction (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  partnership_id  uuid NOT NULL REFERENCES partnership(id) ON DELETE CASCADE,
  from_user_id    uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  kind            text NOT NULL CHECK (kind IN ('cheer','nudge')),
  body_key        text NOT NULL,
  created_at      timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS partner_reaction_by_partnership
  ON partner_reaction (partnership_id, created_at DESC);

-- Elevate Together · Rooms (Phase 3)
CREATE TABLE IF NOT EXISTS room (
  id                 uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name               text NOT NULL,
  visibility         text NOT NULL DEFAULT 'private'
                     CHECK (visibility IN ('public','private')),
  target_cents       bigint NOT NULL CHECK (target_cents > 0),
  due_at             timestamptz,
  destination_text   text NOT NULL DEFAULT '',
  agreed_cents       bigint CHECK (agreed_cents IS NULL OR agreed_cents >= 0),
  frequency          text NOT NULL DEFAULT 'week'
                     CHECK (frequency IN ('week','month')),
  invite_code        text NOT NULL UNIQUE,
  owner_id           uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  status             text NOT NULL DEFAULT 'open'
                     CHECK (status IN ('open','closed')),
  created_at         timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS room_by_owner ON room (owner_id);
CREATE INDEX IF NOT EXISTS room_by_visibility ON room (visibility, status);
CREATE INDEX IF NOT EXISTS room_by_code ON room (invite_code);

CREATE TABLE IF NOT EXISTS room_member (
  room_id            uuid NOT NULL REFERENCES room(id) ON DELETE CASCADE,
  user_id            uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  role               text NOT NULL DEFAULT 'member'
                     CHECK (role IN ('owner','admin','member')),
  show_amounts       boolean NOT NULL DEFAULT true,
  appear_in_rankings boolean NOT NULL DEFAULT true,
  joined_at          timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (room_id, user_id)
);

CREATE INDEX IF NOT EXISTS room_member_by_user ON room_member (user_id);

CREATE TABLE IF NOT EXISTS room_contribution (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  room_id         uuid NOT NULL REFERENCES room(id) ON DELETE CASCADE,
  user_id         uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  amount_cents    bigint NOT NULL CHECK (amount_cents > 0),
  time_ms         bigint NOT NULL,
  status          text NOT NULL DEFAULT 'self_reported'
                  CHECK (status IN ('self_reported','confirmed')),
  created_at      timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS room_contribution_by_room
  ON room_contribution (room_id, created_at DESC);

CREATE TABLE IF NOT EXISTS room_message (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  room_id         uuid NOT NULL REFERENCES room(id) ON DELETE CASCADE,
  user_id         uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  body            text NOT NULL,
  created_at      timestamptz NOT NULL DEFAULT now(),
  deleted_at      timestamptz
);

CREATE INDEX IF NOT EXISTS room_message_by_room
  ON room_message (room_id, created_at ASC);
