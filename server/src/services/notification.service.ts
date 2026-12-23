import { randomBytes } from 'node:crypto'
import { supabase } from '../supabase/client.js'
import { reachableUrl } from '../utils/url-guard.js'

// Reminders on the owner's phone, through ntfy (https://ntfy.sh or a server of
// their own). Muse sends them itself, so it does not matter whether the
// reminder came from the web app, Bip or an MCP client such as ChatGPT.

export type NotificationSettings = { enabled: boolean; server: string; topic: string; hide_text: boolean }
export type DueReminder = {
  kind: 'task' | 'event'; id: string; title: string; location: string | null; start_time: string | null
  due_date: string | null; due_time: string | null; server: string; topic: string; hide_text: boolean; ring: boolean
}

const TICK_MS = 15_000

export async function getNotificationSettings(userId: string): Promise<NotificationSettings | null> {
  const { data, error } = await supabase.from('notification_settings').select('enabled,server,topic,hide_text').eq('user_id', userId).maybeSingle()
  if (error) throw error
  return data
}

export async function saveNotificationSettings(userId: string, input: Omit<NotificationSettings, 'topic'>): Promise<NotificationSettings> {
  const topic = (await getNotificationSettings(userId))?.topic ?? `muse-${randomBytes(16).toString('hex')}`
  const { data, error } = await supabase.from('notification_settings')
    .upsert({ user_id: userId, ...input, topic, updated_at: new Date().toISOString() }).select('enabled,server,topic,hide_text').single()
  if (error) throw error
  return data
}

export async function sendPush(to: Pick<NotificationSettings, 'server' | 'topic'>, push: { title: string; message: string }, ring = false) {
  const response = await fetch(reachableUrl(to.server), {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    // 5 is the only priority the ntfy app can keep ringing for until dismissed.
    body: JSON.stringify({ topic: to.topic, ...push, priority: ring ? 5 : 4, tags: ['alarm_clock'] }),
    redirect: 'error',
    signal: AbortSignal.timeout(10_000)
  })
  if (!response.ok) throw new Error(`${new URL(to.server).host} answered ${response.status}.`)
}

function duration(minutes: number) {
  if (minutes < 60) return `${minutes} min`
  if (minutes < 1440) return minutes % 60 ? `${Math.floor(minutes / 60)} h ${minutes % 60} min` : `${minutes / 60} hour${minutes === 60 ? '' : 's'}`
  const days = Math.round(minutes / 1440)
  return `${days} day${days === 1 ? '' : 's'}`
}

export function reminderMessage(item: DueReminder, now = new Date()): { title: string; message: string } {
  if (item.hide_text) return { title: 'Muse reminder', message: 'Open Muse to see it.' }
  if (item.kind === 'task') {
    const time = item.due_time ? ` at ${item.due_time.slice(0, 5)}` : ''
    return { title: item.title, message: item.due_date ? `Due ${item.due_date}${time}` : 'Task reminder' }
  }
  // Relative wording needs no timezone. Rounded up, because sending always takes a few seconds.
  const minutes = Math.ceil((new Date(item.start_time!).getTime() - now.getTime() - TICK_MS) / 60_000)
  const when = minutes > 0 ? `Starts in ${duration(minutes)}` : minutes === 0 ? 'Starting now' : `Started ${duration(-minutes)} ago`
  return { title: item.title, message: item.location ? `${when} · ${item.location}` : when }
}

async function sendDueReminders() {
  const { data, error } = await supabase.rpc('claim_due_reminders')
  if (error) throw error
  await Promise.all(((data || []) as DueReminder[]).map(async item => {
    try {
      await sendPush(item, reminderMessage(item), item.ring)
    } catch (sendError) {
      // Unclaim it, so the next tick tries again.
      console.warn(`[reminders] Notification failed, will retry: ${(sendError as Error).message}`)
      const { error: releaseError } = await supabase.from(item.kind === 'task' ? 'tasks' : 'events').update({ reminder_notified_for: null }).eq('id', item.id)
      if (releaseError) console.error('[reminders] Could not queue the retry', releaseError)
    }
  }))
}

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

export function startReminderWorker() {
  const tick = async () => {
    try { await sendDueReminders() } catch (error) { console.error('[reminders] Check failed', error) }
    try { await pingPhones() } catch (error) { console.error('[phone] Ping check failed', error) }
    setTimeout(tick, TICK_MS)
  }
  void tick()
}
