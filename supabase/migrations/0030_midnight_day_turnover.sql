-- The day turns over at each participant's local midnight, not at their
-- morning hour.
--
-- daily-push used to do two things in one step at the morning hour: advance
-- current_day and send the morning message. It now advances current_day on
-- its first run after local midnight (stamping last_push_on, which keeps its
-- one-advance-per-local-day guard), and sends the morning message separately
-- at the morning hour.
--
-- morning_due_on is the local date whose morning message is still owed: set
-- when the day advances at midnight, cleared once the morning message is
-- sent. Null means nothing is owed, which is also what a fresh activation
-- leaves, so nobody is sent a morning message for the day they signed up.

alter table users
  add column if not exists morning_due_on date;

comment on column users.morning_due_on is
  'Local calendar date (in `timezone`) whose morning message is still to be sent: set by daily-push when the day advances at local midnight, cleared after the morning send. Null means nothing is owed.';
