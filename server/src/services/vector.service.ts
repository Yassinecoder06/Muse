import { qdrant, ensureCollection } from '../qdrant/client.js'
import { ai } from './ai.service.js'
import { env } from '../utils/env.js'
import { encrypt } from '../utils/crypto.js'
import { stripImages } from '../utils/images.js'
import { collectionName, embeddingIdentity, embedFor } from './providers/router.js'
import { providerRepository } from './providers/repository.js'
import { notes } from './note.repository.js'
import type { Note } from '../types/index.js'

function pointId(id: string) { return id }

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

const userFilter = (userId: string) => ({ must: [{ key: 'userId', match: { value: userId } }] })

export type ReindexStatus = { running: boolean; total: number; done: number; failed: number; collection: string; error?: string }
const reindexStatus = new Map<string, ReindexStatus>()

export const vectors = {
  /** The Qdrant collection for this user's current embedding model. */
  async collectionFor(userId: string) { return collectionName(await embeddingIdentity(userId)) },

  async upsertVector(note: Note) {
    const collection = await this.collectionFor(note.user_id)
    const vector = await embedding(note.user_id, `${note.title}\n${note.summary || ''}\n${stripImages(note.content)}`)
    if (!vector) return
    await ensureCollection(vector.length, collection)
    await qdrant.upsert(collection, { wait: true, points: [{ id: pointId(note.id), vector, payload: { userId: note.user_id, noteId: note.id, title: encrypt(note.user_id, note.title), summary: encrypt(note.user_id, note.summary || ''), tags: note.tags } }] })
  },

  async deleteVectors(noteIds: string[], userId: string) {
    if (!noteIds.length) return
    // Current collection plus the original one, so switching back finds no ghosts.
    const collections = new Set([await this.collectionFor(userId), 'notes'])
    await Promise.all([...collections].map(c => qdrant.delete(c, { wait: true, points: noteIds.map(pointId) }).catch(() => {})))
  },

  async deleteVector(noteId: string, userId: string) { await this.deleteVectors([noteId], userId) },

  async searchSimilarNotes(userId: string, question: string, limit = env.RAG_TOP_K) {
    const collection = await this.collectionFor(userId)
    const vector = await embedding(userId, question)
    if (!vector) return keywordMatches(await notes.list(userId, 'all'), question, limit)
    await ensureCollection(vector.length, collection)
    const result = await qdrant.search(collection, { vector, limit, with_payload: true, filter: userFilter(userId) })
    return result.map(point => String((point.payload as Record<string, unknown>)?.noteId || '')).filter(Boolean)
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
      // Clear this user's old points in the target collection (notes deleted
      // since it was last used), then embed everything again.
      await qdrant.delete(collection, { wait: true, filter: userFilter(userId) }).catch(() => {})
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
