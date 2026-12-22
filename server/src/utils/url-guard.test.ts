import assert from 'node:assert/strict'
import test from 'node:test'
import { normalizeBaseUrl, reachableUrl } from './url-guard.js'

test('custom server addresses are accepted however they are pasted', () => {
  const custom = (raw: string) => normalizeBaseUrl(raw, 'openai_compatible')
  assert.equal(custom('http://localhost:8080'), 'http://localhost:8080/v1')
  assert.equal(custom('http://localhost:8080/v1/'), 'http://localhost:8080/v1')
  assert.equal(custom(' http://192.168.1.20:8888/v1/chat/completions '), 'http://192.168.1.20:8888/v1')
  assert.equal(custom('https://api.groq.com/openai/v1/models'), 'https://api.groq.com/openai/v1')
  assert.equal(normalizeBaseUrl('http://localhost:11434', 'ollama_local'), 'http://localhost:11434') // native API, no /v1
  assert.equal(normalizeBaseUrl('', 'openai_compatible'), null)
})

test('bad and internal addresses are refused with a clear message', () => {
  assert.throws(() => normalizeBaseUrl('localhost:8080'), /must start with http/)
  assert.throws(() => normalizeBaseUrl('not a url'), /not a valid address/)
  assert.throws(() => normalizeBaseUrl('http://qdrant:6333'), /belongs to Muse/)
})

test('localhost means the host machine when Muse runs in Docker', () => {
  assert.equal(reachableUrl('http://localhost:8080/v1', 'host.docker.internal'), 'http://host.docker.internal:8080/v1')
  assert.equal(reachableUrl('http://127.0.0.1:8080/v1', 'host.docker.internal'), 'http://host.docker.internal:8080/v1')
  assert.equal(reachableUrl('http://192.168.1.20:8080/v1', 'host.docker.internal'), 'http://192.168.1.20:8080/v1')
  assert.equal(reachableUrl('http://localhost:8080/v1', undefined), 'http://localhost:8080/v1')
})
