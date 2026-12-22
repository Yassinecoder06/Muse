# Local models and phone reminders: implementation plan

**Goal:** Use any OpenAI-compatible server, and send Muse reminders to the phone.
**Spec:** docs/superpowers/specs/2026-12-22-local-models-and-phone-reminders-design.md
**Execution:** native, in this session, test-first where there is logic.

## Review focus
1. `localhost:8080` pasted without `http://` gets a clear error, not a crash.
2. Turning embeddings off must not wipe the index or fail AI jobs.
3. An event created less than its lead time ahead still notifies, at once.
4. ntfy down: retried, never marked as sent.
5. A chosen local server that is down reports its own address, not "add a Gemini key".

## Tasks
- [ ] 1. Addresses and discovery: `normalizeBaseUrl(raw, kind)`, `reachableUrl(url)` in
      `utils/url-guard.ts`; optional key; model classification. Tests: `url-guard.test.ts`,
      `providers.test.ts`.
- [ ] 2. Remove the automatic Ollama chat fallback (`ai.service`, `agent.service`, jobs,
      controllers); `hasChatModel(userId, requested?)` in `providers/router.ts`.
- [ ] 3. Embeddings optional: `keywordMatches(notes, question, limit)` in
      `vector.service.ts`. Test: `vector.service.test.ts`.
- [ ] 4. Migration 024: event reminder columns, `notification_settings`,
      `claim_due_reminders()`, carry over automatic embeddings.
- [ ] 5. `resolveEventReminder(body, current)` in `calendar.controller.ts`; event tools.
      Test: `calendar.reminder.test.ts`.
- [ ] 6. `notification.service.ts` (settings, `sendPush`, `reminderMessage`, worker), routes,
      `rememberTimezone`. Test: `notification.service.test.ts`.
- [ ] 7. Client: provider form, phone notification card, event reminder select, event alarms.
- [ ] 8. Docs, full test/build, migration run on a scratch database, deploy to the homelab
      (database backup first).
