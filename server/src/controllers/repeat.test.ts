import assert from 'node:assert/strict'
import test from 'node:test'
import { repeatArg } from '../services/agent-tools.service.js'
import { eventChanges } from './calendar.controller.js'
import { showTasks, taskChanges } from './tasks.controller.js'

const zone = 'Africa/Tunis', now = new Date('2026-12-24T11:00:00Z') // Thursday, 12:00 in Tunis
const daily = { due_date: '2026-12-20', due_time: '07:00', completed: false, reminder_minutes_before: 0, reminder_at: '2026-12-20T06:00:00.000Z', repeat: 'FREQ=DAILY', snoozed_until: null, last_done: null }
const change = (body: object, row: any = daily, ahead = false) => taskChanges(body as any, row, zone, { now, ahead }) as any

test('"ring me every weekday at 7", said at noon, starts tomorrow', () => {
  const made = change({ reminder_at: '2026-12-25T06:00:00Z', repeat: 'FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR' }, null)
  assert.deepEqual([made.due_date, made.due_time, made.reminder_minutes_before, made.reminder_at], ['2026-12-25', '07:00', 0, '2026-12-25T06:00:00.000Z'])
  assert.equal(change({ due_date: '2026-12-24', due_time: '07:00', reminder_minutes_before: 0, repeat: 'FREQ=DAILY' }, null, true).due_date, '2026-12-25')
  assert.equal(change({ due_date: '2026-12-24', due_time: '07:00', repeat: 'FREQ=DAILY' }, null).due_date, '2026-12-24') // the phone decides for itself
  assert.equal(change({ due_date: null, repeat: 'FREQ=WEEKLY;BYDAY=SA' }, null).due_date, '2026-12-26')
})
test('done, done twice, undo', () => {
  const done = change({ completed: true, done_for: '2026-12-24' })
  assert.deepEqual([done.due_date, done.last_done, done.completed], ['2026-12-25', '2026-12-24', undefined])
  assert.deepEqual(change({ completed: true, done_for: '2026-12-24' }, { ...daily, ...done }), {})
  assert.equal(change({ completed: false, done_for: '2026-12-24' }, { ...daily, ...done }).due_date, '2026-12-24')
})
test('snooze moves this time only, also from an older app', () => {
  assert.deepEqual(change({ snoozed_until: '2026-12-24T11:10:00Z' }), { snoozed_until: '2026-12-24T11:10:00Z' })
  assert.deepEqual(change({ reminder_at: '2026-12-24T11:10:00Z' }), { snoozed_until: '2026-12-24T11:10:00Z' })
  assert.equal(change({ snoozed_until: '2026-12-24T11:10:00Z' }, { ...daily, repeat: null }).reminder_at, '2026-12-24T11:10:00.000Z')
})
test('other changes', () => {
  assert.equal('snoozed_until' in change({ text: 'New name', due_date: '2026-12-20', due_time: '07:00', reminder_minutes_before: 0 }), false)
  assert.equal(change({ due_time: '08:00' }).snoozed_until, null)
  assert.deepEqual(change({ text: 'New name' }), { text: 'New name' })
  assert.deepEqual(change({ due_time: '08:00' }).reminder_at, '2026-12-20T07:00:00.000Z')
  const stopped = change({ repeat: null })
  assert.deepEqual([stopped.repeat, stopped.due_date, stopped.reminder_at], [null, '2026-12-24', '2026-12-24T06:00:00.000Z'])
  assert.equal(change({ due_date: null }).repeat, null)
  assert.equal(change({ due_date: '2026-12-26' }, { ...daily, due_date: '2026-12-21', repeat: 'FREQ=WEEKLY;BYDAY=MO' }).repeat, 'FREQ=WEEKLY;BYDAY=SA')
  assert.throws(() => change({ repeat: 'FREQ=DAILY;UNTIL=20261201' }), /before the first/)
  assert.throws(() => change({ due_date: '2026-12-24', due_time: '07:00', reminder_at: '2026-12-24T09:00:00Z', repeat: 'FREQ=DAILY' }, null), /before it is due/)
})
test('a day lists the repeats that fall on it', () => {
  const rows = [daily, { ...daily, repeat: 'FREQ=WEEKLY;BYDAY=MO', due_date: '2026-12-21' }, { ...daily, repeat: null, due_date: '2026-12-26' }]
  assert.deepEqual(showTasks(rows, zone, '2026-12-28', now).map(row => row.repeat), ['FREQ=DAILY', 'FREQ=WEEKLY;BYDAY=MO'])
  assert.deepEqual(showTasks(rows, zone, '2026-12-26', now).map(row => row.repeat), ['FREQ=DAILY', null])
})

const meeting = { start_time: '2026-12-07T09:00:00.000Z', end_time: '2026-12-07T10:00:00.000Z', reminder_minutes_before: 30, reminder_at: null, repeat: 'FREQ=WEEKLY;BYDAY=MO', snoozed_until: null }
test('events: first time, moving, stopping', () => {
  const made = eventChanges({ start_time: '2026-12-24T09:00:00Z', end_time: '2026-12-24T10:00:00Z', repeat: 'FREQ=WEEKLY;BYDAY=MO', reminder_at: '2026-12-24T08:30:00Z' }, null, zone, now) as any
  assert.deepEqual([made.start_time, made.end_time, made.reminder_minutes_before], ['2026-12-28T09:00:00.000Z', '2026-12-28T10:00:00.000Z', 30])
  // To 3 pm, said of the next Monday: the earlier Mondays stay.
  const later = eventChanges({ start_time: '2026-12-28T14:00:00Z', end_time: '2026-12-28T15:00:00Z' }, meeting, zone, now) as any
  assert.deepEqual([later.start_time, later.end_time, later.repeat], ['2026-12-07T14:00:00.000Z', '2026-12-07T15:00:00.000Z', meeting.repeat])
  assert.equal((eventChanges({ start_time: '2026-12-29T09:00:00Z' }, meeting, zone, now) as any).repeat, 'FREQ=WEEKLY;BYDAY=TU')
  assert.equal((eventChanges({ repeat: null }, meeting, zone, now) as any).start_time, '2026-12-28T09:00:00.000Z')
  assert.deepEqual(eventChanges({ location: 'Room 4' }, meeting, zone, now), { location: 'Room 4' })
})
test('what an AI can ask for', () => {
  assert.equal(repeatArg({ repeat: 'weekdays' }, zone), 'FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR')
  assert.equal(repeatArg({ repeat: 'Mon, wednesday', repeat_until: '2027-03-01' }, zone), 'FREQ=WEEKLY;BYDAY=MO,WE;UNTIL=20270301')
  assert.equal(repeatArg({ repeat_until: '2027-03-01' }, zone, 'FREQ=DAILY;UNTIL=20270101'), 'FREQ=DAILY;UNTIL=20270301')
  assert.deepEqual([repeatArg({ repeat: 'none' }, zone), repeatArg({}, zone)], [null, undefined])
  for (const wish of ['every 2 weeks', 'first monday', 'hourly']) assert.throws(() => repeatArg({ repeat: wish }, zone), /cannot repeat/)
})
