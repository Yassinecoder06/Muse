import { db, sql } from '../db.js'
import { ai } from './ai.service.js'
import { env } from '../utils/env.js'
import { decryptIfPresent } from '../utils/crypto.js'
import { boards } from './boards/repository.js'
import { boardText } from './boards/scene.js'
import { describeItems, type Item } from './link.service.js'
import { LOCAL_MODEL, MIN_LOCAL_SCORE, embedLocally } from './providers/local-embedding.js'
import { collectionName, embeddingIdentity, embedFor } from './providers/router.js'
import { providerRepository } from './providers/repository.js'
import { notes } from './note.repository.js'
import type { Note } from '../types/index.js'

// Search by meaning over notes, boards, tasks and events. Vectors live in
// Postgres (search_vectors). A background loop keeps them current whoever
// changed an item: the web app, the phone, Bip or an MCP client.

export type SearchKind = 'note' | 'board' | 'task' | 'event'
export const SEARCH_KINDS: readonly SearchKind[] = ['note', 'board', 'task', 'event']

/** No choice in Settings means Muse's own model. 'builtin:none' turns search by meaning off. */
async function chosenModel(userId: string) { return (await providerRepository.resolved(userId)).prefs.embedding ?? 'builtin:local' }

// The chosen model is used strictly: if it fails we report it rather than fall
// back, because mixing two models' vectors in one index silently breaks search.
async function embedding(userId: string, text: string): Promise<number[][] | null> {
  const model = await chosenModel(userId)
  if (model === 'builtin:none') return null
  if (model === 'builtin:local') return embedLocally(text)
  const vector: number[] | null = model === 'builtin:default' ? await ai.generateEmbedding(text) : await embedFor(userId, text)
  return vector && [vector]
}

const plain = (html: string) => html.replace(/<[^>]*>/g, ' ').replace(/&nbsp;/g, ' ').replace(/&amp;/g, '&').replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/\s+/g, ' ').trim()

/** Ids of the items sharing the most telling words with the question, best first. */
export function keywordMatches(all: Pick<Note, 'id' | 'title' | 'content'>[], question: string, limit: number): string[] {
  const words = (text: string) => new Set(text.toLowerCase().split(/[^\p{L}\p{N}]+/u).filter(word => word.length > 2))
  const indexed = all.map(note => ({ id: note.id, title: words(note.title), body: words(plain(note.content)) }))
  const scores = new Map<string, number>()
  for (const word of words(question)) {
    const hits = indexed.filter(note => note.title.has(word) || note.body.has(word))
    // A word found in few notes says more than one found everywhere.
    for (const note of hits) scores.set(note.id, (scores.get(note.id) ?? 0) + (note.title.has(word) ? 2 : 1) / hits.length)
  }
  return [...scores].sort((a, b) => b[1] - a[1]).slice(0, limit).map(([id]) => id)
}

// ---------------------------------------------------------------- The index

type Stale = { kind: SearchKind; id: string; version: string }
// `version` changes whenever the text of the item does.
const ITEMS = `
  select 'note' as kind, id, extract(epoch from updated_at)::text as version, updated_at as changed from notes where user_id = $1 and deleted_at is null
  union all select 'board', id, extract(epoch from updated_at)::text, updated_at from boards where user_id = $1 and deleted_at is null
  union all select 'task', id, md5(text), created_at from tasks where user_id = $1
  union all select 'event', id, md5(concat_ws(' ', title, description, location)), updated_at from events where user_id = $1`

const staleItems = (userId: string, model: string, limit: number) => sql<Stale>(`select items.kind, items.id, items.version from (${ITEMS}) items
  left join search_vectors v on v.kind = items.kind and v.item_id = items.id and v.model = $2 and v.part = 0
  where v.version is distinct from items.version order by items.changed desc limit $3`, [userId, model, limit])

async function textOf(userId: string, { kind, id }: Stale): Promise<string> {
  if (kind === 'note') { const note = await notes.get(userId, id); return `${note.title}\n${note.summary || ''}\n${plain(note.content)}` }
  if (kind === 'board') { const board = await boards.get(userId, id); return `${board.title}\n${boardText(board.elements)}` }
  const { data, error } = await db.from(kind === 'task' ? 'tasks' : 'events').select('*').eq('id', id).eq('user_id', userId).single()
  if (error) throw error
  return kind === 'task' ? data.text : [data.title, data.description, data.location].filter(Boolean).join('\n')
}

export type ReindexStatus = { running: boolean; total: number; done: number; failed: number; collection: string; error?: string }
const reindexStatus = new Map<string, ReindexStatus>()

const POLL_MS = 4000, RETRY_MS = 10 * 60_000, BATCH = 50
const failed = new Map<string, number>() // item and version → when to try again
let timer: NodeJS.Timeout | null = null
let working = false, again = false

async function indexUser(userId: string) {
  if (await chosenModel(userId) === 'builtin:none') return
  const status = reindexStatus.get(userId)
  let inARow = 0
  while (true) {
    const model = await vectors.collectionFor(userId) // may change in Settings while this runs
    const now = Date.now()
    for (const [key, until] of failed) if (until < now) failed.delete(key)
    const keyOf = (item: Stale) => `${model}|${item.kind}|${item.id}|${item.version}`
    const batch = (await staleItems(userId, model, BATCH + failed.size)).filter(item => !failed.has(keyOf(item)))
    if (!batch.length) break
    for (const item of batch) {
      try {
        const parts = await embedding(userId, await textOf(userId, item))
        if (!parts) return // just turned off
        if (await vectors.collectionFor(userId) !== model) break
        // One statement, so a search never sees half an item.
        await sql(`with gone as (delete from search_vectors where kind = $2 and item_id = $3 and model = $4 and part >= $7)
          insert into search_vectors (user_id, kind, item_id, model, version, part, vector)
          select $1, $2, $3, $4, $5, (value->>'part')::smallint, array(select jsonb_array_elements_text(value->'vector')::real) from jsonb_array_elements($6::jsonb)
          on conflict (kind, item_id, model, part) do update set version = excluded.version, vector = excluded.vector`,
          [userId, item.kind, item.id, model, item.version, JSON.stringify(parts.map((vector, part) => ({ part, vector }))), parts.length])
        inARow = 0
      } catch (error) {
        failed.set(keyOf(item), Date.now() + RETRY_MS)
        console.warn(`[search] Could not index a ${item.kind}: ${(error as Error).message}`)
        if (status?.running) { status.failed++; status.error = (error as Error).message }
        if (++inARow >= 3) return // the model is down: leave the rest for later
      }
      if (status?.running) status.done++
    }
  }
}

async function indexAll() {
  if (working) { again = true; return }
  working = true
  if (timer) clearTimeout(timer)
  try {
    const users = await sql<{ user_id: string }>('select user_id from notes union select user_id from boards union select user_id from tasks union select user_id from events')
    for (const { user_id } of users) {
      try { await indexUser(user_id) } finally { const status = reindexStatus.get(user_id); if (status) status.running = false }
    }
  } catch (error) {
    console.error('[search] Indexing failed', error)
  } finally {
    working = false
    timer = setTimeout(() => void indexAll(), again ? 0 : POLL_MS)
    timer.unref()
    again = false
  }
}

export const startSearchIndex = () => void indexAll()

// ------------------------------------------------------------------- Search

export type SearchHit = Item & { kind: SearchKind; snippet: string; match: 'words' | 'meaning' }

function snippetOf(text: string, query: string) {
  const at = text.toLowerCase().indexOf(query.toLowerCase()), from = Math.max(0, at - 60)
  return `${from ? '…' : ''}${text.slice(from, from + 200).trim()}${text.length > from + 200 ? '…' : ''}`
}

export const vectors = {
  /** Marks which embedding model a vector came from: only vectors of the same one compare. */
  async collectionFor(userId: string) {
    return await chosenModel(userId) === 'builtin:local' ? LOCAL_MODEL : collectionName(await embeddingIdentity(userId))
  },

  /** Indexes a change now instead of at the next round. */
  wake() { if (timer) void indexAll() },

  /** Items closest in meaning, best first. Null = no embedding model. */
  async nearest(userId: string, question: string, kinds: readonly SearchKind[], limit: number): Promise<{ kind: SearchKind; id: string; score: number }[] | null> {
    const model = await this.collectionFor(userId)
    const vector = (await embedding(userId, question))?.[0]
    if (!vector) return null
    // shortcut: compares with every item (cosine), fine up to some 10,000; then add the pgvector extension.
    const found = await sql<{ kind: SearchKind; id: string; score: number }>(`select kind, item_id as id, max(score) as score from search_vectors,
      lateral (select sum(a * b) / nullif(sqrt(sum(a * a) * sum(b * b)), 0) as score from unnest(vector, $3::real[]) as pair(a, b)) as compared
      where user_id = $1 and model = $2 and kind = any($4) and cardinality(vector) = cardinality($3::real[]) group by kind, item_id order by max(score) desc nulls last limit $5`, [userId, model, vector, kinds, limit])
    return model === LOCAL_MODEL ? found.filter(row => row.score >= Math.max(MIN_LOCAL_SCORE, found[0].score * 0.6)) : found
  },

  async searchSimilarNotes(userId: string, question: string, limit = env.RAG_TOP_K) {
    const found = await this.nearest(userId, question, ['note'], limit)
    const ids = found?.map(row => row.id) ?? []
    // Too few by meaning (or no model): add the notes sharing the most words.
    if (ids.length < limit) for (const id of keywordMatches(await notes.list(userId, 'all'), question, limit)) if (!ids.includes(id) && ids.length < limit) ids.push(id)
    return ids
  },

  /** Notes, boards, tasks and events in one list: first those with the words, then those with the meaning. */
  async searchEverything(userId: string, query: string, { kinds = SEARCH_KINDS, limit = 20, zone = 'UTC' }: { kinds?: readonly SearchKind[]; limit?: number; zone?: string } = {}): Promise<SearchHit[]> {
    const rows = async (table: string) => { const { data, error } = await db.from(table).select('*').eq('user_id', userId); if (error) throw error; return data ?? [] }
    const wants = (kind: SearchKind) => kinds.includes(kind)
    const [noteList, boardList, taskList, eventList] = await Promise.all([
      wants('note') ? notes.list(userId, 'all') : [], wants('board') ? boards.list(userId) : [], wants('task') ? rows('tasks') : [], wants('event') ? rows('events') : []
    ])
    const texts = new Map<string, { kind: SearchKind; id: string; title: string; content: string }>()
    const put = (kind: SearchKind, id: string, title: string, content: string) => texts.set(`${kind}:${id}`, { kind, id, title, content })
    for (const note of noteList) put('note', note.id, note.title, plain(note.content))
    for (const board of boardList) put('board', board.id, board.title, boardText(board.elements).replace(/\s+/g, ' '))
    for (const task of taskList) put('task', task.id, task.text, '')
    for (const event of eventList) put('event', event.id, event.title, [event.location, event.description].filter(Boolean).join(' · '))

    const needle = query.trim().toLowerCase(), all = [...texts.entries()]
    const byWords = [
      ...all.filter(([, item]) => item.title.toLowerCase().includes(needle)),
      ...all.filter(([, item]) => item.content.toLowerCase().includes(needle))
    ].map(([key]) => key)
    const near = await this.nearest(userId, query, kinds, limit).catch(error => { console.warn(`[search] Searching by words only: ${(error as Error).message}`); return null })
    const partly = keywordMatches(all.map(([id, { title, content }]) => ({ id, title, content })), query, limit)
    const order = new Map<string, 'words' | 'meaning'>()
    for (const key of byWords) order.set(key, 'words')
    for (const { kind, id } of near ?? []) if (!order.has(`${kind}:${id}`)) order.set(`${kind}:${id}`, 'meaning')
    for (const key of partly) if (!order.has(key)) order.set(key, 'words')

    const best = [...order].filter(([key]) => texts.has(key)).slice(0, limit)
    const items = await describeItems(userId, best.map(([key]) => texts.get(key)!), zone)
    return best.flatMap(([key, match]) => {
      const item = items.get(key), text = texts.get(key)!
      return item ? [{ ...item, kind: text.kind, snippet: snippetOf(text.content, query), match }] : []
    })
  },

  async all(userId: string): Promise<Map<string, number[]>> {
    const rows = await sql<{ item_id: string; vector: number[] }>(`select item_id, vector from search_vectors where kind = 'note' and part = 0 and user_id = $1 and model = $2`, [userId, await this.collectionFor(userId)])
    return new Map(rows.map(row => [row.item_id, row.vector]))
  },

  reindexStatus(userId: string) { return reindexStatus.get(userId) ?? null },

  /** After the embedding model changes: shows progress while the index is built with the new one. */
  async reindexUser(userId: string) {
    if (await chosenModel(userId) === 'builtin:none') { reindexStatus.delete(userId); return }
    const collection = await this.collectionFor(userId)
    failed.clear()
    const total = (await staleItems(userId, collection, 1e6)).length
    reindexStatus.set(userId, { running: total > 0, total, done: 0, failed: 0, collection })
    void indexAll()
  }
}
