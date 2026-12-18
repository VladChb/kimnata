-- Up Migration

-- Кімнати. Поточний стан гри живе в пам'яті сервера, а тут лишаються результати.
CREATE TABLE sessions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES users (id) ON DELETE CASCADE,
  -- Вікторину можуть видалити, а результати мають лишитися.
  quiz_id uuid REFERENCES quizzes (id) ON DELETE SET NULL,
  name text NOT NULL,
  -- 6 цифр. Закриті кімнати можуть мати однаковий код.
  code text NOT NULL CHECK (code ~ '^[0-9]{6}$'),
  -- Знімок питань у тому порядку, в якому їх побачили учасники.
  questions jsonb NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  -- NULL: кімната відкрита або сервер зупинився аварійно.
  closed_at timestamptz
);

CREATE INDEX sessions_user_id_idx ON sessions (user_id);

CREATE TABLE participants (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  session_id uuid NOT NULL REFERENCES sessions (id) ON DELETE CASCADE,
  name text NOT NULL CHECK (length(name) BETWEEN 1 AND 20),
  score integer NOT NULL DEFAULT 0 CHECK (score >= 0),
  joined_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX participants_session_id_idx ON participants (session_id);

CREATE TABLE answers (
  participant_id uuid NOT NULL REFERENCES participants (id) ON DELETE CASCADE,
  -- Номер питання у sessions.questions, перше має номер 0.
  question_index integer NOT NULL CHECK (question_index >= 0),
  option integer NOT NULL CHECK (option >= 0),
  points integer NOT NULL CHECK (points >= 0),
  elapsed_ms integer NOT NULL CHECK (elapsed_ms >= 0),
  -- Одна відповідь на питання.
  PRIMARY KEY (participant_id, question_index)
);

-- Down Migration

DROP TABLE answers;
DROP TABLE participants;
DROP TABLE sessions;
