import { sql } from '../db.js'
import { ai } from './ai.service.js'
import { env } from '../utils/env.js'
import { stripImages } from '../utils/images.js'
import { collectionName, embeddingIdentity, embedFor } from './providers/router.js'
import { providerRepository } from './providers/repository.js'
import { notes } from './note.repository.js'
import type { Note } from '../types/index.js'

// The embedding model chosen in Settings is used strictly: if it fails we
// report it rather than fall back, because mixing two models' vectors in one
// index silently breaks search. Null = no model chosen: notes are not indexed
// and search matches keywords instead.
async function embedding(userId: string, text: string): Promise<number[] | null> {
  const { prefs } = await providerRepository.resolved(userId)
  return prefs.embedding === 'builtin:default' ? ai.generateEmbedding(text) : embedFor(userId, text)
}

/** Ids of the notes sharing the most telling words with the question, best first. */
export function keywordMatches(all: Pick<Note, 'id' | 'title' | 'content'>[], question: string, limit: number): string[] {
  const words = (text: string) => new Set(text.toLowerCase().split(/[^\p{L}\p{N}]+/u).filter(word => word.length > 2))
  const indexed = all.map(note => ({ id: note.id, title: words(note.title), body: words(stripImages(note.content)) }))
  const scores = new Map<string, number>()
  for (const word of words(question)) {
    const hits = indexed.filter(note => note.title.has(word) || note.body.has(word))
    // A word found in few notes says more than one found everywhere.
    for (const note of hits) scores.set(note.id, (scores.get(note.id) ?? 0) + (note.title.has(word) ? 2 : 1) / hits.length)
  }
  return [...scores].sort((a, b) => b[1] - a[1]).slice(0, limit).map(([id]) => id)
}

export type ReindexStatus = { running: boolean; total: number; done: number; failed: number; collection: string; error?: string }
const reindexStatus = new Map<string, ReindexStatus>()

export const vectors = {
  /** Marks which embedding model a vector came from: only vectors of the same one compare. */
  async collectionFor(userId: string) { return collectionName(await embeddingIdentity(userId)) },

  async upsertVector(note: Note) {
    const model = await this.collectionFor(note.user_id)
    const vector = await embedding(note.user_id, `${note.title}\n${note.summary || ''}\n${stripImages(note.content)}`)
    if (!vector) return
    await sql(`insert into note_vectors (note_id, user_id, model, vector) values ($1, $2, $3, $4)
      on conflict (note_id, model) do update set vector = excluded.vector`, [note.id, note.user_id, model, vector])
  },

  async deleteVectors(noteIds: string[], userId: string) {
    await sql('delete from note_vectors where user_id = $1 and note_id = any($2)', [userId, noteIds])
  },

  async deleteVector(noteId: string, userId: string) { await this.deleteVectors([noteId], userId) },

  async searchSimilarNotes(userId: string, question: string, limit = env.RAG_TOP_K) {
    const model = await this.collectionFor(userId)
    const vector = await embedding(userId, question)
    if (!vector) return keywordMatches(await notes.list(userId, 'all'), question, limit)
    // shortcut: compares with every note (cosine), fine up to some 10,000 notes; then add the pgvector extension.
    const found = await sql<{ note_id: string }>(`select note_id from note_vectors,
      lateral (select sum(a * b) / nullif(sqrt(sum(a * a) * sum(b * b)), 0) as score from unnest(vector, $3::real[]) as pair(a, b)) as compared
      where user_id = $1 and model = $2 and cardinality(vector) = cardinality($3::real[]) order by score desc nulls last limit $4`, [userId, model, vector, limit])
    return found.map(row => row.note_id)
  },

  async all(userId: string): Promise<Map<string, number[]>> {
    const rows = await sql<{ note_id: string; vector: number[] }>('select note_id, vector from note_vectors where user_id = $1 and model = $2', [userId, await this.collectionFor(userId)])
    return new Map(rows.map(row => [row.note_id, row.vector]))
  },

  reindexStatus(userId: string) { return reindexStatus.get(userId) ?? null },

  /**
   * Rebuilds the user's index with their current embedding model (after they
   * change it). Runs in the background; progress via reindexStatus().
   */
  async reindexUser(userId: string) {
    if (reindexStatus.get(userId)?.running) return
    // No model chosen: keep the old index, there is nothing to rebuild it with.
    if (!(await providerRepository.resolved(userId)).prefs.embedding) { reindexStatus.delete(userId); return }
    const collection = await this.collectionFor(userId)
    const status: ReindexStatus = { running: true, total: 0, done: 0, failed: 0, collection }
    reindexStatus.set(userId, status)
    try {
      // Start clean, then embed everything again.
      await sql('delete from note_vectors where user_id = $1 and model = $2', [userId, collection])
      const all = [...await notes.list(userId, 'all'), ...await notes.list(userId, 'archive')]
      status.total = all.length
      for (const note of all) {
        try { await this.upsertVector(note) } catch (error) {
          status.failed++
          status.error = (error as Error).message
        }
        status.done++
      }
    } catch (error) {
      status.error = (error as Error).message
    } finally {
      status.running = false
    }
  }
}
