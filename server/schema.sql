CREATE SEQUENCE IF NOT EXISTS tx_seq;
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
  seq        bigint NOT NULL
);
CREATE INDEX IF NOT EXISTS tx_by_seq ON tx (seq);
