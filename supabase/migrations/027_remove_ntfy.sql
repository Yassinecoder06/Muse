-- 027: reminders reach the phone only through the Muse app, which sets its own
-- alarms. Everything that existed to send them through ntfy goes.

drop function if exists public.claim_due_reminders();
drop function if exists public.sync_phone(uuid, text, text, jsonb);
drop table if exists public.notification_settings;

alter table public.tasks drop column if exists reminder_notified_for, drop column if exists reminder_on_phone_for;
alter table public.events drop column if exists reminder_notified_for, drop column if exists reminder_on_phone_for;
alter table public.phones drop column if exists push_endpoint;

notify pgrst, 'reload schema';
