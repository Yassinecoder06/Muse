import assert from 'node:assert/strict'
import test from 'node:test'
import { keywordMatches } from './vector.service.js'

const note = (id: string, title: string, content: string) => ({ id, title, content })
const all = [
  note('gym', 'Gym', '<p>What I did today: squats and bench</p>'),
  note('trip', 'Trip', '<p>What to pack: été, sandals</p>'),
  note('work', 'Work', '<p>What Sarah said about squats</p>')
]

test('without an embedding model, the notes with the most telling words come first', () => {
  assert.deepEqual(keywordMatches(all, 'What did I write about the gym squats?', 10).slice(0, 2), ['gym', 'work'])
  assert.deepEqual(keywordMatches(all, 'été', 10), ['trip'])
  assert.deepEqual(keywordMatches(all, 'nothing matches', 10), [])
  assert.equal(keywordMatches(all, 'what', 1).length, 1)
})
