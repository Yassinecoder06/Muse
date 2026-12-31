import { randomInt, randomUUID } from 'node:crypto'
import { BoardError, COLORS, bounds, edgePoint, elementSchema, measure, wrap, type BoxElement, type Element, type Patch } from './scene.js'

// Turns what an AI agent writes ("a box called API, an arrow from it to the
// database") into board elements. Positions are optional: whatever has none is
// laid out in rows that follow the arrows, below what the board already holds.

export type AgentShape = Record<string, any>
const GAP_X = 90, GAP_Y = 80, PAD = 16, MAX_COLUMNS = 6
const TYPES: Record<string, string> = { box: 'rectangle', rect: 'rectangle', square: 'rectangle', circle: 'ellipse', oval: 'ellipse', rhombus: 'diamond', decision: 'diamond', label: 'text', title: 'text', connector: 'arrow', pen: 'freehand', draw: 'freehand', path: 'freehand', note: 'sticky' }

const finite = (value: unknown) => typeof value === 'number' && Number.isFinite(value) ? value : undefined
const isBox = (element: Element): element is BoxElement => 'w' in element

function colorOf(value: unknown, name: string): string | null | undefined {
  if (value === undefined || value === null || value === '') return undefined
  const text = String(value).toLowerCase()
  if (text === 'none' || text === 'transparent') return null
  if ((COLORS as readonly string[]).includes(text) || /^#[0-9a-f]{6}$/.test(text)) return text
  if (text === 'black' || text === 'white') return 'ink'
  if (text === 'grey') return 'gray'
  throw new BoardError(`Unknown ${name} "${value}". Use ${COLORS.join(', ')} or #rrggbb.`)
}

function pointsOf(value: unknown): [number, number][] {
  if (!Array.isArray(value)) return []
  return value.map(p => {
    const [x, y] = Array.isArray(p) ? p : [p?.x, p?.y]
    if (finite(x) === undefined || finite(y) === undefined) throw new BoardError('Points must be [x, y] pairs of numbers.')
    return [x, y] as [number, number]
  })
}

/** Rows by distance from the shapes no arrow points to; loops end up after what leads to them. */
export function layers(ids: string[], arrows: { from: string; to: string }[]): string[][] {
  const known = new Set(ids), depth = new Map(ids.map(id => [id, 0]))
  const edges = arrows.filter(a => known.has(a.from) && known.has(a.to) && a.from !== a.to)
  const targets = new Set(edges.map(edge => edge.to))
  const queue = ids.filter(id => !targets.has(id)), seen = new Set(queue)
  const waiting = new Map(ids.map(id => [id, edges.filter(edge => edge.to === id).length]))
  while (queue.length || seen.size < ids.length) {
    if (!queue.length) { const next = ids.find(id => !seen.has(id))!; seen.add(next); queue.push(next) } // a loop: enter it at the first shape
    const id = queue.shift()!
    for (const edge of edges.filter(e => e.from === id && !seen.has(e.to))) {
      depth.set(edge.to, Math.max(depth.get(edge.to)!, depth.get(id)! + 1))
      waiting.set(edge.to, waiting.get(edge.to)! - 1)
      if (waiting.get(edge.to) === 0) { seen.add(edge.to); queue.push(edge.to) }
    }
  }
  const rows: string[][] = []
  for (const id of ids) (rows[depth.get(id)!] ??= []).push(id)
  return rows.filter(Boolean).flatMap(row => Array.from({ length: Math.ceil(row.length / MAX_COLUMNS) }, (_, i) => row.slice(i * MAX_COLUMNS, (i + 1) * MAX_COLUMNS)))
}

function build(raw: AgentShape, id: string, z: number, old?: Element): { element: any; placed: boolean } {
  const asked = String(raw.type ?? old?.type ?? 'rectangle').toLowerCase()
  const type = TYPES[asked] ?? asked
  const sticky = type === 'sticky'
  const common: any = {
    ...(old ?? { rough: 1, seed: randomInt(1, 2 ** 31 - 1), stroke: 'ink', fill: sticky ? 'yellow' : null, width: 2, group: null }),
    id, z: old?.z ?? z, type: sticky ? 'rectangle' : type
  }
  const stroke = colorOf(raw.color ?? raw.stroke, 'color'), fill = colorOf(raw.fill, 'fill')
  if (stroke) common.stroke = stroke
  if (fill !== undefined) common.fill = fill
  if (finite(raw.stroke_width)) common.width = raw.stroke_width
  if (finite(raw.rough) !== undefined) common.rough = raw.rough

  if (common.type === 'freehand') {
    const points = raw.points ? pointsOf(raw.points) : (old as any)?.points
    if (!points?.length) throw new BoardError('A freehand line needs "points", a list of [x, y] pairs.')
    return { element: { ...common, points }, placed: true }
  }
  if (common.type === 'line' || common.type === 'arrow') {
    const before = old as any
    const points = raw.points ? pointsOf(raw.points) : before?.points
    const from = raw.from !== undefined ? raw.from && String(raw.from) : before?.from ?? null
    const to = raw.to !== undefined ? raw.to && String(raw.to) : before?.to ?? null
    if (!points && !(from && to)) throw new BoardError(`A ${common.type} needs "from" and "to" (ids of shapes) or "points".`)
    return { element: { ...common, points: points ?? [[0, 0], [1, 1]], from: from || null, to: to || null, text: String(raw.text ?? before?.text ?? ''), size: finite(raw.font_size) ?? before?.size ?? 16 }, placed: true }
  }

  const before = old as any
  const x = finite(raw.x) ?? before?.x, y = finite(raw.y) ?? before?.y
  const placed = x !== undefined && y !== undefined
  if (common.type === 'card') {
    const ref = raw.item ?? before?.ref
    if (!ref?.kind || !ref?.id) throw new BoardError('A card needs "item": {"kind": "note" | "board" | "task" | "event", "id": "…"}.')
    return { element: { ...common, x: x ?? 0, y: y ?? 0, w: finite(raw.width) ?? before?.w ?? 240, h: finite(raw.height) ?? before?.h ?? 96, ref: { kind: ref.kind, id: ref.id } }, placed }
  }
  if (common.type === 'image') {
    const src = raw.image_id ? `/api/images/${raw.image_id}` : before?.src
    if (!src) throw new BoardError('An image needs "image_id".')
    return { element: { ...common, x: x ?? 0, y: y ?? 0, w: finite(raw.width) ?? before?.w ?? 320, h: finite(raw.height) ?? before?.h ?? 240, src }, placed }
  }
  if (!['rectangle', 'ellipse', 'diamond', 'text'].includes(common.type)) throw new BoardError(`Unknown shape type "${raw.type}". Use rectangle, ellipse, diamond, text, sticky, arrow, line, freehand, card or image.`)

  const size = finite(raw.font_size) ?? before?.size ?? (asked === 'title' ? 36 : 20)
  const source = String(raw.text ?? before?.text ?? '')
  const width = finite(raw.width) ?? before?.w
  const isText = common.type === 'text'
  // Ellipses and diamonds only have their middle to write in.
  const room = isText ? 1 : common.type === 'diamond' ? 0.5 : common.type === 'ellipse' ? 0.7 : 1
  const padding = isText ? 0 : PAD * 2
  const text = raw.text === undefined && before ? source : wrap(source, width && !isText ? Math.max(4, Math.floor((width * room - padding) / (size * 0.52))) : isText ? 60 : 24)
  const needed = measure(text, size)
  const grown = { w: Math.ceil((needed.w + padding) / room), h: Math.ceil((needed.h + padding) / room) }
  return {
    element: {
      ...common, x: x ?? 0, y: y ?? 0, text, size,
      w: isText ? grown.w : width ?? Math.max(grown.w, 140),
      h: isText ? grown.h : Math.max(finite(raw.height) ?? before?.h ?? 64, source ? grown.h : 0)
    },
    placed
  }
}

/** The patch that adds and changes the given shapes. Throws a readable BoardError if something is wrong. */
export function agentPatch(existing: Element[], add: AgentShape[] = [], update: AgentShape[] = [], remove: string[] = []): { patch: Patch; ids: string[] } {
  const all = new Map(existing.map(element => [element.id, element]))
  for (const id of remove) if (!all.delete(id)) throw new BoardError(`There is no element "${id}" on this board.`)
  const oldBounds = [...all.values()].map(bounds)
  let z = Math.max(0, ...existing.map(element => element.z))
  const put = new Map<string, any>(), loose: string[] = []
  // Agents name shapes "api" or "db". The same name may already be on the board.
  const renamed = new Map<string, string>()
  for (const raw of add) {
    if (!raw || typeof raw !== 'object') throw new BoardError('Each shape must be an object.')
    const wanted = String(raw.id ?? '').replace(/[^\w-]+/g, '-').slice(0, 56)
    const id = wanted && !all.has(wanted) && !put.has(wanted) ? wanted : `${wanted || 's'}-${randomUUID().slice(0, 6)}`
    if (raw.id !== undefined && !renamed.has(String(raw.id))) renamed.set(String(raw.id), id)
    const { element, placed } = build(raw, id, ++z)
    put.set(id, element)
    if (!placed) loose.push(id)
  }
  for (const raw of update) {
    const id = String(raw?.id ?? ''), old = all.get(id)
    if (!old) throw new BoardError(`There is no element "${id}" on this board. Use read_board to see the ids.`)
    put.set(id, build({ ...raw, type: raw.type ?? old.type }, id, old.z, old).element)
  }

  for (const element of put.values()) for (const end of ['from', 'to'] as const) {
    if (!element[end]) continue
    const id = renamed.get(element[end]) ?? element[end]
    const target = put.get(id) ?? all.get(id)
    if (!target || !isBox(target)) throw new BoardError(`An arrow points at "${element[end]}", but there is no shape with that id.`)
    element[end] = id
  }

  if (loose.length) {
    const placedNow = [...put.values()].filter(e => !loose.includes(e.id) && !e.from && !e.to).map(e => bounds(e))
    const taken = [...oldBounds, ...placedNow]
    let y = taken.length ? Math.max(...taken.map(r => r.y + r.h)) + GAP_Y : 0
    const left = taken.length ? Math.min(...taken.map(r => r.x)) : 0
    const rows = layers(loose, [...put.values()].filter(e => e.from && e.to)).map(row => row.map(id => put.get(id)))
    const widthOf = (row: any[]) => row.reduce((sum, e) => sum + e.w, 0) + GAP_X * (row.length - 1)
    const widest = Math.max(...rows.map(widthOf))
    for (const row of rows) {
      const height = Math.max(...row.map(e => e.h))
      let x = left + (widest - widthOf(row)) / 2
      for (const element of row) {
        element.x = Math.round(x); element.y = Math.round(y + (height - element.h) / 2)
        x += element.w + GAP_X
      }
      y += height + GAP_Y
    }
  }

  const merged = new Map<string, any>([...all, ...put])
  for (const [id, element] of merged) {
    const joined = [element.from, element.to].filter(Boolean)
    if (!joined.length) continue
    // Shapes may have moved or gone: attached ends follow.
    if (joined.every((end: string) => !put.has(end) && all.has(end)) && !put.has(id)) continue
    put.set(id, attach(element, merged))
  }
  const elements = [...put.values()].map(element => {
    const parsed = elementSchema.safeParse(element)
    if (!parsed.success) throw new BoardError(`Shape "${element.id}": ${parsed.error.issues.map(issue => `${issue.path.join('.')} ${issue.message}`).join('; ')}`)
    return parsed.data
  })
  return { patch: { put: elements, remove }, ids: elements.filter(e => !all.has(e.id)).map(e => e.id) }
}

function attach(element: any, on: Map<string, any>) {
  const points = element.points.map((p: [number, number]) => [...p])
  const from = element.from ? on.get(element.from) : null, to = element.to ? on.get(element.to) : null
  const middle = (box: BoxElement): [number, number] => [box.x + box.w / 2, box.y + box.h / 2]
  const last = points.length - 1
  if (from) points[0] = edgePoint(from, last > 1 ? points[1] : to ? middle(to) : points[last])
  if (to) points[last] = edgePoint(to, last > 1 ? points[last - 1] : from ? middle(from) : points[0])
  return { ...element, points, from: from ? element.from : null, to: to ? element.to : null }
}

const round = (value: number) => Math.round(value)
/** What read_board tells an agent: short, in the same words it writes with. */
export function describeElement(element: Element): Record<string, unknown> {
  const { type, id } = element
  const style = { ...(element.stroke !== 'ink' ? { color: element.stroke } : {}), ...(element.fill ? { fill: element.fill } : {}) }
  if (type === 'line' || type === 'arrow') return { id, type, ...(element.from ? { from: element.from } : {}), ...(element.to ? { to: element.to } : {}), ...(element.text ? { text: element.text } : {}), points: element.points.map(p => p.map(round)), ...style }
  const box = bounds(element), place = { x: round(box.x), y: round(box.y), width: round(box.w), height: round(box.h) }
  if (type === 'freehand') return { id, type, ...place, point_count: element.points.length, ...style }
  if (type === 'card') return { id, type, ...place, item: element.ref }
  if (type === 'image') return { id, type, ...place, image_id: element.src.split('/').pop() }
  return { id, type, ...place, text: element.text, ...style }
}
