import type { BipSoundType, VoiceSettings } from './voice.types'

const SETTINGS_KEY = 'muse-voice-settings'

const DEFAULT_SETTINGS: VoiceSettings = {
  voiceURI: '',
  rate: 1.0,
  pitch: 1.0,
  volume: 1.0,
  autoReadAloud: false,
  soundEffectsEnabled: true,
  soundEffectsVolume: 0.5,
  lang: 'en-US',
  sttEngine: 'gemini',
  ttsEngine: 'neural',
  neuralVoice: 'en-US-JennyNeural'
}

export function loadVoiceSettings(): VoiceSettings {
  try {
    const raw = localStorage.getItem(SETTINGS_KEY)
    if (raw) {
      return { ...DEFAULT_SETTINGS, ...JSON.parse(raw) }
    }
  } catch {}
  return { ...DEFAULT_SETTINGS }
}

export function saveVoiceSettings(updates: Partial<VoiceSettings>): VoiceSettings {
  const current = loadVoiceSettings()
  const next = { ...current, ...updates }
  try {
    localStorage.setItem(SETTINGS_KEY, JSON.stringify(next))
  } catch {}
  return next
}

type Note = [offset: number, from: number, to: number, length: number, loudness?: number]

// The calls of a small bird, in Hz and seconds.
const CALLS: Record<BipSoundType, Note[]> = {
  blip: [[0, 3200, 3900, 0.05, 0.35]],
  boop: [[0, 2600, 1700, 0.09, 0.45]],
  chirp: [[0, 2400, 3800, 0.07], [0.09, 2900, 4300, 0.08]],
  whoosh: [[0, 900, 1500, 0.1, 0.25], [0.05, 1300, 2100, 0.1, 0.2]],
  thinking: [[0, 2700, 2900, 0.04, 0.2], [0.09, 2900, 2700, 0.04, 0.2]],
  success: [[0, 2100, 2500, 0.08], [0.1, 2600, 3100, 0.08], [0.2, 3100, 4200, 0.16]],
  excited: [[0, 2800, 4000, 0.05], [0.07, 2800, 4000, 0.05], [0.14, 2800, 4000, 0.05], [0.21, 3300, 4600, 0.12]],
  error: [[0, 2300, 1500, 0.14, 0.45], [0.18, 1900, 1100, 0.18, 0.45]],
  dizzy: [[0, 3600, 2400, 0.13], [0.15, 3100, 2000, 0.14], [0.31, 2600, 1500, 0.16], [0.49, 2000, 900, 0.24]]
}

class RobotAudioService {
  private ctx: AudioContext | null = null
  private thinkingTimer: number | null = null

  private getAudioContext(): AudioContext | null {
    if (typeof window === 'undefined') return null
    if (!this.ctx) {
      const AudioCtx = window.AudioContext || (window as any).webkitAudioContext
      if (AudioCtx) {
        this.ctx = new AudioCtx()
      }
    }
    if (this.ctx && this.ctx.state === 'suspended') {
      void this.ctx.resume().catch(() => {})
    }
    return this.ctx
  }

  public play(type: BipSoundType) {
    const settings = loadVoiceSettings()
    if (!settings.soundEffectsEnabled || settings.soundEffectsVolume <= 0) {
      return
    }

    const ctx = this.getAudioContext()
    if (!ctx) return

    const now = ctx.currentTime
    const masterGain = ctx.createGain()
    masterGain.gain.setValueAtTime(settings.soundEffectsVolume * 0.4, now)
    masterGain.connect(ctx.destination)

    this.sing(ctx, masterGain, now, CALLS[type])
  }

  /**
   * One burst of Bip's alarm: a bright rising beep-beep-BEEP. Reminders call
   * it on a loop. Not gated by the UI sound-effects toggle: an alarm the user
   * set should be heard.
   */
  public alarmBurst() {
    const ctx = this.getAudioContext()
    if (!ctx) return
    const now = ctx.currentTime
    const master = ctx.createGain()
    master.gain.setValueAtTime(0.5, now)
    master.connect(ctx.destination)
    const notes: [number, number][] = [[0, 880], [0.18, 880], [0.36, 1320]]
    for (const [offset, frequency] of notes) {
      const osc = ctx.createOscillator()
      const gain = ctx.createGain()
      osc.type = 'square'
      osc.frequency.setValueAtTime(frequency, now + offset)
      gain.gain.setValueAtTime(0.001, now + offset)
      gain.gain.linearRampToValueAtTime(0.35, now + offset + 0.01)
      gain.gain.exponentialRampToValueAtTime(0.001, now + offset + (frequency > 1000 ? 0.3 : 0.12))
      osc.connect(gain)
      gain.connect(master)
      osc.start(now + offset)
      osc.stop(now + offset + 0.32)
    }
  }

  /** Each note glides from one pitch to another, as small birds do. */
  private sing(ctx: AudioContext, master: GainNode, now: number, notes: Note[]) {
    for (const [offset, from, to, length, loudness = 0.5] of notes) {
      const osc = ctx.createOscillator()
      const gain = ctx.createGain()
      const start = now + offset
      osc.type = 'sine'
      osc.frequency.setValueAtTime(from, start)
      osc.frequency.exponentialRampToValueAtTime(to, start + length)
      gain.gain.setValueAtTime(0.001, start)
      gain.gain.linearRampToValueAtTime(loudness, start + length * 0.25)
      gain.gain.exponentialRampToValueAtTime(0.001, start + length)
      osc.connect(gain)
      gain.connect(master)
      osc.start(start)
      osc.stop(start + length + 0.01)
    }
  }

  public startThinkingLoop() {
    this.stopThinkingLoop()
    this.play('thinking')
    this.thinkingTimer = window.setInterval(() => {
      this.play('thinking')
    }, 1200)
  }

  public stopThinkingLoop() {
    if (this.thinkingTimer) {
      window.clearInterval(this.thinkingTimer)
      this.thinkingTimer = null
    }
  }
}

export const robotAudio = new RobotAudioService()
