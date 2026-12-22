import assert from 'node:assert/strict'
import test from 'node:test'
import { alarmsFrom } from './reminders'

test('Bip rings for open tasks and events that have a reminder', () => {
  const task = { id: 't', note_id: null, text: 'Pay rent', completed: false, created_at: '', reminder_at: '2026-12-23T06:00:00Z' }
  const event = { id: 'e', title: 'Meeting', start_time: '2026-12-23T07:00:00Z', all_day: false, reminder_at: '2026-12-23T06:00:00Z' }
  const alarms = alarmsFrom([task, { ...task, id: 'done', completed: true }, { ...task, id: 'none', reminder_at: null }], [event, { ...event, id: 'quiet', reminder_at: null }])
  assert.deepEqual(alarms.map(alarm => [alarm.kind, alarm.id, alarm.text]), [['task', 't', 'Pay rent'], ['event', 'e', 'Meeting']])
  assert.equal(alarms[1].due?.toISOString(), '2026-12-23T07:00:00.000Z')
})
