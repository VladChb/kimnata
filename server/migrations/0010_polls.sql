-- Up Migration

-- Чим займалася кімната. Усі попередні кімнати були вікторинами.
ALTER TABLE sessions
  ADD COLUMN activity text NOT NULL DEFAULT 'quiz' CHECK (activity IN ('quiz', 'poll'));

-- Завершені голосування. Зберігаємо лише кількість голосів:
-- хто за що голосував, не знає навіть база.
CREATE TABLE polls (
  session_id uuid NOT NULL REFERENCES sessions (id) ON DELETE CASCADE,
  -- Перше голосування в кімнаті має номер 0.
  poll_index integer NOT NULL CHECK (poll_index >= 0),
  text text NOT NULL,
  options jsonb NOT NULL,
  -- counts[i]: скільки голосів отримав варіант options[i].
  counts jsonb NOT NULL,
  PRIMARY KEY (session_id, poll_index)
);

-- Down Migration

DROP TABLE polls;
-- Без стовпця activity голосування виглядали б як вікторини без питань.
DELETE FROM sessions WHERE activity = 'poll';
ALTER TABLE sessions DROP COLUMN activity;
