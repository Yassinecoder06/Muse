import { db, sql } from '../../db.js'
import { decryptIfPresent, encryptIfPresent } from '../../utils/crypto.js'
import { syncCardLinks } from '../link.service.js'
import { applyPatch, type Element, type Patch } from './scene.js'

export type Board = { id: string; title: string; revision: number; elements: Element[]; deleted_at: string | null; created_at: string; updated_at: string }

const COLUMNS = 'id,user_id,title,scene,revision,deleted_at,created_at,updated_at'
function open(row: any): Board {
  const { user_id, scene, title, ...rest } = row
  return { ...rest, title: decryptIfPresent(user_id, title) ?? '', elements: scene ? JSON.parse(decryptIfPresent(user_id, scene)!) : [] }
}
const notFound = () => Object.assign(new Error('Board not found.'), { statusCode: 404 })

export const boards = {
  async list(userId: string, scope: 'all' | 'trash' = 'all'): Promise<Board[]> {
    const query = db.from('boards').select(COLUMNS).eq('user_id', userId).order('updated_at', { ascending: false })
    const { data, error } = await (scope === 'trash' ? query.not('deleted_at', 'is', null) : query.is('deleted_at', null))
    if (error) throw error
    return (data ?? []).map(open)
  },
  /** Without what is drawn on them, for the phone: it fetches only boards with a new revision. */
  async names(userId: string): Promise<Omit<Board, 'elements'>[]> {
    const { data, error } = await db.from('boards').select('id,title,revision,deleted_at,created_at,updated_at').eq('user_id', userId).is('deleted_at', null).order('updated_at', { ascending: false })
    if (error) throw error
    return (data ?? []).map((row: any) => ({ ...row, title: decryptIfPresent(userId, row.title) ?? '' }))
  },
  async get(userId: string, id: string): Promise<Board> {
    const { data, error } = await db.from('boards').select(COLUMNS).eq('id', id).eq('user_id', userId).maybeSingle()
    if (error) throw error
    if (!data) throw notFound()
    return open(data)
  },
  async revision(userId: string, id: string): Promise<{ revision: number; updated_at: string }> {
    const { data, error } = await db.from('boards').select('revision,updated_at').eq('id', id).eq('user_id', userId).maybeSingle()
    if (error) throw error
    if (!data) throw notFound()
    return data
  },
  async create(userId: string, title: string, id?: string): Promise<Board> {
    const { data, error } = await db.from('boards').insert({ id, user_id: userId, title: encryptIfPresent(userId, title.trim()) }).select(COLUMNS).single()
    if (error?.code === '23505' && id) return this.get(userId, id)
    if (error) throw error
    return open(data)
  },
  async rename(userId: string, id: string, title: string): Promise<Board> {
    // A new revision, so that boards open elsewhere notice the new name.
    const renamed = await sql('update boards set title = $1, revision = revision + 1 where id = $2 and user_id = $3 returning id', [encryptIfPresent(userId, title.trim()), id, userId])
    if (!renamed.length) throw notFound()
    return this.get(userId, id)
  },
  /**
   * Changes the scene. `make` sees the newest elements; if someone else saved
   * in the meantime it runs again, so two writers never undo each other.
   */
  async change(userId: string, id: string, make: (elements: Element[]) => Patch): Promise<Board> {
    for (let attempt = 0; attempt < 8; attempt++) {
      const board = await this.get(userId, id)
      const elements = applyPatch(board.elements, make(board.elements))
      const [saved] = await sql(`update boards set scene = $1, revision = revision + 1 where id = $2 and user_id = $3 and revision = $4
        returning revision, updated_at`, [encryptIfPresent(userId, JSON.stringify(elements)), id, userId, board.revision])
      if (!saved) continue
      const cards = (list: Element[]) => list.flatMap(e => e.type === 'card' ? [`${e.ref.kind}:${e.ref.id}`] : []).sort().join()
      if (cards(board.elements) !== cards(elements)) await syncCardLinks(userId, id)
      return { ...board, elements, revision: saved.revision, updated_at: new Date(saved.updated_at).toISOString() }
    }
    throw Object.assign(new Error('This board is changing too fast. Try again.'), { statusCode: 409 })
  },
  async setTrashed(userId: string, id: string, trashed: boolean): Promise<void> {
    const { data, error } = await db.from('boards').update({ deleted_at: trashed ? new Date().toISOString() : null }).eq('id', id).eq('user_id', userId).select('id')
    if (error) throw error
    if (!data?.length) throw notFound()
  },
  async deleteForever(userId: string, id: string): Promise<void> {
    const { error } = await db.from('boards').delete().eq('id', id).eq('user_id', userId)
    if (error) throw error
  }
}
