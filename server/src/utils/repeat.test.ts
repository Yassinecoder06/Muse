import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import test from 'node:test'
import { anchorRule, currentDay, expandEvents, finishTask, nextDay, reopenTask, showEvent, showTask } from './repeat.js'

const cases = JSON.parse(readFileSync(new URL('./repeat.cases.json', import.meta.url), 'utf8'))
const zone = 'Africa/Tunis', now = new Date('2026-12-24T11:00:00Z') // Thursday, 12:00 in Tunis
const task = (fields = {}) => ({ due_date: '2026-12-24', due_time: '07:00', completed: false, reminder_minutes_before: 0, reminder_at: null, repeat: 'FREQ=DAILY', snoozed_until: null, last_done: null, ...fields })
const event = (fields = {}) => ({ start_time: '2026-12-21T09:00:00.000Z', end_time: '2026-12-21T10:00:00.000Z', reminder_minutes_before: 30, reminder_at: null, repeat: 'FREQ=WEEKLY;BYDAY=MO', snoozed_until: null, ...fields })

test('the examples shared with the phone', () => {
  for (const [rule, day, expected] of cases.next) assert.equal(nextDay(rule, day), expected, `${rule} from ${day}`)
  for (const [rule, first, today, expected] of cases.current) assert.equal(currentDay(rule, first, today), expected, `${rule} on ${today}`)
  for (const [rule, day, moved, expected] of cases.anchor) assert.equal(anchorRule(rule, day, moved), expected)
  for (const rule of cases.refused) assert.throws(() => anchorRule(rule, '2026-12-24'), /cannot repeat/, rule)
})

test('done moves to the next day, once', () => {
  const row = task(), done = finishTask(row, '2026-12-24', zone, now)
  assert.deepEqual(done, { due_date: '2026-12-25', last_done: '2026-12-24', snoozed_until: null, reminder_at: '2026-12-25T06:00:00.000Z' })
  assert.deepEqual(finishTask({ ...row, ...done }, '2026-12-24', zone, now), {})
  assert.deepEqual(reopenTask({ ...row, ...done }, '2026-12-24', zone), { completed: false, due_date: '2026-12-24', last_done: null, reminder_at: '2026-12-24T06:00:00.000Z' })
  assert.deepEqual(reopenTask({ ...row, ...done }, '2026-12-20', zone), {})
})
test('finishing a missed one keeps today', () => {
  assert.equal(finishTask(task({ due_date: '2026-12-20' }), '2026-12-23', zone, now).due_date, '2026-12-24')
  assert.equal(finishTask(task({ due_date: '2026-12-20' }), undefined, zone, now).due_date, '2026-12-25')
})
test('the last one ends the series, and can be opened again', () => {
  const row = task({ repeat: 'FREQ=DAILY;UNTIL=20261224' }), done = finishTask(row, undefined, zone, now)
  assert.deepEqual([done.completed, done.due_date], [true, '2026-12-24'])
  assert.equal(reopenTask({ ...row, ...done }, undefined, zone).completed, false)
})
test('a missed task shows once, with the next reminder', () => {
  const shown = showTask(task({ due_date: '2026-12-20' }), zone, now)
  assert.deepEqual([shown.due_date, shown.reminder_at], ['2026-12-24', '2026-12-25T06:00:00.000Z'])
  assert.equal(showTask(task(), zone, new Date('2026-12-24T06:10:00Z')).reminder_at, '2026-12-24T06:00:00.000Z') // still ringing
  assert.equal(showTask(task({ snoozed_until: '2026-12-24T11:10:00.000Z' }), zone, now).reminder_at, '2026-12-24T11:10:00.000Z')
})
test('events repeat inside a range, at the same time on the clock', () => {
  const paris = expandEvents([event({ start_time: '2027-03-22T09:00:00.000Z', end_time: '2027-03-22T10:00:00.000Z' })], { from: new Date('2027-03-22T00:00:00Z'), to: new Date('2027-04-06T00:00:00Z') }, 'Europe/Paris', now)
  assert.deepEqual(paris.map(e => e.start_time), ['2027-03-22T09:00:00.000Z', '2027-03-29T08:00:00.000Z', '2027-04-05T08:00:00.000Z'])
  assert.equal(paris[1].end_time, '2027-03-29T09:00:00.000Z')
  assert.equal(paris[1].reminder_at, '2027-03-29T07:30:00.000Z')
  const plain = event({ repeat: null })
  assert.deepEqual(expandEvents([plain], {}, zone, now), [plain])
  assert.deepEqual(expandEvents([event()], {}, zone, now).map(e => e.start_time), ['2026-12-28T09:00:00.000Z'])
  assert.deepEqual(expandEvents([event({ repeat: 'FREQ=DAILY;UNTIL=20261222' })], {}, zone, now), [])
})
test('an event keeps its first start and shows its next reminder', () => {
  const shown = showEvent(event(), zone, now)
  assert.deepEqual([shown.start_time, shown.reminder_at], ['2026-12-21T09:00:00.000Z', '2026-12-28T08:30:00.000Z'])
})
