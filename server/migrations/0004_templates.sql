-- Up Migration

CREATE TABLE templates (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES users (id) ON DELETE CASCADE,
  name text NOT NULL CHECK (length(name) BETWEEN 1 AND 50),
  -- Що робити, якщо пристрій офлайн: пропустити, зачекати або скасувати запуск.
  offline_policy text NOT NULL CHECK (offline_policy IN ('skip', 'wait', 'cancel')),
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX templates_user_id_idx ON templates (user_id);

CREATE TABLE template_actions (
  template_id uuid NOT NULL REFERENCES templates (id) ON DELETE CASCADE,
  position integer NOT NULL CHECK (position >= 0),
  -- Разом із пристроєм зникають і його дії в шаблонах.
  device_id uuid NOT NULL REFERENCES devices (id) ON DELETE CASCADE,
  -- Пауза перед дією.
  delay_seconds integer NOT NULL CHECK (delay_seconds BETWEEN 0 AND 3600),
  type text NOT NULL,
  -- У кожного типу дії свої параметри, тому вони в JSONB.
  params jsonb NOT NULL,
  PRIMARY KEY (template_id, position)
);

CREATE INDEX template_actions_device_id_idx ON template_actions (device_id);

-- Down Migration

DROP TABLE template_actions;
DROP TABLE templates;
