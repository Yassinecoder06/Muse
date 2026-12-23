-- 029: only the Muse server may use the database API.
-- 009 and 012 let the public key (it used to ship in the web page) read and
-- change events, chats and memories without signing in. Nothing in Muse needs
-- that: the server uses the service role, which these rules do not limit.
drop policy if exists "events anon access" on public.events;
drop policy if exists "events belong to user" on public.events;
drop policy if exists "chat_sessions anon" on public.chat_sessions;
drop policy if exists "chat_sessions authenticated" on public.chat_sessions;
drop policy if exists "chat_messages anon" on public.chat_messages;
drop policy if exists "chat_messages authenticated" on public.chat_messages;
drop policy if exists "user_memories anon" on public.user_memories;
drop policy if exists "user_memories authenticated" on public.user_memories;

do $$ declare t record; begin
  for t in select c.oid::regclass as name from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'p') loop
    execute format('alter table %s enable row level security', t.name);
  end loop;
end $$;

revoke all on all tables in schema public from anon, authenticated;
revoke all on all sequences in schema public from anon, authenticated;
revoke execute on all functions in schema public from public, anon, authenticated;
grant execute on all functions in schema public to service_role;

-- Tables and functions made by later migrations start closed too.
alter default privileges in schema public revoke all on tables from anon, authenticated;
alter default privileges in schema public revoke all on sequences from anon, authenticated;
alter default privileges in schema public revoke execute on functions from anon, authenticated;
alter default privileges revoke execute on functions from public;
alter default privileges in schema public grant execute on functions to service_role;

notify pgrst, 'reload schema';
