import assert from 'node:assert/strict'
import test from 'node:test'
import { addPhoneStream, phoneConnected } from './phone.service.js'

test('a phone counts as connected until its last connection closes', () => {
  const written: string[] = [], stream = () => ({ write: (chunk: string) => written.push(chunk) })
  const closeOld = addPhoneStream('u1', stream()), closeNew = addPhoneStream('u1', stream())
  closeOld()
  assert.deepEqual([phoneConnected('u1'), phoneConnected('u2')], [true, false])
  closeNew()
  assert.equal(phoneConnected('u1'), false)
  assert.equal(written.length, 2)
})
