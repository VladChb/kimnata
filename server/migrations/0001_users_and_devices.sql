-- Up Migration

CREATE TABLE users (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  email text NOT NULL,
  password_hash text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);

-- Ivan@mail.com та ivan@mail.com — це один користувач.
CREATE UNIQUE INDEX users_email_key ON users (lower(email));

CREATE TABLE devices (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  -- Разом із користувачем видаляються і його пристрої.
  user_id uuid NOT NULL REFERENCES users (id) ON DELETE CASCADE,
  name text NOT NULL CHECK (length(name) BETWEEN 1 AND 50),
  platform text NOT NULL CHECK (platform IN ('windows', 'linux', 'android', 'web')),
  key_hash text NOT NULL UNIQUE,
  -- NULL означає, що пристрій ще жодного разу не підключався.
  last_seen_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX devices_user_id_idx ON devices (user_id);

-- Down Migration

DROP TABLE devices;
DROP TABLE users;
