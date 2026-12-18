-- Up Migration

-- Вигляд намальованої кімнати, коли вибрано цей шаблон.
ALTER TABLE templates ADD COLUMN scene text NOT NULL DEFAULT 'day'
  CHECK (scene IN ('day', 'defence', 'cinema', 'study', 'night'));

-- Один розклад на шаблон.
CREATE TABLE template_schedules (
  template_id uuid PRIMARY KEY REFERENCES templates (id) ON DELETE CASCADE,
  -- Дні тижня: 1 — понеділок, 7 — неділя.
  days integer[] NOT NULL CHECK (days <@ ARRAY[1, 2, 3, 4, 5, 6, 7] AND cardinality(days) > 0),
  -- Місцевий час «23:00» у часовому поясі сервера.
  time text NOT NULL,
  enabled boolean NOT NULL,
  -- Хвилина останнього запуску «2026-12-18 23:00»: удруге тієї ж хвилини не запускаємо.
  last_minute text
);

ALTER TABLE template_runs ADD COLUMN scheduled boolean NOT NULL DEFAULT false;

-- Down Migration

ALTER TABLE template_runs DROP COLUMN scheduled;
DROP TABLE template_schedules;
ALTER TABLE templates DROP COLUMN scene;
