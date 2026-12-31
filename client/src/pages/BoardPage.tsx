import { useCallback, useEffect, useMemo, useReducer, useRef, useState, type ClipboardEvent as ReactClipboardEvent, type PointerEvent as ReactPointerEvent } from 'react'
import { useQuery, useQueryClient } from '@tanstack/react-query'
import { useNavigate, useParams, useSearchParams } from 'react-router-dom'
import { ArrowLeft, ArrowUpRight, BringToFront, Circle, Copy, Diamond, Download, Eraser, Group, Hand, Image as ImageIcon, Link2, Magnet, Maximize, Minus, MousePointer2, PanelRight, Pencil, Plus, Redo2, RotateCcw, SendToBack, Slash, Square, StickyNote, Trash2, Type, Undo2, Ungroup } from 'lucide-react'
import '@fontsource/patrick-hand/latin.css'
import '@fontsource/patrick-hand/latin-ext.css'
import { api } from '../services/api'
import { itemPath, refKey } from '../services/items'
import { BoardStore } from '../services/board/store'
import { HANDLES, bounds, boundsOf, boxAt, distanceToSegment, elementAt, fitTo, handlePoint, hits, inside, middle, moveBy, pullHandle, rectOf, simplify, snapAngle, snapBox, snapToGrid, stretch, toScreen, toWorld, zoomAt, GRID, type Camera, type Guide, type Handle } from '../services/board/geometry'
import { FONT, LINE_HEIGHT, fitText } from '../services/board/text'
import { COLORS, hasText, isBox, isLine, type CardElement, type CardKind, type Element, type Item, type ItemRef, type LineElement, type Point, type Rect, type ShapeElement } from '../services/board/types'
import { ElementView, fillColor, strokeColor } from '../components/board/ElementView'
import { ItemIcon, ItemPicker } from '../components/ItemPicker'
import { LinksPanel, linksKey } from '../components/LinksPanel'
import '../components/board/board.css'

type Tool = 'select' | 'hand' | 'rectangle' | 'ellipse' | 'diamond' | 'arrow' | 'line' | 'freehand' | 'text' | 'sticky' | 'eraser'
const TOOLS: { tool: Tool; name: string; key: string; icon: typeof Square }[] = [
  { tool: 'select', name: 'Select', key: 'V', icon: MousePointer2 }, { tool: 'hand', name: 'Move around', key: 'H', icon: Hand },
  { tool: 'rectangle', name: 'Rectangle', key: 'R', icon: Square }, { tool: 'diamond', name: 'Diamond', key: 'D', icon: Diamond }, { tool: 'ellipse', name: 'Ellipse', key: 'O', icon: Circle },
  { tool: 'arrow', name: 'Arrow', key: 'A', icon: ArrowUpRight }, { tool: 'line', name: 'Line', key: 'L', icon: Slash }, { tool: 'freehand', name: 'Pen', key: 'P', icon: Pencil },
  { tool: 'text', name: 'Text', key: 'T', icon: Type }, { tool: 'sticky', name: 'Sticky note', key: 'S', icon: StickyNote }, { tool: 'eraser', name: 'Eraser', key: 'E', icon: Eraser }
]
type Style = { stroke: string; fill: string | null; width: number; rough: number; size: number }
type Gesture =
  | { kind: 'pan'; from: Point; camera: Camera }
  | { kind: 'move'; from: Point; items: Element[]; others: Rect[]; moved: boolean; copy: boolean }
  | { kind: 'resize'; handle: Handle; box: Rect; items: Element[] }
  | { kind: 'end'; id: string; index: number }
  | { kind: 'marquee'; from: Point; keep: Set<string> }
  | { kind: 'draw'; id: string; from: Point }
  | { kind: 'pen'; id: string }
  | { kind: 'erase'; last: Point }

const newId = () => crypto.randomUUID().slice(0, 13)
const NONE: ReadonlySet<string> = new Set<string>()

export default function BoardPage({ onToast }: { onToast: (message: string | { message: string; action?: { label: string; onClick: () => void } }) => void }) {
  const { id = '' } = useParams()
  return <OpenBoard key={id} id={id} onToast={onToast}/>
}

function OpenBoard({ id, onToast }: { id: string; onToast: Parameters<typeof BoardPage>[0]['onToast'] }) {
  const navigate = useNavigate()
  const queryClient = useQueryClient()
  const [params, setParams] = useSearchParams()
  const [store] = useState(() => new BoardStore(id, api))
  const [, redraw] = useReducer((n: number) => n + 1, 0)
  const [missing, setMissing] = useState('')
  const [camera, setCamera] = useState<Camera>({ x: 0, y: 0, zoom: 1 })
  const [tool, setTool] = useState<Tool>('select')
  const [selected, setSelected] = useState<ReadonlySet<string>>(NONE)
  const [style, setStyle] = useState<Style>({ stroke: 'ink', fill: null, width: 2, rough: 1, size: 20 })
  const [snap, setSnap] = useState(() => localStorage.getItem('muse-board-snap') !== 'off')
  const [grid, setGrid] = useState(() => localStorage.getItem('muse-board-grid') === 'on')
  const [guides, setGuides] = useState<Guide[]>([])
  const [marquee, setMarquee] = useState<Rect | null>(null)
  const [holds, setHolds] = useState<string | null>(null) // the box an arrow end would hold on to
  const [editing, setEditing] = useState<string | null>(null)
  const [picker, setPicker] = useState<'card' | 'link' | null>(null)
  const [panel, setPanel] = useState(false)
  const [space, setSpace] = useState(false)
  const [title, setTitle] = useState<string | null>(null)
  const area = useRef<HTMLDivElement>(null)
  const svg = useRef<SVGSVGElement>(null)
  const scene = useRef<SVGGElement>(null)
  const files = useRef<HTMLInputElement>(null)
  const gesture = useRef<Gesture | null>(null)
  const pointers = useRef(new Map<number, Point>())
  const pinch = useRef<{ distance: number; middle: Point } | null>(null)
  const cursor = useRef<Point | null>(null)
  const lastTap = useRef({ at: 0, id: '' })
  const elements = store.elements()
  const now = useRef({ camera, tool, selected, style, snap, grid, space, editing })
  now.current = { camera, tool, selected, style, snap, grid, space, editing }

  // ---------------------------------------------------------------- loading
  useEffect(() => {
    const leave = store.subscribe(redraw)
    const poll = () => store.poll().then(() => setMissing(''), (error: Error) => { if (!store.loaded) setMissing(error.message) })
    void poll()
    void document.fonts.load(`20px ${FONT}`).then(() => redraw())
    const timer = window.setInterval(() => { if (!document.hidden) void poll() }, 1500)
    const flush = () => store.flush()
    window.addEventListener('pagehide', flush)
    return () => {
      leave(); window.clearInterval(timer); window.removeEventListener('pagehide', flush)
      store.end()
      void store.save().then(() => { void queryClient.invalidateQueries({ queryKey: ['boards'] }); void queryClient.invalidateQueries({ queryKey: ['links'] }) })
    }
  }, [store, queryClient])

  const size = useCallback(() => { const box = area.current?.getBoundingClientRect(); return { w: box?.width ?? 1000, h: box?.height ?? 700 } }, [])
  const showAll = useCallback(() => setCamera(fitTo(boundsOf(store.elements()), size())), [store, size])
  const shown = useRef(false)
  useEffect(() => { if (store.loaded && !shown.current) { shown.current = true; showAll() } })
  // A link to one shape opens the board there.
  const wanted = params.get('el')
  useEffect(() => {
    if (!wanted || !store.loaded) return
    const element = store.get(wanted)
    if (element) { setSelected(new Set([wanted])); setCamera(fitTo(bounds(element), size(), 160)) } else onToast('That shape is no longer on the board.')
    setParams({}, { replace: true })
  }, [wanted, store.loaded]) // eslint-disable-line react-hooks/exhaustive-deps

  // Cards show what their items look like now.
  const refs = useMemo(() => [...new Map(elements.flatMap(e => e.type === 'card' ? [[refKey(e.ref), e.ref as ItemRef] as const] : [])).values()], [elements])
  const items = useQuery({ queryKey: ['board-items', id, refs.map(refKey).sort().join()], queryFn: () => api.readItems(refs), enabled: refs.length > 0, refetchInterval: 8000, placeholderData: old => old })
  const itemOf = useMemo(() => new Map((items.data ?? []).map(item => [refKey(item), item])), [items.data])
  const cardItem = (element: Element) => element.type !== 'card' ? undefined : itemOf.get(refKey(element.ref)) ?? (items.data && !items.isPlaceholderData ? null : undefined)
  const links = useQuery({ queryKey: linksKey({ kind: 'board', id }), queryFn: () => api.listLinks({ kind: 'board', id }), refetchInterval: 15_000 })
  const linksOf = useMemo(() => {
    const byElement = new Map<string, Item[]>()
    for (const link of links.data ?? []) if (link.element_id) byElement.set(link.element_id, [...byElement.get(link.element_id) ?? [], link.item])
    return byElement
  }, [links.data])

  const toggleItem = useCallback(async (item: Item) => {
    try {
      await api.updateTask(item.id, { completed: !item.done, ...(item.when ? { done_for: item.when } : {}) })
      void queryClient.invalidateQueries({ queryKey: ['board-items'] }); void queryClient.invalidateQueries({ queryKey: ['all-tasks'] })
    } catch (error) { onToast(error instanceof Error ? error.message : 'The task was not saved.') }
  }, [queryClient, onToast])

  // --------------------------------------------------------------- changing
  const chosen = elements.filter(element => selected.has(element.id))
  const top = () => (store.elements().at(-1)?.z ?? 0) + 1
  const withGroups = useCallback((ids: Iterable<string>) => {
    const set = new Set(ids), all = store.elements(), groups = new Set(all.flatMap(e => set.has(e.id) && e.group ? [e.group] : []))
    return new Set(all.filter(e => set.has(e.id) || (e.group && groups.has(e.group))).map(e => e.id))
  }, [store])
  const base = () => ({ id: newId(), z: top(), stroke: style.stroke, fill: style.fill, width: style.width, rough: style.rough, seed: 1 + Math.floor(Math.random() * 2 ** 30), group: null })
  const update = (change: (element: Element) => Element) => { const next = chosen.map(change); if (next.length) store.change(next) }
  const remove = () => { store.change([], [...selected]); setSelected(NONE) }
  const addCopies = (originals: Element[], dx: number, dy: number) => {
    const ids = new Map(originals.map(e => [e.id, newId()])), groups = new Map(originals.flatMap(e => e.group ? [[e.group, newId()]] : []))
    let z = top()
    const copies = [...originals].sort((a, b) => a.z - b.z).map(e => {
      const copy = { ...moveBy(e, dx, dy), id: ids.get(e.id)!, z: z++, group: e.group ? groups.get(e.group)! : null }
      return isLine(copy) ? { ...copy, from: copy.from && ids.get(copy.from) || null, to: copy.to && ids.get(copy.to) || null } : copy
    })
    store.change(copies)
    setSelected(new Set(copies.map(e => e.id)))
  }
  const order = (front: boolean) => {
    const all = store.elements(), edge = front ? top() : (all[0]?.z ?? 0) - chosen.length
    store.change(chosen.map((element, index) => ({ ...element, z: edge + index })))
  }
  const group = () => { const id = newId(); update(e => ({ ...e, group: id })) }
  const applyStyle = (part: Partial<Style>) => {
    setStyle(old => ({ ...old, ...part }))
    const { size, ...rest } = part
    update(e => { const next = { ...e, ...rest } as Element; return size !== undefined && hasText(next) ? fitText({ ...next, size }) : next })
  }
  const center = () => { const view = size(); return toWorld(now.current.camera, [view.w / 2, view.h / 2]) }

  const addImages = async (list: File[], at: Point) => {
    for (const file of list.filter(file => file.type.startsWith('image/'))) try {
      const { url } = await api.uploadImage(file)
      if (!/^\/api\/images\/[0-9a-f-]{36}$/i.test(url)) throw new Error('Pictures cannot be added while the Secure Vault is open.')
      const picture = await createImageBitmap(file).catch(() => null), scale = Math.min(1, 480 / Math.max(picture?.width ?? 480, picture?.height ?? 360))
      const w = Math.round((picture?.width ?? 480) * scale), h = Math.round((picture?.height ?? 360) * scale)
      const element: Element = { ...base(), type: 'image', fill: null, x: at[0] - w / 2, y: at[1] - h / 2, w, h, src: url }
      store.change([element]); setSelected(new Set([element.id])); setTool('select')
    } catch (error) { onToast(error instanceof Error ? error.message : 'The picture could not be added.') }
  }
  const addCard = (ref: ItemRef) => {
    const [x, y] = center(), element: CardElement = { ...base(), type: 'card', stroke: 'ink', fill: null, x: x - 120, y: y - 48, w: 240, h: 96, ref: ref as { kind: CardKind; id: string } }
    store.change([element]); setSelected(new Set([element.id])); setTool('select')
    setTimeout(() => void queryClient.invalidateQueries({ queryKey: ['links'] }), 1500) // the card is a link once saved
  }

  // ------------------------------------------------------------------- text
  const startText = (point: Point) => {
    const element: ShapeElement = { ...base(), type: 'text', fill: null, x: point[0], y: point[1] - style.size * LINE_HEIGHT / 2, w: 8, h: style.size * LINE_HEIGHT, text: '', size: style.size }
    store.begin(); store.change([element]); setEditing(element.id); setSelected(new Set([element.id])); setTool('select')
  }
  const editText = (element: Element) => { if (!hasText(element)) return; store.begin(); setEditing(element.id); setSelected(new Set([element.id])) }
  const endText = () => {
    const element = editing && store.get(editing)
    if (element && element.type === 'text' && !element.text.trim()) { store.change([], [element.id]); setSelected(NONE) }
    store.end(); setEditing(null)
  }

  // --------------------------------------------------------------- pointers
  const local = (event: { clientX: number; clientY: number }): Point => { const box = area.current!.getBoundingClientRect(); return [event.clientX - box.left, event.clientY - box.top] }
  const reach = () => 7 / now.current.camera.zoom

  const onPointerDown = (event: ReactPointerEvent) => {
    if (editing) (document.activeElement as HTMLElement | null)?.blur()
    area.current?.focus({ preventScroll: true })
    const at = local(event), point = toWorld(camera, at)
    pointers.current.set(event.pointerId, at)
    svg.current?.setPointerCapture(event.pointerId)
    if (pointers.current.size === 2) { // two fingers: zoom and move, forget what one finger began
      store.cancel(); gesture.current = null; setMarquee(null); setGuides([]); setHolds(null)
      const [a, b] = [...pointers.current.values()]
      pinch.current = { distance: Math.hypot(a[0] - b[0], a[1] - b[1]), middle: [(a[0] + b[0]) / 2, (a[1] + b[1]) / 2] }
      return
    }
    if (pointers.current.size > 2) return
    if (event.button === 1 || space || tool === 'hand') { gesture.current = { kind: 'pan', from: at, camera }; return }
    if (event.button !== 0) return

    const start = snap && grid && tool !== 'freehand' ? snapToGrid(point) : point
    switch (tool) {
      case 'select': return selectAt(event, at, point)
      case 'text': { const under = elementAt(store.elements(), point, reach()); event.preventDefault(); return under && hasText(under) ? editText(under) : startText(point) }
      case 'eraser': store.begin(); gesture.current = { kind: 'erase', last: point }; return erase(point, point)
      case 'freehand': {
        const element: Element = { ...base(), type: 'freehand', fill: null, points: [point] }
        store.begin(); store.change([element]); gesture.current = { kind: 'pen', id: element.id }; return
      }
      case 'arrow': case 'line': {
        const from = boxAt(store.elements(), point, reach())
        const element: LineElement = { ...base(), type: tool, fill: null, points: [start, start], from: from?.id ?? null, to: null, text: '', size: 16 }
        store.begin(); store.change([element]); gesture.current = { kind: 'draw', id: element.id, from: start }; return
      }
      default: {
        const sticky = tool === 'sticky'
        const element: ShapeElement = { ...base(), type: sticky ? 'rectangle' : tool, ...(sticky ? { fill: style.fill ?? 'yellow' } : {}), x: start[0], y: start[1], w: 0, h: 0, text: '', size: style.size }
        store.begin(); store.change([element]); gesture.current = { kind: 'draw', id: element.id, from: start }
      }
    }
  }

  const selectAt = (event: ReactPointerEvent, at: Point, point: Point) => {
    const box = boundsOf(chosen), line = chosen.length === 1 && isLine(chosen[0]) ? chosen[0] : null
    const grab = event.pointerType === 'touch' ? 20 : 10, close = (p: Point) => { const [x, y] = toScreen(camera, p); return Math.hypot(x - at[0], y - at[1]) <= grab }
    if (line) {
      const index = line.points.findIndex(close)
      if (index >= 0) { store.begin(); gesture.current = { kind: 'end', id: line.id, index }; return }
    } else if (box) {
      const handle = HANDLES.find(handle => close(handlePoint(padded(box, camera.zoom), handle)))
      if (handle) { store.begin(); gesture.current = { kind: 'resize', handle, box, items: chosen }; return }
    }
    // Inside the frame of a larger selection everything moves together.
    const hit = elementAt(store.elements(), point, reach()) ?? (chosen.length > 1 && box && inside({ x: point[0], y: point[1], w: 0, h: 0 }, box) ? chosen[0] : null)
    const again = event.timeStamp - lastTap.current.at < 400 && lastTap.current.id === (hit?.id ?? '')
    lastTap.current = { at: event.timeStamp, id: hit?.id ?? '' }
    if (!hit) {
      if (again) { // twice inside an empty outline writes in it, on free space it starts a text
        const around = boxAt(store.elements(), point, 0)
        return around ? editText(around) : startText(point)
      }
      if (event.pointerType === 'touch') { setSelected(NONE); gesture.current = { kind: 'pan', from: at, camera }; return }
      const keep = new Set(event.shiftKey ? selected : [])
      setSelected(keep); gesture.current = { kind: 'marquee', from: point, keep }; return
    }
    if (again) {
      event.preventDefault()
      if (hit.type === 'card') { const item = itemOf.get(refKey(hit.ref)); if (item) navigate(itemPath(item)) } else editText(hit)
      return
    }
    const hitIds = withGroups([hit.id])
    let ids: ReadonlySet<string> = selected.has(hit.id) ? selected : hitIds
    if (event.shiftKey) { ids = new Set(selected.has(hit.id) ? [...selected].filter(id => !hitIds.has(id)) : [...selected, ...hitIds]) }
    setSelected(ids)
    if (!ids.has(hit.id)) return
    const moving = store.elements().filter(e => ids.has(e.id))
    store.begin()
    gesture.current = { kind: 'move', from: point, items: moving, others: store.elements().filter(e => isBox(e) && !ids.has(e.id)).map(bounds), moved: false, copy: event.altKey }
  }

  const erase = (a: Point, b: Point) => {
    const gone = store.elements().filter(e => hits(e, b, reach()) || (!isBox(e) && e.points.some(p => distanceToSegment(p, a, b) < reach())))
    if (gone.length) store.change([], [...withGroups(gone.map(e => e.id))])
  }

  const onPointerMove = (event: ReactPointerEvent) => {
    const at = local(event), point = toWorld(camera, at)
    cursor.current = point
    if (pointers.current.has(event.pointerId)) pointers.current.set(event.pointerId, at)
    if (pinch.current && pointers.current.size >= 2) {
      const [a, b] = [...pointers.current.values()], before = pinch.current
      const after = { distance: Math.hypot(a[0] - b[0], a[1] - b[1]), middle: [(a[0] + b[0]) / 2, (a[1] + b[1]) / 2] as Point }
      pinch.current = after
      setCamera(old => zoomAt({ ...old, x: old.x + after.middle[0] - before.middle[0], y: old.y + after.middle[1] - before.middle[1] }, after.middle, after.distance / (before.distance || 1)))
      return
    }
    const g = gesture.current
    if (!g) {
      if (tool === 'arrow' || tool === 'line') setHolds(boxAt(store.elements(), point, reach())?.id ?? null)
      return
    }
    const free = event.ctrlKey || event.metaKey || !snap // Ctrl turns snapping off for a moment
    const snapped = !free && grid ? snapToGrid(point) : point
    switch (g.kind) {
      case 'pan': setCamera({ ...g.camera, x: g.camera.x + at[0] - g.from[0], y: g.camera.y + at[1] - g.from[1] }); break
      case 'marquee': {
        const rect = rectOf(g.from, point)
        setMarquee(rect); setSelected(withGroups([...g.keep, ...store.elements().filter(e => inside(bounds(e), rect)).map(e => e.id)])); break
      }
      case 'erase': erase(g.last, point); g.last = point; break
      case 'move': {
        let dx = point[0] - g.from[0], dy = point[1] - g.from[1]
        if (!g.moved && Math.hypot(dx, dy) * camera.zoom < 4) return
        if (!g.moved && g.copy) { // Alt: leave the originals and take copies along
          addCopies(g.items, 0, 0)
          const count = g.items.length
          g.items = store.elements().slice(-count)
        }
        g.moved = true
        if (event.shiftKey) { if (Math.abs(dx) > Math.abs(dy)) dy = 0; else dx = 0 }
        const box = boundsOf(g.items)!
        if (!free) {
          const found = snapBox({ ...box, x: box.x + dx, y: box.y + dy }, g.others, 6 / camera.zoom)
          const [gx, gy] = snapToGrid([box.x + dx, box.y + dy]), has = (axis: 'x' | 'y') => found.guides.some(guide => guide.axis === axis)
          dx = has('x') ? dx + found.dx : grid ? gx - box.x : dx
          dy = has('y') ? dy + found.dy : grid ? gy - box.y : dy
          setGuides(found.guides)
        } else setGuides([])
        // A held arrow moved on its own lets go; together with its boxes it stays.
        const ids = new Set(g.items.map(e => e.id))
        store.change(g.items.map(e => { const next = moveBy(e, dx, dy); return isLine(next) ? { ...next, from: next.from && ids.has(next.from) ? next.from : null, to: next.to && ids.has(next.to) ? next.to : null } : next }))
        break
      }
      case 'resize': {
        const only = g.items.length === 1 ? g.items[0] : null
        const keep = event.shiftKey || g.items.length > 1 || only?.type === 'text' || only?.type === 'image'
        const box = pullHandle(g.box, g.handle, snapped, keep)
        store.change(g.items.map(e => { const next = stretch(e, g.box, box); return next.type === 'text' ? fitText(next) : next })); break
      }
      case 'end': {
        const line = store.get(g.id) as LineElement | null
        if (!line) return
        const last = line.points.length - 1, first = g.index === 0, end = g.index === last
        const box = first || end ? boxAt(store.elements(), point, reach(), first ? line.to : line.from) : null
        const target = event.shiftKey ? snapAngle(line.points[first ? 1 : g.index - 1], point) : snapped
        setHolds(box?.id ?? null)
        store.change([{ ...line, points: line.points.map((p, i) => i === g.index ? target : p), ...(first ? { from: box?.id ?? null } : {}), ...(end ? { to: box?.id ?? null } : {}) }]); break
      }
      case 'pen': {
        const element = store.get(g.id)
        if (element?.type !== 'freehand') return
        const more = (event.nativeEvent.getCoalescedEvents?.() ?? []).map(e => toWorld(camera, local(e)))
        store.change([{ ...element, points: [...element.points, ...(more.length ? more : [point])] }]); break
      }
      case 'draw': {
        const element = store.get(g.id)
        if (!element) return
        if (isLine(element)) {
          const from = element.from ?? boxAt(store.elements(), g.from, reach())?.id ?? null, over = boxAt(store.elements(), point, reach(), from)
          const start = store.get(from ?? ''), leaves = start && !hits({ ...start, fill: 'ink' } as Element, point, 0)
          setHolds(over?.id ?? null)
          store.change([{ ...element, points: [g.from, event.shiftKey ? snapAngle(g.from, point) : snapped], from: leaves ? from : null, to: over?.id ?? null }])
        } else if (isBox(element)) {
          const rect = rectOf(g.from, snapped), side = Math.max(rect.w, rect.h)
          store.change([{ ...element, ...(event.shiftKey ? { x: snapped[0] < g.from[0] ? g.from[0] - side : g.from[0], y: snapped[1] < g.from[1] ? g.from[1] - side : g.from[1], w: side, h: side } : rect) }])
        }
      }
    }
  }

  const onPointerUp = (event: ReactPointerEvent) => {
    pointers.current.delete(event.pointerId)
    if (pinch.current) { if (pointers.current.size < 2) pinch.current = null; return }
    const g = gesture.current
    gesture.current = null
    setMarquee(null); setGuides([]); setHolds(null)
    if (!g) return
    if (event.type === 'pointercancel') { store.cancel(); return }
    if (g.kind === 'move' && !g.moved && !event.shiftKey) {
      // A click on one of several selected picks that one.
      const hit = elementAt(store.elements(), g.from, reach())
      if (hit) setSelected(withGroups([hit.id]))
    }
    if (g.kind === 'pen') {
      const element = store.get(g.id)
      if (element?.type === 'freehand') store.change([{ ...element, points: simplify(element.points, 0.4 / camera.zoom).slice(0, 5000).map(([x, y]) => [Math.round(x * 10) / 10, Math.round(y * 10) / 10]) }])
    }
    if (g.kind === 'draw') {
      const element = store.get(g.id)
      if (element && isLine(element)) {
        const [a, b] = element.points
        if (Math.hypot(a[0] - b[0], a[1] - b[1]) * camera.zoom < 8) { store.cancel(); return }
      } else if (element && isBox(element)) {
        const sticky = tool === 'sticky'
        // A click without dragging makes one of the usual size.
        if (Math.max(element.w, element.h) * camera.zoom < 8) store.change([{ ...element, x: g.from[0], y: g.from[1], w: 160, h: sticky ? 160 : 90 }])
        else store.change([{ ...element, w: Math.max(element.w, 4), h: Math.max(element.h, 4) }])
        if (sticky) { setTool('select'); setSelected(new Set([g.id])); setEditing(g.id); return } // writing belongs to the same step
      }
      setTool('select'); setSelected(new Set([g.id]))
    }
    store.end()
  }

  // The browser must not scroll or zoom the page itself.
  useEffect(() => {
    const node = area.current
    if (!node) return
    const wheel = (event: WheelEvent) => {
      if ((event.target as HTMLElement).closest('.board-ui')) return
      event.preventDefault()
      const unit = event.deltaMode === 1 ? 18 : 1, box = node.getBoundingClientRect()
      if (event.ctrlKey || event.metaKey) setCamera(old => zoomAt(old, [event.clientX - box.left, event.clientY - box.top], Math.exp(-event.deltaY * unit * 0.0022 * (Math.abs(event.deltaY) < 30 ? 3 : 1))))
      else setCamera(old => ({ ...old, x: old.x - (event.shiftKey ? event.deltaY : event.deltaX) * unit, y: old.y - (event.shiftKey ? 0 : event.deltaY) * unit }))
    }
    node.addEventListener('wheel', wheel, { passive: false })
    return () => node.removeEventListener('wheel', wheel)
  }, [store.loaded])

  // --------------------------------------------------------------- keyboard
  const zoomBy = (factor: number) => { const view = size(); setCamera(old => zoomAt(old, [view.w / 2, view.h / 2], factor)) }
  const keys = (event: KeyboardEvent) => {
    const typing = (event.target as HTMLElement | null)?.closest('input,textarea,select,[contenteditable=true],[role=dialog]')
    if (typing || picker) return
    const command = event.ctrlKey || event.metaKey, key = event.key.toLowerCase()
    const run = (work: () => void) => { event.preventDefault(); work() }
    if (event.key === ' ') { if (!(event.target as HTMLElement).closest('button')) run(() => setSpace(true)); return }
    if (command) {
      if (key === 'z') return run(() => event.shiftKey ? store.redo() : store.undo())
      if (key === 'y') return run(() => store.redo())
      if (key === 'a') return run(() => setSelected(new Set(store.elements().map(e => e.id))))
      if (key === 'd') return run(() => { if (chosen.length) addCopies(chosen, 24, 24) })
      if (key === 'g') return run(() => event.shiftKey ? update(e => ({ ...e, group: null })) : chosen.length > 1 && group())
      if (key === '=' || key === '+') return run(() => zoomBy(1.2))
      if (key === '-') return run(() => zoomBy(1 / 1.2))
      if (key === '0') return run(() => zoomBy(1 / now.current.camera.zoom))
      return
    }
    if (event.altKey) return
    if (key === 'escape') return run(() => { if (gesture.current) { store.cancel(); gesture.current = null; setMarquee(null); setGuides([]) } setSelected(NONE); setTool('select') })
    if (key === 'delete' || key === 'backspace') return run(() => { if (selected.size) remove() })
    if (key === 'enter' && chosen.length === 1) return run(() => editText(chosen[0]))
    if (key === '[' || key === ']') return run(() => { if (chosen.length) order(key === ']') })
    if (event.key === '!' || (event.shiftKey && event.code === 'Digit1')) return run(showAll)
    if (key.startsWith('arrow')) return run(() => {
      const step = event.shiftKey ? GRID : 2
      if (chosen.length) update(e => moveBy(e, key === 'arrowleft' ? -step : key === 'arrowright' ? step : 0, key === 'arrowup' ? -step : key === 'arrowdown' ? step : 0))
    })
    if (key === 'c') return run(() => setPicker('card'))
    if (key === 'i') return run(() => files.current?.click())
    const next = TOOLS.find(item => item.key.toLowerCase() === key) ?? TOOLS.filter(item => item.tool !== 'hand')[Number(key) - 1]
    if (next) run(() => { setTool(next.tool); if (next.tool !== 'select') setSelected(NONE) })
  }
  const onKeys = useRef(keys)
  onKeys.current = keys
  useEffect(() => {
    const down = (event: KeyboardEvent) => onKeys.current(event), up = (event: KeyboardEvent) => { if (event.key === ' ') setSpace(false) }
    window.addEventListener('keydown', down); window.addEventListener('keyup', up)
    return () => { window.removeEventListener('keydown', down); window.removeEventListener('keyup', up) }
  }, [])

  const onCopy = (event: ReactClipboardEvent) => {
    if (editing || !chosen.length) return
    event.preventDefault()
    event.clipboardData.setData('text/plain', JSON.stringify({ muse_board: chosen }))
    if (event.type === 'cut') remove()
  }
  const onPaste = (event: ReactClipboardEvent) => {
    if (editing || (event.target as HTMLElement).closest('input')) return
    event.preventDefault()
    const at = cursor.current ?? center(), pictures = [...event.clipboardData.files]
    if (pictures.length) { void addImages(pictures, at); return }
    const text = event.clipboardData.getData('text/plain')
    try {
      const copied = JSON.parse(text).muse_board as Element[], box = Array.isArray(copied) && boundsOf(copied)
      if (box) { const [x, y] = middle(box); addCopies(copied, Math.round(at[0] - x), Math.round(at[1] - y)); return }
    } catch { /* ordinary text */ }
    if (text.trim()) {
      const element = fitText<ShapeElement>({ ...base(), type: 'text', fill: null, x: at[0], y: at[1], w: 8, h: 8, text: text.trim().slice(0, 10_000), size: style.size })
      store.change([element]); setSelected(new Set([element.id])); setTool('select')
    }
  }

  // ----------------------------------------------------------------- screen
  if (missing) return <div className="app-loading">{missing}</div>
  if (!store.loaded) return <div className="app-loading"><div className="loader"/>Opening board</div>

  const box = boundsOf(chosen), frame = box && padded(box, camera.zoom), line = chosen.length === 1 && isLine(chosen[0]) ? chosen[0] : null
  const edited = editing ? store.get(editing) : null
  const styled = chosen.length > 0 || !['select', 'hand', 'eraser'].includes(tool)
  const look = chosen[0] ?? style, textSize = chosen.find(hasText)?.size ?? style.size
  const only = chosen.length === 1 ? chosen[0] : null
  const fillable = tool === 'select' ? chosen.some(e => ['rectangle', 'ellipse', 'diamond'].includes(e.type)) : ['rectangle', 'ellipse', 'diamond', 'sticky'].includes(tool)
  const saveTitle = async () => {
    const name = title?.trim()
    setTitle(null)
    if (name === undefined || name === store.title) return
    try { store.receive(await api.renameBoard(id, name)) } catch (error) { onToast(error instanceof Error ? error.message : 'The name was not saved.') }
  }
  const trash = async () => {
    await store.save()
    await api.trashBoard(id)
    void queryClient.invalidateQueries({ queryKey: ['boards'] })
    navigate('/boards')
    onToast({ message: 'Board moved to trash.', action: { label: 'Undo', onClick: () => { void api.restoreBoard(id).then(() => { void queryClient.invalidateQueries({ queryKey: ['boards'] }); navigate(`/board/${id}`) }) } } })
  }
  const exportFile = async () => {
    const all = boundsOf(store.elements())
    if (!all || !scene.current) return onToast('There is nothing to export yet.')
    try { const { exportPng } = await import('../components/board/export'); await exportPng(scene.current, all, store.title || 'board') } catch { onToast('The picture could not be made.') }
  }
  const spacing = GRID * camera.zoom * (camera.zoom < 0.5 ? 5 : 1)

  return <div className="board-page">
    <header className="board-top">
      <button className="back-btn" onClick={() => navigate('/boards')} title="All boards"><ArrowLeft size={18}/></button>
      <input className="board-title" aria-label="Board name" value={title ?? store.title} placeholder="Untitled board" maxLength={300} onFocus={() => setTitle(store.title)} onChange={event => setTitle(event.target.value)} onBlur={() => void saveTitle()} onKeyDown={event => { if (event.key === 'Enter') event.currentTarget.blur() }}/>
      <span className={`board-state ${store.state}`} role="status">{store.state === 'failed' ? 'Not saved, trying again' : store.state === 'saving' ? 'Saving' : 'Saved'}</span>
      <div className="board-actions">
        <button onClick={() => store.undo()} disabled={!store.canUndo} title="Undo (Ctrl Z)"><Undo2 size={17}/></button>
        <button onClick={() => store.redo()} disabled={!store.canRedo} title="Redo (Ctrl Shift Z)"><Redo2 size={17}/></button>
        <button onClick={() => void exportFile()} title="Save as picture (PNG)"><Download size={17}/></button>
        <button onClick={() => void trash()} title="Move board to trash"><Trash2 size={17}/></button>
        <button onClick={() => setPanel(!panel)} aria-pressed={panel} title="What this board is connected to"><PanelRight size={17}/><span>{links.data?.length || ''}</span></button>
      </div>
    </header>
    {store.trashed && <div className="board-notice">This board is in the trash. <button onClick={() => void api.restoreBoard(id).then(() => { store.trashed = false; redraw(); void queryClient.invalidateQueries({ queryKey: ['boards'] }) })}><RotateCcw size={13}/> Restore</button></div>}
    <div className="board-body">
      <div ref={area} className="board-area" tabIndex={-1} onCopy={onCopy} onCut={onCopy} onPaste={onPaste}
        onDragOver={event => event.preventDefault()} onDrop={event => { event.preventDefault(); void addImages([...event.dataTransfer.files], toWorld(camera, local(event))) }}>
        <svg ref={svg} className={`board-svg tool-${space ? 'hand' : tool}`} onMouseDown={event => event.preventDefault()} role="application" aria-label={`Drawing area of ${store.title || 'this board'}`} onPointerDown={onPointerDown} onPointerMove={onPointerMove} onPointerUp={onPointerUp} onPointerCancel={onPointerUp} onContextMenu={event => event.preventDefault()}>
          {grid && <><defs><pattern id="board-grid" width={spacing} height={spacing} patternUnits="userSpaceOnUse" x={camera.x} y={camera.y}><circle cx={1} cy={1} r={1} fill="var(--board-dots)"/></pattern></defs><rect width="100%" height="100%" fill="url(#board-grid)"/></>}
          <g ref={scene} transform={`translate(${camera.x} ${camera.y}) scale(${camera.zoom})`}>
            {elements.map(element => <ElementView key={element.id} element={element} item={cardItem(element)} editing={element.id === editing} onToggle={toggleItem}/>)}
          </g>
          <g pointerEvents="none">
            {[...linksOf].map(([elementId, joined]) => {
              const element = store.get(elementId)
              if (!element) return null
              const r = bounds(element), [x, y] = toScreen(camera, [r.x + r.w, r.y])
              return <g key={elementId} className="board-link-badge" pointerEvents="all" transform={`translate(${x} ${y})`} onPointerDown={event => { event.stopPropagation(); if (joined.length === 1) navigate(itemPath(joined[0])); else setSelected(new Set([elementId])) }}><title>{`Linked to ${joined.map(item => item.title).join(', ')}`}</title><circle r={11}/><Link2 x={-6} y={-6} width={12} height={12}/></g>
            })}
            {holds && store.get(holds) && (() => { const r = padded(bounds(store.get(holds)!), camera.zoom), [x, y] = toScreen(camera, [r.x, r.y]); return <rect className="board-hold" x={x} y={y} width={r.w * camera.zoom} height={r.h * camera.zoom} rx={6}/> })()}
            {guides.map(({ axis, at }) => { const [x, y] = toScreen(camera, [at, at]); return axis === 'x' ? <line key={axis} className="board-guide" x1={x} x2={x} y1={0} y2="100%"/> : <line key={axis} className="board-guide" y1={y} y2={y} x1={0} x2="100%"/> })}
            {marquee && (() => { const [x, y] = toScreen(camera, [marquee.x, marquee.y]); return <rect className="board-marquee" x={x} y={y} width={marquee.w * camera.zoom} height={marquee.h * camera.zoom}/> })()}
            {frame && !line && !editing && (() => { const [x, y] = toScreen(camera, [frame.x, frame.y]); return <rect className="board-frame" x={x} y={y} width={frame.w * camera.zoom} height={frame.h * camera.zoom}/> })()}
            {frame && !line && !editing && tool === 'select' && HANDLES.map(handle => { const [x, y] = toScreen(camera, handlePoint(frame, handle)); return <rect key={handle} className={`board-handle ${handle}`} pointerEvents="all" x={x - 5} y={y - 5} width={10} height={10} rx={2}/> })}
            {line && !editing && line.points.map((point, index) => { const [x, y] = toScreen(camera, point); return <circle key={index} className="board-handle" pointerEvents="all" cx={x} cy={y} r={6}/> })}
          </g>
        </svg>
        {edited && hasText(edited) && <TextEditor key={edited.id} element={edited} camera={camera} onText={text => store.change([fitText({ ...edited, text })])} onDone={endText}/>}
        {!elements.length && <div className="board-empty"><p>Pick a tool and draw, or press T and write.</p><p>Bip and your connected agents can draw here too.</p></div>}

        <nav className="board-ui board-tools" aria-label="Tools">
          {TOOLS.map(({ tool: name, name: label, key, icon: Icon }) => <button key={name} className={tool === name ? 'on' : ''} aria-pressed={tool === name} aria-label={label} title={`${label} (${key})`} onClick={() => { setTool(name); if (name !== 'select') setSelected(NONE) }}><Icon size={18}/></button>)}
          <i/>
          <button aria-label="Picture" title="Picture (I)" onClick={() => files.current?.click()}><ImageIcon size={18}/></button>
          <button className="board-card-btn" title="Put a note, task, event or board here (C)" onClick={() => setPicker('card')}><Plus size={16}/> Muse item</button>
        </nav>
        <input ref={files} type="file" accept="image/*" multiple hidden onChange={event => { void addImages([...event.target.files ?? []], center()); event.target.value = '' }}/>

        {styled && !editing && <aside className="board-ui board-style" aria-label="Look">
          <Swatches label="Line" value={look.stroke} paint={strokeColor} onPick={stroke => applyStyle({ stroke: stroke ?? 'ink' })}/>
          {fillable && <Swatches label="Fill" value={look.fill} paint={fillColor} none onPick={fill => applyStyle({ fill })}/>}
          <Choices label="Width" value={look.width} options={[[1, 'Thin'], [2, 'Normal'], [4, 'Bold'], [8, 'Thick']]} onPick={width => applyStyle({ width })} draw={value => <svg width={18} height={12}><line x1={1} x2={17} y1={6} y2={6} stroke="currentColor" strokeWidth={Math.min(value, 7)} strokeLinecap="round"/></svg>}/>
          <Choices label="Hand" value={look.rough} options={[[0, 'Clean'], [1, 'Hand-drawn'], [2, 'Sketchy']]} onPick={rough => applyStyle({ rough })} draw={value => <svg width={18} height={12} fill="none" stroke="currentColor" strokeWidth={1.6} strokeLinecap="round"><path d={value === 0 ? 'M1 6 H17' : value === 1 ? 'M1 7 Q6 3 10 6 T17 5' : 'M1 9 L5 3 L8 9 L12 3 L17 8'}/></svg>}/>
          <Choices label="Text" value={textSize} options={[[16, 'Small'], [20, 'Normal'], [28, 'Large'], [44, 'Huge']]} onPick={value => applyStyle({ size: value })} draw={value => <b style={{ fontSize: 9 + value / 5, fontWeight: 500, lineHeight: 1 }}>A</b>}/>
        </aside>}

        {chosen.length > 0 && !editing && <div className="board-ui board-selection" role="toolbar" aria-label="Selection">
          {only && <button className="board-link-btn" onClick={() => setPicker('link')} title="Link this to a note, task, event, day or alarm"><Link2 size={16}/> Link</button>}
          {only && linksOf.get(only.id)?.map(item => <button key={refKey(item)} className="board-linked" onClick={() => navigate(itemPath(item))} title={`Open ${item.title}`}><ItemIcon item={item} size={14}/><span>{item.title}</span></button>)}
          <button onClick={() => addCopies(chosen, 24, 24)} title="Duplicate (Ctrl D)" aria-label="Duplicate"><Copy size={16}/></button>
          <button onClick={() => order(true)} title="Bring to front (])" aria-label="Bring to front"><BringToFront size={16}/></button>
          <button onClick={() => order(false)} title="Send to back ([)" aria-label="Send to back"><SendToBack size={16}/></button>
          {chosen.length > 1 && (chosen.every(e => e.group && e.group === chosen[0].group) ? <button onClick={() => update(e => ({ ...e, group: null }))} title="Ungroup (Ctrl Shift G)" aria-label="Ungroup"><Ungroup size={16}/></button> : <button onClick={group} title="Group (Ctrl G)" aria-label="Group"><Group size={16}/></button>)}
          <button onClick={remove} title="Erase (Delete)" aria-label="Erase"><Trash2 size={16}/></button>
        </div>}

        <div className="board-ui board-zoom">
          <button onClick={() => zoomBy(1 / 1.2)} aria-label="Zoom out" title="Zoom out"><Minus size={15}/></button>
          <button className="board-percent" onClick={() => zoomBy(1 / camera.zoom)} title="Back to 100% (Ctrl 0)">{Math.round(camera.zoom * 100)}%</button>
          <button onClick={() => zoomBy(1.2)} aria-label="Zoom in" title="Zoom in"><Plus size={15}/></button>
          <button onClick={showAll} aria-label="Show everything" title="Show everything (Shift 1)"><Maximize size={15}/></button>
          <button className={snap ? 'on' : ''} aria-pressed={snap} onClick={() => { localStorage.setItem('muse-board-snap', snap ? 'off' : 'on'); setSnap(!snap) }} aria-label="Snap" title="Line things up (hold Ctrl to turn off for a moment)"><Magnet size={15}/></button>
          <button className={`board-grid-btn${grid ? ' on' : ''}`} aria-pressed={grid} onClick={() => { localStorage.setItem('muse-board-grid', grid ? 'off' : 'on'); setGrid(!grid) }} aria-label="Grid" title="Dots and grid">⠿</button>
        </div>
      </div>
      {panel && <aside className="board-side"><LinksPanel of={{ kind: 'board', id }} text={store.title}/><p>To link one shape, select it and choose Link.</p></aside>}
    </div>
    {picker === 'card' && <ItemPicker title="Put on the board" days={false} exclude={{ kind: 'board', id }} onClose={() => setPicker(null)} onPick={addCard}/>}
    {picker === 'link' && only && <ItemPicker title="Link to" exclude={{ kind: 'board', id }} text={hasText(only) ? only.text : ''} onClose={() => setPicker(null)} onPick={async item => {
      await store.save() // the server must know the shape first
      await api.addLink({ kind: 'board', id }, item, only.id)
      void queryClient.invalidateQueries({ queryKey: ['links'] })
    }}/>}
  </div>
}

const padded = ({ x, y, w, h }: Rect, zoom: number): Rect => { const p = 7 / zoom; return { x: x - p, y: y - p, w: w + p * 2, h: h + p * 2 } }

function TextEditor({ element, camera, onText, onDone }: { element: ShapeElement | LineElement; camera: Camera; onText: (text: string) => void; onDone: () => void }) {
  const field = useRef<HTMLTextAreaElement>(null)
  const [text, setText] = useState(element.text)
  useEffect(() => { const node = field.current!; node.focus(); node.select() }, [])
  const box = bounds(element), free = element.type === 'text', lined = isLine(element)
  const high = Math.max(1, text.split('\n').length) * element.size * LINE_HEIGHT
  const [x, y] = toScreen(camera, lined ? [box.x + box.w / 2 - 90, box.y + box.h / 2 - high / 2] : [box.x, box.y])
  const inset = element.type === 'ellipse' ? box.w * 0.15 : element.type === 'diamond' ? box.w * 0.25 : 12
  useEffect(() => { const node = field.current!; node.style.height = '0px'; node.style.height = `${node.scrollHeight}px`; if (!free && !lined) node.style.top = `${y + Math.max(0, (box.h - node.scrollHeight) / 2) * camera.zoom}px` })
  return <textarea ref={field} className="board-text" value={text} aria-label="Text" spellCheck={false}
    onChange={event => { setText(event.target.value); onText(event.target.value) }} onBlur={onDone}
    onKeyDown={event => { event.stopPropagation(); if (event.key === 'Escape' || (event.key === 'Enter' && (event.ctrlKey || event.metaKey))) event.currentTarget.blur() }}
    style={{ left: x + (free || lined ? 0 : inset * camera.zoom), top: y, width: free ? Math.max(box.w + element.size * 2, 60) : lined ? 180 : Math.max(box.w - inset * 2, element.size), transform: `scale(${camera.zoom})`, fontFamily: FONT, fontSize: element.size, lineHeight: LINE_HEIGHT, color: strokeColor(element.stroke), textAlign: free ? 'left' : 'center', whiteSpace: free ? 'pre' : 'pre-wrap' }}/>
}

function Swatches({ label, value, paint, none = false, onPick }: { label: string; value: string | null; paint: (color: string) => string; none?: boolean; onPick: (color: string | null) => void }) {
  return <div className="board-row"><span>{label}</span><div className="board-swatches">
    {none && <button className={value === null ? 'on none' : 'none'} aria-pressed={value === null} aria-label={`${label}: none`} title="None" onClick={() => onPick(null)}/>}
    {COLORS.map(color => <button key={color} className={value === color ? 'on' : ''} aria-pressed={value === color} aria-label={`${label}: ${color}`} title={color} style={{ background: paint(color) }} onClick={() => onPick(color)}/>)}
  </div></div>
}
function Choices({ label, value, options, draw, onPick }: { label: string; value: number; options: [number, string][]; draw: (value: number) => React.ReactNode; onPick: (value: number) => void }) {
  return <div className="board-row"><span>{label}</span><div className="board-choices">{options.map(([option, name]) => <button key={option} className={value === option ? 'on' : ''} aria-pressed={value === option} aria-label={`${label}: ${name}`} title={name} onClick={() => onPick(option)}>{draw(option)}</button>)}</div></div>
}
