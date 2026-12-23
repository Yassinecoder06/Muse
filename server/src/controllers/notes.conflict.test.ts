import assert from 'node:assert/strict'
import test from 'node:test'
import { isEditConflict } from './notes.controller.js'

test('an edit conflicts only when the note no longer says what the edit started from', () => {
  assert.equal(isEditConflict('a', 'a', 'b'), false)
  assert.equal(isEditConflict('changed elsewhere', 'a', 'b'), true)
  assert.equal(isEditConflict('b', 'a', 'b'), false, 'the same edit sent twice')
  assert.equal(isEditConflict('changed elsewhere', undefined, 'b'), false, 'clients that send no base')
  assert.equal(isEditConflict('changed elsewhere', 'a', undefined), false, 'only the title or tags change')
})
