import { FilePlus2, Moon, PenTool, Search, Sparkles, X } from 'lucide-react'
import { useEffect, useState, type KeyboardEvent } from 'react'
import { useQuery } from '@tanstack/react-query'
import { api } from '../services/api'
import { itemPath } from '../services/items'
import { ItemRow } from './ItemPicker'

/** Commands, and a search by words and meaning over notes, boards, tasks and events. */
export function CommandPalette({ open, close, create, board, ask, theme, go }: { open: boolean; close: () => void; create: () => void; board: () => void; ask: () => void; theme: () => void; go: (path: string) => void }) {
  const [query, setQuery] = useState('')
  const [asked, setAsked] = useState('')
  useEffect(() => { if (!open) { setQuery(''); setAsked('') } }, [open])
  useEffect(() => { const timer = setTimeout(() => setAsked(query.trim()), 200); return () => clearTimeout(timer) }, [query])
  const found = useQuery({ queryKey: ['search-all', asked], queryFn: () => api.searchAll(asked), enabled: open && asked.length > 1, placeholderData: old => old })
  if (!open) return null

  const commands = [
    { name: 'Create a new note', hint: '⌘ M', icon: FilePlus2, run: create }, { name: 'Create a new board', hint: '', icon: PenTool, run: board },
    { name: 'Ask my notes', hint: 'AI', icon: Sparkles, run: ask }, { name: 'Toggle appearance', hint: '', icon: Moon, run: theme }
  ].filter(command => command.name.toLowerCase().includes(query.toLowerCase()))
  const hits = asked.length > 1 && query.trim() ? found.data ?? [] : []
  // Arrow keys walk through the buttons themselves.
  const walk = (event: KeyboardEvent<HTMLDivElement>) => {
    if (event.key !== 'ArrowDown' && event.key !== 'ArrowUp' && event.key !== 'Enter') return
    const buttons = [...event.currentTarget.querySelectorAll<HTMLButtonElement>('.command-list button')], at = buttons.indexOf(document.activeElement as HTMLButtonElement)
    if (event.key === 'Enter') { if (at < 0 && document.activeElement?.tagName === 'INPUT') { event.preventDefault(); buttons[0]?.click() } return }
    event.preventDefault()
    if (event.key === 'ArrowUp' && at <= 0) event.currentTarget.querySelector('input')?.focus()
    else buttons[event.key === 'ArrowDown' ? Math.min(at + 1, buttons.length - 1) : at - 1]?.focus()
  }

  return <div className="command-backdrop" onMouseDown={close}>
    <div className="command" onMouseDown={event => event.stopPropagation()} onKeyDown={walk}>
      <div className="command-input"><Search size={19}/><input autoFocus value={query} onChange={event => setQuery(event.target.value)} placeholder="Search everything, or run a command"/><button onClick={close} aria-label="Close"><X size={17}/></button></div>
      <div className="command-list command-results">
        {hits.map(hit => <button key={`${hit.kind}${hit.id}`} onClick={() => { go(itemPath(hit)); close() }}><ItemRow item={hit} snippet={hit.snippet}/></button>)}
        {commands.map(({ name, hint, icon: Icon, run }) => <button key={name} onClick={() => { run(); close() }}><Icon size={18}/><span>{name}</span><kbd>{hint}</kbd></button>)}
        {!hits.length && !commands.length && <p>{found.isFetching ? 'Searching…' : 'Nothing found.'}</p>}
      </div>
      <div className="command-footer">Use <kbd>↑↓</kbd> to navigate <kbd>↵</kbd> to select</div>
    </div>
  </div>
}
