# Muse for Android

**Why:** reminders set from any AI must ring like a real alarm, even with the phone offline or the
homelab down. ntfy alone cannot do that. The app is also the quick way to capture and look things up.

**Split:** phone = capture and be reminded; web = write and manage; the AI is ChatGPT, Claude or
Gemini through MCP. No Bip, chats or AI settings on the phone.

| | Phone | Web |
|---|---|---|
| Real alarms, offline | yes | only while open |
| Add note, task, event, alarm | yes | yes |
| Month calendar | yes | yes |
| Save text shared from another app | yes | no |
| Notes offline, search | yes | no |
| Edit notes | basic formatting | full editor |
| Research and template notes | read only | full |
| Graph, insights, AI providers, connected apps, Secure Vault | no | yes |

**Screens:** Today, Calendar (month + day list), Notes, Alarms; one + button (Note, Task, Event,
Alarm). Each type has its own colour, icon and word. Every reminder says "Rings" or "Notifies".

**How it works**
- Flutter, Android only. Local SQLite holds items and an outbox of changes made offline. The app
  creates the ids, so sending a change twice cannot create a duplicate.
- The phone schedules every reminder with Android's alarm clock and confirms them to Muse
  (`reminder_on_phone_for`). Muse skips ntfy for confirmed reminders while the phone synced in the
  last 24 hours; otherwise ntfy sends them as before.
- Sync: on open, after each change, every 15 minutes, and at once when Muse pings the phone
  through UnifiedPush (the ntfy app). Only reminder changes ping, to stay inside ntfy's daily limit.
- Editing a note sends the text it started from. If the note changed meanwhile, both are kept.
- The session (30 days) is renewed on each day's first sync.
- The APK is served from `downloads/` on the homelab.

**Approaches considered:** ntfy only (needs a connection at that minute), React Native (no gain over
Flutter, which is installed and proven here), native Kotlin (best fit for alarms, but closes the
door on iPhone).

**Not in version 1:** repeating alarms, widgets, photo notes, iPhone, more than one phone.
