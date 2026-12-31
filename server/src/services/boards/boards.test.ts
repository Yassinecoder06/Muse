import assert from 'node:assert/strict'
import test from 'node:test'
import { agentPatch, describeElement, layers } from './agent-shapes.js'
import { applyPatch, bounds, edgePoint, elementSchema, patchSchema, wrap, type BoxElement, type Element } from './scene.js'
import { chunks } from '../providers/local-embedding.js'
import { visibleKinds } from '../workspace-tools.js'
import { itemRef } from '../link.service.js'

const draw = (add: any[], on: Element[] = []) => { const { patch } = agentPatch(on, add); return applyPatch(on, patch) }
const overlap = (a: Element, b: Element) => { const p = bounds(a), q = bounds(b); return p.x < q.x + q.w && q.x < p.x + p.w && p.y < q.y + q.h && q.y < p.y + p.h }

test('a diagram without positions is laid out along its arrows, with nothing on top of anything', () => {
  const scene = draw([
    { type: 'rectangle', id: 'web', text: 'Web app' }, { type: 'ellipse', id: 'phone', text: 'Phone with a rather long name that wraps' },
    { type: 'rectangle', id: 'api', text: 'API' }, { type: 'diamond', id: 'ok', text: 'Allowed?' }, { type: 'rectangle', id: 'db', text: 'Postgres' },
    { type: 'arrow', from: 'web', to: 'api', text: 'HTTPS' }, { type: 'arrow', from: 'phone', to: 'api' }, { type: 'arrow', from: 'api', to: 'ok' }, { type: 'arrow', from: 'ok', to: 'db' }
  ])
  const boxes = scene.filter(e => 'w' in e), y = (id: string) => bounds(scene.find(e => e.id === id)!).y
  for (const a of boxes) for (const b of boxes) if (a !== b) assert.ok(!overlap(a, b), `${a.id} covers ${b.id}`)
  assert.ok(y('web') < y('api') && y('phone') < y('api') && y('api') < y('ok') && y('ok') < y('db'))
  const arrow = scene.find(e => e.type === 'arrow')!
  assert.ok('points' in arrow && arrow.points[1][1] > arrow.points[0][1], 'the arrow points down')
})

test('layout survives loops, self arrows and wide rows', () => {
  assert.deepEqual(layers(['a', 'b', 'c'], [{ from: 'a', to: 'b' }, { from: 'b', to: 'c' }, { from: 'c', to: 'a' }]).flat().sort(), ['a', 'b', 'c'])
  assert.deepEqual(layers(['a'], [{ from: 'a', to: 'a' }]), [['a']])
  assert.equal(layers(Array.from({ length: 14 }, (_, i) => `s${i}`), []).length, 3)
})

test('new shapes go below what is already there, and never take over its ids', () => {
  const first = draw([{ type: 'sticky', id: 'idea', text: 'One', x: 0, y: 0 }])
  const second = draw([{ type: 'sticky', id: 'idea', text: 'Two' }, { type: 'arrow', from: 'idea', to: first[0].id }], first)
  assert.equal(second.length, 3)
  assert.equal(second.filter(e => 'text' in e && e.text === 'One').length, 1)
  const added = second.find(e => 'text' in e && e.text === 'Two')!
  assert.ok(!overlap(first[0], added))
})

test('moving a shape takes its arrows along; erasing one lets go of them', () => {
  const scene = draw([{ type: 'rectangle', id: 'a', x: 0, y: 0 }, { type: 'rectangle', id: 'b', x: 0, y: 300 }, { type: 'arrow', id: 'ab', from: 'a', to: 'b' }])
  const moved = applyPatch(scene, agentPatch(scene, [], [{ id: 'b', x: 900 }]).patch)
  const end = (list: Element[]) => { const e = list.find(x => x.id === 'ab') as any; return e.points[1] }
  assert.ok(end(moved)[0] > end(scene)[0] + 500)
  const erased = applyPatch(scene, agentPatch(scene, [], [], ['b']).patch)
  assert.equal((erased.find(e => e.id === 'ab') as any).to, null)
})

test('changing one thing about a shape leaves the rest alone', () => {
  const scene = draw([{ type: 'sticky', id: 's', text: 'Hello', x: 10, y: 20, color: 'red' }])
  const [after] = applyPatch(scene, agentPatch(scene, [], [{ id: 's', fill: 'blue' }]).patch) as any[]
  assert.deepEqual({ ...after, fill: 0 }, { ...(scene[0] as any), fill: 0 })
  assert.equal(after.fill, 'blue')
})

test('mistakes are explained to the agent', () => {
  assert.throws(() => draw([{ type: 'arrow', from: 'x', to: 'y' }]), /no shape with that id/)
  assert.throws(() => draw([{ type: 'hexagon' }]), /Unknown shape type/)
  assert.throws(() => draw([{ type: 'rectangle', color: 'magenta-ish' }]), /Unknown color/)
  assert.throws(() => draw([{ type: 'freehand' }]), /points/)
  assert.throws(() => agentPatch([], [], [{ id: 'nope', text: 'x' }]), /read_board/)
  assert.throws(() => draw([{ type: 'card', item: { kind: 'note', id: 'not-a-uuid' } }]))
})

test('two writers changing different shapes both keep their work', () => {
  const scene = draw([{ type: 'rectangle', id: 'a', x: 0, y: 0 }, { type: 'rectangle', id: 'b', x: 300, y: 0 }])
  const mine = patchSchema.parse({ put: [{ ...scene[0], stroke: 'red' }] }), theirs = agentPatch(scene, [], [{ id: 'b', color: 'blue' }]).patch
  const result = applyPatch(applyPatch(scene, mine), theirs)
  assert.deepEqual(result.map(e => e.stroke), ['red', 'blue'])
})

test('only safe image addresses and sane numbers are stored', () => {
  const image = { type: 'image', id: 'i', z: 1, x: 0, y: 0, w: 1, h: 1 }
  assert.equal(elementSchema.safeParse({ ...image, src: 'https://evil.example/x.png' }).success, false)
  assert.equal(elementSchema.safeParse({ ...image, src: '/api/images/00000000-0000-4000-8000-000000000000' }).success, true)
  assert.equal(elementSchema.safeParse({ ...image, src: '/api/images/00000000-0000-4000-8000-000000000000', x: Infinity }).success, false)
})

test('geometry and text helpers', () => {
  const box = draw([{ type: 'rectangle', id: 'r', x: 0, y: 0, width: 200, height: 100 }])[0] as BoxElement
  assert.deepEqual(edgePoint(box, [1000, 50], 0), [200, 50])
  assert.deepEqual(edgePoint({ ...box, type: 'ellipse' } as BoxElement, [100, -500], 0), [100, 0])
  assert.equal(wrap('one two three', 7), 'one two\nthree')
  assert.equal(describeElement(box).width, 200)
  const long = 'This is one sentence about gardens. '.repeat(60)
  assert.ok(chunks(long).length > 3 && chunks(long).every(part => part.length <= 450))
  assert.deepEqual(chunks('  '), [])
})

test('an MCP connection only sees the kinds it has permission for', () => {
  assert.deepEqual([...visibleKinds(['notes:read'])], ['note', 'board'])
  assert.deepEqual([...visibleKinds(['tasks', 'calendar'])], ['task', 'event', 'day'])
  assert.equal(visibleKinds().size, 5)
  assert.ok(itemRef.safeParse({ kind: 'day', id: '2026-12-31' }).success)
  assert.ok(!itemRef.safeParse({ kind: 'day', id: '2026-02-31' }).success)
  assert.ok(!itemRef.safeParse({ kind: 'note', id: '2026-12-31' }).success)
})
