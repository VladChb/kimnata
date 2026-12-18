-- Up Migration

-- Скільки питань справді поставили. Якщо кімнату закрили раніше,
-- решта питань не має псувати підсумок.
ALTER TABLE sessions
  ADD COLUMN asked_count integer NOT NULL DEFAULT 0 CHECK (asked_count >= 0);

-- Для вже зіграних ігор беремо останнє питання, на яке є відповідь.
UPDATE sessions s SET asked_count = COALESCE(
  (
    SELECT max(a.question_index) + 1
    FROM answers a JOIN participants p ON p.id = a.participant_id
    WHERE p.session_id = s.id
  ),
  0
);

-- Down Migration

ALTER TABLE sessions DROP COLUMN asked_count;
