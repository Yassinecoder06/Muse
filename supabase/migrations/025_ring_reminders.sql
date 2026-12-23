-- 025: a reminder can ring the phone until dismissed instead of notifying once.

alter table public.tasks add column if not exists reminder_ring boolean not null default false;
alter table public.events add column if not exists reminder_ring boolean not null default false;

-- Same as in 024, plus the ring column. Its return type changes, so it is
-- dropped first.
drop function if exists public.claim_due_reminders();
create function public.claim_due_reminders()
returns table (kind text, id uuid, title text, location text, start_time timestamptz, due_date date, due_time time, server text, topic text, hide_text boolean, ring boolean)
language sql set search_path = public as $$
  with due_tasks as (
    update public.tasks t set reminder_notified_for = t.reminder_at
    from public.notification_settings s
    where s.user_id = t.user_id and s.enabled and not t.completed
      and t.reminder_at <= now() and t.reminder_at > now() - interval '30 minutes'
      and t.reminder_notified_for is distinct from t.reminder_at
    returning t.id, t.text, t.due_date, t.due_time, s.server, s.topic, s.hide_text, t.reminder_ring
  ), due_events as (
    update public.events e set reminder_notified_for = e.reminder_at
    from public.notification_settings s
    where s.user_id = e.user_id and s.enabled
      and e.reminder_at <= now() and greatest(e.reminder_at, e.start_time) > now() - interval '30 minutes'
      and e.reminder_notified_for is distinct from e.reminder_at
    returning e.id, e.title, e.location, e.start_time, s.server, s.topic, s.hide_text, e.reminder_ring
  )
  select 'task', d.id, d.text, null::text, null::timestamptz, d.due_date, d.due_time::time, d.server, d.topic, d.hide_text, d.reminder_ring from due_tasks d
  union all
  select 'event', d.id, d.title, d.location, d.start_time, null::date, null::time, d.server, d.topic, d.hide_text, d.reminder_ring from due_events d
$$;
revoke all on function public.claim_due_reminders() from public, anon, authenticated;
grant execute on function public.claim_due_reminders() to service_role;

notify pgrst, 'reload schema';
