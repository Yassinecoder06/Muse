import assert from 'node:assert/strict'
import test from 'node:test'
import { addPhoneStream, phoneConnected, reminderMessage, sendPush, type DueReminder } from './notification.service.js'

const now = new Date('2026-12-23T06:00:00Z')
const base = { id: '1', location: null, start_time: null, due_date: null, due_time: null, server: 'https://ntfy.sh', topic: 'muse-x', hide_text: false, ring: false }
const event = (start_time: string, extra: Partial<DueReminder> = {}): DueReminder => ({ ...base, kind: 'event', title: 'Meeting', start_time, ...extra })

test('events say how far away they are', () => {
  assert.deepEqual(reminderMessage(event('2026-12-23T07:00:00Z'), now), { title: 'Meeting', message: 'Starts in 1 hour' })
  assert.equal(reminderMessage(event('2026-12-23T07:30:00Z', { location: 'Room 4' }), now).message, 'Starts in 1 h 30 min · Room 4')
  assert.equal(reminderMessage(event('2026-12-23T06:10:00Z'), now).message, 'Starts in 10 min')
  assert.equal(reminderMessage(event('2026-12-23T06:00:10Z'), now).message, 'Starting now')
  // Sent a few seconds late: still the hour the owner asked for.
  assert.equal(reminderMessage(event('2026-12-23T06:59:20Z'), now).message, 'Starts in 1 hour')
  assert.equal(reminderMessage(event('2026-12-25T06:00:00Z'), now).message, 'Starts in 2 days')
  assert.equal(reminderMessage(event('2026-12-23T05:50:00Z'), now).message, 'Started 10 min ago')
})
test('tasks show their due time as the owner wrote it', () => {
  const task: DueReminder = { ...base, kind: 'task', title: 'Pay rent', due_date: '2026-12-23', due_time: '08:00:00' }
  assert.deepEqual(reminderMessage(task, now), { title: 'Pay rent', message: 'Due 2026-12-23 at 08:00' })
  assert.equal(reminderMessage({ ...task, due_date: null, due_time: null }, now).message, 'Task reminder')
})
test('hidden text never leaves Muse', () => {
  const hidden = JSON.stringify(reminderMessage(event('2026-12-23T07:00:00Z', { hide_text: true, location: 'Clinic' }), now))
  assert.ok(!/Meeting|Clinic/.test(hidden))
})
test('push posts JSON to the ntfy root and reports a refusal', async () => {
  const original = globalThis.fetch
  const calls: any[] = []
  try {
    globalThis.fetch = (async (url: any, init: any) => { calls.push({ url, body: JSON.parse(init.body) }); return new Response('{}', { status: calls.length === 1 ? 200 : 429 }) }) as typeof fetch
    await sendPush({ server: 'https://ntfy.sh', topic: 'muse-x' }, { title: 'Réunion ⏰', message: 'Starts in 1 hour' })
    assert.equal(calls[0].url, 'https://ntfy.sh')
    assert.equal(calls[0].body.topic, 'muse-x')
    assert.equal(calls[0].body.title, 'Réunion ⏰')
    assert.equal(calls[0].body.priority, 4)
    await assert.rejects(sendPush({ server: 'https://ntfy.sh', topic: 'muse-x' }, { title: 'a', message: 'b' }, true), /429/)
    assert.equal(calls[1].body.priority, 5, 'a ringing reminder uses the top priority')
  } finally { globalThis.fetch = original }
})
test('a phone counts as connected until its last connection closes', () => {
  const written: string[] = [], stream = () => ({ write: (chunk: string) => written.push(chunk) })
  const closeOld = addPhoneStream('u1', stream()), closeNew = addPhoneStream('u1', stream())
  closeOld()
  assert.deepEqual([phoneConnected('u1'), phoneConnected('u2')], [true, false])
  closeNew()
  assert.equal(phoneConnected('u1'), false)
  assert.equal(written.length, 2)
})
