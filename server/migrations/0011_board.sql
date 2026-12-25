-- Up Migration

-- Спільна дошка. Малюнок у базу не записуємо: він живе, доки відкрита кімната.
-- Записуємо лише саму кімнату та учасників, як і для інших активностей.
ALTER TABLE sessions DROP CONSTRAINT sessions_activity_check;
ALTER TABLE sessions
  ADD CONSTRAINT sessions_activity_check CHECK (activity IN ('quiz', 'poll', 'board'));

-- Down Migration

DELETE FROM sessions WHERE activity = 'board';
ALTER TABLE sessions DROP CONSTRAINT sessions_activity_check;
ALTER TABLE sessions
  ADD CONSTRAINT sessions_activity_check CHECK (activity IN ('quiz', 'poll'));
