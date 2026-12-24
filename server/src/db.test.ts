import test from 'node:test'
import assert from 'node:assert/strict'
import { randomUUID } from 'node:crypto'
import { db, isDatabaseError, sql } from './db.js'

// Needs a migrated, empty Muse database: PGHOST=… PGUSER=muse PGPASSWORD=… npm test
const user = randomUUID()
test('queries against a real database', { skip: !process.env.PGHOST && 'no PGHOST' }, async t => {
  t.after(async () => { for (const table of ['tasks', 'tags', 'ai_preferences', 'ai_providers']) await db.from(table).delete().eq('user_id', user) })
  const texts = (result: { data: any[] | null; error: any }) => { assert.equal(result.error, null); return result.data!.map(row => row.text) }

  await t.test('insert keeps defaults, dates stay text, JSON and lists survive', async () => {
    const { data, error } = await db.from('tasks').insert({ id: undefined, user_id: user, text: `it's "a" $1 ? test`, due_date: '2026-12-24', due_time: '07:30' }).select().single()
    assert.equal(error, null)
    assert.equal(data.text, `it's "a" $1 ? test`)
    assert.equal(data.due_date, '2026-12-24')
    assert.equal(data.due_time, '07:30:00')
    assert.match(data.created_at, /^\d{4}-\d\d-\d\dT[\d:.]+\+00:00$/)
    assert.equal(data.completed, false)
    const models = [{ id: 'x', capabilities: ['chat'] }]
    const provider = await db.from('ai_providers').insert({ user_id: user, kind: 'gemini', name: 'G', models }).select('id,models').single()
    assert.deepEqual(provider.data.models, models)
  })
  await t.test('filters, order, limits and counts', async () => {
    await db.from('tasks').insert([{ user_id: user, text: 'b', repeat: 'FREQ=DAILY' }, { user_id: user, text: 'c', due_date: '2026-12-25' }])
    assert.deepEqual(texts(await db.from('tasks').select('text').eq('user_id', user).where('(due_date = ? or repeat is not null)', '2026-12-25').order('text')), ['b', 'c'])
    assert.deepEqual(texts(await db.from('tasks').select('text').eq('user_id', user).in('text', ['b', 'c']).order('text', { ascending: false }).limit(1)), ['c'])
    assert.deepEqual(texts(await db.from('tasks').select('text').eq('user_id', user).order('due_date', { nullsFirst: false }).range(1, 2)), ['c', 'b'])
    assert.deepEqual(texts(await db.from('tasks').select('text').eq('user_id', user).in('text', [])), [])
    assert.deepEqual(texts(await db.from('tasks').select('text').eq('user_id', user).is('due_date', null)), ['b'])
    assert.equal((await db.from('tasks').select('id', { count: 'exact', head: true }).eq('user_id', user).not('due_date', 'is', null)).count, 2)
  })
  await t.test('an unknown value never matches everything', async () => {
    await db.from('tasks').delete().eq('user_id', undefined)
    assert.deepEqual(texts(await db.from('tasks').insert([]).select()), [])
    assert.equal((await db.from('tasks').select('id', { count: 'exact', head: true }).eq('user_id', user)).count, 3)
  })
  await t.test('update returns the rows; nothing to change is not an error', async () => {
    const { data } = await db.from('tasks').update({ completed: true, due_date: null, text: undefined }).eq('user_id', user).eq('text', 'c').select('text,completed,due_date,completed_at').single()
    assert.deepEqual({ ...data, completed_at: !!data.completed_at }, { text: 'c', completed: true, due_date: null, completed_at: true })
    assert.equal((await db.from('tasks').update({ text: undefined }).eq('user_id', user)).error, null)
  })
  await t.test('upsert updates the row it meets', async () => {
    const first = await db.from('tags').upsert([{ user_id: user, name: 'x' }], { onConflict: 'user_id,name' }).select('id').single()
    const again = await db.from('tags').upsert([{ user_id: user, name: 'x' }, { user_id: user, name: 'y' }], { onConflict: 'user_id,name' }).select('id,name')
    assert.equal(again.data!.find(tag => tag.name === 'x').id, first.data.id)
    for (const embedding of ['a', null]) await db.from('ai_preferences').upsert({ user_id: user, embedding }, { onConflict: 'user_id' })
    assert.equal((await db.from('ai_preferences').select('embedding').eq('user_id', user).single()).data.embedding, null)
  })
  await t.test('errors are returned, not thrown', async () => {
    const missing = db.from('tasks').select().eq('id', randomUUID())
    assert.equal((await missing.maybeSingle()).data, null)
    assert.equal((await db.from('tasks').select().eq('id', randomUUID()).single()).error.statusCode, 404)
    assert.ok((await db.from('tasks').select().eq('user_id', user).maybeSingle()).error)
    const twice = await db.from('tags').insert({ user_id: user, name: 'x' })
    assert.equal(twice.error.code, '23505')
    assert.ok(isDatabaseError(twice.error))
    assert.ok(isDatabaseError((await db.from('tasks').insert({ user_id: user, text: 'x', 'id") values (1); --': 1 })).error))
  })
  await t.test('AI jobs are handed out once', async () => {
    await db.from('ai_jobs').insert({ user_id: user, type: 'title', payload: { a: 1 } })
    const [job] = await sql('select * from claim_next_ai_job()')
    assert.deepEqual(job.payload, { a: 1 })
    assert.deepEqual(await sql('select * from claim_next_ai_job()'), [])
    await db.from('ai_jobs').delete().eq('user_id', user)
  })
})
