import { useEffect, useState } from 'react'
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import { useNavigate, useSearchParams } from 'react-router-dom'
import { ArrowLeft, Bell, Calendar as CalendarIcon, ChevronLeft, ChevronRight, Clock, MapPin, Plus, Repeat, Sparkles, Trash2, FileText, X } from 'lucide-react'
import { api } from '../services/api'
import type { CalendarEvent } from '../types'
import { RingToggle } from './ReminderPicker'
import { REMINDER_PRESETS, describeMinutes, describeReminder } from '../services/reminders'
import { ConfirmModal } from './ConfirmModal'
import { LinksPanel } from './LinksPanel'
import { RepeatPicker } from './RepeatPicker'

const NO_REMINDER = 'none'
const eventReminderLabel = (minutes: number) => minutes === 0 ? 'When it starts' : describeMinutes(minutes)

/** `minutes` before the start; null = none. `exact` labels a reminder set at a fixed time. */
function EventReminderSelect({ minutes, exact, onChange }: { minutes: number | null; exact?: string | null; onChange: (minutes: number | null) => void }) {
  const options = REMINDER_PRESETS.map(preset => preset.minutes)
  if (minutes !== null && !options.includes(minutes)) options.push(minutes)
  return (
    <select
      className="setting-select"
      aria-label="Reminder"
      value={minutes !== null ? String(minutes) : exact ? 'exact' : NO_REMINDER}
      onChange={event => {
        const value = event.target.value
        if (value === 'exact') return
        onChange(value === NO_REMINDER ? null : Number(value))
        // Ask once, from this click, so alarms can also show outside the tab.
        if (value !== NO_REMINDER && 'Notification' in window && Notification.permission === 'default') void Notification.requestPermission()
      }}
    >
      <option value={NO_REMINDER}>No reminder</option>
      {exact && <option value="exact">{exact}</option>}
      {options.sort((a, b) => a - b).map(value => <option key={value} value={String(value)}>{eventReminderLabel(value)}</option>)}
    </select>
  )
}

export function toDateKey(date: Date): string {
  const y = date.getFullYear()
  const m = String(date.getMonth() + 1).padStart(2, '0')
  const d = String(date.getDate()).padStart(2, '0')
  return `${y}-${m}-${d}`
}

export function getEventDateKey(iso: string): string {
  try {
    const d = new Date(iso)
    if (isNaN(d.getTime())) return ''
    return toDateKey(d)
  } catch {
    return ''
  }
}

export function CalendarView({ onBack }: { onBack: () => void }) {
  const navigate = useNavigate()
  const queryClient = useQueryClient()
  const [currentDate, setCurrentDate] = useState(() => new Date())
  const [selectedDate, setSelectedDate] = useState(() => new Date())
  // A link to a day or an event opens that day.
  const [params] = useSearchParams()
  useEffect(() => {
    const day = params.get('day'), date = day && /^\d{4}-\d{2}-\d{2}$/.test(day) ? new Date(`${day}T12:00:00`) : null
    if (date && !isNaN(date.getTime())) { setCurrentDate(date); setSelectedDate(date) }
  }, [params])
  const [prompt, setPrompt] = useState('')
  const [quickAddError, setQuickAddError] = useState('')
  const [manualModal, setManualModal] = useState(false)
  const [manualTitle, setManualTitle] = useState('')
  const [manualTime, setManualTime] = useState('10:00')
  const [manualDuration, setManualDuration] = useState('60')
  const [manualLocation, setManualLocation] = useState('')
  const [manualReminder, setManualReminder] = useState<number | null>(null)
  const [manualRing, setManualRing] = useState(false)
  const [manualRepeat, setManualRepeat] = useState<string | null>(null)
  const [confirmDelete, setConfirmDelete] = useState<CalendarEvent | null>(null)

  const year = currentDate.getFullYear()
  const month = currentDate.getMonth()

  // First day of month & days in month
  const firstDayIndex = new Date(year, month, 1).getDay()
  const daysInMonth = new Date(year, month + 1, 0).getDate()

  // Fetch events for current month (with buffer)
  const fromIso = new Date(year, month, 1 - 7).toISOString()
  const toIso = new Date(year, month + 1, 7).toISOString()

  const { data: events = [], isLoading } = useQuery({
    queryKey: ['calendar-events', year, month],
    queryFn: () => api.listEvents(fromIso, toIso)
  })

  const quickAdd = useMutation({
    mutationFn: (text: string) => {
      // Use noon on selectedDate to ensure safe timezone reference
      const refDate = new Date(
        selectedDate.getFullYear(),
        selectedDate.getMonth(),
        selectedDate.getDate(),
        12,
        0,
        0
      )
      return api.quickAddEvent(text, refDate.toISOString())
    },
    onSuccess: (newEvent) => {
      setPrompt('')
      setQuickAddError('')
      queryClient.invalidateQueries({ queryKey: ['calendar-events'] })
      if (newEvent?.start_time) {
        setSelectedDate(new Date(newEvent.start_time))
      }
    },
    onError: (err) => {
      setQuickAddError(err instanceof Error ? err.message : 'Could not add event')
    }
  })

  const createManual = useMutation({
    mutationFn: (data: Partial<CalendarEvent>) => api.createEvent(data),
    onSuccess: (newEvent) => {
      setManualModal(false)
      setManualTitle('')
      setManualReminder(null)
      setManualRing(false)
      setManualRepeat(null)
      queryClient.invalidateQueries({ queryKey: ['calendar-events'] })
      if (newEvent?.start_time) {
        setSelectedDate(new Date(newEvent.start_time))
      }
    }
  })

  const saveReminder = useMutation({
    mutationFn: ({ id, patch }: { id: string; patch: Pick<CalendarEvent, 'reminder_minutes_before' | 'reminder_ring' | 'repeat'> }) => api.updateEvent(id, patch),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['calendar-events'] })
      queryClient.invalidateQueries({ queryKey: ['alarm-events'] })
    }
  })

  const deleteEvent = useMutation({
    mutationFn: (id: string) => api.deleteEvent(id),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['calendar-events'] })
      queryClient.invalidateQueries({ queryKey: ['alarm-events'] })
    }
  })

  const prevMonth = () => setCurrentDate(new Date(year, month - 1, 1))
  const nextMonth = () => setCurrentDate(new Date(year, month + 1, 1))
  const goToday = () => {
    const today = new Date()
    setCurrentDate(today)
    setSelectedDate(today)
  }

  const selectedDateKey = toDateKey(selectedDate)
  const todayKey = toDateKey(new Date())
  const dayEvents = events.filter(e => getEventDateKey(e.start_time) === selectedDateKey)

  const handleQuickAdd = (e: React.FormEvent) => {
    e.preventDefault()
    if (!prompt.trim()) return
    quickAdd.mutate(prompt.trim())
  }

  const handleCreateManual = (e: React.FormEvent) => {
    e.preventDefault()
    if (!manualTitle.trim()) return
    const [hours, mins] = manualTime.split(':').map(Number)
    const start = new Date(
      selectedDate.getFullYear(),
      selectedDate.getMonth(),
      selectedDate.getDate(),
      isNaN(hours) ? 10 : hours,
      isNaN(mins) ? 0 : mins,
      0,
      0
    )
    const end = new Date(start.getTime() + Number(manualDuration || 60) * 60 * 1000)

    createManual.mutate({
      title: manualTitle.trim(),
      start_time: start.toISOString(),
      end_time: end.toISOString(),
      all_day: false,
      location: manualLocation.trim(),
      reminder_minutes_before: manualReminder,
      reminder_ring: manualRing && manualReminder !== null,
      repeat: manualRepeat
    })
  }

  const createEventScratchpad = async (event: CalendarEvent) => {
    const note = await api.createNote({
      title: `${event.title} - Notes`,
      content: `<p><strong>Event:</strong> ${event.title}</p><p><strong>When:</strong> ${new Date(event.start_time).toLocaleString()}</p>${event.location ? `<p><strong>Location:</strong> ${event.location}</p>` : ''}<hr/><p>Write your thoughts and logs here...</p>`
    })
    await api.updateEvent(event.id, { note_id: note.id })
    queryClient.invalidateQueries({ queryKey: ['calendar-events'] })
    navigate(`/note/${note.id}`)
  }

  return (
    <div className="calendar-page">
      <header className="calendar-topbar">
        <div className="calendar-top-left">
          <button className="back-btn" onClick={onBack} title="Back to Notes">
            <ArrowLeft size={18} />
          </button>
          <h2>Calendar</h2>
        </div>
        <div className="calendar-month-controls">
          <button onClick={prevMonth} title="Previous Month"><ChevronLeft size={18} /></button>
          <span className="month-label">
            {currentDate.toLocaleDateString(undefined, { month: 'long', year: 'numeric' })}
          </span>
          <button onClick={nextMonth} title="Next Month"><ChevronRight size={18} /></button>
          <button className="today-btn" onClick={goToday}>Today</button>
        </div>
        <button className="add-event-btn" onClick={() => setManualModal(true)}>
          <Plus size={16} /> New Event
        </button>
      </header>

      {/* Natural Language Prompt Input */}
      <section className="nl-prompt-container">
        <form onSubmit={handleQuickAdd} className="nl-prompt-form">
          <Sparkles size={18} className="sparkle-icon" />
          <input
            type="text"
            value={prompt}
            onChange={(e) => setPrompt(e.target.value)}
            placeholder="Write a prompt e.g. 'going to the gym at 20h pm tomorrow' or 'Team sync on Friday 10am'..."
            disabled={quickAdd.isPending}
          />
          <button type="submit" disabled={quickAdd.isPending || !prompt.trim()}>
            {quickAdd.isPending ? 'Scheduling…' : 'Schedule'}
          </button>
        </form>
        {quickAddError && <p className="nl-error">{quickAddError}</p>}
        <div className="nl-prompt-suggestions">
          <span className="suggestion-label">Quick suggestions:</span>
          {[
            'Gym at 20h tonight',
            'Friend passing by at 18h to talk project',
            'Team sync Friday at 10am',
            'Dinner before gym at 19h'
          ].map((sug) => (
            <button
              key={sug}
              type="button"
              className="suggestion-pill"
              onClick={() => setPrompt(sug)}
            >
              {sug}
            </button>
          ))}
        </div>
      </section>

      <div className="calendar-main-grid">
        {/* Month View Table */}
        <section className="calendar-grid-card">
          <div className="weekdays-row">
            {['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'].map(day => (
              <div key={day} className="weekday-cell">{day}</div>
            ))}
          </div>

          <div className="days-grid">
            {/* Blank padding cells before 1st of month */}
            {Array.from({ length: firstDayIndex }).map((_, i) => (
              <div key={`blank-${i}`} className="day-cell day-cell-empty" />
            ))}

            {/* Days of current month */}
            {Array.from({ length: daysInMonth }).map((_, i) => {
              const dayNum = i + 1
              const cellDate = new Date(year, month, dayNum, 12, 0, 0)
              const cellKey = toDateKey(cellDate)
              const isSelected = cellKey === selectedDateKey
              const isToday = cellKey === todayKey
              const cellEvents = events.filter(e => getEventDateKey(e.start_time) === cellKey)

              return (
                <div
                  key={dayNum}
                  className={`day-cell ${isSelected ? 'selected' : ''} ${isToday ? 'today' : ''}`}
                  onClick={() => setSelectedDate(cellDate)}
                >
                  <div className="day-cell-header">
                    <span className="day-number">{dayNum}</span>
                    {cellEvents.length > 0 && <span className="event-count-badge">{cellEvents.length}</span>}
                  </div>
                  <div className="day-cell-events">
                    {cellEvents.slice(0, 2).map(event => (
                      <div key={event.id} className="event-pill" title={event.title}>
                        <span className="pill-dot" />
                        <span className="pill-title">{event.title}</span>
                      </div>
                    ))}
                    {cellEvents.length > 2 && (
                      <span className="more-pill">+{cellEvents.length - 2} more</span>
                    )}
                  </div>
                </div>
              )
            })}
          </div>
        </section>

        {/* Selected Day Agenda Drawer */}
        <aside className="calendar-day-agenda">
          <header className="agenda-header">
            <div>
              <h3>{selectedDate.toLocaleDateString(undefined, { weekday: 'long' })}</h3>
              <p>{selectedDate.toLocaleDateString(undefined, { month: 'long', day: 'numeric', year: 'numeric' })}</p>
            </div>
            <button className="small-add-btn" onClick={() => setManualModal(true)} title="Add event for this day">
              <Plus size={16} />
            </button>
          </header>

          <LinksPanel compact of={{ kind: 'day', id: selectedDateKey }} />

          <div className="agenda-events-list">
            {isLoading ? (
              <p className="agenda-empty">Loading events…</p>
            ) : dayEvents.length === 0 ? (
              <div className="agenda-empty-state">
                <CalendarIcon size={28} />
                <p>No events scheduled for this day.</p>
                <small>Use the prompt bar above or click + to add an event.</small>
              </div>
            ) : (
              dayEvents.map(event => {
                const startTimeStr = new Date(event.start_time).toLocaleTimeString(undefined, { hour: '2-digit', minute: '2-digit' })
                const endTimeStr = event.end_time ? new Date(event.end_time).toLocaleTimeString(undefined, { hour: '2-digit', minute: '2-digit' }) : null

                return (
                  <article key={event.id} className={`agenda-event-card${event.id === params.get('event') ? ' task-found' : ''}`}>
                    <div className="agenda-card-top">
                      <div className="event-time">
                        <Clock size={14} />
                        <span>{event.all_day ? 'All day' : `${startTimeStr}${endTimeStr ? ` - ${endTimeStr}` : ''}`}</span>
                      </div>
                      <button
                        className="delete-event-btn"
                        onClick={() => event.repeat ? setConfirmDelete(event) : deleteEvent.mutate(event.id)}
                        title="Delete event"
                      >
                        <Trash2 size={14} />
                      </button>
                    </div>

                    <h4>{event.title}</h4>
                    {event.location && (
                      <p className="event-location"><MapPin size={13} /> {event.location}</p>
                    )}

                    <p className="event-location">
                      <Bell size={13} />
                      <EventReminderSelect
                        minutes={event.reminder_minutes_before ?? null}
                        exact={event.reminder_minutes_before == null ? describeReminder(event) : null}
                        onChange={minutes => saveReminder.mutate({ id: event.id, patch: minutes === null ? { reminder_minutes_before: null, reminder_ring: false } : { reminder_minutes_before: minutes } })}
                      />
                    </p>
                    <div className="event-location">
                      <Repeat size={13} />
                      <RepeatPicker value={event.repeat ?? null} day={new Date(event.start_time)} disabled={saveReminder.isPending} onChange={repeat => saveReminder.mutate({ id: event.id, patch: { repeat } })} />
                    </div>
                    {event.reminder_at && <RingToggle checked={Boolean(event.reminder_ring)} disabled={saveReminder.isPending} onChange={ring => saveReminder.mutate({ id: event.id, patch: { reminder_ring: ring } })} />}
                    {saveReminder.isError && saveReminder.variables?.id === event.id && <p className="nl-error" role="alert">{saveReminder.error instanceof Error ? saveReminder.error.message : 'This was not saved. Try again.'}</p>}

                    <LinksPanel compact of={{ kind: 'event', id: event.id }} text={event.title}/>
                    <div className="agenda-card-footer">
                      {!event.note_id && (
                        <button
                          className="create-scratchpad-btn"
                          onClick={() => createEventScratchpad(event)}
                        >
                          <FileText size={13} /> Open Scratchpad
                        </button>
                      )}
                    </div>
                  </article>
                )
              })
            )}
          </div>
        </aside>
      </div>

      <ConfirmModal
        isOpen={confirmDelete !== null}
        title="Delete repeating event?"
        message={`“${confirmDelete?.title}” will be deleted with every time it repeats, also the past ones.`}
        confirmText="Delete"
        icon="trash"
        onCancel={() => setConfirmDelete(null)}
        onConfirm={() => { if (confirmDelete) deleteEvent.mutate(confirmDelete.id); setConfirmDelete(null) }}
      />

      {/* Manual Event Modal */}
      {manualModal && (
        <div className="command-backdrop" onClick={() => setManualModal(false)}>
          <div className="command manual-modal" onClick={e => e.stopPropagation()}>
            <header>
              <strong>New Calendar Event</strong>
              <button onClick={() => setManualModal(false)}><X size={17} /></button>
            </header>
            <form onSubmit={handleCreateManual} className="manual-form">
              <label>
                <span>Event Title</span>
                <input
                  type="text"
                  required
                  placeholder="e.g. Gym workout, Dentist, Project sync"
                  value={manualTitle}
                  onChange={e => setManualTitle(e.target.value)}
                  autoFocus
                />
              </label>
              <div className="form-row">
                <label>
                  <span>Start Time</span>
                  <input
                    type="time"
                    value={manualTime}
                    onChange={e => setManualTime(e.target.value)}
                  />
                </label>
                <label>
                  <span>Duration (mins)</span>
                  <input
                    type="number"
                    min="15"
                    step="15"
                    value={manualDuration}
                    onChange={e => setManualDuration(e.target.value)}
                  />
                </label>
              </div>
              <label>
                <span>Location (optional)</span>
                <input
                  type="text"
                  placeholder="e.g. Golds Gym, Zoom, Room 4"
                  value={manualLocation}
                  onChange={e => setManualLocation(e.target.value)}
                />
              </label>
              <label>
                <span>Reminder</span>
                <EventReminderSelect minutes={manualReminder} onChange={setManualReminder} />
              </label>
              <div className="manual-repeat">
                <span>Repeat</span>
                <RepeatPicker value={manualRepeat} day={selectedDate} onChange={setManualRepeat} />
              </div>
              {manualReminder !== null && <RingToggle checked={manualRing} onChange={setManualRing} />}
              <div className="modal-actions">
                <button type="button" onClick={() => setManualModal(false)} className="cancel-btn">Cancel</button>
                <button type="submit" disabled={createManual.isPending || !manualTitle.trim()} className="save-btn">
                  {createManual.isPending ? 'Saving…' : 'Create Event'}
                </button>
              </div>
            </form>
          </div>
        </div>
      )}
    </div>
  )
}
