CREATE TABLE tasks (
  id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  wedding_id    UUID NOT NULL REFERENCES weddings(id) ON DELETE CASCADE,
  title         TEXT NOT NULL,
  notes         TEXT,
  due_date      DATE,
  assigned_to   UUID REFERENCES users(id),
  category      TEXT,
  completed     BOOLEAN NOT NULL DEFAULT FALSE,
  completed_at  TIMESTAMPTZ,
  is_template   BOOLEAN NOT NULL DEFAULT FALSE,
  months_before INT,
  created_at    TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_tasks_wedding  ON tasks(wedding_id);
CREATE INDEX idx_tasks_due_date ON tasks(due_date);
