# Any local model, and reminders that reach the phone

Status: approved in conversation, 2026-12-22.

## Why
Ollama is wired in as Muse's special local engine. Owners want to paste the address of
whatever they run (llama.cpp, Unsloth, LM Studio, vLLM, Ollama) or use an API key.
Separately, "meeting at 8:00, tell me an hour before", said to ChatGPT over MCP, must
buzz the phone. An MCP server cannot push through the ChatGPT app, so Muse sends it.

## Approaches
- **Notification from Muse through ntfy (picked):** works whichever AI created the reminder
  and follows edits. Muse must be running at that moment.
- ChatGPT scheduled tasks: work with Muse off, but the model must create them, they are
  limited in number, and they go stale when the event moves.
- Web push: no extra app, but needs a service worker and per-device subscriptions.

## Models
- "Local or custom server" = the OpenAI-compatible kind: address required, key optional.
  A bare origin gets `/v1`; a pasted `/chat/completions` or `/models` suffix is dropped.
- In Docker, `localhost` in a saved address means the host machine (`HOST_GATEWAY`).
- "…-Instruct" models are chat models. Common local embedding names are recognised.
- Ollama is one option among others: no automatic chat fallback to it. The Gemini cascade
  stays for owners with a Gemini key.
- No embedding model chosen = keyword search, and Settings says so.
- Existing installs keep working: automatic Ollama embeddings become the explicit choice
  `builtin:default` (same index, no re-index); saved providers and choices are untouched.

## Reminders
- Events get `reminder_at` / `reminder_minutes_before`, like tasks. Moving the event moves
  a relative reminder.
- MCP and Bip: `create_calendar_event` and the new `update_calendar_event` take
  `remind_minutes_before` / `remind_at`. If the user wants a reminder but gives no lead
  time, the assistant asks.
- A server worker claims due reminders in the database, so each is sent once; a failed send
  is retried for 30 minutes.
- Settings → General → Phone notifications: on/off, ntfy server, random private topic, hide
  reminder text, test button.
- MCP dates use the owner's timezone, learned from the web app when none was saved
  (it silently defaulted to UTC, which would shift every reminder).
- The in-browser alarm also rings for events.

## Not doing
ntfy access tokens, repeating reminders, email or web push, any ChatGPT-side scheduling.
