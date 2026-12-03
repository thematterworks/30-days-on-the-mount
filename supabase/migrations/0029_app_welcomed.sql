-- The app's welcome, remembered per account rather than per phone: someone
-- who has been welcomed never sees it again, even after signing back in or
-- reinstalling (app/api/mobile/me, AppModel.finishWelcome).
alter table users
  add column if not exists app_welcomed_at timestamptz;

comment on column users.app_welcomed_at is 'When this participant finished or skipped the app''s welcome (null: not yet).';
