# Muse for Android

**Why:** reminders set from any AI must ring like a real alarm, even with the phone offline or the
homelab down. A push service cannot do that. The app is also the quick way to capture and look things up.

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
| Boards (since 1.4) | made for fingers, offline | full |
| Research and template notes | read only | full |
| Graph, insights, AI providers, connected apps, Secure Vault | no | yes |

**Screens:** Today, Calendar (month + day list), Notes, Alarms; one + button (Note, Task, Event,
Alarm). Each type has its own word.
Every reminder says "Rings" or "Notifies".

**Look (1.3, Hummingbird):** green is where you are and what comes next; ruby only means late or
ringing. What you tap is a leaf: round, with one tight corner. The bird shows the day: hovering with
its beak at the next time, on its branch when you are free, asleep when the day is done, wings wide on
ruby while an alarm rings. Rows with lines, no cards. Font: Familjen Grotesk, plus leaf shapes for ☐ and ☑.

**How it works**
- Flutter, Android only. Local SQLite holds items and an outbox of changes made offline. The app
  creates the ids, so sending a change twice cannot create a duplicate.
- The phone schedules every reminder with Android's alarm clock. Nothing else sends
  reminders to a phone; without the app they ring only while Muse is open in a browser.
- Sync: on open, after each change, every 15 minutes, and at once when Muse says so over a
  connection the app keeps open (`GET /api/phone/events`, a foreground service).
- Editing a note sends the text it started from. If the note changed meanwhile, both are kept.
- The session (30 days) is renewed on each day's first sync.
- The APK is served from `downloads/` on the homelab.

**Approaches considered:** a push service only (needs a connection at that minute), React Native (no gain over
Flutter, which is installed and proven here), native Kotlin (best fit for alarms, but closes the
door on iPhone).

**Not in version 1:** repeating alarms, widgets, photo notes, iPhone, more than one phone.
