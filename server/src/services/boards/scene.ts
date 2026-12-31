import { z } from 'zod'

// What a board is made of. The shape model follows drafftink-core 0.1.0
// (MIT OR Apache-2.0), see THIRD_PARTY_NOTICES.md. The browser has the same
// types in client/src/services/board/types.ts.

export const LINK_KINDS = ['note', 'board', 'task', 'event', 'day'] as const
export type LinkKind = (typeof LINK_KINDS)[number]
export const CARD_KINDS = ['note', 'board', 'task', 'event'] as const

export const COLORS = ['ink', 'gray', 'red', 'orange', 'yellow', 'green', 'teal', 'blue', 'purple', 'pink'] as const
/** A palette name (adapts to light and dark), or a fixed #rrggbb. */
const color = z.union([z.enum(COLORS), z.string().regex(/^#[0-9a-f]{6}$/i)])

const number = z.number().finite().min(-1e6).max(1e6)
const size = z.number().finite().min(0).max(1e6)
const point = z.tuple([number, number])
const elementId = z.string().regex(/^[\w-]{1,64}$/)

const base = {
  id: elementId,
  z: z.number().finite(),
  stroke: color.default('ink'),
  fill: color.nullable().default(null),
  width: z.number().min(0.5).max(24).default(2),
  /** 0 = clean lines, 1 = hand-drawn, 2 = very sketchy. */
  rough: z.number().min(0).max(2).default(1),
  seed: z.number().int().min(0).max(2 ** 31 - 1).default(1),
  group: elementId.nullable().default(null)
}
const box = { x: number, y: number, w: size, h: size }
const text = { text: z.string().max(10_000).default(''), size: z.number().min(6).max(200).default(20) }

const shape = z.object({ type: z.enum(['rectangle', 'ellipse', 'diamond']), ...base, ...box, ...text })
const label = z.object({ type: z.literal('text'), ...base, ...box, ...text })
const line = z.object({
  type: z.enum(['line', 'arrow']), ...base, ...text,
  points: z.array(point).min(2).max(200),
  /** Ids of the elements the two ends are attached to. */
  from: elementId.nullable().default(null),
  to: elementId.nullable().default(null)
})
const freehand = z.object({ type: z.literal('freehand'), ...base, points: z.array(point).min(1).max(5000) })
const image = z.object({ type: z.literal('image'), ...base, ...box, src: z.string().regex(/^\/api\/images\/[0-9a-f-]{36}$/i) })
const card = z.object({ type: z.literal('card'), ...base, ...box, ref: z.object({ kind: z.enum(CARD_KINDS), id: z.string().uuid() }) })

export const elementSchema = z.discriminatedUnion('type', [shape.extend({ type: z.literal('rectangle') }), shape.extend({ type: z.literal('ellipse') }), shape.extend({ type: z.literal('diamond') }), label, line.extend({ type: z.literal('line') }), line.extend({ type: z.literal('arrow') }), freehand, image, card])
export type Element = z.infer<typeof elementSchema>
export type BoxElement = Extract<Element, { w: number }>

export const MAX_ELEMENTS = 5000
export const patchSchema = z.object({
  put: z.array(elementSchema).max(MAX_ELEMENTS).default([]),
  remove: z.array(elementId).max(MAX_ELEMENTS).default([])
})
export type Patch = z.infer<typeof patchSchema>

export class BoardError extends Error { statusCode = 400 }

/** Adds or replaces elements by id, then removes others. Back to front by z. */
export function applyPatch(elements: Element[], patch: Patch): Element[] {
  const byId = new Map(elements.map(element => [element.id, element]))
  for (const element of patch.put) byId.set(element.id, element)
  for (const id of patch.remove) byId.delete(id)
  if (byId.size > MAX_ELEMENTS) throw new BoardError(`A board can hold ${MAX_ELEMENTS} elements.`)
  return [...byId.values()].sort((a, b) => a.z - b.z)
}

export type Rect = { x: number; y: number; w: number; h: number }
export function bounds(element: Element): Rect {
  if ('w' in element) return { x: element.x, y: element.y, w: element.w, h: element.h }
  const xs = element.points.map(p => p[0]), ys = element.points.map(p => p[1])
  const x = Math.min(...xs), y = Math.min(...ys)
  return { x, y, w: Math.max(...xs) - x, h: Math.max(...ys) - y }
}

export const boardText = (elements: Element[]) =>
  elements.map(element => 'text' in element ? element.text.trim() : '').filter(Boolean).join('\n')

const LINE_HEIGHT = 1.25
/** Room the text needs; the hand-drawn font is about half as wide as it is high. */
export function measure(value: string, fontSize: number) {
  const lines = value.split('\n')
  return { w: Math.ceil(Math.max(...lines.map(l => l.length), 1) * fontSize * 0.52), h: Math.ceil(lines.length * fontSize * LINE_HEIGHT) }
}

export function wrap(value: string, columns: number): string {
  return value.split('\n').map(paragraph => {
    const lines = ['']
    for (const word of paragraph.split(' ')) {
      const last = lines[lines.length - 1]
      if (last && last.length + word.length + 1 > columns) lines.push(word)
      else lines[lines.length - 1] = last ? `${last} ${word}` : word
    }
    return lines.join('\n')
  }).join('\n')
}

/** Where the line from the middle of a box towards `target` leaves the box. */
export function edgePoint(element: BoxElement, target: [number, number], gap = 6): [number, number] {
  const cx = element.x + element.w / 2, cy = element.y + element.h / 2
  const dx = target[0] - cx, dy = target[1] - cy
  const distance = Math.hypot(dx, dy)
  if (!distance) return [cx, cy]
  const a = element.w / 2 || 1, b = element.h / 2 || 1
  const t = element.type === 'ellipse' ? 1 / Math.hypot(dx / a, dy / b)
    : element.type === 'diamond' ? 1 / (Math.abs(dx) / a + Math.abs(dy) / b)
    : Math.min(dx ? a / Math.abs(dx) : Infinity, dy ? b / Math.abs(dy) : Infinity)
  const reach = Math.min(1, t + gap / distance)
  return [Math.round(cx + dx * reach), Math.round(cy + dy * reach)]
}
