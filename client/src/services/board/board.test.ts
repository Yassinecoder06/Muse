import assert from 'node:assert/strict'
import test from 'node:test'
import { bounds, boxAt, edgePoint, elementAt, fitTo, pullHandle, simplify, snapAngle, snapBox, snapToGrid, stretch, toScreen, toWorld, zoomAt } from './geometry'
import { BoardStore } from './store'
import type { Board, Element, LineElement, Patch, Point, ShapeElement } from './types'

const base = { z: 1, stroke: 'ink', fill: null, width: 2, rough: 1, seed: 1, group: null }
const box = (id: string, x: number, y: number, more: Partial<ShapeElement> = {}): ShapeElement => ({ ...base, id, type: 'rectangle', x, y, w: 100, h: 50, text: '', size: 20, ...more })
const arrow = (id: string, from: string | null, to: string | null, points: Point[] = [[0, 0], [1, 1]]): LineElement => ({ ...base, id, z: 9, type: 'arrow', points, from, to, text: '', size: 16 })
const near = (a: Point, b: Point) => assert.ok(Math.hypot(a[0] - b[0], a[1] - b[1]) < 0.01, `${a} is not ${b}`)

// The cases of drafftink-core's own tests, for the parts ported from it.
test('camera: screen and world agree, and zooming keeps the point under the cursor', () => {
  const camera = { x: 30, y: -20, zoom: 2 }
  near(toWorld(camera, toScreen(camera, [12, 34])), [12, 34])
  const zoomed = zoomAt(camera, [200, 100], 1.5)
  near(toWorld(zoomed, [200, 100]), toWorld(camera, [200, 100]))
  assert.equal(zoomAt(camera, [0, 0], 1e9).zoom, 10)
  near(toScreen(fitTo({ x: 0, y: 0, w: 400, h: 100 }, { w: 1000, h: 800 }), [200, 50]), [500, 400])
})
test('snapping: grid, 15 degree angles, and other shapes on each axis', () => {
  assert.deepEqual(snapToGrid([29, 31]), [20, 40])
  near(snapAngle([0, 0], [100, 4]), [Math.hypot(100, 4), 0])
  const diagonal = snapAngle([0, 0], [100, 95]); assert.ok(Math.abs(diagonal[0] - diagonal[1]) < 0.01)
  const snapped = snapBox({ x: 103, y: 300, w: 100, h: 50 }, [{ x: 100, y: 0, w: 100, h: 50 }], 8)
  assert.equal(snapped.dx, -3); assert.equal(snapped.dy, 0); assert.deepEqual(snapped.guides.map(g => g.axis), ['x'])
})
test('resizing: corners flip over, shift keeps proportions, selections stretch together', () => {
  assert.deepEqual(pullHandle({ x: 0, y: 0, w: 100, h: 100 }, 'se', [150, 150], false), { x: 0, y: 0, w: 150, h: 150 })
  assert.deepEqual(pullHandle({ x: 0, y: 0, w: 100, h: 100 }, 'se', [-50, 100], false), { x: -50, y: 0, w: 50, h: 100 })
  assert.deepEqual(pullHandle({ x: 0, y: 0, w: 100, h: 50 }, 'nw', [-100, 0], true), { x: -100, y: -50, w: 200, h: 100 })
  assert.deepEqual(bounds(stretch(box('a', 50, 50), { x: 0, y: 0, w: 200, h: 100 }, { x: 0, y: 0, w: 400, h: 200 })), { x: 100, y: 100, w: 200, h: 100 })
})
test('clicking: empty outlines let through, filled ones do not, corners of ellipses miss', () => {
  const back = box('back', 20, 10, { fill: 'red', w: 20, h: 20 }), front = box('front', 0, 0, { z: 2 })
  assert.equal(elementAt([back, front], [30, 20], 4)?.id, 'back')
  assert.equal(elementAt([back, { ...front, fill: 'blue' }], [30, 20], 4)?.id, 'front')
  assert.equal(elementAt([{ ...front, type: 'ellipse', fill: 'blue' }], [2, 2], 1), null)
  assert.equal(elementAt([arrow('l', null, null, [[0, 0], [100, 0]])], [50, 5], 4)?.id, 'l')
  assert.equal(boxAt([front], [50, 25], 0)?.id, 'front')
})
test('strokes keep their shape with far fewer points', () => {
  const wave = Array.from({ length: 400 }, (_, i): Point => [i, Math.sin(i / 40) * 50]), small = simplify(wave, 0.5)
  assert.ok(small.length < 60 && small.length > 10); assert.deepEqual(small[0], wave[0]); assert.deepEqual(small.at(-1), wave.at(-1))
})
test('arrows leave a box at its edge', () => near(edgePoint(box('a', 0, 0), [500, 25], 0), [100, 25]))

/** A server with one board, changed by the store and by "someone else". */
function fake(elements: Element[]) {
  const board: Board = { id: 'b', title: 'T', revision: 0, elements, deleted_at: null, created_at: '', updated_at: '' }
  const apply = (patch: Patch) => {
    const all = new Map(board.elements.map(e => [e.id, e]))
    patch.put.forEach(e => all.set(e.id, e)); patch.remove.forEach(id => all.delete(id))
    board.elements = [...all.values()]; board.revision++
  }
  const server = { offline: false, sent: [] as Patch[], apply, board }
  const store = new BoardStore('b', {
    getBoard: async (_id, since) => since === board.revision ? undefined : structuredClone(board),
    patchBoard: async (_id, patch) => { if (server.offline) throw new Error('offline'); server.sent.push(patch); apply(structuredClone(patch)); return { revision: board.revision } }
  }, () => {})
  return { server, store }
}
const ids = (elements: Element[]) => elements.map(e => e.id).sort().join()

test('only changed elements are sent, and work done elsewhere at the same time survives', async () => {
  const { server, store } = fake([box('a', 0, 0), box('b', 300, 0)])
  await store.poll()
  store.change([{ ...store.get('a')!, stroke: 'red' }])
  server.apply({ put: [box('agent', 0, 500)], remove: ['b'] })
  await store.save(); await store.poll()
  assert.deepEqual(server.sent.map(p => p.put.map(e => e.id)), [['a']])
  assert.equal(ids(store.elements()), 'a,agent'); assert.equal(ids(server.board.elements), 'a,agent')
  assert.equal(store.get('a')!.stroke, 'red')
})
test('undo takes back my last step only, also after others drew, and redo repeats it', async () => {
  const { server, store } = fake([box('a', 0, 0), box('b', 300, 0), arrow('ab', 'a', 'b')])
  await store.poll()
  store.begin(); for (let x = 10; x <= 100; x += 10) store.change([{ ...store.get('b')! as ShapeElement, x: 300 + x }]); store.end()
  const end = () => (store.get('ab') as LineElement).points[1][0]
  assert.equal(end(), 394) // the arrow came along
  await store.save(); server.apply({ put: [box('agent', 0, 500)], remove: [] }); await store.poll()
  store.undo()
  assert.equal(bounds(store.get('b')!).x, 300); assert.ok(store.get('agent')); assert.equal(store.canUndo, false)
  store.redo(); assert.equal(end(), 394)
  store.change([], ['b']); assert.equal((store.get('ab') as LineElement).to, null)
  store.undo(); assert.equal((store.get('ab') as LineElement).to, 'b')
})
test('a cancelled gesture leaves nothing behind', async () => {
  const { store } = fake([box('a', 0, 0)]); await store.poll()
  store.begin(); store.change([box('new', 5, 5)]); store.change([], ['a']); store.cancel()
  assert.equal(ids(store.elements()), 'a'); assert.equal(store.canUndo, false)
})
test('offline work is kept and sent later', async () => {
  const { server, store } = fake([]); await store.poll()
  server.offline = true; store.change([box('a', 0, 0)]); await store.save()
  assert.equal(store.state, 'failed'); assert.equal(ids(store.elements()), 'a')
  server.offline = false; await store.poll()
  assert.equal(store.state, 'saved'); assert.equal(ids(server.board.elements), 'a')
})
test('changes made while saving are sent next, and a late answer is ignored', async () => {
  const { server, store } = fake([box('a', 0, 0)]); await store.poll()
  const old = structuredClone(server.board)
  store.change([box('b', 0, 0)]); const saving = store.save(); store.change([box('b', 77, 0)]); await saving; await store.save()
  assert.equal(bounds(server.board.elements.find(e => e.id === 'b')!).x, 77)
  store.receive(old); assert.equal(ids(store.elements()), 'a,b')
})
