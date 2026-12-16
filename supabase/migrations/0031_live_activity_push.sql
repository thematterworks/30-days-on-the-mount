-- Live Activities driven from the server.
--
-- devices.live_activity_token (0017) now carries the phone's push-to-start
-- token, which lets the evening check-in start the day's Live Activity at the
-- evening hour. activity_token is the running activity's own update token,
-- with the day it belongs to, so the server can end it at midnight.

alter table devices
  add column if not exists activity_token text,
  add column if not exists activity_day integer;

comment on column devices.live_activity_token is
  'ActivityKit push-to-start token for DayActivityAttributes: lets the server start the evening Live Activity.';
comment on column devices.activity_token is
  'Update token of the Live Activity currently running on this device (for activity_day): lets the server update and end it.';
