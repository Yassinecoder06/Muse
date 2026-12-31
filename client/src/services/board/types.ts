// The same shapes as server/src/services/boards/scene.ts, which checks them.
export type LinkKind = 'note' | 'board' | 'task' | 'event' | 'day'
export type CardKind = Exclude<LinkKind, 'day'>
export type Point = [number, number]
export type Rect = { x: number; y: number; w: number; h: number }

export const COLORS = ['ink', 'gray', 'red', 'orange', 'yellow', 'green', 'teal', 'blue', 'purple', 'pink'] as const

type Base = { id: string; z: number; stroke: string; fill: string | null; width: number; rough: number; seed: number; group: string | null }
type Label = { text: string; size: number }
export type ShapeElement = Base & Rect & Label & { type: 'rectangle' | 'ellipse' | 'diamond' | 'text' }
export type LineElement = Base & Label & { type: 'line' | 'arrow'; points: Point[]; from: string | null; to: string | null }
export type FreehandElement = Base & { type: 'freehand'; points: Point[] }
export type ImageElement = Base & Rect & { type: 'image'; src: string }
export type CardElement = Base & Rect & { type: 'card'; ref: { kind: CardKind; id: string } }
export type BoxElement = ShapeElement | ImageElement | CardElement
export type Element = BoxElement | LineElement | FreehandElement
export type Patch = { put: Element[]; remove: string[] }

export type Board = { id: string; title: string; revision: number; elements: Element[]; deleted_at: string | null; created_at: string; updated_at: string }
export type ItemRef = { kind: LinkKind; id: string }
export type Item = ItemRef & { title: string; when: string | null; all_day?: boolean; time?: string | null; done?: boolean; rings?: boolean; note_kind?: string }
export type ItemLink = { id: string; item: Item; element_id: string | null; from_card: boolean }
export type SearchHit = Item & { snippet: string; match: 'words' | 'meaning' }

export const isBox = (element: Element): element is BoxElement => 'w' in element
export const isLine = (element: Element): element is LineElement => element.type === 'line' || element.type === 'arrow'
export const hasText = (element: Element): element is ShapeElement | LineElement => 'text' in element
