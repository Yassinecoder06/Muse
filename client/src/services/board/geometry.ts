import { isBox, isLine, type BoxElement, type Element, type Point, type Rect } from './types'

// The camera, snapping, hit tests, resizing and stroke simplifying are ported
// from the Rust crate drafftink-core 0.1.0 (MIT OR Apache-2.0), the engine of
// Drafft.ink. See THIRD_PARTY_NOTICES.md. Diamonds, attached arrows, corner
// resizing of any shape and scaling of whole selections are Muse's own.

// ------------------------------------------------------------------- Camera

/** Screen = world × zoom + offset. */
export type Camera = { x: number; y: number; zoom: number }
export const MIN_ZOOM = 0.1, MAX_ZOOM = 10
const clamp = (value: number, low: number, high: number) => Math.min(high, Math.max(low, value))

export const toWorld = (camera: Camera, [x, y]: Point): Point => [(x - camera.x) / camera.zoom, (y - camera.y) / camera.zoom]
export const toScreen = (camera: Camera, [x, y]: Point): Point => [x * camera.zoom + camera.x, y * camera.zoom + camera.y]

/** Zooms while the given point of the screen stays where it is. */
export function zoomAt(camera: Camera, at: Point, factor: number): Camera {
  const zoom = clamp(camera.zoom * factor, MIN_ZOOM, MAX_ZOOM), [x, y] = toWorld(camera, at)
  return { zoom, x: at[0] - x * zoom, y: at[1] - y * zoom }
}

export function fitTo(area: Rect | null, view: { w: number; h: number }, padding = 70, maxZoom = 1.25): Camera {
  if (!area) return { x: view.w / 2, y: view.h / 2, zoom: 1 }
  const zoom = clamp(Math.min(Math.max(view.w - padding * 2, 1) / (area.w || 1), Math.max(view.h - padding * 2, 1) / (area.h || 1)), MIN_ZOOM, maxZoom)
  return { zoom, x: view.w / 2 - (area.x + area.w / 2) * zoom, y: view.h / 2 - (area.y + area.h / 2) * zoom }
}

// ------------------------------------------------------------------- Bounds

export function rectOf(a: Point, b: Point): Rect {
  return { x: Math.min(a[0], b[0]), y: Math.min(a[1], b[1]), w: Math.abs(a[0] - b[0]), h: Math.abs(a[1] - b[1]) }
}
export function bounds(element: Element): Rect {
  if (isBox(element)) return { x: element.x, y: element.y, w: element.w, h: element.h }
  let [x0, y0] = element.points[0], x1 = x0, y1 = y0
  for (const [x, y] of element.points) { x0 = Math.min(x0, x); y0 = Math.min(y0, y); x1 = Math.max(x1, x); y1 = Math.max(y1, y) }
  return { x: x0, y: y0, w: x1 - x0, h: y1 - y0 }
}
export function boundsOf(elements: Element[]): Rect | null {
  if (!elements.length) return null
  const all = elements.map(bounds), x = Math.min(...all.map(r => r.x)), y = Math.min(...all.map(r => r.y))
  return { x, y, w: Math.max(...all.map(r => r.x + r.w)) - x, h: Math.max(...all.map(r => r.y + r.h)) - y }
}
export const middle = ({ x, y, w, h }: Rect): Point => [x + w / 2, y + h / 2]
export const inside = (inner: Rect, outer: Rect) => inner.x >= outer.x && inner.y >= outer.y && inner.x + inner.w <= outer.x + outer.w && inner.y + inner.h <= outer.y + outer.h

// ----------------------------------------------------------------- Snapping

export const GRID = 20
const ANGLE = 15
/** The end of a line, turned to the nearest 15° without changing its length. */
export function snapAngle(start: Point, end: Point): Point {
  const dx = end[0] - start[0], dy = end[1] - start[1], length = Math.hypot(dx, dy)
  if (length < 0.001) return end
  const angle = Math.round(Math.atan2(dy, dx) * 180 / Math.PI / ANGLE) * ANGLE * Math.PI / 180
  return [start[0] + length * Math.cos(angle), start[1] + length * Math.sin(angle)]
}
export const snapToGrid = ([x, y]: Point): Point => [Math.round(x / GRID) * GRID, Math.round(y / GRID) * GRID]

export type Guide = { axis: 'x' | 'y'; at: number }
/** Lines up the edges and middle of a moving box with those of others; each axis on its own. */
export function snapBox(moving: Rect, others: Rect[], reach: number): { dx: number; dy: number; guides: Guide[] } {
  const axis = (start: number, size: number, lines: (r: Rect) => number[]) => {
    let best: { delta: number; at: number } | null = null
    for (const other of others) for (const at of lines(other)) for (const mine of [start, start + size / 2, start + size])
      if (Math.abs(at - mine) < Math.min(reach, best ? Math.abs(best.delta) : Infinity)) best = { delta: at - mine, at }
    return best as { delta: number; at: number } | null
  }
  const x = axis(moving.x, moving.w, r => [r.x, r.x + r.w / 2, r.x + r.w]), y = axis(moving.y, moving.h, r => [r.y, r.y + r.h / 2, r.y + r.h])
  return { dx: x?.delta ?? 0, dy: y?.delta ?? 0, guides: [...(x ? [{ axis: 'x' as const, at: x.at }] : []), ...(y ? [{ axis: 'y' as const, at: y.at }] : [])] }
}

// ---------------------------------------------------------------- Hit tests

export function distanceToSegment([px, py]: Point, a: Point, b: Point) {
  const vx = b[0] - a[0], vy = b[1] - a[1], length = vx * vx + vy * vy
  const t = length ? clamp(((px - a[0]) * vx + (py - a[1]) * vy) / length, 0, 1) : 0
  return Math.hypot(px - a[0] - t * vx, py - a[1] - t * vy)
}
function insideShape(element: BoxElement, [x, y]: Point, tolerance: number) {
  const a = element.w / 2 + tolerance, b = element.h / 2 + tolerance
  if (a <= 0 || b <= 0) return false
  const dx = Math.abs(x - element.x - element.w / 2) / a, dy = Math.abs(y - element.y - element.h / 2) / b
  return element.type === 'ellipse' ? dx * dx + dy * dy <= 1 : element.type === 'diamond' ? dx + dy <= 1 : dx <= 1 && dy <= 1
}
export function hits(element: Element, point: Point, tolerance: number): boolean {
  if (isBox(element)) {
    if (!insideShape(element, point, tolerance)) return false
    // An empty outline lets you click what lies behind it.
    const open = element.type !== 'text' && element.type !== 'image' && element.type !== 'card' && !element.fill && !element.text
    return !open || !insideShape(element, point, -tolerance - element.width)
  }
  const reach = tolerance + element.width / 2, { points } = element
  return points.length === 1 ? Math.hypot(point[0] - points[0][0], point[1] - points[0][1]) <= reach
    : points.some((end, index) => index > 0 && distanceToSegment(point, points[index - 1], end) <= reach)
}
/** The front element under the point. */
export const elementAt = (elements: Element[], point: Point, tolerance: number) => [...elements].reverse().find(element => hits(element, point, tolerance)) ?? null
/** The box an arrow drawn to this point should hold on to. */
export const boxAt = (elements: Element[], point: Point, tolerance: number, not?: string | null) =>
  [...elements].reverse().find((element): element is BoxElement => isBox(element) && element.id !== not && insideShape(element, point, tolerance)) ?? null

// ------------------------------------------------------------------ Changing

const r = (value: number) => Math.round(value * 100) / 100
export function moveBy<T extends Element>(element: T, dx: number, dy: number): T {
  return isBox(element) ? { ...element, x: r(element.x + dx), y: r(element.y + dy) } : { ...element, points: element.points.map(([x, y]) => [r(x + dx), r(y + dy)]) } as T
}

export type Handle = 'nw' | 'n' | 'ne' | 'e' | 'se' | 's' | 'sw' | 'w'
export const HANDLES: Handle[] = ['nw', 'n', 'ne', 'e', 'se', 's', 'sw', 'w']
export function handlePoint({ x, y, w, h }: Rect, handle: Handle): Point {
  return [handle.includes('w') ? x : handle.includes('e') ? x + w : x + w / 2, handle.includes('n') ? y : handle.includes('s') ? y + h : y + h / 2]
}
/** The box after pulling a handle to a point. It may flip over; `keep` holds its proportions. */
export function pullHandle(box: Rect, handle: Handle, [px, py]: Point, keep: boolean): Rect {
  let x0 = box.x, y0 = box.y, x1 = box.x + box.w, y1 = box.y + box.h
  if (handle.includes('w')) x0 = px
  if (handle.includes('e')) x1 = px
  if (handle.includes('n')) y0 = py
  if (handle.includes('s')) y1 = py
  if (keep && handle.length === 2 && box.w && box.h) {
    const scale = Math.max(Math.abs(x1 - x0) / box.w, Math.abs(y1 - y0) / box.h)
    const w = box.w * scale * (Math.sign(x1 - x0) || 1), h = box.h * scale * (Math.sign(y1 - y0) || 1)
    if (handle.includes('w')) x0 = x1 - w; else x1 = x0 + w
    if (handle.includes('n')) y0 = y1 - h; else y1 = y0 + h
  }
  const rect = rectOf([x0, y0], [x1, y1])
  return { ...rect, w: Math.max(rect.w, 1), h: Math.max(rect.h, 1) }
}
/** An element that was in `from`, stretched with it to `to`. */
export function stretch<T extends Element>(element: T, from: Rect, to: Rect): T {
  const sx = from.w ? to.w / from.w : 1, sy = from.h ? to.h / from.h : 1
  const at = ([x, y]: Point): Point => [r(to.x + (x - from.x) * sx), r(to.y + (y - from.y) * sy)]
  if (!isBox(element)) return { ...element, points: element.points.map(at) }
  const [x, y] = at([element.x, element.y])
  return { ...element, x, y, w: r(element.w * sx), h: r(element.h * sy), ...(element.type === 'text' ? { size: clamp(r(element.size * sy), 6, 200) } : {}) }
}

/** Where the line from the middle of a box towards `target` leaves the box. */
export function edgePoint(element: BoxElement, target: Point, gap = 6): Point {
  const [cx, cy] = middle(element), dx = target[0] - cx, dy = target[1] - cy, distance = Math.hypot(dx, dy)
  if (!distance) return [cx, cy]
  const a = element.w / 2 || 1, b = element.h / 2 || 1
  const t = element.type === 'ellipse' ? 1 / Math.hypot(dx / a, dy / b)
    : element.type === 'diamond' ? 1 / (Math.abs(dx) / a + Math.abs(dy) / b)
    : Math.min(dx ? a / Math.abs(dx) : Infinity, dy ? b / Math.abs(dy) : Infinity)
  const reach = Math.min(1, t + gap / distance)
  return [r(cx + dx * reach), r(cy + dy * reach)]
}

/** The lines and arrows that must move because an element they hold on to changed or went away. */
export function followers(elements: Element[], changed: Set<string>): Element[] {
  const byId = new Map(elements.map(element => [element.id, element]))
  return elements.flatMap(element => {
    if (!isLine(element) || !(element.from || element.to)) return []
    if (![element.id, element.from, element.to].some(id => id && changed.has(id))) return []
    const box = (id: string | null) => { const found = id ? byId.get(id) : null; return found && isBox(found) ? found : null }
    const from = box(element.from), to = box(element.to), points = [...element.points], last = points.length - 1
    if (from) points[0] = edgePoint(from, last > 1 ? points[1] : to ? middle(to) : points[last])
    if (to) points[last] = edgePoint(to, last > 1 ? points[last - 1] : from ? middle(from) : points[0])
    return [{ ...element, points, from: from ? element.from : null, to: to ? element.to : null }]
  })
}

/** Ramer-Douglas-Peucker: drops the points of a stroke that nobody would miss. */
export function simplify(points: Point[], tolerance: number): Point[] {
  if (points.length < 3) return points
  const first = points[0], last = points[points.length - 1]
  let far = 0, index = 0
  for (let i = 1; i < points.length - 1; i++) { const d = distanceToSegment(points[i], first, last); if (d > far) { far = d; index = i } }
  if (far <= tolerance) return [first, last]
  return [...simplify(points.slice(0, index + 1), tolerance).slice(0, -1), ...simplify(points.slice(index), tolerance)]
}
