import { useEffect, useState } from 'react'
import { Smartphone } from 'lucide-react'
import { api } from '../services/api'
import { SettingsCard, SettingsRow } from '../pages/settings/ui'

/** Settings → General → Phone notifications: the Muse app for Android. */
export function PhoneNotifications() {
  const [phone, setPhone] = useState<Awaited<ReturnType<typeof api.phone>>>(null)

  useEffect(() => { api.phone().then(setPhone).catch(() => {}) }, []) // without it the row still offers the download

  return (
    <SettingsCard title="Phone notifications" description="Task and event reminders on your phone, even when Muse is closed. Also for reminders set from ChatGPT, Claude or Bip." icon={<Smartphone size={16}/>}>
      <SettingsRow label="Muse for Android" description={phone
        ? `Connected: ${phone.name || 'your phone'}, last seen ${new Date(phone.seenAt).toLocaleString()}. ${phone.instant ? 'New alarms arrive in seconds.' : 'Not connected right now, so new alarms arrive within 15 minutes.'}`
        : 'Notes, calendar and alarms that ring until you stop them, also offline. Open this page on your phone to install it.'}>
        <a className="setting-toggle" href="/downloads/muse.apk" download>{phone ? 'Download again' : 'Download'}</a>
      </SettingsRow>
    </SettingsCard>
  )
}
