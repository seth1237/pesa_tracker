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
