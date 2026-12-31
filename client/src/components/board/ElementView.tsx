import { memo, useMemo } from 'react'
import rough from 'roughjs'
import type { Options } from 'roughjs/bin/core'
import { getStroke } from 'perfect-freehand'
import { Bell, Calendar, CheckSquare, FileText, PenTool, Square } from 'lucide-react'
import { resolveApiImageSrc } from '../../services/api'
import { KIND_LABEL, whenLabel } from '../../services/items'
import { LINE_HEIGHT, FONT, roomFor, textWidth, wrapped } from '../../services/board/text'
import { hasText, isLine, type CardElement, type Element, type FreehandElement, type Item, type LineElement, type Point, type ShapeElement } from '../../services/board/types'

const generator = rough.generator()
/** Palette names follow the theme; #rrggbb stays as it is. */
export const strokeColor = (color: string) => color.startsWith('#') ? color : `var(--bs-${color})`
export const fillColor = (color: string) => color.startsWith('#') ? color : `var(--bf-${color})`

type Paths = { d: string; stroke: string; fill: string; width: number }[]
function toPaths(drawables: ReturnType<typeof generator.path>[], width: number): Paths {
  return drawables.flatMap(drawable => generator.toPaths(drawable)).map(({ d, stroke, fill }) => ({ d, stroke, fill: fill || 'none', width: stroke === 'none' ? 0 : width }))
}

function boxPaths({ type, w, h, stroke, fill, width, rough: roughness, seed }: ShapeElement): Paths {
  const options: Options = { roughness, seed, stroke: strokeColor(stroke), strokeWidth: width, fill: fill ? fillColor(fill) : undefined, fillStyle: 'solid', bowing: roughness, preserveVertices: roughness < 1 }
  if (type === 'ellipse') return toPaths([generator.ellipse(w / 2, h / 2, w, h, { ...options, curveFitting: 1 })], width)
  if (type === 'diamond') return toPaths([generator.polygon([[w / 2, 0], [w, h / 2], [w / 2, h], [0, h / 2]], options)], width)
  const c = Math.min(w, h, 64) / 8
  return toPaths([generator.path(`M ${c} 0 L ${w - c} 0 Q ${w} 0 ${w} ${c} L ${w} ${h - c} Q ${w} ${h} ${w - c} ${h} L ${c} ${h} Q 0 ${h} 0 ${h - c} L 0 ${c} Q 0 0 ${c} 0`, options)], width)
}

function linePaths({ type, points, stroke, width, rough: roughness, seed }: LineElement): Paths {
  const options: Options = { roughness, seed, stroke: strokeColor(stroke), strokeWidth: width, bowing: roughness }
  const drawn = [points.length > 2 ? generator.curve(points, options) : generator.line(...points[0], ...points[1], options)]
  if (type === 'arrow') {
    const end = points[points.length - 1], before = points[points.length - 2]
    const angle = Math.atan2(end[1] - before[1], end[0] - before[0]), length = Math.min(12 + width * 3, Math.hypot(end[0] - before[0], end[1] - before[1]) * 0.6)
    const side = (turn: number): Point => [end[0] - length * Math.cos(angle + turn), end[1] - length * Math.sin(angle + turn)]
    drawn.push(generator.linearPath([side(0.45), end, side(-0.45)], { ...options, roughness: Math.min(roughness, 0.6) }))
  }
  return toPaths(drawn, width)
}

function strokeOutline({ points, width }: FreehandElement) {
  const outline = getStroke(points, { size: width * 2.2, thinning: 0.5, smoothing: 0.6, streamline: 0.35, simulatePressure: true })
  if (!outline.length) return ''
  const mid = (a: number[], b: number[]) => `${((a[0] + b[0]) / 2).toFixed(1)} ${((a[1] + b[1]) / 2).toFixed(1)}`
  return `M ${mid(outline[0], outline[1] ?? outline[0])} ` + outline.map((p, i) => i ? `Q ${p[0].toFixed(1)} ${p[1].toFixed(1)} ${mid(p, outline[(i + 1) % outline.length])}` : '').join(' ') + ' Z'
}

function Lines({ lines, x, y, size, color, centered, halo }: { lines: string[]; x: number; y: number; size: number; color: string; centered: boolean; halo?: boolean }) {
  return <text fontFamily={FONT} fontSize={size} fill={color} textAnchor={centered ? 'middle' : 'start'} style={{ whiteSpace: 'pre', userSelect: 'none' }} {...(halo ? { stroke: 'var(--board-bg)', strokeWidth: 6, paintOrder: 'stroke', strokeLinejoin: 'round' as const } : {})}>
    {lines.map((line, index) => <tspan key={index} x={x} y={y + (index + 0.76) * size * LINE_HEIGHT}>{line || ' '}</tspan>)}
  </text>
}

/** Cuts a text at the width of a card. */
function cut(text: string, size: number, room: number, rows: number) {
  const lines = wrapped(text, size, room)
  if (lines.length <= rows) return lines
  let last = lines[rows - 1]
  while (last && textWidth(`${last}…`, size) > room) last = last.slice(0, -1)
  return [...lines.slice(0, rows - 1), `${last}…`]
}

const ICONS = { note: FileText, board: PenTool, task: Square, event: Calendar }
function Card({ element, item, onToggle }: { element: CardElement; item?: Item | null; onToggle?: (item: Item) => void }) {
  const { w, h, ref } = element
  const Icon = item?.done ? CheckSquare : item?.rings && ref.kind !== 'task' ? Bell : ICONS[ref.kind]
  const size = 19, rows = Math.max(1, Math.floor((h - 44) / (size * LINE_HEIGHT)))
  const label = item ? [item.rings ? 'Alarm' : KIND_LABEL[ref.kind], whenLabel(item)].filter(Boolean).join(' · ') : item === null ? `${KIND_LABEL[ref.kind]} no longer there` : KIND_LABEL[ref.kind]
  const toggles = ref.kind === 'task' && item && onToggle
  return <>
    <rect width={w} height={h} rx={10} fill="var(--card-bg)" stroke={`var(--card-${ref.kind})`} strokeWidth={1.5}/>
    <g className={toggles ? 'board-card-check' : undefined} onPointerDown={toggles ? event => { event.stopPropagation(); onToggle(item) } : undefined}>
      {toggles && <title>{item.done ? 'Mark as not done' : 'Mark as done'}</title>}
      <rect x={4} y={4} width={32} height={34} fill="transparent"/>
      <Icon x={12} y={12} width={18} height={18} stroke={`var(--card-${ref.kind})`}/>
    </g>
    <g opacity={item?.done ? 0.55 : 1} textDecoration={item?.done ? 'line-through' : undefined}><Lines lines={cut(item?.title ?? '…', size, w - 54, rows)} x={40} y={8} size={size} color="var(--bs-ink)" centered={false}/></g>
    <Lines lines={cut(label, 14, w - 26, 1)} x={13} y={h - 27} size={14} color="var(--card-label)" centered={false}/>
  </>
}

/** One element, drawn by hand. Moving a shape does not redraw its lines. */
export const ElementView = memo(function ElementView({ element, item, editing, onToggle }: { element: Element; item?: Item | null; editing?: boolean; onToggle?: (item: Item) => void }) {
  const drawn = element.type === 'rectangle' || element.type === 'ellipse' || element.type === 'diamond'
  const look = [element.type, element.stroke, element.fill, element.width, element.rough, element.seed]
  const paths = useMemo(() => drawn ? boxPaths(element as ShapeElement) : isLine(element) ? linePaths(element) : null, [...look, ...(drawn ? [element.w, element.h] : isLine(element) ? [element.points] : [])])
  const pen = useMemo(() => element.type === 'freehand' ? strokeOutline(element) : '', [element])
  const box = 'w' in element
  return <g data-element={element.id} transform={box ? `translate(${element.x} ${element.y})` : undefined}>
    {paths?.map((path, index) => <path key={index} d={path.d} stroke={path.stroke} strokeWidth={path.width} fill={path.fill} strokeLinecap="round" strokeLinejoin="round"/>)}
    {pen && <path d={pen} fill={strokeColor(element.stroke)}/>}
    {element.type === 'image' && <image href={resolveApiImageSrc(element.src)} width={element.w} height={element.h} preserveAspectRatio="none"/>}
    {element.type === 'card' && <Card element={element} item={item} onToggle={onToggle}/>}
    {!editing && hasText(element) && element.text && (() => {
      const color = strokeColor(element.stroke)
      if (isLine(element)) {
        const lines = element.text.split('\n'), last = element.points.length - 1, at = Math.floor(last / 2), a = element.points[at], b = last % 2 ? element.points[at + 1] : a
        return <Lines lines={lines} x={(a[0] + b[0]) / 2} y={(a[1] + b[1]) / 2 - lines.length * element.size * LINE_HEIGHT / 2} size={element.size} color={color} centered halo/>
      }
      if (element.type === 'text') return <Lines lines={element.text.split('\n')} x={0} y={0} size={element.size} color={color} centered={false}/>
      const lines = wrapped(element.text, element.size, roomFor(element))
      return <Lines lines={lines} x={element.w / 2} y={(element.h - lines.length * element.size * LINE_HEIGHT) / 2} size={element.size} color={color} centered/>
    })()}
  </g>
})
