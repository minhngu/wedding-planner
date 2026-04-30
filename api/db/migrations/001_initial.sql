CREATE EXTENSION IF NOT EXISTS "pgcrypto";

CREATE TABLE weddings (
  id                 UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name               TEXT NOT NULL,
  wedding_date       DATE NOT NULL,
  total_budget_cents INT NOT NULL DEFAULT 0,
  timezone           TEXT NOT NULL DEFAULT 'America/New_York',
  created_at         TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE users (
  id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  wedding_id    UUID NOT NULL REFERENCES weddings(id) ON DELETE CASCADE,
  email         TEXT NOT NULL UNIQUE,
  name          TEXT NOT NULL,
  role          TEXT NOT NULL DEFAULT 'owner',
  password_hash TEXT NOT NULL,
  invite_token  TEXT,
  created_at    TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE vendors (
  id                UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  wedding_id        UUID NOT NULL REFERENCES weddings(id) ON DELETE CASCADE,
  name              TEXT NOT NULL,
  category          TEXT NOT NULL,
  status            TEXT NOT NULL DEFAULT 'searching',
  contact_name      TEXT,
  contact_email     TEXT,
  contact_phone     TEXT,
  website_url       TEXT,
  total_cost_cents  INT,
  contract_url      TEXT,
  contract_signed   BOOLEAN NOT NULL DEFAULT FALSE,
  notes             TEXT,
  last_contacted_at TIMESTAMPTZ,
  created_at        TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at        TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE payments (
  id             UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  vendor_id      UUID NOT NULL REFERENCES vendors(id) ON DELETE CASCADE,
  wedding_id     UUID NOT NULL REFERENCES weddings(id) ON DELETE CASCADE,
  label          TEXT NOT NULL,
  amount_cents   INT NOT NULL,
  due_date       DATE NOT NULL,
  status         TEXT NOT NULL DEFAULT 'upcoming',
  paid_at        DATE,
  is_estimated   BOOLEAN NOT NULL DEFAULT FALSE,
  created_at     TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE vendor_needed (
  id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  wedding_id UUID NOT NULL REFERENCES weddings(id) ON DELETE CASCADE,
  category   TEXT NOT NULL,
  dismissed  BOOLEAN NOT NULL DEFAULT FALSE
);

CREATE TABLE comms_log (
  id           UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  vendor_id    UUID NOT NULL REFERENCES vendors(id) ON DELETE CASCADE,
  direction    TEXT NOT NULL,
  summary      TEXT NOT NULL,
  contacted_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_vendors_wedding   ON vendors(wedding_id);
CREATE INDEX idx_payments_wedding  ON payments(wedding_id);
CREATE INDEX idx_payments_due_date ON payments(due_date);
CREATE INDEX idx_payments_vendor   ON payments(vendor_id);
CREATE INDEX idx_comms_vendor      ON comms_log(vendor_id);
