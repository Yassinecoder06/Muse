import type { Note } from '../types'

const TITLE = 'Weekly reflection'

/** Monday 00:00, local time, of the week this date is in. */
export function weekStart(date: Date) {
  return new Date(date.getFullYear(), date.getMonth(), date.getDate() - ((date.getDay() + 6) % 7))
}

export const weekKey = (date: Date) => weekStart(date).toLocaleDateString('en-CA')

/** The reflection written in the same week as `now`, if there is one. */
export function reflectionOfWeek(notes: Note[], now: Date) {
  const start = weekStart(now).getTime()
  return notes.find(note => !note.deleted_at && !note.archived
    && note.title.trim().toLowerCase().startsWith(TITLE.toLowerCase())
    && new Date(note.created_at).getTime() >= start)
}

export function newReflection(now: Date) {
  return {
    title: `${TITLE}, ${weekStart(now).toLocaleDateString(undefined, { day: 'numeric', month: 'long' })}`,
    content: '<h3>What gave me energy this week?</h3><p><br></p><h3>What do I want more of?</h3><p><br></p>',
    tags: ['rituals', 'personal'],
    favorite: true
  }
}

/** What was written under the questions, without the questions themselves. */
export function reflectionAnswers(content: string) {
  return content
    .replace(/<h[1-6][^>]*>[\s\S]*?<\/h[1-6]>/gi, ' ')
    .replace(/^\s*#{1,6} .*$/gm, ' ')
    .replace(/<[^>]*>/g, ' ')
    .replace(/&nbsp;/g, ' ')
    .replace(/\s+/g, ' ')
    .trim()
}
