import { vectors } from './vector.service.js'
import { notes } from './note.repository.js'
import { boards } from './boards/repository.js'
import { describeItems, links, type ItemRef } from './link.service.js'
import { LOCAL_MODEL } from './providers/local-embedding.js'

export type GraphNode = {
  id: string
  title: string
  kind: string
  tags: string[]
  updated_at: string
  created_at: string
  favorite: boolean
  archived: boolean
  word_count: number
  /** Tasks, events and days: when they are. */
  when?: string | null
}
export type GraphEdge = { source: string; target: string; strength: number; reason: 'similar' | 'tag' | 'both' | 'link' }
export type GraphData = { nodes: GraphNode[]; edges: GraphEdge[] }

// The graph is derived, never stored: edges come from the note embeddings that
// already stored for search (cosine similarity between notes), shared tags and
// the links people and agents made, which also bring in boards, tasks and events.
// This keeps it in sync with the RAG pipeline — the same vectors that power
// "Ask my notes" define which dots connect here.
const SIMILARITY_THRESHOLD = 0.72
const MAX_NODES = 200
const MAX_SIMILAR_EDGES_PER_NODE = 5
const MAX_EDGES = 400
const CACHE_TTL_MS = 30_000
const cache = new Map<string, { at: number; data: GraphData }>()

function cosine(a: number[], b: number[]) {
  let dot = 0; let na = 0; let nb = 0
  for (let i = 0; i < a.length; i++) { dot += a[i] * b[i]; na += a[i] * a[i]; nb += b[i] * b[i] }
  if (!na || !nb) return 0
  return dot / (Math.sqrt(na) * Math.sqrt(nb))
}

export async function graph(userId: string, minSimilarity?: number, zone = 'UTC'): Promise<GraphData> {
  // Clamped and rounded so arbitrary query values cannot grow the cache.
  const requested = typeof minSimilarity === 'number' && Number.isFinite(minSimilarity) ? minSimilarity : SIMILARITY_THRESHOLD
  const threshold = Math.round(Math.min(0.99, Math.max(0.55, requested)) * 100) / 100
  const cacheKey = `${userId}:${threshold}`
  const cached = cache.get(cacheKey)
  if (cached && Date.now() - cached.at < CACHE_TTL_MS) return cached.data
  const [list, boardList, joined] = await Promise.all([notes.list(userId, 'all'), boards.list(userId), links.all(userId)])
  const selected = list.slice(0, MAX_NODES)
  const nodes: GraphNode[] = selected.map(note => {
    const plain = note.content ? note.content.replace(/<[^>]*>/g, ' ').replace(/\s+/g, ' ').trim() : ''
    const word_count = plain ? plain.split(/\s+/).filter(Boolean).length : 0
    return {
      id: note.id,
      title: note.title || 'Untitled note',
      kind: note.kind,
      tags: note.tags || [],
      updated_at: note.updated_at,
      created_at: note.created_at || note.updated_at,
      favorite: Boolean(note.favorite),
      archived: Boolean(note.archived),
      word_count
    }
  })
  const edges = new Map<string, GraphEdge>()
  if (nodes.length > 1) {
    const noteVectors = await vectors.all(userId)
    // Muse's own model scores related texts near 0.5 where others say 0.75.
    const own = await vectors.collectionFor(userId) === LOCAL_MODEL
    const pairKey = (a: string, b: string) => a < b ? `${a}|${b}` : `${b}|${a}`
    // Similarity edges from the stored note vectors.
    for (let i = 0; i < nodes.length; i++) {
      const a = noteVectors.get(nodes[i].id)
      if (!a) continue
      const candidates: { other: GraphNode; score: number }[] = []
      for (let j = i + 1; j < nodes.length; j++) {
        const b = noteVectors.get(nodes[j].id)
        if (!b) continue
        const score = own ? (1 + cosine(a, b)) / 2 : cosine(a, b)
        if (score >= threshold) candidates.push({ other: nodes[j], score })
      }
      candidates.sort((x, y) => y.score - x.score)
      for (const { other, score } of candidates.slice(0, MAX_SIMILAR_EDGES_PER_NODE)) {
        const source = nodes[i]; const target = other; const key = pairKey(source.id, target.id)
        if (edges.size >= MAX_EDGES) break
        const existing = edges.get(key)
        edges.set(key, existing ? { ...existing, strength: Math.max(existing.strength, score), reason: 'both' } : { source: source.id, target: target.id, strength: score, reason: 'similar' })
      }
    }
    // Tag edges: notes in the same collection are conceptually linked.
    for (let i = 0; i < nodes.length; i++) {
      for (let j = i + 1; j < nodes.length; j++) {
        const shared = nodes[i].tags.filter(tag => nodes[j].tags.includes(tag)).length
        if (!shared || edges.size >= MAX_EDGES) continue
        const key = pairKey(nodes[i].id, nodes[j].id)
        const strength = Math.min(0.6, 0.25 * shared)
        const existing = edges.get(key)
        edges.set(key, existing ? { ...existing, strength: Math.max(existing.strength, Math.min(1, existing.strength + 0.15)), reason: 'both' } : { source: nodes[i].id, target: nodes[j].id, strength, reason: 'tag' })
      }
    }
  }
  // Everything linked by hand, by a card on a board, or by an agent.
  const known = new Set(nodes.map(node => node.id))
  const others = [...boardList.map((board): ItemRef => ({ kind: 'board', id: board.id })), ...joined.flatMap(({ a, b }) => [a, b]).filter(ref => ref.kind !== 'note')].slice(0, MAX_NODES * 2)
  for (const item of (await describeItems(userId, others, zone)).values()) {
    const board = item.kind === 'board' ? boardList.find(candidate => candidate.id === item.id) : null
    if (item.kind === 'board' && !board) continue
    const changed = board?.updated_at ?? (item.when ? new Date(item.when).toISOString() : new Date().toISOString())
    nodes.push({ id: item.id, title: item.title, kind: item.kind, tags: [], updated_at: changed, created_at: board?.created_at ?? changed, favorite: false, archived: false, word_count: 0, when: item.when })
    known.add(item.id)
  }
  const manual = new Map<string, GraphEdge>()
  for (const { a, b } of joined) if (known.has(a.id) && known.has(b.id)) manual.set([a.id, b.id].sort().join('|'), { source: a.id, target: b.id, strength: 1, reason: 'link' })
  for (const key of manual.keys()) edges.delete(key)
  const data = { nodes, edges: [...manual.values(), ...edges.values()] }
  cache.set(cacheKey, { at: Date.now(), data })
  return data
}
