import { db } from '../db.js'
import { decryptIfPresent, encryptIfPresent } from '../utils/crypto.js'
import type { Note, NoteInput, Task, NoteKind } from '../types/index.js'

const select = `id,user_id,title,content,summary,favorite,archived,deleted_at,created_at,updated_at,kind,specialized,
  array(select tags.name from note_tags join tags on tags.id = note_tags.tag_id where note_tags.note_id = notes.id) as tags,
  array(select json_build_object('id', id, 'user_id', user_id, 'note_id', note_id, 'text', text, 'completed', completed, 'created_at', created_at) from tasks where tasks.note_id = notes.id) as tasks`
function normalize(row: any): Note { return { ...row, title: decryptIfPresent(row.user_id, row.title), content: decryptIfPresent(row.user_id, row.content), summary: decryptIfPresent(row.user_id, row.summary), tags: row.tags || [], tasks: row.tasks || [], specialized: row.specialized || undefined } }

async function tagsFor(userId: string, noteId: string, names: string[]) {
  const cleaned = [...new Set(names.map(name => name.trim().toLowerCase()).filter(Boolean))].slice(0, 6)
  const { error: removeError } = await db.from('note_tags').delete().eq('note_id', noteId)
  if (removeError) throw removeError
  if (!cleaned.length) return
  const { data, error } = await db.from('tags').upsert(cleaned.map(name => ({ user_id: userId, name })), { onConflict: 'user_id,name' }).select('id,name')
  if (error) throw error
  const { error: linkError } = await db.from('note_tags').insert((data || []).map(tag => ({ note_id: noteId, tag_id: tag.id })))
  if (linkError) throw linkError
}

export const notes = {
  async list(userId: string, scope = 'all') {
    let query = db.from('notes').select(select).eq('user_id', userId).order('updated_at', { ascending: false })
    if (scope === 'trash') query = query.not('deleted_at', 'is', null)
    else {
      query = query.is('deleted_at', null)
      if (scope === 'favorites') query = query.eq('favorite', true)
      if (scope === 'archive') query = query.eq('archived', true)
      else query = query.eq('archived', false)
    }
    const { data, error } = await query
    if (error) throw error
    return (data || []).map(normalize)
  },
  async get(userId: string, id: string) {
    const { data, error } = await db.from('notes').select(select).eq('id', id).eq('user_id', userId).single()
    if (error) throw error
    return normalize(data)
  },
  async create(userId: string, input: NoteInput, kind: NoteKind = 'note') {
    const noteKind = input.kind || kind || 'note'
    const { tags = [], kind: _k, ...data } = input
    const { data: note, error } = await db.from('notes').insert({ ...data, id: input.id, kind: noteKind, user_id: userId, title: encryptIfPresent(userId, data.title || ''), content: encryptIfPresent(userId, data.content || ''), favorite: data.favorite || false, archived: data.archived || false }).select().single()
    if (error?.code === '23505' && input.id) return this.get(userId, input.id) // the phone sent the same creation twice
    if (error) throw error
    await tagsFor(userId, note.id, tags)
    return this.get(userId, note.id)
  },
  async update(userId: string, id: string, input: NoteInput) {
    const { tags, ...data } = input
    const encrypted = { ...data, title: encryptIfPresent(userId, data.title), content: encryptIfPresent(userId, data.content) }
    const { error } = await db.from('notes').update(encrypted).eq('id', id).eq('user_id', userId)
    if (error) throw error
    if (tags) await tagsFor(userId, id, tags)
    return this.get(userId, id)
  },
  async setGenerated(userId: string, id: string, values: { title?: string; summary?: string | null; tags?: string[] }) {
    const { tags, ...data } = values
    const encrypted = { ...data, title: encryptIfPresent(userId, data.title), summary: encryptIfPresent(userId, data.summary) }
    if (Object.keys(data).length) { const { error } = await db.from('notes').update(encrypted).eq('id', id).eq('user_id', userId); if (error) throw error }
    if (tags) await tagsFor(userId, id, tags)
    return this.get(userId, id)
  },
  async trash(userId: string, id: string) { const { error } = await db.from('notes').update({ deleted_at: new Date().toISOString() }).eq('id', id).eq('user_id', userId); if (error) throw error },
  async trashMany(userId: string, ids: string[]) { if (!ids.length) return; const { error } = await db.from('notes').update({ deleted_at: new Date().toISOString() }).eq('user_id', userId).in('id', ids); if (error) throw error },
  async restore(userId: string, id: string) { const { error } = await db.from('notes').update({ deleted_at: null }).eq('id', id).eq('user_id', userId); if (error) throw error; return this.get(userId, id) },
  async trashIds(userId: string) { const { data, error } = await db.from('notes').select('id').eq('user_id', userId).not('deleted_at', 'is', null); if (error) throw error; return (data || []).map((row: any) => row.id as string) },
  async deleteMany(userId: string, ids: string[]) { if (!ids.length) return; const { error } = await db.from('notes').delete().eq('user_id', userId).in('id', ids); if (error) throw error },
  async restoreMany(userId: string, ids: string[]) { if (!ids.length) return; const { error } = await db.from('notes').update({ deleted_at: null }).eq('user_id', userId).in('id', ids); if (error) throw error },
  async deletePermanently(userId: string, id: string) { const { error } = await db.from('notes').delete().eq('id', id).eq('user_id', userId); if (error) throw error },
  async replaceTasks(userId: string, noteId: string, values: string[]) {
    const { error: removeError } = await db.from('tasks').delete().eq('note_id', noteId).eq('user_id', userId)
    if (removeError) throw removeError
    if (values.length) { const { error } = await db.from('tasks').insert(values.map(text => ({ user_id: userId, note_id: noteId, text }))); if (error) throw error }
  },
  async setTask(userId: string, id: string, completed: boolean): Promise<Task> { const { data, error } = await db.from('tasks').update({ completed }).eq('id', id).eq('user_id', userId).select().single(); if (error) throw error; return data }
}
