-- 024: calendar event reminders, phone notifications (ntfy), and embeddings as
-- an explicit choice instead of automatic local Ollama.

alter table public.events add column if not exists reminder_at timestamptz;
alter table public.events add column if not exists reminder_minutes_before integer
  check (reminder_minutes_before is null or reminder_minutes_before between 0 and 43200);
create index if not exists events_reminder_idx on public.events(reminder_at) where reminder_at is not null;
create index if not exists tasks_reminder_idx on public.tasks(reminder_at) where reminder_at is not null;

-- The reminder_at a phone notification was already sent for. Moving the
-- reminder makes the two differ again, so the new time notifies too.
alter table public.events add column if not exists reminder_notified_for timestamptz;
alter table public.tasks add column if not exists reminder_notified_for timestamptz;

create table if not exists public.notification_settings (
  user_id uuid primary key references auth.users(id) on delete cascade,
  enabled boolean not null default false,
  server text not null default 'https://ntfy.sh',
  topic text not null,              -- random: knowing it is enough to read the notifications
  hide_text boolean not null default false,
  updated_at timestamptz not null default now()
);
alter table public.notification_settings enable row level security;
revoke all on public.notification_settings from anon, authenticated;
grant select, insert, update, delete on public.notification_settings to service_role;

-- Marks due reminders as handled and returns them, in one statement, so each is
-- sent once. Reminders missed by more than 30 minutes (Muse was off) are
-- dropped, unless the event itself is still ahead.
create or replace function public.claim_due_reminders()
returns table (kind text, id uuid, title text, location text, start_time timestamptz, due_date date, due_time time, server text, topic text, hide_text boolean)
language sql set search_path = public as $$
  with due_tasks as (
    update public.tasks t set reminder_notified_for = t.reminder_at
    from public.notification_settings s
    where s.user_id = t.user_id and s.enabled and not t.completed
      and t.reminder_at <= now() and t.reminder_at > now() - interval '30 minutes'
      and t.reminder_notified_for is distinct from t.reminder_at
    returning t.id, t.text, t.due_date, t.due_time, s.server, s.topic, s.hide_text
  ), due_events as (
    update public.events e set reminder_notified_for = e.reminder_at
    from public.notification_settings s
    where s.user_id = e.user_id and s.enabled
      and e.reminder_at <= now() and greatest(e.reminder_at, e.start_time) > now() - interval '30 minutes'
      and e.reminder_notified_for is distinct from e.reminder_at
    returning e.id, e.title, e.location, e.start_time, s.server, s.topic, s.hide_text
  )
  select 'task', d.id, d.text, null::text, null::timestamptz, d.due_date, d.due_time::time, d.server, d.topic, d.hide_text from due_tasks d
  union all
  select 'event', d.id, d.title, d.location, d.start_time, null::date, null::time, d.server, d.topic, d.hide_text from due_events d
$$;
revoke all on function public.claim_due_reminders() from public, anon, authenticated;
grant execute on function public.claim_due_reminders() to service_role;

-- Notes were embedded with local Ollama whenever no model was chosen. Write that
-- down as the choice for everyone who already has notes, so their index and
-- search stay as they are. New owners start with keyword search.
insert into public.ai_preferences (user_id, embedding)
select distinct user_id, 'builtin:default' from public.notes
on conflict (user_id) do update set embedding = 'builtin:default' where public.ai_preferences.embedding is null;

notify pgrst, 'reload schema';
