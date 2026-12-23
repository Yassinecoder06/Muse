import type { Request, Response, NextFunction } from 'express'
import { z } from 'zod'
import { existingRow, supabase } from '../supabase/client.js'
import { RepeatError, addDays, anchorRule, finishTask, nextDay, reopenTask, showTask, taskDay, type RepeatingTask } from '../utils/repeat.js'
import { localDateString, parseClock, reminderInstant, requestTimezone } from '../utils/timezone.js'

const taskSchema = z.object({
  // Chosen by the phone, so sending the same creation twice makes one item.
  id: z.string().uuid().optional(),
  text: z.string().trim().min(1, 'Task text is required').max(2000),
  completed: z.boolean().optional().default(false),
  due_date: z.string().regex(/^\d{4}-\d{2}-\d{2}$/).optional().nullable(),
  due_time: z.string().max(20).optional().nullable(),
  priority: z.enum(['low', 'medium', 'high']).optional().default('medium'),
  note_id: z.string().uuid().optional().nullable(),
  // Either "N minutes before the due time" or an exact moment; null clears.
  reminder_minutes_before: z.number().int().min(0).max(43200).optional().nullable(),
  reminder_at: z.string().datetime({ offset: true }).optional().nullable(),
  // Ring the phone until dismissed, instead of one notification.
  reminder_ring: z.boolean().optional(),
  // How it repeats, see utils/repeat.ts; null = once.
  repeat: z.string().max(100).optional().nullable(),
  // Rings this one time again, later.
  snoozed_until: z.string().datetime({ offset: true }).optional().nullable(),
  // With `completed` on a repeating task: which day was done (default: the one shown now).
  done_for: z.string().regex(/^\d{4}-\d{2}-\d{2}$/).optional()
})
type TaskBody = Partial<z.infer<typeof taskSchema>>

type TaskRow = { due_date: string | null; due_time: string | null; reminder_minutes_before: number | null; reminder_at: string | null }
type ReminderFields = { reminder_at?: string | null; reminder_minutes_before?: number | null }

class ReminderError extends Error { statusCode = 400 }

/**
 * Works out reminder columns for a create/update. A relative reminder follows
 * the due date/time, so it is recomputed whenever those change.
 */
export function resolveReminder(body: Partial<z.infer<typeof taskSchema>>, current: TaskRow | null, zone: string): ReminderFields {
  const dueDate = body.due_date !== undefined ? body.due_date : current?.due_date ?? null
  const dueTime = body.due_time !== undefined ? body.due_time : current?.due_time ?? null

  if (body.reminder_at !== undefined && body.reminder_minutes_before === undefined) {
    return { reminder_at: body.reminder_at ? new Date(body.reminder_at).toISOString() : null, reminder_minutes_before: null }
  }

  const minutes = body.reminder_minutes_before !== undefined ? body.reminder_minutes_before : current?.reminder_minutes_before ?? null
  const dueChanged = body.due_date !== undefined || body.due_time !== undefined
  if (body.reminder_minutes_before === undefined && !dueChanged) return {}
  if (minutes === null) return body.reminder_minutes_before === null ? { reminder_at: null, reminder_minutes_before: null } : {}
  if (!dueDate) {
    if (body.reminder_minutes_before !== undefined) throw new ReminderError('Give the task a due date first, or pick an exact reminder time.')
    return { reminder_at: null } // due date removed: the relative reminder has nothing to follow
  }
  return { reminder_at: reminderInstant(dueDate, dueTime, minutes, zone).toISOString(), reminder_minutes_before: minutes }
}

/** Everything a new task (`current` null) or a change means for its row. `ahead`: start with a time that is still to come. */
export function taskChanges(body: TaskBody, current: RepeatingTask | null, zone: string, { ahead = false, now = new Date() } = {}) {
  const { done_for, snoozed_until, ...fields } = body
  const repeat = body.repeat !== undefined ? body.repeat : body.due_date === null ? null : current?.repeat ?? null
  if (!repeat) {
    // An item that no longer repeats stays on the day it showed.
    const stop = current?.repeat ? { repeat: null, snoozed_until: null, last_done: null, due_date: current.completed ? current.due_date : taskDay(current, zone, now) } : {}
    const plain = { ...stop, ...fields, ...(snoozed_until ? { reminder_at: snoozed_until } : {}) }
    return { ...plain, ...resolveReminder(plain, current, zone) }
  }
  // Snooze moves only this time. Older apps send it as a new reminder time.
  if (current?.repeat && body.reminder_at && Object.keys(body).length === 1) return { snoozed_until: body.reminder_at }

  const columns: Partial<RepeatingTask> = snoozed_until === undefined ? {} : { snoozed_until }
  if ([body.repeat, body.due_date, body.due_time, body.reminder_minutes_before, body.reminder_at].some(value => value !== undefined)) {
    let minutes = body.reminder_minutes_before !== undefined ? body.reminder_minutes_before : body.reminder_at === null ? null : current?.reminder_minutes_before ?? null
    let time = body.due_time !== undefined ? body.due_time : current?.due_time ?? null
    // "Ring me at 7 every day": an exact time becomes one that follows the day.
    const at = body.reminder_minutes_before !== undefined || body.reminder_at === null ? null : body.reminder_at ?? (!current?.repeat && minutes === null ? current?.reminder_at : null)
    const exact = at ? new Date(at) : null
    const due = body.due_date ?? current?.due_date ?? localDateString(zone, exact ?? now)
    if (exact) {
      if (!parseClock(time) && localDateString(zone, exact) === due) {
        time = exact.toLocaleTimeString('en-GB', { timeZone: zone, hour: '2-digit', minute: '2-digit' })
        minutes = 0
      } else minutes = Math.round((reminderInstant(due, time, 0, zone).getTime() - exact.getTime()) / 60_000)
      if (minutes < 0 || minutes > 43_200) throw new ReminderError('The reminder of a repeating task must be before it is due.')
    }
    const rule = anchorRule(repeat, due, body.repeat === undefined && nextDay(repeat, due) !== due)
    let day = nextDay(rule, due)
    if (ahead) for (const today = localDateString(zone, now); day && (day < today || (parseClock(time) && reminderInstant(day, time, 0, zone) <= now));) day = nextDay(rule, day < today ? today : addDays(day, 1))
    if (!day) throw new RepeatError('It would stop repeating before the first time.')
    // The phone sends its whole form, so a new name alone must not end a snooze.
    const same = current?.repeat === rule && current.due_date === day && current.reminder_minutes_before === minutes && String(parseClock(current.due_time)) === String(parseClock(time))
    Object.assign(columns, {
      repeat: rule, due_date: day, due_time: time, ...(same ? {} : { snoozed_until: null }), reminder_minutes_before: minutes,
      reminder_at: minutes === null ? null : reminderInstant(day, time, minutes, zone).toISOString(),
      ...(current?.last_done && current.last_done >= day ? { last_done: null } : {})
    })
  }
  if (!current || body.completed === undefined) return { ...fields, ...columns }
  const { completed, ...rest } = fields, row = { ...current, ...columns }
  return { ...rest, ...columns, ...(completed ? finishTask(row, done_for, zone, now) : reopenTask(row, done_for, zone)) }
}

const scheduleOf = ({ due_date, due_time, reminder_minutes_before, reminder_at, repeat }: TaskBody): TaskBody =>
  Object.fromEntries(Object.entries({ due_date: due_date || null, due_time: due_time || null, reminder_minutes_before, reminder_at, repeat: repeat || null }).filter(([, value]) => value !== undefined))

/** Tasks as people see them now; with `day`, those due then, including repeats to come. */
export function showTasks<T extends RepeatingTask>(rows: T[], zone: string, day?: string | null, now = new Date()): T[] {
  const shown = rows.map(row => showTask(row, zone, now))
  return day ? shown.filter(row => row.due_date === day || (row.repeat && !row.completed && row.due_date! < day && nextDay(row.repeat, day) === day)).map(row => ({ ...row, due_date: day })) : shown
}

export async function listTasks(req: Request, res: Response, next: NextFunction) {
  try {
    let query = supabase
      .from('tasks')
      .select('*')
      .eq('user_id', req.userId!)
      .order('completed', { ascending: true })
      .order('due_date', { ascending: true, nullsFirst: false })
      .order('created_at', { ascending: false })

    const day = req.query.due_date === undefined ? null : z.string().regex(/^\d{4}-\d{2}-\d{2}$/).parse(req.query.due_date)
    if (day) query = query.or(`due_date.eq.${day},repeat.not.is.null`)

    const { data, error } = await query
    if (error) throw error
    res.json(showTasks(data || [], requestTimezone(req), day))
  } catch (error) {
    next(error)
  }
}

export async function createTask(req: Request, res: Response, next: NextFunction) {
  try {
    const body = taskSchema.parse(req.body)
    const { data, error } = await supabase
      .from('tasks')
      .insert({
        id: body.id,
        user_id: req.userId!,
        note_id: body.note_id || null,
        text: body.text,
        completed: body.completed,
        due_date: body.due_date || null,
        due_time: body.due_time || null,
        priority: body.priority,
        reminder_ring: body.reminder_ring,
        ...taskChanges(scheduleOf(body), null, requestTimezone(req))
      })
      .select()
      .single()

    if (error?.code === '23505' && body.id) return res.json(await existingRow('tasks', body.id, req.userId!))
    if (error) throw error
    res.status(201).json(showTask(data, requestTimezone(req)))
  } catch (error) {
    next(error)
  }
}

export async function updateTask(req: Request, res: Response, next: NextFunction) {
  try {
    const id = z.string().uuid().parse(req.params.id)
    const body = taskSchema.omit({ id: true }).partial().parse(req.body)

    const { data: current, error: currentError } = await supabase
      .from('tasks')
      .select('*')
      .eq('id', id)
      .eq('user_id', req.userId!)
      .maybeSingle()
    if (currentError) throw currentError
    if (!current) return res.status(404).json({ error: 'Task not found' })

    const changes = taskChanges(body, current, requestTimezone(req))
    // Nothing left to do, such as "done" sent twice for the same day.
    if (!Object.keys(changes).length) return res.json(showTask(current, requestTimezone(req)))
    const { data, error } = await supabase
      .from('tasks')
      .update(changes)
      .eq('id', id)
      .eq('user_id', req.userId!)
      .select()
      .single()

    if (error) throw error
    res.json(showTask(data, requestTimezone(req)))
  } catch (error) {
    next(error)
  }
}

export async function deleteTask(req: Request, res: Response, next: NextFunction) {
  try {
    const id = z.string().uuid().parse(req.params.id)
    const { error } = await supabase
      .from('tasks')
      .delete()
      .eq('id', id)
      .eq('user_id', req.userId!)

    if (error) throw error
    res.status(204).end()
  } catch (error) {
    next(error)
  }
}
