-- Up Migration

-- Запити на підключення. Після видачі ключа рядок видаляється.
CREATE TABLE pairing_requests (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  -- Код бачить власник, secret знає лише сам пристрій.
  code_hash text NOT NULL UNIQUE,
  secret_hash text NOT NULL UNIQUE,
  name text NOT NULL CHECK (length(name) BETWEEN 1 AND 50),
  platform text NOT NULL CHECK (platform IN ('windows', 'linux', 'android', 'web')),
  -- NULL означає, що власник ще не підтвердив підключення.
  approved_by uuid REFERENCES users (id) ON DELETE CASCADE,
  expires_at timestamptz NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);

-- Down Migration

DROP TABLE pairing_requests;
