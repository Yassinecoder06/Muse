import { useState, useEffect } from 'react'
import { useQueryClient } from '@tanstack/react-query'
import {
  FileText,
  CheckSquare,
  Square,
  Calendar,
  Sparkles,
  MapPin,
  Clock,
  ExternalLink,
  Check,
  SlidersHorizontal,
  Layers3,
  Trash2,
  ShieldAlert,
  X,
  Play,
  Pause,
  Download,
  CheckCircle2,
  RefreshCw,
  ArrowRight,
  PenTool,
  Image as ImageIcon
} from 'lucide-react'
import { api, resolveApiImageSrc } from '../services/api'
import type {
  ActionCard,
  NoteActionCard,
  TaskActionCard,
  EventActionCard,
  MemoryActionCard,
  TemplateActionCard,
  SpecializedNoteActionCard,
  DeletedItemActionCard,
  ConfirmRequiredActionCard,
  GeneratedImageActionCard
} from '../types'

interface ActionCardsProps {
  cards?: ActionCard[]
  onOpenNote?: (id: string) => void
  onNavigate?: (path: string) => void
}

function normalizeCard(raw: any): ActionCard {
  const d = raw?.data || {}
  const type = raw?.type || d?.type || 'note'

  if (type === 'note' || type === 'note_updated') {
    return {
      type: 'note',
      id: raw.id || d.id || '',
      title: raw.title || d.title || 'Untitled Note',
      contentSnippet: raw.contentSnippet || raw.snippet || d.contentSnippet || d.snippet || '',
      tags: raw.tags || d.tags || []
    }
  }
  if (type === 'task' || type === 'task_updated') {
    return {
      type: 'task',
      id: raw.id || d.id || '',
      text: raw.text || d.text || 'Untitled Task',
      completed: typeof raw.completed === 'boolean' ? raw.completed : !!d.completed,
      dueDate: raw.dueDate || raw.due_date || d.dueDate || d.due_date || null,
      priority: raw.priority || d.priority
    }
  }
  if (type === 'event') {
    return {
      type: 'event',
      id: raw.id || d.id || '',
      title: raw.title || d.title || 'Untitled Event',
      startTime: raw.startTime || raw.start_time || d.startTime || d.start_time || '',
      endTime: raw.endTime || raw.end_time || d.endTime || d.end_time || null,
      location: raw.location || d.location || ''
    }
  }
  if (type === 'memory') {
    return {
      type: 'memory',
      id: raw.id || d.id || '',
      fact: raw.fact || d.fact || '',
      category: raw.category || d.category || 'general'
    }
  }
  if (type === 'specialized_note') {
    return {
      type: 'specialized_note',
      id: raw.id || d.id || '',
      title: raw.title || d.title || 'Specialized Note',
      contentSnippet: raw.contentSnippet || raw.snippet || d.contentSnippet || d.snippet || '',
      tags: raw.tags || d.tags || [],
      category: raw.category || d.category || (d.specialized?.category) || 'custom'
    }
  }
  if (type === 'template') {
    return {
      type: 'template',
      id: raw.id || d.id || '',
      title: raw.title || d.title || 'Custom Template',
      contentSnippet: raw.contentSnippet || d.description || '',
      category: raw.category || d.category || 'custom'
    }
  }
  if (type === 'confirm_required') {
    return {
      type: 'confirm_required',
      id: raw.id || d.id,
      title: raw.title || d.title || 'Item',
      itemType: raw.itemType || d.itemType || 'Item',
      status: raw.status || d.status || 'Delete',
      token: d.token || raw.token || ''
    }
  }
  if (type === 'item_deleted' || type === 'deleted') {
    return {
      type: 'item_deleted',
      id: raw.id || d.id || '',
      title: raw.title || d.title || 'Deleted Item',
      contentSnippet: raw.contentSnippet || d.contentSnippet || '',
      category: raw.category || d.category || 'item',
      itemType: raw.itemType || d.itemType || raw.category || 'Item',
      status: raw.status || d.status || 'Deleted'
    }
  }

  if (type === 'generated_image') {
    return {
      type: 'generated_image',
      id: raw.id || d.id || d.imageId || '',
      title: raw.title || d.title || 'Generated Image',
      contentSnippet: raw.contentSnippet || d.prompt || raw.prompt || '',
      data: {
        url: d.url || raw.url || '',
        imageId: d.imageId || raw.id || '',
        prompt: d.prompt || raw.prompt || '',
        model: d.model || raw.model || 'Gemini Image',
        mimeType: d.mimeType || 'image/png'
      }
    }
  }
  return raw
}

export function ActionCards({ cards, onOpenNote, onNavigate }: ActionCardsProps) {
  if (!cards || cards.length === 0) return null

  return (
    <div className="action-cards-container">
      {cards.map((rawCard, idx) => {
        const card = normalizeCard(rawCard)
        if (card.type === 'generated_image') {
          return (
            <GeneratedImageCard
              key={`gen-img-${card.id || idx}-${idx}`}
              card={card}
              onNavigate={onNavigate}
            />
          )
        }
        if (card.type === 'board') {
          return (
            <button key={`board-${card.id}-${idx}`} type="button" className="action-card board-card" onClick={() => onNavigate?.(`/board/${card.id}`)}>
              <PenTool size={16} />
              <span><strong>{card.title}</strong><small>{card.contentSnippet} · Open board</small></span>
            </button>
          )
        }
        if (card.type === 'note') {
          return (
            <NoteCard
              key={`note-${card.id || idx}-${idx}`}
              card={card}
              onOpenNote={onOpenNote}
              onNavigate={onNavigate}
            />
          )
        }
        if (card.type === 'specialized_note') {
          return (
            <SpecializedNoteCard
              key={`spec-note-${card.id || idx}-${idx}`}
              card={card}
              onOpenNote={onOpenNote}
              onNavigate={onNavigate}
            />
          )
        }
        if (card.type === 'template') {
          return <TemplateCard key={`template-${card.id || idx}-${idx}`} card={card} />
        }
        if (card.type === 'task') {
          return <TaskCard key={`task-${card.id || idx}-${idx}`} card={card} />
        }
        if (card.type === 'event') {
          return <EventCard key={`event-${card.id || idx}-${idx}`} card={card} onNavigate={onNavigate} />
        }
        if (card.type === 'memory') {
          return <MemoryCard key={`memory-${card.id || idx}-${idx}`} card={card} />
        }
        if (card.type === 'item_deleted') {
          return <DeletedItemCard key={`deleted-${card.id || idx}-${idx}`} card={card} />
        }
        if (card.type === 'confirm_required') {
          return <ConfirmActionCard key={`confirm-${card.id || idx}-${idx}`} card={card} />
        }
        return null
      })}
    </div>
  )
}

function ConfirmActionCard({ card }: { card: ConfirmRequiredActionCard }) {
  const queryClient = useQueryClient()
  const [state, setState] = useState<'pending' | 'working' | 'done' | 'cancelled'>('pending')
  const [error, setError] = useState('')

  async function confirm() {
    setState('working')
    setError('')
    try {
      await api.confirmAgentAction(card.token)
      setState('done')
      void queryClient.invalidateQueries()
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Could not complete this action.')
      setState('pending')
    }
  }

  const label = `${card.status} ${card.itemType.toLowerCase()}`
  return (
    <div className="action-card action-card-deleted">
      <div className="action-card-header">
        <span className="action-card-badge badge-deleted">
          {state === 'done' ? <Trash2 size={13} /> : <ShieldAlert size={13} />}
          <span>{card.itemType}</span>
        </span>
        <span className="action-card-status-pill">
          {state === 'done' ? 'Done' : state === 'cancelled' ? 'Cancelled' : 'Needs your confirmation'}
        </span>
      </div>
      <h4 className={`action-card-title${state === 'done' ? ' deleted-title' : ''}`}>{card.title}</h4>
      {error && <p className="action-card-snippet" role="alert">{error}</p>}
      {(state === 'pending' || state === 'working') && (
        <div className="action-card-confirm-row">
          <button type="button" className="confirm-modal-btn danger" disabled={state === 'working' || !card.token} onClick={() => void confirm()}>
            <Check size={13} /> {state === 'working' ? 'Working…' : label}
          </button>
          <button type="button" className="confirm-modal-btn cancel" disabled={state === 'working'} onClick={() => setState('cancelled')}>
            <X size={13} /> Cancel
          </button>
        </div>
      )}
    </div>
  )
}

function DeletedItemCard({ card }: { card: DeletedItemActionCard }) {
  return (
    <div className="action-card action-card-deleted">
      <div className="action-card-header">
        <span className="action-card-badge badge-deleted">
          <Trash2 size={13} />
          <span>{card.itemType || 'Deleted'}</span>
        </span>
        <span className="action-card-status-pill">{card.status || 'Deleted'}</span>
      </div>
      <h4 className="action-card-title deleted-title">{card.title}</h4>
      {card.contentSnippet && (
        <p className="action-card-snippet">{card.contentSnippet}</p>
      )}
    </div>
  )
}

function NoteCard({
  card,
  onOpenNote,
  onNavigate
}: {
  card: NoteActionCard
  onOpenNote?: (id: string) => void
  onNavigate?: (path: string) => void
}) {
  const handleClick = (e: React.MouseEvent) => {
    e.stopPropagation()
    if (!card.id) {
      console.warn('[ActionCards] NoteCard clicked with empty id:', card)
      return
    }
    if (onOpenNote) {
      onOpenNote(card.id)
    } else if (onNavigate) {
      onNavigate(`/note/${card.id}`)
    } else {
      window.location.href = `/note/${card.id}`
    }
  }

  return (
    <div className="action-card action-card-note" onClick={handleClick} role="button" tabIndex={0}>
      <div className="action-card-header">
        <span className="action-card-badge badge-note">
          <FileText size={13} />
          <span>Note</span>
        </span>
        <span className="action-card-link-hint">
          Open <ExternalLink size={12} />
        </span>
      </div>
      <h4 className="action-card-title">{card.title || 'Untitled Note'}</h4>
      {card.contentSnippet && (
        <p className="action-card-snippet">{card.contentSnippet}</p>
      )}
      {card.tags && card.tags.length > 0 && (
        <div className="action-card-tags">
          {card.tags.map(tag => (
            <span key={tag} className="action-card-tag">#{tag}</span>
          ))}
        </div>
      )}
    </div>
  )
}

function TaskCard({ card }: { card: TaskActionCard }) {
  const [completed, setCompleted] = useState(card.completed)
  const [loading, setLoading] = useState(false)

  const toggleTask = async (e: React.MouseEvent) => {
    e.stopPropagation()
    const nextState = !completed
    setCompleted(nextState)
    setLoading(true)
    try {
      await api.updateTask(card.id, { completed: nextState })
    } catch {
      // Revert if API failed
      setCompleted(!nextState)
    } finally {
      setLoading(false)
    }
  }

  return (
    <div className={`action-card action-card-task ${completed ? 'completed' : ''}`}>
      <div className="action-card-header">
        <span className="action-card-badge badge-task">
          <CheckSquare size={13} />
          <span>Task</span>
        </span>
        {card.priority && (
          <span className={`priority-badge priority-${card.priority}`}>
            {card.priority}
          </span>
        )}
      </div>
      <div className="task-content-row" onClick={toggleTask}>
        <button
          type="button"
          className={`task-checkbox ${completed ? 'checked' : ''}`}
          disabled={loading}
          aria-label={completed ? 'Mark task incomplete' : 'Mark task complete'}
        >
          {completed ? <Check size={13} /> : <Square size={13} />}
        </button>
        <span className={`task-text ${completed ? 'strikethrough' : ''}`}>
          {card.text}
        </span>
      </div>
      {card.dueDate && (
        <div className="action-card-meta">
          <Clock size={12} />
          <span>Due: {card.dueDate}</span>
        </div>
      )}
    </div>
  )
}

function EventCard({
  card,
  onNavigate
}: {
  card: EventActionCard
  onNavigate?: (path: string) => void
}) {
  const formatTime = (isoString: string) => {
    try {
      const d = new Date(isoString)
      return d.toLocaleDateString(undefined, {
        weekday: 'short',
        month: 'short',
        day: 'numeric',
        hour: 'numeric',
        minute: '2-digit'
      })
    } catch {
      return isoString
    }
  }

  const handleClick = () => {
    if (onNavigate) {
      onNavigate('/calendar')
    } else {
      window.location.href = '/calendar'
    }
  }

  return (
    <div className="action-card action-card-event" onClick={handleClick} role="button" tabIndex={0}>
      <div className="action-card-header">
        <span className="action-card-badge badge-event">
          <Calendar size={13} />
          <span>Calendar Event</span>
        </span>
        <span className="action-card-link-hint">
          Calendar <ExternalLink size={12} />
        </span>
      </div>
      <h4 className="action-card-title">{card.title}</h4>
      <div className="action-card-meta">
        <Clock size={12} />
        <span>{formatTime(card.startTime)}</span>
      </div>
      {card.location && (
        <div className="action-card-meta">
          <MapPin size={12} />
          <span>{card.location}</span>
        </div>
      )}
    </div>
  )
}

function MemoryCard({ card }: { card: MemoryActionCard }) {
  return (
    <div className="action-card action-card-memory">
      <div className="action-card-header">
        <span className="action-card-badge badge-memory">
          <Sparkles size={13} />
          <span>Memory Saved</span>
        </span>
        <span className="memory-category-pill">{card.category || 'general'}</span>
      </div>
      <p className="memory-fact-text">“{card.fact}”</p>
    </div>
  )
}

function SpecializedNoteCard({
  card,
  onOpenNote,
  onNavigate
}: {
  card: SpecializedNoteActionCard
  onOpenNote?: (id: string) => void
  onNavigate?: (path: string) => void
}) {
  const handleClick = () => {
    if (card.id) {
      if (onOpenNote) onOpenNote(card.id)
      else if (onNavigate) onNavigate(`/note/${card.id}`)
    }
  }

  return (
    <div
      className="action-card action-card-note action-card-specialized"
      onClick={handleClick}
      role="button"
      tabIndex={0}
      title="Click to open specialized note in editor"
    >
      <div className="action-card-header">
        <span className="action-card-badge badge-specialized" style={{ color: '#0c5840', background: '#dcf0ea' }}>
          <Layers3 size={13} />
          <span>Specialized · {card.category ? card.category.charAt(0).toUpperCase() + card.category.slice(1) : 'Structured'}</span>
        </span>
        <ExternalLink size={13} className="action-card-external-icon" />
      </div>
      <h4 className="action-card-title">{card.title}</h4>
      {card.contentSnippet && (
        <p className="action-card-snippet">{card.contentSnippet}</p>
      )}
      {card.tags && card.tags.length > 0 && (
        <div className="action-card-tags">
          {card.tags.slice(0, 3).map((tag, idx) => (
            <span key={idx} className="action-card-tag">#{tag}</span>
          ))}
        </div>
      )}
    </div>
  )
}

function TemplateCard({ card }: { card: TemplateActionCard }) {
  return (
    <div className="action-card action-card-template" style={{ borderLeft: '3px solid #0e6a4d' }}>
      <div className="action-card-header">
        <span className="action-card-badge badge-template" style={{ color: '#0a4b37', background: '#e6f9f3' }}>
          <SlidersHorizontal size={13} />
          <span>Template Saved</span>
        </span>
      </div>
      <h4 className="action-card-title">{card.title}</h4>
      {card.contentSnippet && (
        <p className="action-card-snippet" style={{ color: '#6b7280' }}>{card.contentSnippet}</p>
      )}
    </div>
  )
}

function GeneratedImageCard({ card, onNavigate }: { card: GeneratedImageActionCard; onNavigate?: (path: string) => void }) {
  const queryClient = useQueryClient()
  const [savedToNote, setSavedToNote] = useState(false)
  const [saving, setSaving] = useState(false)
  const imgUrl = resolveApiImageSrc(card.data?.url || (card as any).url || '')

  const handleSaveToNote = async () => {
    if (!imgUrl || saving) return
    setSaving(true)
    try {
      const title = card.title || 'Generated Image'
      const content = `<p><img src="${imgUrl}" alt="${card.data?.prompt || title}" /></p><p>${card.data?.prompt || ''}</p>`
      const note = await api.createNote({
        title,
        content,
        tags: ['image', 'ai-generated']
      })
      queryClient.invalidateQueries({ queryKey: ['notes'] })
      setSavedToNote(true)
      setTimeout(() => setSavedToNote(false), 3000)
      if (note?.id && onNavigate) {
        onNavigate(`/note/${note.id}`)
      }
    } catch (err) {
      console.error('Failed to save generated image to note:', err)
    } finally {
      setSaving(false)
    }
  }

  return (
    <div className="action-card generated-image-card" style={{ display: 'flex', flexDirection: 'column', gap: 10 }}>
      <div className="action-card-header" style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
        <div className="action-card-title-group" style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
          <ImageIcon size={16} className="action-card-icon" style={{ color: '#1f9d70' }} />
          <span className="action-card-title" style={{ fontWeight: 600 }}>{card.title || 'Generated Image'}</span>
          {card.data?.model && (
            <span
              className="action-card-badge"
              style={{
                fontSize: 11,
                padding: '2px 8px',
                borderRadius: 12,
                backgroundColor: 'rgba(31, 157, 112, 0.1)',
                color: 'var(--muse-key)',
                border: '1px solid rgba(31, 157, 112, 0.2)'
              }}
            >
              {card.data.model}
            </span>
          )}
        </div>
        <div style={{ display: 'flex', gap: 6, alignItems: 'center' }}>
          {imgUrl && (
            <a
              href={imgUrl}
              target="_blank"
              rel="noopener noreferrer"
              className="action-card-btn"
              title="Open full size in new tab"
              style={{
                display: 'inline-flex',
                alignItems: 'center',
                gap: 4,
                fontSize: 12,
                padding: '4px 10px',
                borderRadius: 6,
                textDecoration: 'none',
                color: 'inherit',
                border: '1px solid var(--border, #cbd5e1)'
              }}
            >
              <ExternalLink size={12} />
              <span>View</span>
            </a>
          )}
          <button
            type="button"
            className="action-card-btn"
            onClick={handleSaveToNote}
            disabled={saving || !imgUrl}
            title="Save as a new note in Muse"
            style={{
              display: 'inline-flex',
              alignItems: 'center',
              gap: 4,
              fontSize: 12,
              padding: '4px 10px',
              borderRadius: 6,
              cursor: saving ? 'wait' : 'pointer',
              border: '1px solid var(--border, #cbd5e1)'
            }}
          >
            {savedToNote ? <><Check size={12} /> Saved</> : <><FileText size={12} /> Save to Note</>}
          </button>
        </div>
      </div>

      {imgUrl && (
        <div style={{ borderRadius: 8, overflow: 'hidden', border: '1px solid var(--border, #e2e8f0)', maxHeight: 320, display: 'flex', justifyContent: 'center', background: '#0000000a' }}>
          <a href={imgUrl} target="_blank" rel="noopener noreferrer" style={{ display: 'block', maxWidth: '100%' }}>
            <img
              src={imgUrl}
              alt={card.data?.prompt || card.title}
              style={{ maxWidth: '100%', maxHeight: 320, objectFit: 'contain', display: 'block' }}
              loading="lazy"
            />
          </a>
        </div>
      )}

      {card.data?.prompt && (
        <p style={{ margin: 0, fontSize: 12, fontStyle: 'italic', color: 'var(--text-secondary, #64748b)' }}>
          "{card.data.prompt}"
        </p>
      )}
    </div>
  )
}


