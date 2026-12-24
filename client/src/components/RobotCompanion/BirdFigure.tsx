import React, { useEffect, useRef, useState } from 'react'
import { animate, motion, useMotionValue, useReducedMotion, type TargetAndTransition } from 'framer-motion'
import './bip.css'

export type BipMood = 'idle' | 'happy' | 'thinking' | 'curious' | 'sleeping' | 'excited' | 'dizzy'

interface BirdFigureProps {
  mood?: BipMood
  /** Degrees it leans while it is carried; positive to the right. */
  lean?: number
  isHovered?: boolean
  isDragging?: boolean
  isSpeaking?: boolean
  /** Leaves its branch now and then for a flight around the window. */
  wanders?: boolean
  onClick?: () => void
  onPointerDown?: React.PointerEventHandler<HTMLDivElement>
  onPointerMove?: React.PointerEventHandler<HTMLDivElement>
  onPointerUp?: React.PointerEventHandler<HTMLDivElement>
  onPointerCancel?: React.PointerEventHandler<HTMLDivElement>
  onMouseEnter?: () => void
  onMouseLeave?: () => void
  size?: number
}

const PERCH_AFTER_MS = 7000
const REST_MS = [14000, 34000] // how long it sits between two flights
const SPEED = 430 // pixels a second

const between = (low: number, high: number) => low + Math.random() * (high - low)
const wait = (ms: number) => new Promise(done => window.setTimeout(done, ms))

type Feather = [angle: number, length: number, width: number, tone: 'light' | 'leaf' | 'mid' | 'deep']
const TONE = { light: '#a5ebc1', leaf: '#5fd08f', mid: '#3fb37a', deep: '#2a8f63' }
const FAR_WING: Feather[] = [[-128, 128, 15, 'deep'], [-117, 146, 16, 'mid'], [-106, 152, 16, 'deep'], [-95, 142, 16, 'mid']]
const NEAR_WING: Feather[] = [[8, 104, 16, 'mid'], [-6, 132, 18, 'leaf'], [-20, 154, 19, 'light'], [-34, 166, 19, 'mid'], [-48, 168, 19, 'leaf'], [-62, 154, 18, 'light'], [-8, 74, 17, 'deep'], [-28, 84, 17, 'mid'], [-48, 78, 16, 'deep']]
const FOLDED_WING: Feather[] = [[62, 132, 20, 'deep'], [56, 122, 19, 'mid'], [50, 104, 18, 'light']]
const TAIL: Feather[] = [[62, 96, 13, 'deep'], [50, 100, 13, 'mid'], [38, 96, 13, 'deep'], [74, 84, 12, 'mid']]

const plume = (l: number, w: number) => `M0 0C${l * 0.25} ${-w} ${l * 0.78} ${-w * 0.95} ${l} 0C${l * 0.8} ${w * 0.42} ${l * 0.3} ${w * 0.62} 0 0Z`
const plumes = (x: number, y: number, feathers: Feather[]) => feathers.map(([angle, length, width, tone]) => (
  <path key={`${angle}-${length}`} d={plume(length, width)} transform={`translate(${x} ${y}) rotate(${angle})`} fill={TONE[tone]} />
))
const clamp = (value: number, limit: number) => Math.max(-limit, Math.min(limit, value))

/** How the whole bird moves in each mood. It is drawn facing left. */
function flight(mood: BipMood, perched: boolean, hovered: boolean): TargetAndTransition {
  const loop = (duration: number) => ({ repeat: Infinity, duration, ease: 'easeInOut' as const })
  if (mood === 'dizzy') return { x: [-10, 12, -8, 9, -10], y: [0, 9, -4, 8, 0], rotate: [-14, 12, -9, 14, -14], transition: loop(1.1) }
  if (mood === 'sleeping') return { x: 0, y: [0, 2.5, 0], rotate: 0, transition: loop(4) }
  if (perched) return { x: 0, y: 0, rotate: 0, transition: { duration: 0.5, ease: 'easeOut' } }
  if (mood === 'thinking') return { x: [-9, 9, -9], y: [0, -7, 0, -7, 0], rotate: [-3, 3, -3], transition: loop(2.6) }
  if (mood === 'excited') return { x: [0, -8, 8, 0], y: [0, -20, -4, 0], rotate: [0, 7, -5, 0], transition: loop(1) }
  // One loop through the air, ending where it began.
  if (mood === 'happy') return { x: [0, -26, 0, 26, 0], y: [0, -26, -52, -26, 0], rotate: [0, 90, 180, 270, 360], transition: { duration: 0.95, ease: 'easeInOut' } }
  if (hovered) return { x: 0, y: [-6, -14, -6], rotate: 0, transition: loop(1.2) }
  return { x: [0, 5, 0, -5, 0], y: [0, -8, 0, -8, 0], rotate: 0, transition: loop(4.4) }
}

function Eye({ mood }: { mood: BipMood }) {
  const line = { fill: 'none', stroke: '#06231a', strokeWidth: 3.8, strokeLinecap: 'round' as const }
  if (mood === 'sleeping') return <path d="M109 94q8 8 16 0" {...line} />
  if (mood === 'happy' || mood === 'excited') return <path d="M109 97q8 -11 16 0" {...line} />
  if (mood === 'dizzy') return <path className="bird-spiral" d="M117 93a2 2 0 0 1 4 0a5 5 0 0 1-9 0a7.5 7.5 0 0 1 14 0a10 10 0 0 1-19 0" {...line} strokeWidth={2.6} />
  return <g className="bird-blink"><circle cx="118" cy="93" r="6.5" fill="#06231a" /><circle cx="115.8" cy="90.8" r="2" fill="#f1fbf5" /></g>
}

export function BirdFigure({
  mood = 'idle', lean = 0, isHovered = false, isDragging = false, isSpeaking = false, wanders = false, size = 104, ...events
}: BirdFigureProps) {
  const still = useReducedMotion() ?? false
  const home = useRef<HTMLDivElement>(null)
  const bird = useRef<HTMLDivElement>(null)
  // Where the cursor is, seen from the bird: x -4…4, y -3…3.
  const [gaze, setGaze] = useState({ x: 0, y: 0 })
  useEffect(() => {
    function look(event: MouseEvent) {
      const box = bird.current?.getBoundingClientRect()
      if (!box) return
      const dx = event.clientX - (box.left + box.width / 2)
      const dy = event.clientY - (box.top + box.height * 0.43)
      const distance = Math.hypot(dx, dy)
      if (distance <= 15) return
      const factor = Math.min(1, 350 / distance)
      setGaze({ x: clamp((dx / 60) * factor, 4), y: clamp((dy / 70) * factor, 3) })
    }
    window.addEventListener('mousemove', look)
    return () => window.removeEventListener('mousemove', look)
  }, [])
  const resting = mood === 'idle' && !isHovered && !isDragging && !isSpeaking
  const [settled, setSettled] = useState(false)
  // A bird with nothing to do lands, and stops moving at the edge of your eye.
  useEffect(() => {
    if (!resting) return setSettled(false)
    const timer = window.setTimeout(() => setSettled(true), PERCH_AFTER_MS)
    return () => window.clearTimeout(timer)
  }, [resting])

  // From time to time it flies around the window and comes back to its branch.
  const [away, setAway] = useState(false)
  const [heading, setHeading] = useState(0)
  const x = useMotionValue(0)
  const y = useMotionValue(0)
  const free = wanders && settled && !still && mood === 'idle'
  useEffect(() => {
    if (!free) return
    let over = false
    const flyTo = async (toX: number, toY: number, speed = SPEED) => {
      const distance = Math.hypot(toX - x.get(), toY - y.get())
      if (distance < 2) return
      setHeading(Math.sign(toX - x.get()))
      const how = { duration: Math.max(0.25, distance / speed), ease: 'easeInOut' as const }
      await Promise.all([animate(x, toX, how), animate(y, toY, { ...how, ease: 'easeOut' })])
    }
    const trip = async () => {
      const from = home.current?.getBoundingClientRect()
      if (over || document.hidden || !from) return
      setAway(true)
      for (let stop = 0, stops = Math.round(between(2, 4)); stop < stops && !over; stop++) {
        await flyTo(between(16, window.innerWidth - size - 16) - from.left, between(16, window.innerHeight - size - 16) - from.top)
        setHeading(0)
        if (!over) await wait(between(350, 1100))
      }
      if (over) return
      await flyTo(0, 0)
      if (!over) { setHeading(0); setAway(false) }
    }
    let timer = 0
    const rest = () => { timer = window.setTimeout(() => void trip().then(() => { if (!over) rest() }), between(REST_MS[0], REST_MS[1])) }
    rest()
    return () => {
      over = true
      window.clearTimeout(timer)
      x.stop()
      y.stop()
      // Called back: straight home.
      void flyTo(0, 0, 2200).then(() => { setHeading(0); setAway(false) })
    }
  }, [free, size, x, y])

  const perched = !away && !isDragging && (mood === 'sleeping' || settled || (still && resting))

  // Turns to the side the cursor is on; the gap in the middle stops it flickering.
  const [right, setRight] = useState(false)
  const side = isDragging ? lean / 4 : heading || gaze.x
  useEffect(() => { if (Math.abs(side) > 0.7) setRight(side > 0) }, [side > 0.7, side < -0.7]) // eslint-disable-line react-hooks/exhaustive-deps

  const awake = mood !== 'sleeping' && mood !== 'dizzy'
  const head = mood === 'thinking' ? 16 : mood === 'curious' ? -14 : mood === 'sleeping' ? -12 : awake ? clamp(-gaze.y * 7, 20) : 0
  const move: TargetAndTransition = still ? { x: 0, y: 0, rotate: 0 }
    : isDragging && mood !== 'dizzy' ? { x: 0, y: -4, rotate: -Math.abs(lean), transition: { type: 'spring', stiffness: 160, damping: 14 } }
    : heading ? { x: 0, y: 0, rotate: -16, transition: { duration: 0.25 } }
    : flight(mood, perched, isHovered)

  return (
    <div
      ref={home}
      className={`bip-figure-wrapper bird mood-${mood} ${perched ? 'is-perched' : ''} ${away ? 'is-away' : ''} ${isDragging ? 'is-dragging' : ''} ${isSpeaking ? 'is-speaking' : ''}`}
      style={{ width: size, height: size }}
      role={events.onClick ? 'button' : 'img'}
      tabIndex={events.onClick ? 0 : undefined}
      aria-label="Bip, your Muse assistant"
      onKeyDown={event => { if (event.key === 'Enter' || event.key === ' ') { event.preventDefault(); events.onClick?.() } }}
      {...events}
    >
      <svg className="bird-branch" viewBox="0 -44 340 340" width="100%" height="100%" aria-hidden="true">
        <path d="M44 234C120 224 210 238 306 220" fill="none" stroke="var(--bird-ink)" strokeWidth="9" strokeLinecap="round" />
        <path d="M66 232C52 216 48 202 54 188C68 196 76 212 74 232Z" fill={TONE.deep} />
      </svg>
      <motion.div ref={bird} className="bird-flyer" style={{ x, y }}>
      <motion.svg viewBox="0 -44 340 340" width="100%" height="100%" aria-hidden="true" initial={false} animate={{ scaleX: right ? -1 : 1 }} transition={{ duration: still ? 0 : 0.22, ease: 'easeInOut' }}>
        <motion.g key={mood === 'happy' ? 'loop' : 'fly'} initial={false} animate={move} style={{ originX: '160px', originY: '150px', transformBox: 'view-box' as never }}>
          <g className="bird-wing bird-wing-far">{plumes(146, 122, FAR_WING)}</g>
          <g className="bird-tail">{plumes(208, 200, TAIL)}</g>
          <path d="M100 122C104 92 162 82 176 120C190 152 208 176 226 206C214 222 190 226 166 218C126 206 98 170 100 122Z" fill={TONE.leaf} />
          <path className="bird-belly" d="M100 126C98 170 126 206 166 218C186 224 206 222 218 214C190 206 166 186 152 158C142 140 122 130 100 126Z" />
          <motion.g initial={false} animate={{ rotate: head }} transition={still ? { duration: 0 } : { type: 'spring', stiffness: 170, damping: 16 }} style={{ originX: '140px', originY: '116px', transformBox: 'view-box' as never }}>
            <path d="M95 104C94 78 114 66 134 69C160 73 176 98 172 124C164 142 118 136 100 124C97 118 95 111 95 104Z" fill={TONE.leaf} />
            <path d="M96 106C94 130 108 150 130 152C146 153 156 142 154 130C140 128 118 118 96 106Z" fill="#d3124a" />
            <g className="bird-scales" fill="#f0527c">
              <path d="M108 121q5 9 13 3l-2-5z" /><path d="M113 134q6 8 14 2l-4-5z" /><path d="M123 128q5 9 14 3l-3-4z" /><path d="M130 139q5 7 13 1l-4-4z" />
            </g>
            <path className="bird-jaw" d="M4 92C40 94 72 97 100 100L97 106C72 100 40 95 4 92Z" fill="var(--bird-ink)" />
            <path d="M101 96C72 90 40 88 4 92C40 93 72 97 98 102Z" fill="var(--bird-ink)" />
            <circle cx="131" cy="97" r="2.5" fill="#f1fbf5" />
            <Eye mood={mood} />
          </motion.g>
          <g className="bird-wing bird-wing-near">{plumes(170, 138, NEAR_WING)}</g>
          <g className="bird-folded">{plumes(150, 122, FOLDED_WING)}</g>
        </motion.g>
        {mood === 'dizzy' && !still && <g className="bird-lost"><path d={plume(44, 9)} fill={TONE.mid} /><path d={plume(36, 8)} fill={TONE.light} /></g>}
      </motion.svg>
      </motion.div>
    </div>
  )
}
