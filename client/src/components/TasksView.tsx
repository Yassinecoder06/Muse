import { useState, useEffect, useRef } from 'react'
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import { useSearchParams } from 'react-router-dom'
import { ArrowLeft, Check, CheckSquare, ChevronRight, Plus, Repeat, Trash2 } from 'lucide-react'
import { api } from '../services/api'
import { describeRepeat, localDateKey, withDoneDays } from '../services/reminders'
import { ConfirmModal } from './ConfirmModal'
import { LinksPanel } from './LinksPanel'
import { ReminderPicker } from './ReminderPicker'
import type { Task } from '../types'

export function TasksView({ onBack }: { onBack: () => void }) {
  const [params] = useSearchParams() // a link to one task opens its day
  const queryClient = useQueryClient()
  const todayStr = localDateKey() // local day; toISOString() is the UTC day
  const [selectedDay, setSelectedDay] = useState(params.get('day') || todayStr)
  useEffect(() => { const day = params.get('day'); if (day) setSelectedDay(day) }, [params])
  const [newTaskText, setNewTaskText] = useState('')
  const [newTaskPriority, setNewTaskPriority] = useState<'low' | 'medium' | 'high'>('medium')
  const [newTaskTime, setNewTaskTime] = useState('')

  const { data: tasks = [], isLoading } = useQuery({
    queryKey: ['all-tasks'],
    queryFn: () => api.listTasks()
  })
  const allTasks = withDoneDays(tasks)

  const createTask = useMutation({
    mutationFn: (data: Parameters<typeof api.createTask>[0]) => api.createTask(data),
    onSuccess: () => {
      setNewTaskText('')
      setNewTaskTime('')
      queryClient.invalidateQueries({ queryKey: ['all-tasks'] })
    }
  })

  const toggleTask = useMutation({
    mutationFn: (task: Task) =>
      api.updateTask(task.id, { completed: !task.completed, ...(task.repeat && task.due_date ? { done_for: task.due_date } : {}) }),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['all-tasks'] })
    }
  })

  const saveReminder = (id: string, patch: Partial<Task>) =>
    api.updateTask(id, patch).then(() => queryClient.invalidateQueries({ queryKey: ['all-tasks'] }))

  const [confirmDelete, setConfirmDelete] = useState<Task | null>(null)
  const [deletedTaskUndo, setDeletedTaskUndo] = useState<{ id: string; text: string; task: Task } | null>(null)
  const undoTimerRef = useRef<any>(null)

  useEffect(() => {
    return () => {
      if (undoTimerRef.current) {
        clearTimeout(undoTimerRef.current)
      }
    }
  }, [])

  const deleteTask = useMutation({
    mutationFn: (id: string) => api.deleteTask(id),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['all-tasks'] })
    }
  })

  const handleDeleteTaskWithUndo = (task: Task) => {
    if (undoTimerRef.current) {
      clearTimeout(undoTimerRef.current)
    }
    deleteTask.mutate(task.id)
    setDeletedTaskUndo({ id: task.id, text: task.text, task })

    // Auto-dismiss undo bar after 10 seconds
    undoTimerRef.current = setTimeout(() => {
      setDeletedTaskUndo(null)
      undoTimerRef.current = null
    }, 10000)
  }

  const handleUndoTask = async () => {
    if (undoTimerRef.current) {
      clearTimeout(undoTimerRef.current)
      undoTimerRef.current = null
    }
    if (deletedTaskUndo) {
      const { task } = deletedTaskUndo
      await createTask.mutateAsync({
        text: task.text,
        due_date: task.due_date ?? null,
        due_time: task.due_time ?? null,
        priority: task.priority || 'medium',
        note_id: task.note_id,
        reminder_ring: task.reminder_ring,
        ...(typeof task.reminder_minutes_before === 'number' ? { reminder_minutes_before: task.reminder_minutes_before } : { reminder_at: task.reminder_at ?? null }),
        repeat: task.repeat ?? null
      })
      setDeletedTaskUndo(null)
    }
  }

  const handleAddTask = (e: React.FormEvent) => {
    e.preventDefault()
    if (!newTaskText.trim()) return
    createTask.mutate({
      text: newTaskText.trim(),
      due_date: selectedDay === 'unscheduled' ? null : selectedDay,
      due_time: newTaskTime || null,
      priority: newTaskPriority
    })
  }

  // Generate 14 day rows starting from 2 days ago up to next 12 days
  const dayRows: { dateStr: string; label: string; isToday: boolean; count: number; completedCount: number }[] = []
  const startDate = new Date()
  startDate.setDate(startDate.getDate() - 1) // Yesterday

  for (let i = 0; i < 14; i++) {
    const d = new Date(startDate)
    d.setDate(d.getDate() + i)
    const iso = localDateKey(d)
    const isToday = iso === todayStr
    const isYesterday = i === 0
    const isTomorrow = i === 2

    let label = d.toLocaleDateString(undefined, { weekday: 'short', month: 'short', day: 'numeric' })
    if (isToday) label = `Today · ${d.toLocaleDateString(undefined, { month: 'short', day: 'numeric' })}`
    if (isTomorrow) label = `Tomorrow · ${d.toLocaleDateString(undefined, { month: 'short', day: 'numeric' })}`
    if (isYesterday) label = `Yesterday · ${d.toLocaleDateString(undefined, { month: 'short', day: 'numeric' })}`

    const tasksForDay = allTasks.filter(t => t.due_date === iso)
    const completedForDay = tasksForDay.filter(t => t.completed).length

    dayRows.push({
      dateStr: iso,
      label,
      isToday,
      count: tasksForDay.length,
      completedCount: completedForDay
    })
  }

  // Also include "No date" row
  const unscheduledTasks = allTasks.filter(t => !t.due_date)
  // A day further away than the list, opened by a link.
  const otherDay = selectedDay !== 'unscheduled' && !dayRows.some(row => row.dateStr === selectedDay)
  const activeDayTasks = selectedDay === 'unscheduled'
    ? unscheduledTasks
    : allTasks.filter(t => t.due_date === selectedDay)

  return (
    <div className="tasks-page">
      <header className="tasks-topbar">
        <div className="tasks-top-left">
          <button className="back-btn" onClick={onBack} title="Back to Notes">
            <ArrowLeft size={18} />
          </button>
          <h2>Tasks Table</h2>
        </div>
        <div className="tasks-summary-pill">
          <CheckSquare size={16} />
          <span>{allTasks.filter(t => t.completed).length} / {allTasks.length} Completed</span>
        </div>
      </header>

      <div className="tasks-layout-grid">
        {/* Left Side: Days as Rows */}
        <section className="days-column-card">
          <header className="days-column-header">
            <h3>Schedule by Day</h3>
            <small>Select a day to view and add tasks</small>
          </header>

          <div className="days-rows-list">
            {dayRows.map(row => {
              const isSelected = selectedDay === row.dateStr
              return (
                <div
                  key={row.dateStr}
                  className={`day-row-item ${isSelected ? 'active' : ''} ${row.isToday ? 'is-today' : ''}`}
                  onClick={() => setSelectedDay(row.dateStr)}
                >
                  <div className="day-row-info">
                    <span className="day-row-label">{row.label}</span>
                  </div>
                  <div className="day-row-metrics">
                    {row.count > 0 ? (
                      <span className={`task-badge ${row.completedCount === row.count ? 'all-done' : ''}`}>
                        {row.completedCount}/{row.count}
                      </span>
                    ) : (
                      <span className="task-badge-empty">—</span>
                    )}
                    <ChevronRight size={14} className="row-arrow" />
                  </div>
                </div>
              )
            })}

            {otherDay && <div className="day-row-item active"><div className="day-row-info"><span className="day-row-label">{new Date(`${selectedDay}T00:00:00`).toLocaleDateString(undefined, { weekday: 'short', month: 'short', day: 'numeric', year: 'numeric' })}</span></div></div>}

            {/* Unscheduled Row */}
            <div
              className={`day-row-item ${selectedDay === 'unscheduled' ? 'active' : ''}`}
              onClick={() => setSelectedDay('unscheduled')}
            >
              <div className="day-row-info">
                <span className="day-row-label">No Due Date (Anytime)</span>
              </div>
              <div className="day-row-metrics">
                {unscheduledTasks.length > 0 ? (
                  <span className="task-badge">{unscheduledTasks.length}</span>
                ) : (
                  <span className="task-badge-empty">—</span>
                )}
                <ChevronRight size={14} className="row-arrow" />
              </div>
            </div>
          </div>
        </section>

        {/* Right Side: Tasks Table for Selected Day */}
        <section className="day-tasks-table-card">
          <header className="day-tasks-header">
            <div>
              <h3>
                {selectedDay === 'unscheduled'
                  ? 'Unscheduled Tasks'
                  : new Date(selectedDay + 'T00:00:00').toLocaleDateString(undefined, { weekday: 'long', month: 'long', day: 'numeric', year: 'numeric' })}
              </h3>
              <small>{activeDayTasks.length} task{activeDayTasks.length === 1 ? '' : 's'} assigned to this day</small>
            </div>
          </header>

          {/* Quick Add Task Input for Selected Day */}
          <form onSubmit={handleAddTask} className="add-task-form">
            <input
              type="text"
              placeholder={`+ Add a task for ${selectedDay === 'unscheduled' ? 'anytime' : 'this day'}...`}
              value={newTaskText}
              onChange={e => setNewTaskText(e.target.value)}
              disabled={createTask.isPending}
            />
            <input
              type="time"
              className="task-time-input"
              value={newTaskTime}
              onChange={e => setNewTaskTime(e.target.value)}
              title="Due time (optional)"
              disabled={selectedDay === 'unscheduled'}
            />
            <select
              value={newTaskPriority}
              onChange={e => setNewTaskPriority(e.target.value as any)}
              className="priority-select"
            >
              <option value="low">Low</option>
              <option value="medium">Medium</option>
              <option value="high">High</option>
            </select>
            <button type="submit" disabled={createTask.isPending || !newTaskText.trim()}>
              <Plus size={16} /> Add
            </button>
          </form>

          {/* Tasks Table */}
          <div className="tasks-table-wrapper">
            {isLoading ? (
              <p className="table-loading">Loading tasks…</p>
            ) : activeDayTasks.length === 0 ? (
              <div className="tasks-empty-state">
                <CheckSquare size={32} />
                <p>No tasks for this day yet.</p>
                <small>Type a task above to schedule it for this day.</small>
              </div>
            ) : (
              <table className="tasks-table">
                <thead>
                  <tr>
                    <th style={{ width: 44 }}>Done</th>
                    <th>Task</th>
                    <th style={{ width: 100 }}>Priority</th>
                    <th style={{ width: 150 }}>Reminder</th>
                    <th style={{ width: 230 }}>Connected to</th>
                    <th style={{ width: 60 }}>Action</th>
                  </tr>
                </thead>
                <tbody>
                  {activeDayTasks.map(task => (
                    <tr key={`${task.id}-${task.due_date}`} className={`${task.completed ? 'task-done' : ''}${task.id === params.get('task') ? ' task-found' : ''}`}>
                      <td className="cell-checkbox">
                        <button
                          className={`task-checkbox ${task.completed ? 'checked' : ''}`}
                          onClick={() => toggleTask.mutate(task)}
                          title={task.completed ? 'Mark incomplete' : 'Mark complete'}
                        >
                          {task.completed && <Check size={13} />}
                        </button>
                      </td>
                      <td className="cell-text">
                        <span>{task.text}</span>
                        {task.due_time && <small className="task-due-time">{task.due_time.slice(0, 5)}</small>}
                        {task.repeat && <small className="task-due-time"><Repeat size={11} /> {describeRepeat(task.repeat)}</small>}
                      </td>
                      <td className="cell-priority">
                        <span className={`priority-tag priority-${task.priority || 'medium'}`}>
                          {task.priority || 'medium'}
                        </span>
                      </td>
                      <td className="cell-reminder">
                        {!task.completed && <ReminderPicker task={task} onSave={patch => saveReminder(task.id, patch)} />}
                      </td>
                      <td className="cell-note">
                        <LinksPanel compact of={{ kind: 'task', id: task.id }} text={task.text}/>
                      </td>
                      <td className="cell-actions">
                        <button
                          className="delete-task-btn"
                          onClick={() => task.repeat ? setConfirmDelete(task) : handleDeleteTaskWithUndo(task)}
                          title="Delete task"
                        >
                          <Trash2 size={14} />
                        </button>
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            )}
          </div>
        </section>
      </div>

      <ConfirmModal
        isOpen={confirmDelete !== null}
        title="Delete repeating task?"
        message={`“${confirmDelete?.text}” will be deleted with every time it repeats.`}
        confirmText="Delete"
        icon="trash"
        onCancel={() => setConfirmDelete(null)}
        onConfirm={() => { if (confirmDelete) handleDeleteTaskWithUndo(tasks.find(task => task.id === confirmDelete.id) ?? confirmDelete); setConfirmDelete(null) }}
      />

      {deletedTaskUndo && (
        <div className="task-undo-bar">
          <span className="task-undo-text">Task "{deletedTaskUndo.text}" deleted</span>
          <button className="task-undo-btn" onClick={handleUndoTask}>
            Undo
          </button>
          <button
            className="task-undo-close"
            onClick={() => setDeletedTaskUndo(null)}
            title="Dismiss"
          >
            ✕
          </button>
        </div>
      )}
    </div>
  )
}
