import { text } from 'node:stream/consumers'
import { db } from '../db.js'
import { providerRepository } from '../services/providers/repository.js'
import { vectors } from '../services/vector.service.js'

// Used once by scripts/move_from_supabase.sh. Reads the keys from Supabase's
// vault as [{ name: "<owner>:<id>", secret }] on stdin, stores them encrypted
// with DATA_ENCRYPTION_KEY, then rebuilds the search index from the notes.

const fail = (error: unknown) => { if (error) throw error }
const keys = JSON.parse(await text(process.stdin) || '[]') as { name: string; secret: string | null }[]
let saved = 0
for (const { name, secret } of keys) {
  const [owner, id] = name.split(':')
  if (!secret) { console.log(`A ${owner} key could not be read from the old vault; enter it again in Settings.`); continue }
  if (owner === 'provider') {
    const { data, error } = await db.from('ai_providers').select('user_id').eq('id', id).maybeSingle()
    fail(error)
    if (!data) continue // the provider was removed
    await providerRepository.update(data.user_id, id, { apiKey: secret })
  } else {
    // From before providers existed: one key per user and service.
    const kind = owner === 'gemini' ? 'gemini' : 'ollama_cloud'
    if ((await providerRepository.list(id)).some(provider => provider.kind === kind)) continue
    await providerRepository.create(id, { kind, name: kind === 'gemini' ? 'Google Gemini' : 'Ollama Cloud', base_url: null, apiKey: secret })
  }
  saved++
}
console.log(`AI keys moved: ${saved}`)

const { data: users, error } = await db.from('ai_preferences').select('user_id')
fail(error)
for (const { user_id } of users || []) {
  await vectors.reindexUser(user_id)
  const status = vectors.reindexStatus(user_id)
  if (status) console.log(`Search index: ${status.done - status.failed} of ${status.total} notes${status.error ? ` (${status.error}). Choose the embedding model again in Settings to retry.` : ''}`)
}
process.exit(0)
