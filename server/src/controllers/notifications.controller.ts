import type { NextFunction, Request, Response } from 'express'
import { z } from 'zod'
import { getNotificationSettings, saveNotificationSettings, sendPush, type NotificationSettings } from '../services/notification.service.js'
import { normalizeBaseUrl } from '../utils/url-guard.js'

const DEFAULT_SERVER = 'https://ntfy.sh'
const view = (s: NotificationSettings | null) => ({ enabled: s?.enabled ?? false, server: s?.server ?? DEFAULT_SERVER, topic: s?.topic ?? null, hideText: s?.hide_text ?? false })

export async function getNotifications(req: Request, res: Response, next: NextFunction) {
  try { res.json(view(await getNotificationSettings(req.userId!))) } catch (error) { next(error) }
}

export async function saveNotifications(req: Request, res: Response, next: NextFunction) {
  try {
    const body = z.object({ enabled: z.boolean(), server: z.string().trim().max(300), hideText: z.boolean() }).parse(req.body)
    const server = normalizeBaseUrl(body.server) ?? DEFAULT_SERVER
    // ntfy only accepts JSON messages at its root.
    if (new URL(server).pathname !== '/') return res.status(400).json({ error: 'Give only the ntfy server address, without a topic (for example https://ntfy.sh).' })
    res.json(view(await saveNotificationSettings(req.userId!, { enabled: body.enabled, server, hide_text: body.hideText })))
  } catch (error) { next(error) }
}

export async function testNotification(req: Request, res: Response, next: NextFunction) {
  try {
    const settings = await getNotificationSettings(req.userId!)
    if (!settings?.enabled) return res.status(400).json({ error: 'Turn on phone notifications first.' })
    try {
      const ring = req.body?.ring === true
      await sendPush(settings, { title: 'Muse', message: ring ? 'Ringing works if this keeps going until you dismiss it.' : 'Phone notifications work. Beep boop!' }, ring)
    } catch (error) {
      return res.status(502).json({ error: `The notification could not be sent: ${(error as Error).message}` })
    }
    res.json({ ok: true })
  } catch (error) { next(error) }
}
