import assert from 'node:assert/strict'
import test from 'node:test'
import { resolveEventReminder } from './calendar.controller.js'

const current = { start_time: '2026-12-23T07:00:00.000Z', reminder_at: '2026-12-23T06:00:00.000Z', reminder_minutes_before: 60 }

test('an hour before the meeting', () => {
  assert.deepEqual(resolveEventReminder({ start_time: '2026-12-23T08:00:00+01:00', reminder_minutes_before: 60 }, null),
    { reminder_at: '2026-12-23T06:00:00.000Z', reminder_minutes_before: 60 })
})
test('moving the event moves its relative reminder', () => {
  assert.deepEqual(resolveEventReminder({ start_time: '2026-12-23T09:00:00.000Z' }, current),
    { reminder_at: '2026-12-23T08:00:00.000Z', reminder_minutes_before: 60 })
})
test('an exact reminder stays put when the event moves', () => {
  assert.deepEqual(resolveEventReminder({ start_time: '2026-12-23T09:00:00.000Z' }, { ...current, reminder_minutes_before: null }), {})
  assert.deepEqual(resolveEventReminder({ reminder_at: '2026-12-23T07:45:00+01:00' }, current), { reminder_at: '2026-12-23T06:45:00.000Z', reminder_minutes_before: null })
})
test('removing, and leaving alone', () => {
  assert.deepEqual(resolveEventReminder({ reminder_minutes_before: null }, current), { reminder_at: null, reminder_minutes_before: null })
  assert.deepEqual(resolveEventReminder({ title: 'Renamed' }, current), {})
})
