-- Up Migration

-- Токени входу власників. Назва sessions зайнята: це кімнати.
CREATE TABLE auth_tokens (
  -- Зберігаємо лише хеш: із копії бази увійти не вийде.
  token_hash text PRIMARY KEY,
  user_id uuid NOT NULL REFERENCES users (id) ON DELETE CASCADE,
  created_at timestamptz NOT NULL DEFAULT now(),
  expires_at timestamptz NOT NULL
);

CREATE INDEX auth_tokens_user_id_idx ON auth_tokens (user_id);

-- Down Migration

DROP TABLE auth_tokens;
