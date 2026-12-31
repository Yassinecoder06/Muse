import { followers } from './geometry'
import type { Board, Element, Patch } from './types'

// The open board: what the server has, plus what was changed here and not yet
// saved. Several people and agents can draw on it at once; everyone sends only
// the elements they changed, so nobody undoes anybody else's work.

type Change = Map<string, { before: Element | null; after: Element | null }>
export type SaveState = 'saved' | 'saving' | 'failed'
export type BoardApi = {
  getBoard(id: string, since?: number): Promise<Board | undefined>
  patchBoard(id: string, patch: Patch, leaving?: boolean): Promise<{ revision: number }>
}

const patchOf = (dirty: Map<string, Element | null>): Patch => ({
  put: [...dirty.values()].filter((element): element is Element => element !== null),
  remove: [...dirty].filter(([, element]) => element === null).map(([id]) => id)
})

export class BoardStore {
  private base = new Map<string, Element>()
  private dirty = new Map<string, Element | null>()
  private revision = -1
  private undoStack: Change[] = []
  private redoStack: Change[] = []
  private gesture: Change | null = null
  private busy = false
  private scheduled = false
  private listeners = new Set<() => void>()
  private view: Element[] = []
  title = ''
  trashed = false
  loaded = false
  state: SaveState = 'saved'

  constructor(readonly id: string, private api: BoardApi, private saveSoon: (run: () => void) => void = run => { setTimeout(run, 450) }) {}

  subscribe = (listener: () => void) => { this.listeners.add(listener); return () => { this.listeners.delete(listener) } }
  /** Back to front. The same array until something changes. */
  elements = () => this.view
  get = (id: string) => this.dirty.has(id) ? this.dirty.get(id) ?? null : this.base.get(id) ?? null
  get canUndo() { return this.undoStack.length > 0 }
  get canRedo() { return this.redoStack.length > 0 }

  private schedule() {
    if (this.scheduled) return
    this.scheduled = true
    this.saveSoon(() => { this.scheduled = false; void this.save() })
  }

  private emit() {
    const all = new Map(this.base)
    for (const [id, element] of this.dirty) if (element) all.set(id, element); else all.delete(id)
    this.view = [...all.values()].sort((a, b) => a.z - b.z)
    for (const listener of this.listeners) listener()
  }

  receive(board: Board) {
    if (board.revision < this.revision) return // an old answer that came late
    this.title = board.title; this.trashed = Boolean(board.deleted_at)
    this.revision = board.revision
    // Elements that did not change stay the same objects, so they are not drawn again.
    this.base = new Map(board.elements.map(element => {
      const known = this.base.get(element.id)
      return [element.id, known && JSON.stringify(known) === JSON.stringify(element) ? known : element]
    }))
    this.loaded = true
    this.emit()
  }

  async poll() {
    if (this.busy) return
    const board = await this.api.getBoard(this.id, this.loaded ? this.revision : undefined)
    if (board) this.receive(board)
    if (this.dirty.size) await this.save()
  }

  /** Everything until `end` becomes one step to undo. */
  begin() { this.gesture = new Map() }
  end() {
    const change = this.gesture
    this.gesture = null
    if (change) this.remember(change)
    this.schedule()
  }
  /** Puts back what the running gesture did. */
  cancel() {
    const change = this.gesture
    this.gesture = null
    if (change?.size) this.write([...change].map(([id, { before }]) => [id, before]))
  }

  private remember(change: Change) {
    for (const [id, { before, after }] of change) if (before === after) change.delete(id)
    if (!change.size) return
    this.undoStack.push(change)
    if (this.undoStack.length > 200) this.undoStack.shift()
    this.redoStack = []
  }

  change(put: Element[], remove: string[] = []) {
    const touched = new Map<string, Element | null>([...put.map(element => [element.id, element] as const), ...remove.map(id => [id, null] as const)])
    const now = this.view.flatMap(element => touched.has(element.id) ? [] : [element]).concat(put)
    for (const line of followers(now, new Set(touched.keys()))) touched.set(line.id, line)
    const change: Change = this.gesture ?? new Map()
    for (const [id, after] of touched) change.set(id, { before: change.has(id) ? change.get(id)!.before : this.get(id), after })
    if (!this.gesture) this.remember(change)
    this.write([...touched])
  }

  private write(entries: (readonly [string, Element | null])[]) {
    for (const [id, element] of entries) this.dirty.set(id, element)
    this.emit()
    this.schedule()
  }

  undo() { this.step(this.undoStack, this.redoStack, 'before') }
  redo() { this.step(this.redoStack, this.undoStack, 'after') }
  private step(from: Change[], to: Change[], side: 'before' | 'after') {
    if (this.gesture) return
    const change = from.pop()
    if (!change) return
    to.push(change)
    this.write([...change].map(([id, sides]) => [id, sides[side]]))
  }

  async save() {
    if (this.busy || this.gesture || !this.dirty.size || !this.loaded) return // a gesture is saved once it ends
    this.busy = true
    const sent = new Map(this.dirty)
    this.state = 'saving'
    for (const listener of this.listeners) listener()
    try {
      const { revision } = await this.api.patchBoard(this.id, patchOf(sent))
      for (const [id, element] of sent) {
        if (element) this.base.set(id, element); else this.base.delete(id)
        if (this.dirty.get(id) === element) this.dirty.delete(id)
      }
      // More than one step ahead: someone else drew too, the next poll brings it.
      if (revision === this.revision + 1) this.revision = revision
      this.state = 'saved'
    } catch {
      this.state = 'failed' // stays dirty; the next poll tries again
    } finally {
      this.busy = false
      this.emit()
    }
    if (this.state === 'saved' && this.dirty.size) this.schedule()
  }

  /** Last chance when the page closes. */
  flush() { if (this.dirty.size && this.loaded) void this.api.patchBoard(this.id, patchOf(this.dirty), true).catch(() => {}) }
}
