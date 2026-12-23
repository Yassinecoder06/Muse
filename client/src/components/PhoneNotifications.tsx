import { useEffect, useState } from 'react'
import { Copy, Loader2, Smartphone } from 'lucide-react'
import { api, type PhoneNotificationSettings } from '../services/api'
import { SettingsCard, SettingsRow, SettingsSwitch } from '../pages/settings/ui'

/** Settings → General → Phone notifications: reminders delivered through the ntfy app. */
export function PhoneNotifications() {
  const [settings, setSettings] = useState<PhoneNotificationSettings | null>(null)
  const [server, setServer] = useState('')
  const [busy, setBusy] = useState(false)
  const [status, setStatus] = useState<{ ok: boolean; text: string } | null>(null)

  const load = (next: PhoneNotificationSettings) => { setSettings(next); setServer(next.server) }
  const fail = (error: unknown) => setStatus({ ok: false, text: error instanceof Error ? error.message : 'Something went wrong.' })

  const [phone, setPhone] = useState<Awaited<ReturnType<typeof api.phone>>>(null)

  useEffect(() => {
    api.phoneNotifications().then(load).catch(fail)
    api.phone().then(setPhone).catch(() => {}) // only decorates the row below
  }, [])

  async function run(action: () => Promise<string | void>) {
    setBusy(true)
    setStatus(null)
    try {
      const text = await action()
      if (text) setStatus({ ok: true, text })
    } catch (error) { fail(error) } finally { setBusy(false) }
  }

  const save = (patch: Partial<PhoneNotificationSettings>, done?: string) => run(async () => {
    const { enabled, server, hideText } = { ...settings!, ...patch }
    load(await api.savePhoneNotifications({ enabled, server, hideText }))
    return done
  })

  return (
    <SettingsCard title="Phone notifications" description="Task and event reminders on your phone, even when Muse is closed. Also for reminders set from ChatGPT, Claude or Bip." icon={<Smartphone size={16}/>}>
      <SettingsRow label="Muse for Android" description={phone
        ? `Connected: ${phone.name || 'your phone'}, last seen ${new Date(phone.seenAt).toLocaleString()}. ${phone.instant ? 'New alarms arrive in seconds.' : 'New alarms arrive within 15 minutes; turn on instant updates in the app’s settings.'} It rings by itself, so ntfy stays quiet for those.`
        : 'Notes, calendar and alarms that ring until you stop them, also offline. Open this page on your phone to install it.'}>
        <a className="setting-toggle" href="/downloads/muse.apk" download>{phone ? 'Download again' : 'Download'}</a>
      </SettingsRow>
      {settings && <>
        <SettingsRow label="Send reminders to my phone" description="Uses ntfy, a free app for Android and iPhone.">
          <SettingsSwitch checked={settings.enabled} disabled={busy} onChange={enabled => void save({ enabled })} label="Send reminders to my phone"/>
        </SettingsRow>
        {settings.enabled && <>
          <SettingsRow label="Your private topic" description="Install the ntfy app, tap +, and subscribe to this topic. Anyone who knows it can read your reminders, so keep it to yourself.">
            <code style={{ wordBreak: 'break-all' }}>{settings.topic}</code>
            <button type="button" className="setting-toggle" onClick={() => void run(async () => { await navigator.clipboard.writeText(settings.topic || ''); return 'Topic copied.' })}><Copy size={14}/> Copy</button>
          </SettingsRow>
          <SettingsRow label="Hide reminder text" description="The notification only says to open Muse. Otherwise the text passes through the ntfy server.">
            <SettingsSwitch checked={settings.hideText} disabled={busy} onChange={hideText => void save({ hideText })} label="Hide reminder text"/>
          </SettingsRow>
          <SettingsRow label="ntfy server" description="Change this only if you host your own, and use the same one in the app.">
            <input className="setting-input" aria-label="ntfy server" value={server} onChange={event => setServer(event.target.value)}/>
            <button type="button" className="setting-toggle" disabled={busy || server.trim() === settings.server} onClick={() => void save({ server: server.trim() }, 'Server saved.')}>Save</button>
          </SettingsRow>
          <SettingsRow label="Ring like an alarm" description="Android only: in the ntfy app's settings, turn on Keep alerting for highest priority. Then reminders set to ring don't stop until you dismiss them. On iPhone they arrive as normal notifications.">
            <button type="button" className="setting-toggle" disabled={busy} onClick={() => void run(async () => { await api.testPhoneNotification(true); return 'Sent. Your phone should ring until you dismiss it.' })}>Test ring</button>
          </SettingsRow>
          <SettingsRow label="Test" description="Sends a notification now.">
            <button type="button" className="setting-toggle" disabled={busy} onClick={() => void run(async () => { await api.testPhoneNotification(); return 'Sent. It should reach your phone in a few seconds.' })}>{busy && <Loader2 size={14} className="spin"/>} Send test</button>
          </SettingsRow>
        </>}
      </>}
      {status && <p className={status.ok ? 'ai-muted' : 'setting-error'} role="status">{status.text}</p>}
    </SettingsCard>
  )
}
