-- Up Migration

CREATE TABLE quizzes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES users (id) ON DELETE CASCADE,
  name text NOT NULL CHECK (length(name) BETWEEN 1 AND 50),
  category text NOT NULL
    CHECK (category IN ('geography', 'history', 'science', 'technology', 'culture', 'other')),
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX quizzes_user_id_idx ON quizzes (user_id);

CREATE TABLE questions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  quiz_id uuid NOT NULL REFERENCES quizzes (id) ON DELETE CASCADE,
  position integer NOT NULL CHECK (position >= 0),
  text text NOT NULL CHECK (length(text) BETWEEN 1 AND 300),
  -- Масив рядків. Варіанти завжди читаємо разом, тому окрема таблиця не потрібна.
  options jsonb NOT NULL CHECK (jsonb_array_length(options) BETWEEN 2 AND 6),
  -- Номер правильного варіанта, перший має номер 0.
  correct_option integer NOT NULL,
  explanation text NOT NULL CHECK (length(explanation) <= 500),
  UNIQUE (quiz_id, position),
  CHECK (correct_option >= 0 AND correct_option < jsonb_array_length(options))
);

-- Down Migration

DROP TABLE questions;
DROP TABLE quizzes;
