import assert from 'node:assert/strict'
import { randomUUID } from 'node:crypto'
import test from 'node:test'
import { db, sql } from '../db.js'
import { boards } from './boards/repository.js'
import { agentPatch } from './boards/agent-shapes.js'
import { links } from './link.service.js'
import { notes } from './note.repository.js'

// Needs a migrated Muse database: PGHOST=… PGUSER=muse PGPASSWORD=… npm test
const user = randomUUID(), other = randomUUID(), zone = 'Africa/Tunis'
test('boards and links against a real database', { skip: !process.env.PGHOST && 'no PGHOST' }, async t => {
  t.after(async () => { for (const table of ['links', 'boards', 'tasks', 'events', 'notes']) for (const id of [user, other]) await db.from(table).delete().eq('user_id', id) })
  const note = await notes.create(user, { title: 'Plan', content: '<p>x</p>', tags: [] } as any)
  const task = (await db.from('tasks').insert({ user_id: user, text: 'Ring', due_date: '2027-01-02', due_time: '07:00', reminder_at: '2027-01-02T06:00:00Z', reminder_ring: true }).select().single()).data
  const board = await boards.create(user, 'Secret name')
  const noteRef = { kind: 'note' as const, id: note.id }, boardRef = { kind: 'board' as const, id: board.id }, taskRef = { kind: 'task' as const, id: task.id }
  const joined = async (ref: any) => (await links.of(user, ref, zone)).map(link => link.item.title).sort()

  await t.test('title and drawing are encrypted at rest', async () => {
    await boards.change(user, board.id, now => agentPatch(now, [{ type: 'rectangle', id: 'a', text: 'Hidden words' }]).patch)
    const [row] = await sql('select title, scene from boards where id = $1', [board.id])
    assert.ok(!row.title.includes('Secret') && !row.scene.includes('Hidden'))
  })
  await t.test('the phone gets names and revisions without the drawings, and nobody else gets them', async () => {
    const [named, ...rest] = await boards.names(user)
    assert.deepEqual([named.title, named.revision, 'elements' in named, 'scene' in named, 'user_id' in named, rest.length], ['Secret name', 2, false, false, false, 0])
    assert.deepEqual(await boards.names(other), [])
  })
  await t.test('several writers at once all keep their shape', async () => {
    await Promise.all(Array.from({ length: 6 }, (_, i) => boards.change(user, board.id, now => agentPatch(now, [{ type: 'ellipse', id: `w${i}` }]).patch)))
    assert.equal((await boards.get(user, board.id)).elements.length, 7)
  })
  await t.test('a link shows on both sides, once, and an alarm is marked', async () => {
    await links.add(user, noteRef, taskRef, zone); await links.add(user, taskRef, noteRef, zone)
    assert.deepEqual(await joined(noteRef), ['Ring']); assert.deepEqual(await joined(taskRef), ['Plan'])
    assert.equal((await links.of(user, noteRef, zone))[0].item.rings, true)
  })
  await t.test('links refuse what is missing, foreign or the item itself', async () => {
    await assert.rejects(links.add(user, noteRef, noteRef, zone), /itself/)
    await assert.rejects(links.add(user, noteRef, { kind: 'task', id: randomUUID() }, zone), /does not exist/)
    await assert.rejects(links.add(other, noteRef, taskRef, zone), /does not exist/)
    await assert.rejects(links.add(user, boardRef, noteRef, zone, 'nope'), /no element/)
    assert.deepEqual(await links.of(other, noteRef, zone), [])
    await assert.rejects(boards.get(other, board.id), /not found/)
  })
  await t.test('older note_id links are shown and can be removed', async () => {
    const event = (await db.from('events').insert({ user_id: user, title: 'Old way', start_time: '2027-01-05T10:00:00Z', note_id: note.id }).select().single()).data
    const link = (await links.of(user, noteRef, zone)).find(l => l.item.id === event.id)!
    assert.ok(await links.remove(user, link.id))
    assert.deepEqual(await joined({ kind: 'event', id: event.id }), [])
  })
  await t.test('trash hides a board from links and restoring brings it back; deleting cleans up', async () => {
    await links.add(user, boardRef, noteRef, zone, 'a')
    await boards.setTrashed(user, board.id, true); assert.deepEqual(await joined(noteRef), ['Ring'])
    await boards.setTrashed(user, board.id, false); assert.deepEqual(await joined(noteRef), ['Ring', 'Secret name'])
    await boards.deleteForever(user, board.id)
    assert.deepEqual(await sql("select 1 as x from links where a_id = $1 or b_id = $1", [board.id]), [])
  })
})
