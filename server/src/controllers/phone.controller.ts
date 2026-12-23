import type { NextFunction, Request, Response } from 'express'
import { z } from 'zod'
import { supabase } from '../supabase/client.js'
import { addPhoneStream, phoneConnected } from '../services/notification.service.js'

// The Android app. It rings on its own; see supabase/migrations/026_phone_app.sql.

export async function getPhone(req: Request, res: Response, next: NextFunction) {
  try {
    const { data, error } = await supabase.from('phones').select('name, seen_at').eq('user_id', req.userId!).maybeSingle()
    if (error) throw error
    res.json(data ? { name: data.name, seenAt: data.seen_at, instant: phoneConnected(req.userId!) } : null)
  } catch (error) { next(error) }
}

/** Stays open while the phone listens for changed reminders. */
export function phoneEvents(req: Request, res: Response) {
  res.status(200).set({ 'Content-Type': 'text/event-stream', 'Cache-Control': 'no-cache, no-transform', Connection: 'keep-alive', 'X-Accel-Buffering': 'no' })
  res.on('close', addPhoneStream(req.userId!, res))
}

/** Called after every sync with all the reminders the phone has set. */
export async function syncPhone(req: Request, res: Response, next: NextFunction) {
  try {
    const body = z.object({
      name: z.string().trim().max(80).default(''),
      alarms: z.array(z.object({ id: z.string().uuid(), at: z.string().datetime({ offset: true }) })).max(500)
    }).parse(req.body)
    const { error } = await supabase.rpc('sync_phone', { p_user: req.userId!, p_name: body.name, p_endpoint: null, p_alarms: body.alarms })
    if (error) throw error
    res.json({ ok: true })
  } catch (error) { next(error) }
}

/** Signing out on the phone: ntfy takes the reminders back. */
export async function removePhone(req: Request, res: Response, next: NextFunction) {
  try {
    const { error } = await supabase.from('phones').delete().eq('user_id', req.userId!)
    if (error) throw error
    res.status(204).end()
  } catch (error) { next(error) }
}
