import assert from 'node:assert/strict'
import test from 'node:test'
import { alarmsFrom, buildRepeat, describeRepeat, parseRepeat, snoozePatch, withDoneDays } from './reminders'

test('Bip rings for open tasks and events that have a reminder', () => {
  const task = { id: 't', note_id: null, text: 'Pay rent', completed: false, created_at: '', reminder_at: '2026-12-23T06:00:00Z' }
  const event = { id: 'e', title: 'Meeting', start_time: '2026-12-23T07:00:00Z', all_day: false, reminder_at: '2026-12-23T06:00:00Z' }
  const alarms = alarmsFrom([task, { ...task, id: 'done', completed: true }, { ...task, id: 'none', reminder_at: null }], [event, { ...event, id: 'quiet', reminder_at: null }])
  assert.deepEqual(alarms.map(alarm => [alarm.kind, alarm.id, alarm.text]), [['task', 't', 'Pay rent'], ['event', 'e', 'Meeting']])
  assert.equal(alarms[1].due?.toISOString(), '2026-12-23T07:00:00.000Z')
})

test('repeating: names, snooze and the day that was done', () => {
  assert.equal(buildRepeat('WEEKLY', ['MO', 'WE'], '2027-03-01'), 'FREQ=WEEKLY;BYDAY=MO,WE;UNTIL=20270301')
  assert.deepEqual(parseRepeat('FREQ=MONTHLY;BYMONTHDAY=31;UNTIL=20270301'), { freq: 'MONTHLY', days: [], day: '31', until: '2027-03-01' })
  assert.deepEqual(['FREQ=DAILY', 'FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR', 'FREQ=MONTHLY;BYMONTHDAY=31', null].map(describeRepeat), ['Every day', 'Weekdays', 'Monthly on day 31', null])
  const task = { id: 't', note_id: null, text: 'Pills', completed: false, created_at: '', due_date: '2026-12-25', reminder_at: '2026-12-25T06:00:00Z', repeat: 'FREQ=DAILY', last_done: '2026-12-24' }
  assert.deepEqual(withDoneDays([task]).map(row => [row.due_date, row.completed]), [['2026-12-25', false], ['2026-12-24', true]])
  const [alarm] = alarmsFrom([task], []), at = new Date('2026-12-25T06:10:00Z')
  assert.equal(alarm.day, '2026-12-25')
  assert.deepEqual([snoozePatch(alarm, at), snoozePatch({ ...alarm, repeats: false }, at)], [{ snoozed_until: at.toISOString() }, { reminder_at: at.toISOString() }])
})
