-- Whiteboards, links between any two items, and one search index for everything.

create table public.boards (
    id uuid primary key default gen_random_uuid(),
    user_id uuid not null,
    title text not null default '',        -- encrypted by the server, like notes
    scene text not null default '',        -- encrypted JSON: the list of elements
    revision integer not null default 1,   -- grows with every change to the scene
    deleted_at timestamptz,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);
create index boards_user_updated_idx on public.boards (user_id, updated_at desc);
create trigger boards_set_updated_at before update on public.boards for each row execute function public.set_updated_at();

-- A link has no direction: the server always stores the smaller "kind:id" as a.
-- An id is a uuid, or YYYY-MM-DD for a calendar day.
create table public.links (
    id uuid primary key default gen_random_uuid(),
    user_id uuid not null,
    a_kind text not null check (a_kind in ('note', 'board', 'task', 'event', 'day')),
    a_id text not null,
    b_kind text not null check (b_kind in ('note', 'board', 'task', 'event', 'day')),
    b_id text not null,
    element_id text not null default '',   -- the element meant on a board; '' = the whole item
    from_card boolean not null default false, -- made by a card on a board, and removed with it
    created_at timestamptz not null default now(),
    unique (user_id, a_kind, a_id, b_kind, b_id, element_id)
);
create index links_a_idx on public.links (user_id, a_kind, a_id);
create index links_b_idx on public.links (user_id, b_kind, b_id);

-- Vectors per item and embedding model, for search by meaning. Part 0 is the
-- whole item; long ones also have a part for each passage. `version`
-- says which text it was made from, so changed items are found and redone.
create table public.search_vectors (
    user_id uuid not null,
    kind text not null check (kind in ('note', 'board', 'task', 'event')),
    item_id uuid not null,
    model text not null,
    part smallint not null default 0,
    version text not null default '',
    vector real[] not null,
    primary key (kind, item_id, model, part)
);
create index search_vectors_user_idx on public.search_vectors (user_id, model);
insert into public.search_vectors (user_id, kind, item_id, model, version, vector)
  select v.user_id, 'note', v.note_id, v.model, extract(epoch from n.updated_at)::text, v.vector
  from public.note_vectors v join public.notes n on n.id = v.note_id;
drop table public.note_vectors;

-- Whatever deletes an item, its links and vectors go with it.
create function public.forget_item() returns trigger language plpgsql as $$
begin
  delete from public.links where user_id = old.user_id and ((a_kind = tg_argv[0] and a_id = old.id::text) or (b_kind = tg_argv[0] and b_id = old.id::text));
  delete from public.search_vectors where kind = tg_argv[0] and item_id = old.id;
  return old;
end $$;
create trigger notes_forget after delete on public.notes for each row execute function public.forget_item('note');
create trigger boards_forget after delete on public.boards for each row execute function public.forget_item('board');
create trigger tasks_forget after delete on public.tasks for each row execute function public.forget_item('task');
create trigger events_forget after delete on public.events for each row execute function public.forget_item('event');
