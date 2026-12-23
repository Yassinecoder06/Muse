import { localDateString, offsetMinutes, reminderInstant, zonedInstant } from './timezone.js'

// Repeating tasks and events stay one row with a rule: a small part of the
// calendar standard (RFC 5545), such as "FREQ=WEEKLY;BYDAY=MO,TU;UNTIL=20270301".
// mobile/lib/data/repeat.dart holds the same rules; repeat.cases.json tests both.
// Days are "YYYY-MM-DD" on the user's calendar.

const DAYS = ['MO', 'TU', 'WE', 'TH', 'FR', 'SA', 'SU']
const DAY_MS = 86_400_000

export class RepeatError extends Error { statusCode = 400 }

type Rule = { freq: 'DAILY' | 'WEEKLY' | 'MONTHLY' | 'YEARLY'; days: number[]; month?: number; day?: number; until?: string }

const utc = (day: string) => Date.parse(`${day}T00:00:00Z`)
export const addDays = (day: string, count: number) => new Date(utc(day) + count * DAY_MS).toISOString().slice(0, 10)
const weekday = (day: string) => (new Date(utc(day)).getUTCDay() + 6) % 7 // Monday = 0
const parts = (day: string) => day.split('-').map(Number) as [number, number, number]
const isDay = (day: string) => !isNaN(utc(day)) && addDays(day, 0) === day

function parse(text: string): Rule {
  const fail = () => new RepeatError(`Muse cannot repeat like "${text}". It can repeat every day, on chosen days of the week, every month or every year.`)
  const fields = new Map(text.split(';').map(part => part.split('=', 2) as [string, string]))
  const freq = fields.get('FREQ')
  if (freq !== 'DAILY' && freq !== 'WEEKLY' && freq !== 'MONTHLY' && freq !== 'YEARLY') throw fail()
  const rule: Rule = { freq, days: [] }
  for (const [key, value] of fields) {
    const number = /^\d{1,2}$/.test(value ?? '') ? Number(value) : 0
    if (key === 'FREQ') continue
    else if (key === 'BYDAY' && freq === 'WEEKLY') {
      rule.days = [...new Set(value.split(',').map(name => DAYS.indexOf(name)))].sort()
      if (rule.days.includes(-1)) throw fail()
    } else if (key === 'BYMONTHDAY' && (freq === 'MONTHLY' || freq === 'YEARLY') && number >= 1 && number <= 31) rule.day = number
    else if (key === 'BYMONTH' && freq === 'YEARLY' && number >= 1 && number <= 12) rule.month = number
    else if (key === 'UNTIL' && /^\d{8}$/.test(value ?? '')) {
      rule.until = `${value.slice(0, 4)}-${value.slice(4, 6)}-${value.slice(6)}`
      if (!isDay(rule.until)) throw fail()
    } else throw fail()
  }
  return rule
}

const format = (rule: Rule) => [
  `FREQ=${rule.freq}`,
  rule.days.length && `BYDAY=${rule.days.map(day => DAYS[day]).join(',')}`,
  rule.month && `BYMONTH=${rule.month}`,
  rule.day && `BYMONTHDAY=${rule.day}`,
  rule.until && `UNTIL=${rule.until.replaceAll('-', '')}`
].filter(Boolean).join(';')

/**
 * Writes into the rule what it takes from its first day ("monthly" from the 31st
 * is "monthly on the 31st", also after a February). `moved`: the day was changed,
 * so what came from the old one goes. Several chosen weekdays stay.
 */
export function anchorRule(text: string, day: string, moved = false) {
  const rule = parse(text), [, month, date] = parts(day)
  if (rule.freq === 'WEEKLY' && (!rule.days.length || (moved && rule.days.length === 1))) rule.days = [weekday(day)]
  if (rule.freq === 'MONTHLY' && (!rule.day || moved)) rule.day = date
  if (rule.freq === 'YEARLY' && (!rule.day || !rule.month || moved)) { rule.day = date; rule.month = month }
  return format(rule)
}

function fallsOn(rule: Rule, day: string) {
  if (rule.until && day > rule.until) return false
  if (rule.freq === 'DAILY') return true
  if (rule.freq === 'WEEKLY') return rule.days.includes(weekday(day))
  const [year, month, date] = parts(day)
  // The 31st is the last day of shorter months.
  return (rule.freq === 'MONTHLY' || rule.month === month) && date === Math.min(rule.day!, new Date(Date.UTC(year, month, 0)).getUTCDate())
}

/** The first day on or after `day`; null when the rule has ended. */
export function nextDay(text: string, day: string): string | null {
  const rule = parse(text)
  for (let i = 0; i <= 366; i++, day = addDays(day, 1)) if (fallsOn(rule, day)) return day
  return null
}

/** The day to show: the latest one that has come, so missed ones never pile up, or the first to come. */
export function currentDay(text: string, first: string, today: string) {
  const rule = parse(text)
  for (let day = today; day > first; day = addDays(day, -1)) if (fallsOn(rule, day)) return day
  return first
}

// ---- tasks ------------------------------------------------------------------

export type RepeatingTask = {
  due_date: string | null; due_time: string | null; completed: boolean
  reminder_minutes_before: number | null; reminder_at: string | null
  repeat: string | null; snoozed_until: string | null; last_done: string | null
}

export const taskDay = (task: RepeatingTask, zone: string, now = new Date()) => currentDay(task.repeat!, task.due_date!, localDateString(zone, now))

const remindAt = (task: RepeatingTask, day: string, zone: string) =>
  task.reminder_minutes_before === null ? null : reminderInstant(day, task.due_time, task.reminder_minutes_before, zone).toISOString()

/**
 * Finishes `day` (default: the one shown now) and moves to the next. A day that
 * is already behind changes nothing, so the phone can safely send it twice.
 */
export function finishTask(task: RepeatingTask, day: string | undefined, zone: string, now = new Date()): Partial<RepeatingTask> {
  if (!task.repeat || !task.due_date) return { completed: true }
  const done = day ?? taskDay(task, zone, now)
  if (task.completed || done < task.due_date) return {}
  const next = nextDay(task.repeat, addDays(done, 1))
  if (!next) return { completed: true, due_date: done, last_done: done, snoozed_until: null }
  return { due_date: next, last_done: done, snoozed_until: null, reminder_at: remindAt(task, next, zone) }
}

/** Opens again what was finished last. */
export function reopenTask(task: RepeatingTask, day: string | undefined, zone: string): Partial<RepeatingTask> {
  if (!task.repeat) return { completed: false }
  if (!task.last_done || (day && day !== task.last_done)) return {}
  return { completed: false, due_date: task.last_done, last_done: null, reminder_at: remindAt(task, task.last_done, zone) }
}

// The web rings for what it missed in the last 15 minutes, so that long a
// reminder stays before the next one takes its place.
const RECENT_MS = 15 * 60_000

function nextReminder(snoozed: string | null, days: () => Generator<string>, at: (day: string) => string | null, now: Date) {
  const recent = now.getTime() - RECENT_MS
  if (snoozed && Date.parse(snoozed) > recent) return snoozed
  let last: string | null = null
  for (const day of days()) {
    last = at(day)
    if (!last || Date.parse(last) > recent) break
  }
  return last
}

function* daysFrom(rule: string, first: string) {
  for (let day = nextDay(rule, first); day; day = nextDay(rule, addDays(day, 1))) yield day
}

/** A repeating task as people see it now: the current day and its next reminder. */
export function showTask<T extends RepeatingTask>(task: T, zone: string, now = new Date()): T {
  if (!task.repeat || !task.due_date || task.completed) return task
  const day = taskDay(task, zone, now)
  return { ...task, due_date: day, reminder_at: nextReminder(task.snoozed_until, () => daysFrom(task.repeat!, day), d => remindAt(task, d, zone), now) }
}

// ---- events -----------------------------------------------------------------

export type RepeatingEvent = {
  start_time: string; end_time: string | null; reminder_minutes_before: number | null; reminder_at: string | null
  repeat: string | null; snoozed_until: string | null
}

/** `instant` moved to `day`, at the same time on the clock when summer time starts or ends. */
function sameClock(instant: string, days: number, zone: string) {
  const at = new Date(instant), wall = new Date(at.getTime() + offsetMinutes(zone, at) * 60_000)
  return zonedInstant(addDays(wall.toISOString().slice(0, 10), days), wall.getUTCHours(), wall.getUTCMinutes(), zone).toISOString()
}

/** Start and end moved so that it starts on `day`. */
export function moveEvent(event: { start_time: string; end_time: string | null }, day: string, zone: string) {
  const shift = Math.round((utc(day) - utc(localDateString(zone, new Date(event.start_time)))) / DAY_MS)
  return shift ? { start_time: sameClock(event.start_time, shift, zone), end_time: event.end_time && sameClock(event.end_time, shift, zone) } : { start_time: event.start_time, end_time: event.end_time }
}

function eventOn<T extends RepeatingEvent>(event: T, day: string, zone: string): T {
  const moved = moveEvent(event, day, zone)
  return { ...event, ...moved, reminder_at: event.reminder_minutes_before === null ? null : new Date(Date.parse(moved.start_time) - event.reminder_minutes_before * 60_000).toISOString() }
}

/** The event with its next reminder; its start stays the first one, which the phone counts from. */
export function showEvent<T extends RepeatingEvent>(event: T, zone: string, now = new Date()): T {
  if (!event.repeat) return event
  const first = localDateString(zone, new Date(event.start_time)), day = currentDay(event.repeat, first, localDateString(zone, now))
  return { ...event, reminder_at: nextReminder(event.snoozed_until, () => daysFrom(event.repeat!, day), d => eventOn(event, d, zone).reminder_at, now) }
}

/**
 * Every time a repeating event happens in the range, or only the next one when
 * the range is open. Others pass through; the query has already filtered them.
 */
export function expandEvents<T extends RepeatingEvent>(events: T[], range: { from?: Date; to?: Date }, zone: string, now = new Date()): T[] {
  const from = range.from ?? now
  return events.flatMap(event => {
    if (!event.repeat) return [event]
    const first = localDateString(zone, new Date(event.start_time)), start = localDateString(zone, from), found: T[] = []
    const snoozed = event.snoozed_until && Date.parse(event.snoozed_until) > now.getTime() - RECENT_MS ? showEvent(event, zone, now).reminder_at : null
    for (const day of daysFrom(event.repeat, start > first ? start : first)) {
      const one = eventOn(event, day, zone), at = new Date(one.start_time)
      if (range.to && at > range.to) break
      if (at < from) continue
      found.push(one)
      if (!range.from || !range.to || found.length === 400) break
    }
    // A snoozed one rings once more, on the time it was snoozed from.
    if (snoozed) {
      const day = currentDay(event.repeat, first, localDateString(zone, now)), start_time = eventOn(event, day, zone).start_time
      const at = found.findIndex(one => one.start_time === start_time)
      if (at >= 0) found[at] = { ...found[at], reminder_at: snoozed }
    }
    return found
  }).sort((a, b) => Date.parse(a.start_time) - Date.parse(b.start_time))
}
