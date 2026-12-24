import type { NextFunction, Request, Response } from 'express'
import { z } from 'zod'
import { db } from '../db.js'
import { addPhoneStream, phoneConnected } from '../services/phone.service.js'

// The Android app. It rings on its own; see phone_reminder_changed in database/001_schema.sql.

export async function getPhone(req: Request, res: Response, next: NextFunction) {
  try {
    const { data, error } = await db.from('phones').select('name, seen_at').eq('user_id', req.userId!).maybeSingle()
    if (error) throw error
    res.json(data ? { name: data.name, seenAt: data.seen_at, instant: phoneConnected(req.userId!) } : null)
  } catch (error) { next(error) }
}

/** Stays open while the phone listens for changed reminders. */
export function phoneEvents(req: Request, res: Response) {
  res.status(200).set({ 'Content-Type': 'text/event-stream', 'Cache-Control': 'no-cache, no-transform', Connection: 'keep-alive', 'X-Accel-Buffering': 'no' })
  res.on('close', addPhoneStream(req.userId!, res))
}

/** Called after every sync, so Muse knows the phone is in use. */
export async function syncPhone(req: Request, res: Response, next: NextFunction) {
  try {
    const { name } = z.object({ name: z.string().trim().max(80).default('') }).parse(req.body)
    const { error } = await db.from('phones').upsert({ user_id: req.userId!, name, seen_at: new Date().toISOString() }, { onConflict: 'user_id' })
    if (error) throw error
    res.json({ ok: true })
  } catch (error) { next(error) }
}

/** Signing out on the phone. */
export async function removePhone(req: Request, res: Response, next: NextFunction) {
  try {
    const { error } = await db.from('phones').delete().eq('user_id', req.userId!)
    if (error) throw error
    res.status(204).end()
  } catch (error) { next(error) }
}
