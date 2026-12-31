import type { LineElement, ShapeElement } from './types'

export const FONT = '"Patrick Hand", "Segoe Print", "Comic Sans MS", cursive, sans-serif'
export const LINE_HEIGHT = 1.25
const PAD = 12
let context: CanvasRenderingContext2D | null = null
export function textWidth(text: string, size: number) {
  context ??= document.createElement('canvas').getContext('2d')!
  context.font = `${size}px ${FONT}`
  return context.measureText(text).width
}

/** Ellipses and diamonds only have their middle to write in. */
const ROOM = { rectangle: 1, text: 1, ellipse: 0.7, diamond: 0.5 }
export const roomFor = (element: ShapeElement) => element.type === 'text' ? Infinity : Math.max(element.w * ROOM[element.type] - PAD * 2, element.size)

export function wrapped(text: string, size: number, room: number): string[] {
  if (room === Infinity) return text.split('\n')
  return text.split('\n').flatMap(paragraph => {
    const lines: string[] = []
    let line = ''
    for (let word of paragraph.split(' ')) {
      if (line && textWidth(`${line} ${word}`, size) > room) { lines.push(line); line = '' }
      // A word wider than the shape is cut.
      while (!line && word.length > 1 && textWidth(word, size) > room) {
        let end = word.length - 1
        while (end > 1 && textWidth(word.slice(0, end), size) > room) end--
        lines.push(word.slice(0, end)); word = word.slice(end)
      }
      line = line ? `${line} ${word}` : word
    }
    return [...lines, line]
  })
}

/** The element with room for its text: a text takes its exact size, a shape only grows. */
export function fitText<T extends ShapeElement | LineElement>(element: T): T {
  if (!('w' in element)) return element
  const lines = wrapped(element.text, element.size, roomFor(element)), high = lines.length * element.size * LINE_HEIGHT
  if (element.type === 'text') return { ...element, w: Math.ceil(Math.max(...lines.map(line => textWidth(line, element.size)), 8)), h: Math.ceil(high) }
  const needed = Math.ceil((high + PAD) / ROOM[element.type])
  return element.text && needed > element.h ? { ...element, h: needed } : element
}
