import { supabase } from '../supabase/client.js'

const TICK_MS = 15_000

// The Android app keeps a request open (GET /api/phone/events). Muse writes
// "sync" to it when a reminder changed, and the app fetches the rest itself.
// shortcut: kept in memory, so it needs a shared channel if Muse ever runs as several processes.
type PhoneStream = { write: (chunk: string) => unknown }
const streams = new Map<string, Set<PhoneStream>>()

export const phoneConnected = (userId: string) => streams.has(userId)

/** Returns what to call when the connection closes. */
export function addPhoneStream(userId: string, stream: PhoneStream) {
  const all = streams.get(userId) ?? new Set()
  streams.set(userId, all.add(stream))
  stream.write(': connected\n\n')
  // Often enough for proxies, which drop a connection that says nothing (Cloudflare after 100 seconds).
  const beat = setInterval(() => stream.write(': still here\n\n'), 45_000)
  return () => {
    clearInterval(beat)
    all.delete(stream)
    if (!all.size && streams.get(userId) === all) streams.delete(userId)
  }
}

// A phone that is not connected syncs when it comes back.
export async function pingPhones() {
  if (!streams.size) return
  const { data, error } = await supabase.from('phones').update({ ping_at: null }).not('ping_at', 'is', null).in('user_id', [...streams.keys()]).select('user_id')
  if (error) throw error
  for (const { user_id } of data || []) for (const stream of streams.get(user_id) ?? []) stream.write('data: sync\n\n')
}

// Catches reminders changed on the web; AI tools ping right away.
export function startPhonePings() {
  const tick = async () => {
    try { await pingPhones() } catch (error) { console.error('[phone] Ping check failed', error) }
    setTimeout(tick, TICK_MS)
  }
  void tick()
}
