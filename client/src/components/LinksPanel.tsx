import { useState } from 'react'
import { useQuery, useQueryClient } from '@tanstack/react-query'
import { useNavigate } from 'react-router-dom'
import { Link2, Plus, X } from 'lucide-react'
import { api } from '../services/api'
import { itemPath } from '../services/items'
import type { ItemRef } from '../services/board/types'
import { ItemPicker, ItemRow } from './ItemPicker'

export const linksKey = (ref: ItemRef) => ['links', ref.kind, ref.id]

/** What an item is connected to, with a button to connect more. */
export function LinksPanel({ of, compact = false, text }: { of: ItemRef; compact?: boolean; text?: string }) {
  const navigate = useNavigate()
  const queryClient = useQueryClient()
  const [picking, setPicking] = useState(false)
  const { data: links = [] } = useQuery({ queryKey: linksKey(of), queryFn: () => api.listLinks(of), refetchInterval: compact ? false : 15_000 })
  const refresh = () => {
    void queryClient.invalidateQueries({ queryKey: ['links'] })
    for (const key of ['all-tasks', 'calendar-events', 'notes', 'boards', 'graph']) void queryClient.invalidateQueries({ queryKey: [key] })
  }
  return <section className={`links-panel${compact ? ' compact' : ''}`}>
    {!compact && <header><Link2 size={15}/><strong>Connected to</strong></header>}
    <div className="links-list">
      {links.map(link => <div key={link.id} className="link-chip">
        <button className="link-open" onClick={() => navigate(itemPath(link.item, of.kind === 'board' ? null : link.element_id))} title={`Open ${link.item.title}`}><ItemRow item={link.item}/></button>
        {link.from_card
          ? <span className="link-card" title="A card on the board shows it. Erase the card to remove this link.">on board</span>
          : <button className="link-remove" aria-label={`Remove the link to ${link.item.title}`} title="Remove link" onClick={() => void api.removeLink(link.id).then(refresh)}><X size={13}/></button>}
      </div>)}
      <button className="link-add" onClick={() => setPicking(true)}><Plus size={13}/> {links.length || compact ? 'Link' : 'Link a note, board, task, event, day or alarm'}</button>
    </div>
    {picking && <ItemPicker title="Link to" exclude={of} text={text} onClose={() => setPicking(false)} onPick={async item => { await api.addLink(of, item); refresh() }}/>}
  </section>
}
