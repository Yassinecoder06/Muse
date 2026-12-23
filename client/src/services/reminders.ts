import type { CalendarEvent, Task } from '../types'

// Shared helpers for task reminders (picker labels, alarm timing).

export const REMINDER_PRESETS: { label: string; minutes: number }[] = [
  { label: 'At due time', minutes: 0 },
  { label: '1 min before', minutes: 1 },
  { label: '2 min before', minutes: 2 },
  { label: '5 min before', minutes: 5 },
  { label: '10 min before', minutes: 10 },
  { label: '15 min before', minutes: 15 },
  { label: '30 min before', minutes: 30 },
  { label: '1 hour before', minutes: 60 },
  { label: '2 hours before', minutes: 120 },
  { label: '1 day before', minutes: 1440 }
]

export function describeMinutes(minutes: number) {
  if (minutes === 0) return 'At due time'
  if (minutes % 1440 === 0) return `${minutes / 1440} day${minutes === 1440 ? '' : 's'} before`
  if (minutes % 60 === 0) return `${minutes / 60} hour${minutes === 60 ? '' : 's'} before`
  return `${minutes} min before`
}

export function describeReminder(task: { reminder_at?: string | null; reminder_minutes_before?: number | null }) {
  if (!task.reminder_at) return null
  if (typeof task.reminder_minutes_before === 'number') return describeMinutes(task.reminder_minutes_before)
  return new Date(task.reminder_at).toLocaleString(undefined, { weekday: 'short', hour: 'numeric', minute: '2-digit' })
}

/** The task's due moment in local time (09:00 for date-only tasks). */
export function dueMoment(task: Pick<Task, 'due_date' | 'due_time'>) {
  if (!task.due_date) return null
  const [hour, minute] = (task.due_time || '09:00').split(':').map(Number)
  const [year, month, day] = task.due_date.split('-').map(Number)
  return new Date(year, month - 1, day, hour || 0, minute || 0)
}

/** What Bip rings for: a task or a calendar event with a reminder. */
export type Alarm = { kind: 'task' | 'event'; id: string; text: string; reminder_at: string; due: Date | null; repeats: boolean; day?: string }

export function alarmsFrom(tasks: Task[], events: CalendarEvent[]): Alarm[] {
  return [
    ...tasks.flatMap(task => task.reminder_at && !task.completed ? [{ kind: 'task' as const, id: task.id, text: task.text, reminder_at: task.reminder_at, due: dueMoment(task), repeats: Boolean(task.repeat), ...(task.repeat && task.due_date ? { day: task.due_date } : {}) }] : []),
    ...events.flatMap(event => event.reminder_at ? [{ kind: 'event' as const, id: event.id, text: event.title, reminder_at: event.reminder_at, due: new Date(event.start_time), repeats: Boolean(event.repeat) }] : [])
  ]
}

/** Rings again at `at`; for something that repeats, this time only. */
export const snoozePatch = (alarm: Alarm, at: Date) => alarm.repeats ? { snoozed_until: at.toISOString() } : { reminder_at: at.toISOString() }

/** A repeating task moves on when it is done, so the day that was finished gets a row of its own. */
export const withDoneDays = (tasks: Task[]) => tasks.flatMap(task => task.repeat && task.last_done && !task.completed ? [task, { ...task, due_date: task.last_done, completed: true }] : [task])

// How things repeat, in the calendar standard's words. The server owns the rules
// (server/src/utils/repeat.ts); this only writes and names them.
export const WEEKDAY_NAMES = ['MO', 'TU', 'WE', 'TH', 'FR', 'SA', 'SU']
export const WEEKDAYS = WEEKDAY_NAMES.slice(0, 5)

export const buildRepeat = (freq: string, days: string[], until?: string | null) =>
  [`FREQ=${freq}`, days.length && `BYDAY=${days.join(',')}`, until && `UNTIL=${until.replace(/-/g, '')}`].filter(Boolean).join(';')

export function parseRepeat(rule: string | null | undefined) {
  if (!rule) return null
  const until = rule.match(/UNTIL=(\d{4})(\d{2})(\d{2})/)
  return { freq: rule.match(/FREQ=(\w+)/)?.[1] ?? '', days: rule.match(/BYDAY=([\w,]+)/)?.[1].split(',') ?? [], day: rule.match(/BYMONTHDAY=(\d+)/)?.[1], until: until ? until.slice(1).join('-') : null }
}

/** "Every day", "Weekdays", "Every Mon, Wed until 1 Mar 2027". */
export function describeRepeat(rule: string | null | undefined) {
  const parts = parseRepeat(rule)
  if (!parts) return null
  const what = parts.freq === 'DAILY' ? 'Every day'
    : parts.freq === 'MONTHLY' ? `Monthly${parts.day ? ` on day ${parts.day}` : ''}`
    : parts.freq === 'YEARLY' ? 'Every year'
    : parts.days.join() === WEEKDAYS.join() ? 'Weekdays'
    : `Every ${parts.days.map(name => new Date(2024, 0, WEEKDAY_NAMES.indexOf(name) + 1).toLocaleDateString(undefined, { weekday: 'short' })).join(', ')}`
  return parts.until ? `${what} until ${new Date(`${parts.until}T00:00:00`).toLocaleDateString(undefined, { day: 'numeric', month: 'short', year: 'numeric' })}` : what
}

/** "Due in 01:58", "Due now", "Overdue by 3 min". */
export function countdownLabel(due: Date | null, now = Date.now()) {
  if (!due) return 'Reminder'
  const diff = Math.round((due.getTime() - now) / 1000)
  if (Math.abs(diff) < 30) return 'Due now'
  const abs = Math.abs(diff)
  const hours = Math.floor(abs / 3600)
  const minutes = Math.floor((abs % 3600) / 60)
  const seconds = abs % 60
  const clock = hours > 0
    ? `${hours}:${String(minutes).padStart(2, '0')}:${String(seconds).padStart(2, '0')}`
    : `${String(minutes).padStart(2, '0')}:${String(seconds).padStart(2, '0')}`
  return diff > 0 ? `Due in ${clock}` : `Overdue by ${clock}`
}

/** "YYYY-MM-DD" for a Date in local time (toISOString would use UTC). */
export function localDateKey(date = new Date()) {
  return `${date.getFullYear()}-${String(date.getMonth() + 1).padStart(2, '0')}-${String(date.getDate()).padStart(2, '0')}`
}
