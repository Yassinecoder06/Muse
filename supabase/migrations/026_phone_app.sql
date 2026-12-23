-- 026: the Android app. The phone rings on its own, so Muse has to know which
-- reminders are set there and when to tell it that something changed.

-- shortcut: one phone per owner. Key by a device id when two are needed.
create table if not exists public.phones (
  user_id uuid primary key references auth.users(id) on delete cascade,
  name text not null default '',
  push_endpoint text,                -- UnifiedPush address; null = the phone only checks every 15 minutes
  seen_at timestamptz not null default now(),
  ping_at timestamptz                -- a reminder changed since the last ping
);
alter table public.phones enable row level security;
revoke all on public.phones from anon, authenticated;
grant select, insert, update, delete on public.phones to service_role;

-- The reminder_at the phone has set an alarm for. Differs once the reminder moves.
alter table public.tasks add column if not exists reminder_on_phone_for timestamptz;
alter table public.events add column if not exists reminder_on_phone_for timestamptz;

create or replace function public.phone_reminder_changed() returns trigger
language plpgsql set search_path = public as $$
begin
  update public.phones set ping_at = now() where user_id = coalesce(new.user_id, old.user_id);
  return null;
end $$;

drop trigger if exists tasks_phone_insert on public.tasks;
create trigger tasks_phone_insert after insert on public.tasks for each row
  when (new.reminder_at is not null) execute function public.phone_reminder_changed();
drop trigger if exists tasks_phone_update on public.tasks;
create trigger tasks_phone_update after update on public.tasks for each row
  when ((old.reminder_at is not null or new.reminder_at is not null)
    and (old.reminder_at, old.reminder_ring, old.completed, old.text) is distinct from (new.reminder_at, new.reminder_ring, new.completed, new.text))
  execute function public.phone_reminder_changed();
drop trigger if exists tasks_phone_delete on public.tasks;
create trigger tasks_phone_delete after delete on public.tasks for each row
  when (old.reminder_at is not null) execute function public.phone_reminder_changed();

drop trigger if exists events_phone_insert on public.events;
create trigger events_phone_insert after insert on public.events for each row
  when (new.reminder_at is not null) execute function public.phone_reminder_changed();
drop trigger if exists events_phone_update on public.events;
create trigger events_phone_update after update on public.events for each row
  when ((old.reminder_at is not null or new.reminder_at is not null)
    and (old.reminder_at, old.reminder_ring, old.start_time, old.title) is distinct from (new.reminder_at, new.reminder_ring, new.start_time, new.title))
  execute function public.phone_reminder_changed();
drop trigger if exists events_phone_delete on public.events;
create trigger events_phone_delete after delete on public.events for each row
  when (old.reminder_at is not null) execute function public.phone_reminder_changed();

-- The phone reports in: p_alarms is every reminder it has set, as
-- [{"id", "at"}]. Past ones keep their mark, or ntfy would repeat an alarm
-- that just rang.
create or replace function public.sync_phone(p_user uuid, p_name text, p_endpoint text, p_alarms jsonb) returns void
language sql set search_path = public as $$
  insert into public.phones (user_id, name, push_endpoint) values (p_user, p_name, p_endpoint)
  on conflict (user_id) do update set name = p_name, push_endpoint = p_endpoint, seen_at = now();

  with alarms as (select (a->>'id')::uuid id, (a->>'at')::timestamptz at from jsonb_array_elements(p_alarms) a)
  update public.tasks t set reminder_on_phone_for = x.mark
  from (select k.id, case when exists (select 1 from alarms a where a.id = k.id and abs(extract(epoch from a.at - k.reminder_at)) < 1) then k.reminder_at end mark
        from public.tasks k where k.user_id = p_user and k.reminder_at > now()) x
  where t.id = x.id and t.reminder_on_phone_for is distinct from x.mark;

  with alarms as (select (a->>'id')::uuid id, (a->>'at')::timestamptz at from jsonb_array_elements(p_alarms) a)
  update public.events t set reminder_on_phone_for = x.mark
  from (select k.id, case when exists (select 1 from alarms a where a.id = k.id and abs(extract(epoch from a.at - k.reminder_at)) < 1) then k.reminder_at end mark
        from public.events k where k.user_id = p_user and k.reminder_at > now()) x
  where t.id = x.id and t.reminder_on_phone_for is distinct from x.mark;
$$;
revoke all on function public.sync_phone(uuid, text, text, jsonb) from public, anon, authenticated;
grant execute on function public.sync_phone(uuid, text, text, jsonb) to service_role;

-- Same as in 025, minus reminders the phone rings for itself. A phone not seen
-- for a day no longer counts: the app may be gone.
create or replace function public.claim_due_reminders()
returns table (kind text, id uuid, title text, location text, start_time timestamptz, due_date date, due_time time, server text, topic text, hide_text boolean, ring boolean)
language sql set search_path = public as $$
  with on_phone as (
    select user_id from public.phones where seen_at > now() - interval '24 hours'
  ), due_tasks as (
    update public.tasks t set reminder_notified_for = t.reminder_at
    from public.notification_settings s
    where s.user_id = t.user_id and s.enabled and not t.completed
      and t.reminder_at <= now() and t.reminder_at > now() - interval '30 minutes'
      and t.reminder_notified_for is distinct from t.reminder_at
      and not (t.reminder_on_phone_for is not distinct from t.reminder_at and t.user_id in (select user_id from on_phone))
    returning t.id, t.text, t.due_date, t.due_time, s.server, s.topic, s.hide_text, t.reminder_ring
  ), due_events as (
    update public.events e set reminder_notified_for = e.reminder_at
    from public.notification_settings s
    where s.user_id = e.user_id and s.enabled
      and e.reminder_at <= now() and greatest(e.reminder_at, e.start_time) > now() - interval '30 minutes'
      and e.reminder_notified_for is distinct from e.reminder_at
      and not (e.reminder_on_phone_for is not distinct from e.reminder_at and e.user_id in (select user_id from on_phone))
    returning e.id, e.title, e.location, e.start_time, s.server, s.topic, s.hide_text, e.reminder_ring
  )
  select 'task', d.id, d.text, null::text, null::timestamptz, d.due_date, d.due_time::time, d.server, d.topic, d.hide_text, d.reminder_ring from due_tasks d
  union all
  select 'event', d.id, d.title, d.location, d.start_time, null::date, null::time, d.server, d.topic, d.hide_text, d.reminder_ring from due_events d
$$;

notify pgrst, 'reload schema';
