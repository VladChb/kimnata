-- Up Migration

-- Журнал запусків. Зникає разом із шаблоном.
CREATE TABLE template_runs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  template_id uuid NOT NULL REFERENCES templates (id) ON DELETE CASCADE,
  state text NOT NULL
    CHECK (state IN ('running', 'finished', 'stopped', 'cancelled', 'interrupted')),
  -- Знімок дій із результатами: пізніша зміна шаблону не змінює журнал.
  steps jsonb NOT NULL,
  started_at timestamptz NOT NULL DEFAULT now(),
  finished_at timestamptz
);

CREATE INDEX template_runs_template_id_idx ON template_runs (template_id, started_at);

-- Down Migration

DROP TABLE template_runs;
