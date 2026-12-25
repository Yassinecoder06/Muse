import test from 'node:test'
import assert from 'node:assert/strict'
import type { Note } from '../types'
import { newReflection, reflectionAnswers, reflectionOfWeek, weekKey } from './reflection'

const thursday = new Date(2026, 11, 24, 15)
const note = (over: Partial<Note>) => ({ id: 'n', title: 'Weekly reflection, 21 December', content: '', tags: [], archived: false, created_at: new Date(2026, 11, 22).toISOString(), ...over }) as Note

test('a week runs from Monday to Sunday', () => {
  assert.equal(weekKey(thursday), '2026-12-21')
  assert.equal(weekKey(new Date(2026, 11, 27, 23, 59)), '2026-12-21')
  assert.equal(weekKey(new Date(2026, 11, 28)), '2026-12-28')
})

test('finds this week’s reflection, not last week’s', () => {
  const old = note({ id: 'old', created_at: new Date(2026, 11, 20, 23).toISOString() })
  assert.equal(reflectionOfWeek([old], thursday), undefined)
  assert.equal(reflectionOfWeek([old, note({ id: 'now' })], thursday)?.id, 'now')
})

test('ignores trashed, archived and unrelated notes', () => {
  assert.equal(reflectionOfWeek([note({ deleted_at: 'x' }), note({ archived: true }), note({ title: 'Yoga', tags: ['rituals', 'personal'] })], thursday), undefined)
})

test('a new reflection is recognised, and shows only what was answered', () => {
  const fresh = newReflection(thursday)
  assert.ok(reflectionOfWeek([note(fresh)], thursday))
  assert.equal(reflectionAnswers(fresh.content), '')
  assert.equal(reflectionAnswers('<h3>What gave me energy?</h3><p>Long&nbsp;walks</p>'), 'Long walks')
})
