import { z } from 'zod'
import { db, sql } from '../db.js'
import { decryptIfPresent } from '../utils/crypto.js'
import { showEvent, showTask } from '../utils/repeat.js'
import { boards } from './boards/repository.js'
import { LINK_KINDS, type LinkKind } from './boards/scene.js'

// Joins any two items. Alarms are tasks or events that ring, so they need no
// kind of their own. Vault notes are unknown to the server and cannot be linked.

export type ItemRef = { kind: LinkKind; id: string }
export type Item = ItemRef & { title: string; when: string | null; all_day?: boolean; time?: string | null; done?: boolean; rings?: boolean; note_kind?: string }
export type Link = { id: string; item: Item; element_id: string | null; from_card: boolean }

const isDay = (id: string) => /^\d{4}-\d{2}-\d{2}$/.test(id) && !Number.isNaN(Date.parse(id)) && new Date(id).toISOString().startsWith(id)
export const itemRef = z.object({ kind: z.enum(LINK_KINDS), id: z.string() }).refine(ref => ref.kind === 'day' ? isDay(ref.id) : z.string().uuid().safeParse(ref.id).success, 'Not a valid id for this kind of item.')
const keyOf = (ref: ItemRef) => `${ref.kind}:${ref.id}`
const problem = (message: string, statusCode = 400) => Object.assign(new Error(message), { statusCode })

/** Titles and times of items. Missing and trashed ones are left out. */
export async function describeItems(userId: string, refs: ItemRef[], zone: string): Promise<Map<string, Item>> {
  const ids = (kind: LinkKind) => [...new Set(refs.filter(ref => ref.kind === kind).map(ref => ref.id))]
  const rows = async (table: string, kind: LinkKind, columns = '*') => {
    if (!ids(kind).length) return []
    const query = db.from(table).select(columns).eq('user_id', userId).in('id', ids(kind))
    const { data, error } = await (kind === 'note' || kind === 'board' ? query.is('deleted_at', null) : query)
    if (error) throw error
    return data ?? []
  }
  const [noteRows, boardRows, taskRows, eventRows] = await Promise.all([
    rows('notes', 'note', 'id,title,kind'), rows('boards', 'board', 'id,title'), rows('tasks', 'task'), rows('events', 'event')
  ])
  const found = new Map<string, Item>()
  const put = (item: Item) => found.set(keyOf(item), item)
  for (const row of noteRows) put({ kind: 'note', id: row.id, title: decryptIfPresent(userId, row.title) || 'Untitled note', when: null, note_kind: row.kind })
  for (const row of boardRows) put({ kind: 'board', id: row.id, title: decryptIfPresent(userId, row.title) || 'Untitled board', when: null })
  for (const task of taskRows.map(row => showTask(row, zone))) put({ kind: 'task', id: task.id, title: task.text, when: task.due_date, time: task.due_time?.slice(0, 5) ?? null, done: task.completed, rings: Boolean(task.reminder_at && task.reminder_ring) })
  for (const event of eventRows.map(row => showEvent(row, zone))) put({ kind: 'event', id: event.id, title: event.title, when: event.start_time, all_day: event.all_day, rings: Boolean(event.reminder_at && event.reminder_ring) })
  for (const id of ids('day')) put({ kind: 'day', id, title: new Date(`${id}T12:00:00Z`).toLocaleDateString('en-GB', { weekday: 'long', day: 'numeric', month: 'long', year: 'numeric' }), when: id })
  return found
}

type Row = { id: string; a_kind: LinkKind; a_id: string; b_kind: LinkKind; b_id: string; element_id: string; from_card: boolean }

export const links = {
  /** Everything joined to one item, also through the older note_id of tasks and events. */
  async of(userId: string, ref: ItemRef, zone: string): Promise<Link[]> {
    const rows = await sql<Row>(`select id, a_kind, a_id, b_kind, b_id, element_id, from_card from links
      where user_id = $1 and ((a_kind = $2 and a_id = $3) or (b_kind = $2 and b_id = $3)) order by created_at`, [userId, ref.kind, ref.id])
    const joined = rows.map(row => {
      const other = row.a_kind === ref.kind && row.a_id === ref.id ? { kind: row.b_kind, id: row.b_id } : { kind: row.a_kind, id: row.a_id }
      return { id: row.id, other, element_id: row.element_id || null, from_card: row.from_card }
    })
    const legacy: { kind: LinkKind; id: string; owner: string }[] =
      ref.kind === 'note' ? await sql(`select 'task' as kind, id::text as id, 'task:' || id as owner from tasks where user_id = $1 and note_id = $2::uuid
          union all select 'event', id::text, 'event:' || id from events where user_id = $1 and note_id = $2::uuid`, [userId, ref.id])
      : ref.kind === 'task' || ref.kind === 'event' ? await sql(`select 'note' as kind, note_id::text as id, '${ref.kind}:' || id as owner from ${ref.kind}s where user_id = $1 and id = $2::uuid and note_id is not null`, [userId, ref.id])
      : []
    for (const row of legacy) if (!joined.some(link => keyOf(link.other) === keyOf(row))) joined.push({ id: `note_id:${row.owner}`, other: { kind: row.kind, id: row.id }, element_id: null, from_card: false })
    const items = await describeItems(userId, joined.map(link => link.other), zone)
    return joined.flatMap(({ other, ...link }) => { const item = items.get(keyOf(other)); return item ? [{ ...link, item }] : [] })
  },

  async add(userId: string, first: ItemRef, second: ItemRef, zone: string, elementId?: string | null): Promise<{ id: string; items: [Item, Item] }> {
    if (keyOf(first) === keyOf(second)) throw problem('An item cannot be linked to itself.')
    if (first.kind === 'day' && second.kind === 'day') throw problem('Two calendar days cannot be linked to each other.')
    const items = await describeItems(userId, [first, second], zone)
    for (const ref of [first, second]) if (!items.has(keyOf(ref))) throw problem(`That ${ref.kind} does not exist.`, 404)
    if (elementId) {
      const board = [first, second].find(ref => ref.kind === 'board')
      if (!board) throw problem('Only a link to a board can name one of its elements.')
      if (!(await boards.get(userId, board.id)).elements.some(element => element.id === elementId)) throw problem(`There is no element "${elementId}" on that board.`, 404)
    }
    const [a, b] = [first, second].sort((x, y) => keyOf(x) < keyOf(y) ? -1 : 1)
    const [row] = await sql(`insert into links (user_id, a_kind, a_id, b_kind, b_id, element_id) values ($1, $2, $3, $4, $5, $6)
      on conflict (user_id, a_kind, a_id, b_kind, b_id, element_id) do update set from_card = false returning id`, [userId, a.kind, a.id, b.kind, b.id, elementId || ''])
    return { id: row.id, items: [items.get(keyOf(first))!, items.get(keyOf(second))!] }
  },

  async remove(userId: string, id: string): Promise<boolean> {
    const legacy = /^note_id:(task|event):([0-9a-f-]{36})$/.exec(id)
    if (legacy) return (await sql(`update ${legacy[1]}s set note_id = null where user_id = $1 and id = $2 returning id`, [userId, legacy[2]])).length > 0
    return (await sql('delete from links where user_id = $1 and id = $2 returning id', [userId, z.string().uuid().parse(id)])).length > 0
  },

  /** For the graph: every link, with the older note_id ones. */
  async all(userId: string): Promise<{ a: ItemRef; b: ItemRef }[]> {
    const rows = await sql<Row>(`select a_kind, a_id, b_kind, b_id from links where user_id = $1
      union select 'note', note_id::text, 'task', id::text from tasks where user_id = $1 and note_id is not null
      union select 'note', note_id::text, 'event', id::text from events where user_id = $1 and note_id is not null`, [userId])
    return rows.map(row => ({ a: { kind: row.a_kind, id: row.a_id }, b: { kind: row.b_kind, id: row.b_id } }))
  }
}

/** Cards on a board are links too: adds the new ones, drops those whose card is gone. */
export async function syncCardLinks(userId: string, boardId: string) {
  const board = await boards.get(userId, boardId)
  const wanted = new Map(board.elements.flatMap(element => element.type === 'card' && element.ref.id !== boardId ? [[keyOf(element.ref), element.ref] as const] : []))
  const known = await describeItems(userId, [...wanted.values()], 'UTC')
  const me: ItemRef = { kind: 'board', id: boardId }
  const kept: string[] = []
  for (const [key, ref] of wanted) {
    if (!known.has(key)) continue
    const [a, b] = [me, ref as ItemRef].sort((x, y) => keyOf(x) < keyOf(y) ? -1 : 1)
    // `do update` so an existing link is returned as well.
    const [row] = await sql(`insert into links (user_id, a_kind, a_id, b_kind, b_id, from_card) values ($1, $2, $3, $4, $5, true)
      on conflict (user_id, a_kind, a_id, b_kind, b_id, element_id) do update set from_card = links.from_card returning id`, [userId, a.kind, a.id, b.kind, b.id])
    kept.push(row.id)
  }
  // Another board may hold a card of this one: those links belong to both.
  const others = await sql<{ id: string; other: string }>(`select id, case when a_kind = 'board' and a_id = $2 then b_kind || ':' || b_id else a_kind || ':' || a_id end as other
    from links where user_id = $1 and from_card and ((a_kind = 'board' and a_id = $2) or (b_kind = 'board' and b_id = $2)) and not (id = any($3::uuid[]))`, [userId, boardId, kept])
  for (const { id, other } of others) {
    const [kind, otherId] = other.split(':')
    const back = kind === 'board' && await boards.get(userId, otherId).then(b => b.elements.some(e => e.type === 'card' && e.ref.kind === 'board' && e.ref.id === boardId), () => false)
    if (!back) await sql('delete from links where id = $1', [id])
  }
}
