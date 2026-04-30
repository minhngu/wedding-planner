CREATE TABLE guests (
  id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  wedding_id    UUID NOT NULL REFERENCES weddings(id) ON DELETE CASCADE,
  name          TEXT NOT NULL,
  email         TEXT,
  phone         TEXT,
  rsvp_status   TEXT NOT NULL DEFAULT 'pending',
  dietary_notes TEXT,
  plus_ones     INT NOT NULL DEFAULT 0,
  side          TEXT,
  table_number  INT,
  notes         TEXT,
  created_at    TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_guests_wedding ON guests(wedding_id);
