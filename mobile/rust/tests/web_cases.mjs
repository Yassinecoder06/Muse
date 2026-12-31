// Writes web_cases.txt: what the web's own libraries draw. Run from the project
// root after changing how boards are drawn: node mobile/rust/tests/web_cases.mjs
import { writeFileSync } from 'node:fs'
import { createRequire } from 'node:module'
import { getStroke } from 'perfect-freehand'
const rough = createRequire(import.meta.url)('roughjs')
const g = rough.generator(), CODE = { move: 0, lineTo: 1, bcurveTo: 2 }
const flat = drawables => drawables.flatMap(d => d.sets).flatMap(set => [set.type === 'fillPath' ? 9 : 8, ...set.ops.flatMap(op => [CODE[op.op], ...op.data])])
const cases = [], put = (input, out) => cases.push(`${input.join(' ')} = ${out.join(' ')}`)
for (const roughness of [0, 0.5, 1, 2]) for (const [w, h, seed] of [[160, 90, 1], [700, 40.5, 123456789], [12, 30, 2 ** 31 - 1]]) for (const filled of [0, 1]) {
  const o = { roughness, seed, stroke: 'x', strokeWidth: 2, fill: filled ? 'y' : undefined, fillStyle: 'solid', bowing: roughness, preserveVertices: roughness < 1 }
  const c = Math.min(w, h, 64) / 8
  put(['shape', 0, w, h, roughness, seed, filled], flat([g.path(`M ${c} 0 L ${w - c} 0 Q ${w} 0 ${w} ${c} L ${w} ${h - c} Q ${w} ${h} ${w - c} ${h} L ${c} ${h} Q 0 ${h} 0 ${h - c} L 0 ${c} Q 0 0 ${c} 0`, o)]))
  put(['shape', 1, w, h, roughness, seed, filled], flat([g.ellipse(w / 2, h / 2, w, h, { ...o, curveFitting: 1 })]))
  put(['shape', 2, w, h, roughness, seed, filled], flat([g.polygon([[w / 2, 0], [w, h / 2], [w / 2, h], [0, h / 2]], o)]))
}
const wave = n => Array.from({ length: n }, (_, i) => [i * 3.5, Math.sin(i / 5) * 40 + i])
for (const roughness of [0, 1, 2]) for (const points of [[[0, 0], [300, 80]], [[5, 5], [9, 7]], wave(3), wave(12)]) for (const arrow of [0, 1]) {
  const width = 3, seed = 77, o = { roughness, seed, stroke: 'x', strokeWidth: width, bowing: roughness }
  const drawn = [points.length > 2 ? g.curve(points, o) : g.line(...points[0], ...points[1], o)]
  if (arrow) {
    const end = points.at(-1), before = points.at(-2), angle = Math.atan2(end[1] - before[1], end[0] - before[0]), length = Math.min(12 + width * 3, Math.hypot(end[0] - before[0], end[1] - before[1]) * 0.6)
    const side = turn => [end[0] - length * Math.cos(angle + turn), end[1] - length * Math.sin(angle + turn)]
    drawn.push(g.linearPath([side(0.45), end, side(-0.45)], { ...o, roughness: Math.min(roughness, 0.6) }))
  }
  put(['line', arrow, width, roughness, seed, ...points.flat()], flat(drawn))
}
const zigzag = [[0, 0], [30, 2], [60, 1], [32, 4], [2, 3], [40, 60], [41, 61], [90, 10]]
for (const points of [[[4, 4]], [[0, 0], [50, 10]], [[0, 0], [1, 0], [1, 1]], zigzag, wave(80)]) for (const width of [1, 4])
  put(['pen', width, ...points.flat()], getStroke(points, { size: width * 2.2, thinning: 0.5, smoothing: 0.6, streamline: 0.35, simulatePressure: true }).flat())
writeFileSync(new URL('web_cases.txt', import.meta.url), cases.join('\n') + '\n')
console.log(`${cases.length} cases`)
