import { useState } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useNavigate } from 'react-router-dom'
import { ArrowLeft, PenTool, Plus, RotateCcw, Trash2 } from 'lucide-react'
import '@fontsource/patrick-hand/latin.css'
import { api } from '../services/api'
import { boundsOf } from '../services/board/geometry'
import type { Board } from '../services/board/types'
import { ElementView } from '../components/board/ElementView'
import { ConfirmModal } from '../components/ConfirmModal'
import '../components/board/board.css'

function Preview({ board }: { board: Board }) {
  const area = boundsOf(board.elements)
  if (!area) return <div className="board-preview"><PenTool size={26}/></div>
  const pad = Math.max(area.w, area.h) * 0.05 + 10
  return <div className="board-preview"><svg viewBox={`${area.x - pad} ${area.y - pad} ${area.w + pad * 2} ${area.h + pad * 2}`} aria-hidden="true">{board.elements.slice(0, 250).map(element => <ElementView key={element.id} element={element}/>)}</svg></div>
}

export default function BoardsPage({ onToast }: { onToast: (message: string | { message: string; action?: { label: string; onClick: () => void } }) => void }) {
  const navigate = useNavigate()
  const queryClient = useQueryClient()
  const [scope, setScope] = useState<'all' | 'trash'>('all')
  const [deleting, setDeleting] = useState<Board | null>(null)
  const { data: boards = [], isLoading, error } = useQuery({ queryKey: ['boards', scope], queryFn: () => api.listBoards(scope), refetchInterval: 10_000 })
  const refresh = () => { void queryClient.invalidateQueries({ queryKey: ['boards'] }); void queryClient.invalidateQueries({ queryKey: ['links'] }) }
  const failed = (problem: unknown) => onToast(problem instanceof Error ? problem.message : 'That did not work.')
  const create = useMutation({ mutationFn: () => api.createBoard(), onSuccess: board => { refresh(); navigate(`/board/${board.id}`) }, onError: failed })
  const restore = (board: Board) => api.restoreBoard(board.id).then(refresh, failed)
  const trash = (board: Board) => api.trashBoard(board.id).then(() => { refresh(); onToast({ message: 'Board moved to trash.', action: { label: 'Undo', onClick: () => void restore(board) } }) }, failed)

  return <div className="boards-page">
    <header className="tasks-topbar">
      <div className="tasks-top-left"><button className="back-btn" onClick={() => navigate('/')} title="Back to Notes"><ArrowLeft size={18}/></button><h2>Boards</h2></div>
      <div className="boards-actions">
        <button onClick={() => setScope(scope === 'all' ? 'trash' : 'all')}>{scope === 'all' ? <><Trash2 size={15}/> Trash</> : 'All boards'}</button>
        <button className="boards-new" disabled={create.isPending} onClick={() => create.mutate()}><Plus size={16}/> New board</button>
      </div>
    </header>
    {error ? <p className="boards-message" role="alert">{error instanceof Error ? error.message : 'The boards could not be loaded.'}</p>
      : !isLoading && !boards.length ? <div className="boards-message"><PenTool size={28}/><h3>{scope === 'trash' ? 'The trash is empty' : 'No boards yet'}</h3>{scope === 'all' && <><p>Sketch a plan, map an idea, and put your notes, tasks and events on it.</p><p>You can also ask Bip: “Draw how my project fits together.”</p></>}</div>
      : <div className="boards-grid">{boards.map(board => <article key={board.id}>
          <button className="boards-open" onClick={() => navigate(`/board/${board.id}`)}><Preview board={board}/><strong>{board.title || 'Untitled board'}</strong><small>{new Date(board.updated_at).toLocaleDateString(undefined, { day: 'numeric', month: 'short', year: 'numeric' })}</small></button>
          <div>{scope === 'trash' ? <><button title="Restore" aria-label={`Restore ${board.title || 'board'}`} onClick={() => void restore(board)}><RotateCcw size={15}/></button><button title="Delete permanently" aria-label={`Delete ${board.title || 'board'} permanently`} onClick={() => setDeleting(board)}><Trash2 size={15}/></button></> : <button title="Move to trash" aria-label={`Move ${board.title || 'board'} to trash`} onClick={() => void trash(board)}><Trash2 size={15}/></button>}</div>
        </article>)}</div>}
    <ConfirmModal isOpen={deleting !== null} title="Delete board" message={`Permanently delete “${deleting?.title || 'Untitled board'}”? This cannot be undone.`} confirmText="Delete" icon="trash" onCancel={() => setDeleting(null)} onConfirm={() => { if (deleting) void api.deleteBoard(deleting.id).then(refresh, failed); setDeleting(null) }}/>
  </div>
}
