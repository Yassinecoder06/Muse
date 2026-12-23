import { WEEKDAYS, WEEKDAY_NAMES, buildRepeat, parseRepeat } from '../services/reminders'

/** How a task or event repeats. `day` is its first day, which "weekly" and "monthly" start from. */
export function RepeatPicker({ value, day, disabled, onChange }: { value: string | null; day: Date; disabled?: boolean; onChange: (repeat: string | null) => void }) {
  const rule = parseRepeat(value)
  const mode = !rule ? '' : rule.freq === 'WEEKLY' && rule.days.join() === WEEKDAYS.join() ? 'WEEKDAYS' : rule.freq
  const today = WEEKDAY_NAMES[(day.getDay() + 6) % 7]
  const pick = (next: string) => {
    if (!next) return onChange(null)
    if (next === 'WEEKDAYS') return onChange(buildRepeat('WEEKLY', WEEKDAYS, rule?.until))
    onChange(buildRepeat(next, next === 'WEEKLY' ? [today] : [], rule?.until))
  }
  return (
    <span className="repeat-picker">
      <select className="setting-select" aria-label="Repeat" value={mode} disabled={disabled} onChange={event => pick(event.target.value)}>
        <option value="">Does not repeat</option>
        <option value="DAILY">Every day</option>
        <option value="WEEKDAYS">Weekdays</option>
        <option value="WEEKLY">Every week on…</option>
        <option value="MONTHLY">Every month</option>
        <option value="YEARLY">Every year</option>
      </select>
      {rule?.freq === 'WEEKLY' && (
        <span className="repeat-days" role="group" aria-label="Days of the week">
          {WEEKDAY_NAMES.map((name, index) => {
            const on = rule.days.includes(name)
            const next = on ? rule.days.filter(other => other !== name) : WEEKDAY_NAMES.filter(other => other === name || rule.days.includes(other))
            return (
              <button key={name} type="button" className={on ? 'active' : ''} aria-pressed={on} disabled={disabled || !next.length} onClick={() => onChange(buildRepeat('WEEKLY', next, rule.until))}>
                {new Date(2024, 0, index + 1).toLocaleDateString(undefined, { weekday: 'short' })}
              </button>
            )
          })}
        </span>
      )}
      {rule && (
        <span className="repeat-until">
          Until <input type="date" aria-label="Last day" value={rule.until ?? ''} disabled={disabled} onChange={event => onChange(value!.replace(/;UNTIL=\d+/, '') + (event.target.value ? `;UNTIL=${event.target.value.replace(/-/g, '')}` : ''))} />
        </span>
      )}
    </span>
  )
}
