-- 028: tasks and events can repeat. One row stays one item: `repeat` is the rule
-- (see server/src/utils/repeat.ts), a task's due_date is the first day still to
-- do, and an event's start_time is its first time.

alter table public.tasks
  add column if not exists repeat text,
  add column if not exists snoozed_until timestamptz,  -- rings this one time again
  add column if not exists last_done date;             -- so "done today" can be shown and undone
alter table public.events
  add column if not exists repeat text,
  add column if not exists snoozed_until timestamptz;

-- Same as in 026, plus the new columns: the phone sets its alarms from them.
drop trigger if exists tasks_phone_update on public.tasks;
create trigger tasks_phone_update after update on public.tasks for each row
  when ((old.reminder_at is not null or new.reminder_at is not null)
    and (old.reminder_at, old.reminder_ring, old.completed, old.text, old.repeat, old.snoozed_until, old.due_date) is distinct from (new.reminder_at, new.reminder_ring, new.completed, new.text, new.repeat, new.snoozed_until, new.due_date))
  execute function public.phone_reminder_changed();
drop trigger if exists events_phone_update on public.events;
create trigger events_phone_update after update on public.events for each row
  when ((old.reminder_at is not null or new.reminder_at is not null)
    and (old.reminder_at, old.reminder_ring, old.start_time, old.title, old.repeat, old.snoozed_until) is distinct from (new.reminder_at, new.reminder_ring, new.start_time, new.title, new.repeat, new.snoozed_until))
  execute function public.phone_reminder_changed();

notify pgrst, 'reload schema';
