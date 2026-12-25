-- Up Migration

-- Хмара слів і колесо вибору.
ALTER TABLE sessions DROP CONSTRAINT sessions_activity_check;
ALTER TABLE sessions
  ADD CONSTRAINT sessions_activity_check
  CHECK (activity IN ('quiz', 'poll', 'board', 'drawing', 'words', 'wheel'));

-- Слова завершеної хмари. Хто яке слово надіслав, не записуємо.
-- Результати колеса не зберігаємо, як і малюнки.
CREATE TABLE cloud_words (
  session_id uuid NOT NULL REFERENCES sessions (id) ON DELETE CASCADE,
  word text NOT NULL,
  -- Скільки учасників надіслали це слово.
  count integer NOT NULL CHECK (count > 0),
  PRIMARY KEY (session_id, word)
);

-- Down Migration

DROP TABLE cloud_words;
DELETE FROM sessions WHERE activity IN ('words', 'wheel');
ALTER TABLE sessions DROP CONSTRAINT sessions_activity_check;
ALTER TABLE sessions
  ADD CONSTRAINT sessions_activity_check CHECK (activity IN ('quiz', 'poll', 'board', 'drawing'));
