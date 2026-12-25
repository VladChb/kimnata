-- Up Migration

-- «Вгадай малюнок». Малюнки, як і на дошці, у базу не записуємо.
ALTER TABLE sessions DROP CONSTRAINT sessions_activity_check;
ALTER TABLE sessions
  ADD CONSTRAINT sessions_activity_check CHECK (activity IN ('quiz', 'poll', 'board', 'drawing'));

-- Завершені раунди: хто малював, яке слово й скільки людей його вгадало.
-- Бали учасників лежать у participants.score, як і для вікторини.
CREATE TABLE drawing_rounds (
  session_id uuid NOT NULL REFERENCES sessions (id) ON DELETE CASCADE,
  -- Номер у черзі. Хто вийшов, пропускає чергу, тому номери можуть іти з пропусками.
  round_index integer NOT NULL CHECK (round_index >= 0),
  drawer_id uuid NOT NULL REFERENCES participants (id) ON DELETE CASCADE,
  word text NOT NULL,
  guessed_count integer NOT NULL CHECK (guessed_count >= 0),
  PRIMARY KEY (session_id, round_index)
);

-- Down Migration

DROP TABLE drawing_rounds;
DELETE FROM sessions WHERE activity = 'drawing';
ALTER TABLE sessions DROP CONSTRAINT sessions_activity_check;
ALTER TABLE sessions
  ADD CONSTRAINT sessions_activity_check CHECK (activity IN ('quiz', 'poll', 'board'));
