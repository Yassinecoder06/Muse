import type { Item, ItemRef } from './board/types'

export const KIND_LABEL = { note: 'Note', board: 'Board', task: 'Task', event: 'Event', day: 'Day' } as const

/** Where an item opens. `element` is the shape of a board that is meant. */
export function itemPath(item: ItemRef & { when?: string | null }, element?: string | null) {
  switch (item.kind) {
    case 'note': return `/note/${item.id}`
    case 'board': return `/board/${item.id}${element ? `?el=${element}` : ''}`
    case 'task': return `/tasks?${new URLSearchParams({ day: item.when || 'unscheduled', task: item.id })}`
    case 'event': return `/calendar?${new URLSearchParams({ ...(item.when ? { day: dayOf(item.when) } : {}), event: item.id })}`
    case 'day': return `/calendar?day=${item.id}`
  }
}

const dayOf = (when: string) => { const at = new Date(when); return `${at.getFullYear()}-${String(at.getMonth() + 1).padStart(2, '0')}-${String(at.getDate()).padStart(2, '0')}` }

/** "Tue 5 Jan, 10:00" */
export function whenLabel(item: Item) {
  if (!item.when || item.kind === 'day') return ''
  const dateOnly = item.kind === 'task'
  const at = new Date(dateOnly ? `${item.when}T${item.time || '12:00'}:00` : item.when)
  const day = at.toLocaleDateString(undefined, { weekday: 'short', day: 'numeric', month: 'short' })
  return (dateOnly && !item.time) || item.all_day ? day : `${day}, ${at.toLocaleTimeString(undefined, { hour: '2-digit', minute: '2-digit' })}`
}

export const refKey = (ref: ItemRef) => `${ref.kind}:${ref.id}`
