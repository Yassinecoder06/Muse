import type { Request, Response, NextFunction } from 'express'
import { chronoReference, offsetMinutes, requestTimezone } from '../utils/timezone.js'
import { z } from 'zod'
import * as chrono from 'chrono-node'
import { existingRow, supabase } from '../supabase/client.js'
import { settings } from '../services/settings.repository.js'
import { complete } from '../services/ai.service.js'
import { normalizeTimePhrases } from './detection.controller.js'

const eventSchema = z.object({
  // Chosen by the phone, so sending the same creation twice makes one item.
  id: z.string().uuid().optional(),
  title: z.string().trim().min(1, 'Title is required'),
  description: z.string().optional().default(''),
  start_time: z.string().datetime({ offset: true }),
  end_time: z.string().datetime({ offset: true }).optional().nullable(),
  all_day: z.boolean().optional().default(false),
  location: z.string().optional().default(''),
  note_id: z.string().uuid().optional().nullable(),
  // Either "N minutes before the start" or an exact moment; null clears.
  reminder_minutes_before: z.number().int().min(0).max(43200).optional().nullable(),
  reminder_at: z.string().datetime({ offset: true }).optional().nullable(),
  // Ring the phone until dismissed, instead of one notification.
  reminder_ring: z.boolean().optional()
})

type EventReminder = { start_time: string; reminder_minutes_before: number | null }

/** Reminder columns for a create/update. A relative reminder follows the start time. */
export function resolveEventReminder(body: Partial<z.infer<typeof eventSchema>>, current: EventReminder | null): { reminder_at?: string | null; reminder_minutes_before?: number | null } {
  if (body.reminder_at !== undefined && body.reminder_minutes_before === undefined) {
    return { reminder_at: body.reminder_at ? new Date(body.reminder_at).toISOString() : null, reminder_minutes_before: null }
  }
  if (body.reminder_minutes_before === null) return { reminder_at: null, reminder_minutes_before: null }
  const minutes = body.reminder_minutes_before ?? current?.reminder_minutes_before
  const start = body.start_time ?? current?.start_time
  if (minutes == null || !start || (body.reminder_minutes_before === undefined && body.start_time === undefined)) return {}
  return { reminder_at: new Date(new Date(start).getTime() - minutes * 60_000).toISOString(), reminder_minutes_before: minutes }
}

export async function listEvents(req: Request, res: Response, next: NextFunction) {
  try {
    let query = supabase
      .from('events')
      .select('*')
      .eq('user_id', req.userId!)
      .order('start_time', { ascending: true })

    if (typeof req.query.from === 'string') {
      query = query.gte('start_time', req.query.from)
    }
    if (typeof req.query.to === 'string') {
      query = query.lte('start_time', req.query.to)
    }

    const { data, error } = await query
    if (error) throw error
    res.json(data || [])
  } catch (error) {
    next(error)
  }
}

export async function createEvent(req: Request, res: Response, next: NextFunction) {
  try {
    const body = eventSchema.parse(req.body)
    const { data, error } = await supabase
      .from('events')
      .insert({
        id: body.id,
        user_id: req.userId!,
        title: body.title,
        description: body.description,
        start_time: body.start_time,
        end_time: body.end_time || null,
        all_day: body.all_day,
        location: body.location,
        note_id: body.note_id || null,
        reminder_ring: body.reminder_ring,
        ...resolveEventReminder(body, null)
      })
      .select()
      .single()

    if (error?.code === '23505' && body.id) return res.json(await existingRow('events', body.id, req.userId!))
    if (error) throw error
    res.status(201).json(data)
  } catch (error) {
    next(error)
  }
}

export async function quickAddEvent(req: Request, res: Response, next: NextFunction) {
  try {
    const prompt = typeof req.body.prompt === 'string' ? req.body.prompt.trim() : ''
    if (!prompt) return res.status(400).json({ error: 'Please enter a prompt' })

    const zone = requestTimezone(req)
    const clientDate = req.body.clientDate ? new Date(req.body.clientDate) : null
    const refDate = clientDate && !isNaN(clientDate.getTime()) ? clientDate : new Date()
    const normalizedPrompt = normalizeTimePhrases(prompt)
    const parsedResults = chrono.parse(normalizedPrompt, chronoReference(zone, refDate))

    let title = prompt
    let startTime = new Date(refDate.getTime() + 60 * 60 * 1000) // Default 1 hour from now
    let endTime: Date | null = null
    let allDay = false
    let location = ''

    // Deterministic parsing via chrono
    if (parsedResults.length > 0) {
      const first = parsedResults[0]
      const startDate = first.start.date()
      startTime = startDate
      if (first.end) {
        endTime = first.end.date()
      } else {
        // Default 1 hour duration
        endTime = new Date(startDate.getTime() + 60 * 60 * 1000)
      }

      // Check if time was mentioned or only day
      if (!first.start.isCertain('hour')) {
        allDay = true
      }

      // Strip the date snippet to clean up the title
      const extractedText = normalizedPrompt.replace(first.text, '').replace(/\b(at|on|for|in)\b/gi, '').trim()
      if (extractedText.length > 0) {
        title = extractedText.charAt(0).toUpperCase() + extractedText.slice(1)
      }
    }

    // Attempt AI refinement with the user's chat model
    try {
      const geminiKey = await settings.getGeminiKey(req.userId!)
      const keyContext = { geminiKey, userId: req.userId! }
      const offset = offsetMinutes(zone, refDate)
      const sign = offset < 0 ? '-' : '+'
      const utcOffset = `${sign}${String(Math.floor(Math.abs(offset) / 60)).padStart(2, '0')}:${String(Math.abs(offset) % 60).padStart(2, '0')}`
      const aiPrompt = `The user's local time is ${refDate.toLocaleString('sv-SE', { timeZone: zone })} (${zone}, UTC${utcOffset}). Event prompt: "${prompt}".
Write start_time and end_time as ISO 8601 with the user's offset, e.g. 2026-10-19T15:00:00${utcOffset}.

extract the event details and reply strictly with valid JSON (no markdown):
{
  "title": "Clean Event Title",
  "start_time": "ISO 8601 string",
  "end_time": "ISO 8601 string or null",
  "all_day": false,
  "location": ""
}`
      const aiResponse = await complete(
        'You are an expert calendar assistant that returns strictly JSON.',
        aiPrompt,
        undefined,
        keyContext,
        'lightweight'
      )
      const match = aiResponse.match(/\{[\s\S]*\}/)
      if (match) {
        const parsedAi = JSON.parse(match[0])
        if (parsedAi.title) title = parsedAi.title
        if (parsedAi.start_time) startTime = new Date(parsedAi.start_time)
        if (parsedAi.end_time) endTime = new Date(parsedAi.end_time)
        if (typeof parsedAi.all_day === 'boolean') allDay = parsedAi.all_day
        if (parsedAi.location) location = parsedAi.location
      }
    } catch (err) {
      // Deterministic fallback already set
    }

    // Format title cleanly
    title = title.replace(/\s+/g, ' ').trim() || 'Scheduled Event'

    const { data, error } = await supabase
      .from('events')
      .insert({
        user_id: req.userId!,
        title,
        description: `Created via prompt: "${prompt}"`,
        start_time: startTime.toISOString(),
        end_time: endTime ? endTime.toISOString() : null,
        all_day: allDay,
        location,
        note_id: req.body.note_id || null
      })
      .select()
      .single()

    if (error) throw error
    res.status(201).json(data)
  } catch (error) {
    next(error)
  }
}

export async function updateEvent(req: Request, res: Response, next: NextFunction) {
  try {
    const id = z.string().uuid().parse(req.params.id)
    const body = eventSchema.omit({ id: true }).partial().parse(req.body)

    const { data: current, error: currentError } = await supabase
      .from('events')
      .select('start_time, reminder_minutes_before')
      .eq('id', id)
      .eq('user_id', req.userId!)
      .maybeSingle()
    if (currentError) throw currentError
    if (!current) return res.status(404).json({ error: 'Event not found' })

    const { data, error } = await supabase
      .from('events')
      .update({ ...body, ...resolveEventReminder(body, current) })
      .eq('id', id)
      .eq('user_id', req.userId!)
      .select()
      .single()

    if (error) throw error
    res.json(data)
  } catch (error) {
    next(error)
  }
}

export async function deleteEvent(req: Request, res: Response, next: NextFunction) {
  try {
    const id = z.string().uuid().parse(req.params.id)
    const { error } = await supabase
      .from('events')
      .delete()
      .eq('id', id)
      .eq('user_id', req.userId!)

    if (error) throw error
    res.status(204).end()
  } catch (error) {
    next(error)
  }
}
