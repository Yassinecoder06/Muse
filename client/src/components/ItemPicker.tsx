import { useEffect, useState } from 'react'
import { useQuery } from '@tanstack/react-query'
import { AlarmClock, Bell, Calendar, CheckSquare, Clock, FileText, PenTool, Plus, Search, X } from 'lucide-react'
import { api } from '../services/api'
import { activeVaultUser } from '../services/vault'
import { localDateKey } from '../services/reminders'
import { KIND_LABEL, whenLabel } from '../services/items'
import type { Item, ItemRef, LinkKind } from '../services/board/types'

const ICONS = { note: FileText, board: PenTool, task: CheckSquare, event: Calendar, day: Clock }
export function ItemIcon({ item, size = 15 }: { item: Pick<Item, 'kind' | 'rings'>; size?: number }) {
  const Icon = item.rings ? Bell : ICONS[item.kind]
  return <Icon size={size} className={`item-icon item-${item.kind}`}/>
}

export function ItemRow({ item, snippet }: { item: Item; snippet?: string }) {
  const when = whenLabel(item)
  return <>
    <ItemIcon item={item}/>
    <span className="item-text"><strong className={item.done ? 'item-done' : undefined}>{item.title}</strong>{(when || snippet) && <small>{when || snippet}</small>}</span>
    <em>{item.rings ? 'Alarm' : KIND_LABEL[item.kind]}</em>
  </>
}

/** Finds any item, or makes a new one, to link or to put on a board. */
export function ItemPicker({ title, exclude, days = true, text = '', onPick, onClose }: {
  title: string; exclude?: ItemRef; days?: boolean
  /** What a new item is called at first, such as the text of a shape. */
  text?: string
  onPick: (item: ItemRef) => Promise<unknown> | void; onClose: () => void
}) {
  const vault = Boolean(activeVaultUser()) // the server cannot see vault notes, so they cannot be linked
  const [query, setQuery] = useState('')
  const [asked, setAsked] = useState('')
  const [alarm, setAlarm] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState('')
  useEffect(() => { const timer = setTimeout(() => setAsked(query.trim()), 250); return () => clearTimeout(timer) }, [query])

  const found = useQuery({ queryKey: ['search-all', asked], queryFn: () => api.searchAll(asked), enabled: asked.length > 0 })
  // Before anything is typed: what is at hand.
  const recent = useQuery({ queryKey: ['picker-recent'], enabled: !asked, queryFn: async (): Promise<Item[]> => {
    const [notes, boards, tasks] = await Promise.all([vault ? [] : api.listNotes('all'), api.listBoards(), api.listTasks()])
    return [
      ...boards.slice(0, 4).map((b): Item => ({ kind: 'board', id: b.id, title: b.title || 'Untitled board', when: null })),
      ...notes.slice(0, 6).map((n): Item => ({ kind: 'note', id: n.id, title: n.title || 'Untitled note', when: null })),
      ...tasks.filter(t => !t.completed).slice(0, 5).map((t): Item => ({ kind: 'task', id: t.id, title: t.text, when: t.due_date ?? null, time: t.due_time?.slice(0, 5) ?? null, rings: Boolean(t.reminder_at && t.reminder_ring) }))
    ]
  } })
  const list = (asked ? found.data : recent.data)?.filter(item => !(item.kind === exclude?.kind && item.id === exclude.id)) ?? []
  const name = query.trim() || text.trim().split('\n')[0].slice(0, 200)

  const run = async (work: () => Promise<ItemRef>) => {
    if (busy) return
    setBusy(true); setError('')
    try { await onPick(await work()); onClose() } catch (err) { setError(err instanceof Error ? err.message : 'That did not work.'); setBusy(false) }
  }
  const make: Record<'note' | 'task' | 'board', () => Promise<ItemRef>> = {
    note: async () => ({ kind: 'note' as LinkKind, id: (await api.createNote({ title: name, content: '', tags: [], favorite: false })).id }),
    task: async () => ({ kind: 'task' as LinkKind, id: (await api.createTask({ text: name || 'New task' })).id }),
    board: async () => ({ kind: 'board' as LinkKind, id: (await api.createBoard(name)).id })
  }
  const setAlarmAt = async (): Promise<ItemRef> => {
    const [day, time] = alarm!.split('T')
    return { kind: 'task', id: (await api.createTask({ text: name || 'Alarm', due_date: day, due_time: time, reminder_minutes_before: 0, reminder_ring: true })).id }
  }
  const inAnHour = () => { const at = new Date(Date.now() + 3600_000); return `${localDateKey(at)}T${String(at.getHours()).padStart(2, '0')}:${String(at.getMinutes()).padStart(2, '0')}` }

  return <div className="command-backdrop" onMouseDown={onClose} onKeyDown={event => { event.stopPropagation(); if (event.key === 'Escape') onClose() }}>
    <section className="command item-picker" role="dialog" aria-label={title} onMouseDown={event => event.stopPropagation()}>
      <div className="command-input"><Search size={18}/><input autoFocus value={query} onChange={event => setQuery(event.target.value)} placeholder={`${title}: search, or type a new name`} onKeyDown={event => { if (event.key === 'Enter' && list[0]) void run(async () => list[0]) }}/><button onClick={onClose} aria-label="Close"><X size={17}/></button></div>
      <div className="item-list">
        {list.map(item => <button key={`${item.kind}${item.id}`} disabled={busy} onClick={() => void run(async () => item)}><ItemRow item={item} snippet={'snippet' in item ? String(item.snippet) : undefined}/></button>)}
        {!list.length && <p>{found.isFetching || recent.isLoading ? 'Searching…' : found.isError || recent.isError ? 'The search did not work. Try again in a moment.' : asked ? 'Nothing found. Make something new below.' : 'Nothing here yet.'}</p>}
      </div>
      {error && <p className="item-error" role="alert">{error}</p>}
      <footer className="item-new">
        <span>New</span>
        {!vault && <button disabled={busy} onClick={() => void run(make.note)}><Plus size={13}/> Note</button>}
        <button disabled={busy} onClick={() => void run(make.task)}><Plus size={13}/> Task</button>
        {exclude?.kind !== 'board' && <button disabled={busy} onClick={() => void run(make.board)}><Plus size={13}/> Board</button>}
        {alarm === null ? <button disabled={busy} onClick={() => setAlarm(inAnHour())}><AlarmClock size={13}/> Alarm</button>
          : <span className="item-alarm"><input type="datetime-local" aria-label="Alarm time" value={alarm} onChange={event => setAlarm(event.target.value)}/><button disabled={busy || !alarm} onClick={() => void run(setAlarmAt)}>Set alarm</button></span>}
        {days && exclude?.kind !== 'day' && <label title="Link to a day in the calendar"><Calendar size={13}/> Day<input type="date" aria-label="Day in the calendar" onChange={event => { const day = event.target.value; if (/^20\d\d-/.test(day)) void run(async () => ({ kind: 'day', id: day })) }}/></label>}
      </footer>
    </section>
  </div>
}
