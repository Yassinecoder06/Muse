# Muse

Muse is a self-hosted AI note application built around one principle: **capture first, organize later**. Write or dictate a thought, and Muse titles, tags, summarizes and links it for you, while **Bip**, its robot assistant, can create notes, tasks, events and reminders from a single sentence. It runs on your own machine, works with the AI providers *you* choose (Gemini, OpenAI, Claude, Ollama or any compatible API), and plugs into any AI app through its MCP server, muse-mcp.

The browser and MCP clients talk only to an Express API; that API owns Postgres access, AI calls, and semantic search.

## Architecture

```text
React + Vite (web) ─────> Nginx :8080 (loopback only) ──┐
                                                         ├─> Express API + AI worker ──> Supabase PostgreSQL (source of truth, Vault for keys)
MCP clients ─> Cloudflare Tunnel ─> Nginx :8081 ─────────┘        ├──> Your AI providers: Gemini · OpenAI · Anthropic (Claude) ·
              (muse-mcp, only /mcp, /oauth, /approve)              │    Ollama Cloud · Ollama (Local) · any OpenAI/Anthropic-compatible API
                                                                   ├──> Qdrant (note embeddings, one collection per embedding model)
                                                                   └──> Edge neural voices (built-in read-aloud)
```

The web app is served only on `127.0.0.1:8080`. The public tunnel reaches a separate Nginx listener (`:8081`, `docker/nginx/public.conf`) that exposes the MCP endpoint and its OAuth/approval pages, and returns 404 for everything else.

The API returns note saves immediately. A background processor generates missing titles, tags, summaries, and vectors after the response. Qdrant stores only embeddings and compact metadata; full note text always remains in Supabase.

For a full technical list of all API endpoints and schemas, see [documentation/ENDPOINTS.md](documentation/ENDPOINTS.md).

## Included capabilities

### Notes & knowledge
- **Capture first, organize later**: notes save instantly; a background worker adds titles, tags, summaries and search vectors afterwards.
- **Rich editor**: headings, lists, quotes, code, pasted images (stored in Postgres), read/edit modes, keyboard shortcuts and a command palette (`Ctrl/⌘ K`, `Ctrl/⌘ M`).
- **AI writing tools**: summarize, extract tasks, generate titles and tags, and rewrite (improve, professional, friendly, shorter, longer, grammar). Images survive rewrites untouched.
- **Search by words and by meaning**: keyword search plus semantic search over your notes, and "Ask my notes" / "Ask this note" answers grounded in your own writing.
- **Knowledge graph**: every note is a node linked to similar notes (by embeddings) and shared tags.
- **Specialized notes & templates**: Gym workout, Daily plan & reflection, Expense & decision, plus your own templates with custom fields, accent colors and optional calendar sync.
- **Research reports**: multi-stage web + document research with uploaded PDF/DOCX/TXT sources (security-scanned for macro and prompt-injection patterns), quality checks, and export to HTML, PDF or DOCX.
- **KaTeX math**: `$$…$$` and `$…$` formulas render cleanly.
- **Bulk actions, favorites, archive and trash** with restore.

### Bip, your AI assistant
- **One sentence, many actions**: "add a task to call mom tomorrow at 3pm, remind me 10 minutes before, and put the meeting on my calendar" runs every step through tools.
- **Works on any chat model** you configure: tool calls are normalized across Gemini, OpenAI-style, Anthropic and Ollama APIs, with your fallback models tried in order.
- **Safe by design**: deletions that can't be undone (empty trash, delete forever, delete tasks/events/memories) are only *proposed*; you confirm them on a card. Text from notes, documents and web pages is treated as data, never as instructions.
- **Remembers you**: long-term memories of your preferences and goals, and persistent conversations you can rename, search, edit and resend.
- **Understands your time**: "tomorrow at 8pm" resolves in your own timezone.
- **A real companion**: a draggable animated robot with moods and synthesized sound effects.

### Tasks, calendar & reminders
- **Tasks** with due dates, times, priorities and links to notes; **calendar** with month view and natural-language quick add ("Gym tomorrow at 20h").
- **Schedule detector**: finds dates, appointments and to-dos in a note and adds them in one click.
- **Reminders with Bip alarms**: ring at the due time, N minutes before, or at an exact time. For tasks and calendar events. On the web: an animated Bip alert with a live countdown, alarm sound and browser notification. On your phone: a push through the free [ntfy](https://ntfy.sh) app, even when Muse is closed and whichever AI set the reminder.

### Bring your own AI
- **Any local model or API**: paste the address of your own server (llama.cpp, Unsloth, LM Studio, vLLM, Ollama, …) or use keys for Google Gemini, OpenAI, Anthropic (Claude), Ollama Cloud and any OpenAI- or Anthropic-compatible API (Groq, Mistral, DeepSeek, OpenRouter, …). Keys are encrypted in Supabase Vault.
- **Fetch models**: one click lists every model your keys can use, sorted into chat, embeddings, text-to-speech and speech-to-text, next to built-in options (Edge neural voices, browser speech, local-Ollama embeddings).
- **Pick a model per job**: chat model with ordered fallbacks, embedding model (your notes are re-indexed automatically), read-aloud model and voice, dictation model, each with a **Test** button.
- **Quota resilient**: models that hit their quota are skipped for a while, so answers stay fast.

### Voice
- **Dictation** that keeps listening until you stop (browser speech or a server model of your choice).
- **Read aloud** with Edge neural voices, OpenAI or Gemini voices, or the browser voice; emojis and symbols are skipped for natural speech.

### Use Muse from any AI app (muse-mcp)
- **Everything Bip can do, from Claude, ChatGPT, Cursor or Gemini CLI**: Muse exposes its tools as an MCP server at `https://muse-mcp.yassinejemmali.me/mcp` (see [documentation/MCP.md](documentation/MCP.md)).
- **Standard OAuth sign-in**: clients register themselves and send you to a Muse consent page, where you pick the permissions (notes, tasks, calendar, memory, web, code) and confirm with your passphrase. Personal access tokens are available for clients without OAuth.
- **Three approval modes** (Trust, Minimal, Standard) decide when the AI client or Muse asks before acting. Muse-side approvals show up in **Settings → Connected apps** and on a phone-friendly approval page; deletions keep an undo snapshot.

### Settings
- **A full page at `/settings`**, not a popup, with five sections: **General** (name, theme, Bip), **AI providers**, **Voice & sound**, **Security** (passphrase, lock), and **Connected apps** (MCP connections, approvals, tokens, activity with undo). Each section groups related options into cards; on phones the menu becomes a dropdown. `Esc` returns to your notes.

### Security & privacy
- **Self-hosted, single-owner**: the API requires the owner's passphrase session (MCP clients use scoped, revocable tokens); first-run setup needs a one-time code printed in the server log.
- **Encryption at rest** (AES-256-GCM) for note titles, content, summaries and research text; API keys live in Supabase Vault; an optional zero-knowledge **Secure Vault** encrypts notes in the browser with passkey support.
- **Hardened by default**: row-level security on every table, rate-limited login, sanitized HTML (DOMPurify), hashed access tokens, and private read-aloud audio.
- **Automatic database migrations**: `docker compose up` applies new schema changes safely, one transaction per migration.

## Prerequisites

- **Node.js 20 or newer (22 LTS recommended).** The API will not start on Node 18: `@supabase/supabase-js` v2.49+ requires native WebSocket support, which only exists in Node 22+. Node 18 is end-of-life and insecure.
- **Docker + Docker Compose** for the local Supabase stack and Qdrant.
- npm 9+.

## Quick start

1. Copy the environment template and supply real secrets:

   ```bash
   cp .env.example .env
   ```

   `SUPABASE_ANON_KEY` and `SUPABASE_SERVICE_ROLE_KEY` must be JWTs made with the configured `JWT_SECRET` (see "Environment file" below). The Express API uses the service-role key only; it is never sent to the browser.

2. Create the pgsodium Vault root key **before the first start**. The database
   pins its Vault encryption key to this host file; without it the container
   cannot initialize. This is the same command the Supabase image's
   `pgsodium_getkey.sh` runs when the file is absent:

   ```bash
   head -c 32 /dev/urandom | od -An -tx1 | tr -d ' \n' > docker/pgsodium_root.key
   chmod 644 docker/pgsodium_root.key
   ```

   The file must be readable by the database process (uid 105 in the
   container), so keep it at least `644` (or `600` with `chown 105:106`).
   Never delete `docker/pgsodium_root.key` while the `postgres-data` volume
   exists — encrypted Vault secrets become unrecoverable without it.

3. Start the Docker services:

   ```bash
   docker compose up -d --build
   ```

   This starts Postgres, GoTrue Auth, PostgREST, Qdrant, the Express/AI
   worker, and the Nginx gateway (which also bundles the React client and
   proxies `/auth/v1` and `/rest/v1` directly; there is no Kong). Nginx is
   available at `http://localhost:8080` and Qdrant at `http://localhost:6333`,
   both bound to loopback only. The one-shot `migrate` service applies the
   database schema before the API starts. The Cloudflare connectors are
   opt-in Compose profiles; see "Connect AI apps over a Cloudflare Tunnel".

   **First run:** open `http://localhost:8080`. Muse asks for a one-time setup
   code and a passphrase. The code is printed in the server log:

   ```bash
   docker compose logs server | grep "setup code"
   ```

   Then open **Settings → AI providers** (`http://localhost:8080/settings/ai`),
   add your local server or your keys, click **Fetch models**, and pick a
   model for each job.

4. Install and run Muse for hot-reload development:

   ```bash
   npm install
   npm run dev
   ```

   Open `http://localhost:5174` for the Vite client; Express runs on
   `http://localhost:3002`. The Docker Nginx gateway at
   `http://localhost:8080` will also work while Express is running, but it
   serves the client bundle built when Compose last ran.

   Use `http://localhost:8080` when you want to exercise the same Nginx proxy
   topology used in deployment. Rebuild that bundle after frontend or Nginx
   configuration edits:

   ```bash
   docker compose up -d --build nginx
   ```

5. Verify production compilation:

   ```bash
   npm run build
   ```

6. Sanity-check the running infrastructure:

   ```bash
   curl -s http://localhost:8080/health     # {"ok":true}
   curl -sI http://localhost:8080/ | head -n 1
   docker compose ps                        # db, server, and nginx should be healthy
   ```

   > To start developer tools (Supabase Studio on port 54323 and Postgres-meta):
   > ```bash
   > docker compose -f docker-compose.yml -f docker-compose.dev.yaml up -d
   > ```

### Environment file

`.env.example` ships with the public Supabase demo keys. For a real deployment:

- Set `JWT_SECRET` to a random value **at least 32 characters** long.
- Generate `ANON_KEY` and `SERVICE_ROLE_KEY` as JWTs **signed with that same `JWT_SECRET`**, with `"role": "anon"` / `"role": "service_role"` claims. PostgREST and GoTrue verify them with `JWT_SECRET`, so all three must agree.
- Set `DATA_ENCRYPTION_KEY` to 64 hex characters (32 random bytes) — see "Encryption at rest" below. **Back it up; it cannot be recovered.**
- Never put `POSTGRES_PASSWORD`, `JWT_SECRET`, `SERVICE_ROLE_KEY`, SMTP,
  or Ollama credentials in a `VITE_*` variable. Vite embeds those variables in
  browser JavaScript at build time. The Nginx image receives only
  `VITE_SUPABASE_ANON_KEY`, which is intentionally public.
- For remote AI apps, set `MCP_PUBLIC_URL` (the public MCP hostname) and
  `CLOUDFLARE_TUNNEL_TOKEN`. Both are optional; without them muse-mcp is simply
  not reachable from outside.

### Encryption at rest

All user text is encrypted with **AES-256-GCM** before it reaches the database:

- **Encrypted:** note titles, note content, AI-generated summaries, extracted
  research-document text, research artifacts, and the note metadata stored in
  the Qdrant search index.
- **Encryption key:** `DATA_ENCRYPTION_KEY` in the root `.env` (64 hex
  characters = 32 bytes). Generate one with `openssl rand -hex 32`.
- **Format:** each value is stored as `v1:<base64url(nonce + auth tag +
  ciphertext)>`, bound to its owner's user id, so ciphertext cannot be swapped
  between accounts. Values fail loudly (never silently) if the key changes or
  the data was tampered with.
- **Where it happens:** the Express API encrypts on write and decrypts on
  read — the browser and the database never see the same value, and no SQL,
  search, or client change was needed.

The server validates the key at startup and refuses to start without it. For an
existing database, run the one-time idempotent backfill (it skips rows that are
already encrypted) from the server workspace:

```bash
cd server && npx tsx src/scripts/backfill-encrypt.ts
```

> **Back up `DATA_ENCRYPTION_KEY`** (e.g. in a password manager). Losing it
> while keeping the database makes every note permanently unreadable. The key
> is never sent to the browser and never committed to the repository.

### Transactional email with SMTP

Muse routes Supabase Auth's database-triggered emails through your SMTP provider. This
covers signup verification, password-reset links, secure email changes,
password-change alerts, and email-change alerts. Each message is addressed to
the account email involved: an email change sends confirmation links to both
the old and new addresses.

1. Configure an SMTP account with a sender address you are allowed to use.
   Resend, Postmark, Amazon SES, Mailgun, and a company mail relay all work.
2. Add these values to the root `.env` file. Do not put the password in any
   `VITE_*` variable or commit it.

   ```dotenv
   DISABLE_SIGNUP=false
   ENABLE_EMAIL_AUTOCONFIRM=false
   SMTP_ADMIN_EMAIL=notifications@updates.example.com
   SMTP_HOST=smtp.example.com
   SMTP_PORT=587
   SMTP_USER=your-smtp-user
   SMTP_PASS=your-smtp-password
   SMTP_SENDER_NAME=Muse
   ```

3. Recreate the Auth service so it receives the new SMTP credentials:

   ```bash
   docker compose up -d --force-recreate auth mailer-templates
   ```

4. Create a test account from Muse. The confirmation email is sent to the
   entered address. If it is not visible after a moment, check Spam or Junk.
   The same reminder appears in Muse and in the email templates.

The mailer uses the provider-neutral SMTP values from the root `.env`. The
`supabase/templates` directory is mounted into the Nginx container, which serves
the five templates to GoTrue on the Docker network.

### Changing your name and passphrase

Your display name is under **Settings → General**. The owner passphrase is
changed under **Settings → Security**, which also has **Lock now** to sign the
current browser out.

## Database and migration

The schema lives in `supabase/migrations/NNN_*.sql`. **You never apply these by
hand.** The one-shot `migrate` Compose service runs on every
`docker compose up`. It applies any migration this database has not run yet, in
filename order and one transaction per file, and records it in
`public.schema_migrations`. The API container waits for it to finish, so Muse
never starts against an outdated schema. If a migration fails, it is rolled
back, the API does not start, and the error shows in
`docker compose logs migrate`.

- **Fresh install:** every migration is applied on first start.
- **Existing database from before the runner:** on its first run, the runner
  recognises which migrations are already present (by their tables and
  columns), records them, and applies only the missing ones.
- **Adding a migration:** create the next numbered file, e.g.
  `018_something.sql`, then run `docker compose up -d`. Prefer `if not exists`
  where you can.

To apply migrations without restarting anything else:

```bash
docker compose run --rm migrate
```

The Vault encryption root key is pinned to the host file
`docker/pgsodium_root.key` (gitignored) and bind-mounted into the database
container read-only. The Supabase image only generates a key when that file is
missing, so the pinned file survives container recreations and keeps saved
Vault secrets decryptable. A fresh deployment must create it before the first
start (see "Quick start"). Keep it with `muse_postgres-data`; deleting either
independently can make saved Vault secrets unrecoverable.

### Images

Images live **inside Postgres** (base64 text in `images.data`) — there is no
storage bucket and no filesystem dependency, so backups and restores carry the
binaries automatically. The editor uploads with `?noteId=<note>` so every
image row records its owning note. Note content stores relative URLs
(`/api/images/<uuid>`); the client renders them absolute and sanitizes all
HTML on every edit and load. AI rewrites replace `<img>` tags with `[IMAGE n]`
placeholders before the model call and restore them in the original position
afterwards — images can never be deleted by a rewrite.

Research reports are stored as a distinct note type and use an editorial layout
with an executive summary, analytical sections, findings, conclusion, and
sources. The Research dialog can also include up to five explicitly selected
PDF, DOCX, Markdown/text, or CSV files (10 MB each). Muse stores extracted text
for those files, combines it with web research, and records the eight workflow
artifacts—research, extraction, analysis, critical reasoning, recommendations,
structure, writing, and quality control—against the completed research job.
The Docker Nginx gateway accepts research-file requests up to 11 MB so the
server can enforce the 10 MB per-file limit itself.

### Modular reports

Research is a modular report engine, not one large writing prompt. A planner
selects skills from `server/src/services/reporting/skills.ts` according to the
Business, Technical, Financial, Research, Management, or Project
preset. Skills enrich a structured evidence representation; the writer renders
that representation, then QC can trigger up to two bounded revisions. Financial
formulas such as ROI and payback are calculated in code when their sourced
inputs are available. Each run records its plan, high-level status, artifacts,
quality result, and per-skill timing. A new skill needs a `SkillDefinition` in
the registry plus an executor path in `reporting/engine.ts`—the planner and UI
remain unchanged. Completed reports can be requested as HTML, PDF, or DOCX.

Finished reports are wrapped in a styled, self-contained document (`.muse-report`
with a meta header, KPI cards and charts for sourced numeric data, tables for
structured comparisons, and clean typography for headings, quotes, and
references) — in both light and dark themes, and preserved in PDF/DOCX exports.

## AI configuration

### AI providers (local models or your own keys)

Open **Settings → AI providers**:

1. **Add provider**: for a model on your own machine choose **Local or custom server** and paste its address: llama.cpp `http://localhost:8080/v1`, LM Studio `http://localhost:1234/v1`, vLLM `http://localhost:8000/v1`, Ollama `http://localhost:11434/v1`, or the address Unsloth prints when it starts. Add a key only if the server asks for one. The same option takes cloud APIs such as Groq `https://api.groq.com/openai/v1` or OpenRouter `https://openrouter.ai/api/v1`; Google Gemini, OpenAI, Anthropic (Claude) and Ollama have their own entries. Keys are stored in Supabase Vault and only their last 4 characters are ever shown.
2. **Fetch models**: Muse asks every provider which models your key can use and sorts them into chat, embedding, text-to-speech and speech-to-text. A rejected key shows an error on that provider's card.
3. **Which model does what**: choose a chat model and its fallbacks (tried in order), an embedding model, a read-aloud model and voice, and a dictation model, then **Save choices**. Each has a **Test** button.

Leaving the chat model empty uses Gemini if you added its key; without an embedding model, search matches keywords instead of meaning. If your chosen chat models all fail and a Gemini key is saved, Muse falls back to Gemini; remove that key to stay fully local. Changing the embedding model rebuilds your search index in the background; each embedding model has its own Qdrant collection, so switching back is safe. When Muse runs in Docker, `localhost` in an address means the machine running Docker, so the model server must listen on `0.0.0.0` (llama.cpp: `--host 0.0.0.0`; Ollama: `OLLAMA_HOST=0.0.0.0`), not only on `127.0.0.1`. Base URLs may point to private network addresses (for local and LAN models), but never to Muse's own internal services.

### Muse for Android

The app rings by itself, like a clock: also offline, and also when the server is down. Open **Settings → General → Phone notifications** on your phone, download **Muse for Android**, sign in with your passphrase and follow the checklist. iPhones use ntfy (next section).

| On the phone | On the web |
| --- | --- |
| Alarms and reminders, offline | AI providers, Bip and chats |
| Add and finish tasks, events, alarms, notes | Research, templates, photo notes |
| The month calendar | Note graph and insights |
| Search and edit notes, offline | Secure Vault, connected AI apps |
| Save text shared from another app | |

Ask ChatGPT, Claude or Gemini to "ring me at 7" and the alarm appears in the app: within seconds, because the app keeps its own connection to your server open (a small silent notification, which you can hide), or within 15 minutes if that connection is down. While the app has a reminder set, Muse doesn't also send it through ntfy; if the phone hasn't synced for a day, ntfy takes over. Building the app is described in [`mobile/README.md`](mobile/README.md).

### Reminders through ntfy (iPhone, or without the app)

1. In **Settings → General → Phone notifications**, turn on **Send reminders through ntfy**.
2. Install the ntfy app (Android or iPhone), subscribe to the private topic Muse shows, and press **Send test**.
3. Tell any connected AI, or Bip, "meeting tomorrow at 8, remind me an hour before".
4. To make the phone **ring until you dismiss it** (Android only), turn on **Keep alerting for highest priority** in the ntfy app's settings, then say "ring me an hour before" or tick **Ring phone until dismissed** on the reminder. To ring during Do Not Disturb, also let ntfy's **Max priority** notifications override it in Android's settings.

Muse sends the notification itself, so it must be running at that moment. The reminder text passes through the ntfy server; turn on **Hide reminder text** or use your own ntfy server to avoid that. Opening Muse once also saves your timezone for MCP clients (change it in **Settings → Connected apps**).

### Secure Vault, passkeys, and recovery keys

Muse supports an optional **Secure Vault** with passkeys. Setup generates or
imports a required 32-byte Base64URL AES recovery key; a device passkey can be
added during setup or later. Vault notes are never exposed through MCP.

- A passkey authenticates a device. Muse stores its public credential, ID,
  counter, and transport metadata; the authenticator keeps the private key.
- The recovery key decrypts content. It is converted to a non-extractable
  browser `CryptoKey` in IndexedDB and is never sent to Supabase Vault,
  Postgres, logs, or email. Save it in a password manager or another safe
  place. On a new device, sign in with email/password (or a passkey, if one
  exists), then enter the same recovery key. The user may add a passkey there;
  it must never replace the encryption key.
- New Secure Vault content is AES-256-GCM encrypted in the browser with a
  unique nonce and AAD bound to user, record ID, and envelope version. Search,
  tags, tasks, and graph data are derived after local unlock.
- For existing accounts, the first unlocked browser copies legacy content into
  encrypted envelopes, preserves logical IDs/timestamps, verifies the copy,
  and leaves legacy rows untouched. See
  [Security and migration](documentation/SECURITY_AND_MIGRATION.md).

Secure Vault configuration:

```dotenv
WEBAUTHN_RP_ID=notes.example.com
WEBAUTHN_RP_NAME=Muse
WEBAUTHN_ORIGINS=https://notes.example.com
MUSE_SESSION_SECRET=<at-least-32-random-characters>
VAULT_LEGACY_MIGRATION=enabled
```

`MUSE_SESSION_SECRET` and `VAULT_LEGACY_MIGRATION` apply to every Secure Vault
account. The WebAuthn values apply when passkeys are enabled; WebAuthn requires
HTTPS in production. `WEBAUTHN_RP_ID` is a hostname, not a URL, and must match
or be a registrable suffix of the browser origin. Keep `DATA_ENCRYPTION_KEY`
while legacy data exists; it decrypts only retained legacy rows and is not used
for new vault envelopes.

Provider keys are encrypted at rest with Supabase **Vault** (pgsodium), decrypted only server-side for the AI call, and never returned by any endpoint. A missing or revoked key is reported on that provider's card; the server never logs it.

**Usage**: the **Quota & usage** card under Settings → AI providers shows Gemini's daily free-tier requests and token volume, or Ollama Cloud's session (5-hour) and weekly (7-day) limits, with per-model counts.

Each embedding model gets its own Qdrant collection, sized to that model, so changing the embedding model in Settings re-indexes in the background without breaking search.

Optional AI tuning variables in `.env` (used when no choice is saved in Settings):

- `OLLAMA_NUM_CTX` — the context window in tokens passed to Ollama models (default `32768`). It also sets the character budget used to assemble retrieved context for "Ask my notes", so longer windows allow more notes per answer.
- `RAG_TOP_K` — how many Qdrant matches "Ask my notes" retrieves per question (default `10`).
- `OLLAMA_EMBEDDING_BASE_URL` / `OLLAMA_EMBEDDING_MODEL` — used only by the **Local Ollama (automatic)** embedding choice.
- `OLLAMA_EMBEDDING_BASE_URL_DOCKER` — optional Compose-server override; defaults to `http://host.docker.internal:11434`.

## REST API

| Area | Endpoints |
| --- | --- |
| Notes | `GET /api/notes`, `GET /api/notes/:id`, `POST /api/notes`, `PUT /api/notes/:id`, `DELETE /api/notes/:id` (soft), `DELETE /api/notes/:id/permanent`, bulk/restore/trash helpers |
| Calendar | `GET /api/calendar/events`, `POST /api/calendar/events`, `PUT /api/calendar/events/:id`, `DELETE /api/calendar/events/:id`, `POST /api/calendar/natural` |
| Tasks | `GET /api/tasks`, `POST /api/tasks`, `PUT /api/tasks/:id`, `DELETE /api/tasks/:id`, `PATCH /api/tasks/:id` |
| Detection | `POST /api/detection/schedule` (extracts events and tasks from note text), `POST /api/detection/apply` |
| AI jobs | `POST /api/ai/jobs` (`summary`, `tasks`, `title`, `tags`, `rewrite` + `mode`, `research` + `topic`/`depth`/optional `documentIds`; optional `model` override), `GET /api/ai/jobs/:id`, `GET /api/ai/jobs/:id/artifacts`, `GET /api/models`, `GET /api/ai/usage` |
| Research files | `POST /api/research/documents` (authenticated raw PDF, DOCX, Markdown/text, or CSV body; `X-Research-Filename`; 10 MB) |
| Report export | `GET /api/reports/:noteId/export?format=html|pdf|docx` |
| Graph | `GET /api/graph` — note nodes and similarity/tag edges, derived from the existing Qdrant vectors (cached 30 s) |
| Chat | `POST /api/chat/note`, `POST /api/chat/search` (both accept optional `model`) |
| Images | `POST /api/uploads` (raw body, ≤5 MB, optional `?noteId`), `GET /api/images/:id` (owner-authenticated) |
| Secure Vault | `GET /api/vault`, `PUT /api/vault`, `GET /api/vault/records`, `POST /api/vault/records`, WebAuthn passkey endpoints |
| AI providers | `GET /api/ai/providers`, `POST /api/ai/providers`, `PATCH /api/ai/providers/:id`, `DELETE /api/ai/providers/:id`, `POST /api/ai/providers/fetch`, `PUT /api/ai/preferences`, `POST /api/ai/test`, `GET /api/ai/reindex` |
| Bip | `POST /api/chat/sessions/:id/messages`, `POST /api/agent/confirm` (run a deletion Bip proposed), sessions and memories CRUD |
| Search | `GET /api/notes/search?q=` (keyword + semantic) |
| Owner | `GET /api/auth/owner`, `POST /api/auth/owner/setup`, `POST /api/auth/owner/login` |
| Templates | `GET/POST /api/templates`, `GET/PUT/DELETE /api/templates/:id` |
| Voice | `POST /api/voice/transcribe`, `POST /api/voice/speak` (use your chosen speech models) |
| MCP | `POST/GET/DELETE /mcp` (Streamable HTTP), `/oauth/*` and `/.well-known/oauth-*` (OAuth 2.1 with PKCE and dynamic client registration), `/approve/:id`; owner-side management under `/api/mcp/*` (status, clients, tokens, approvals, activity, undo) |

Muse has no synchronous AI endpoints — every AI call is a job in `ai_jobs` that a background worker processes, and the client polls `GET /api/ai/jobs/:id`.
Provider API keys are stored in Supabase Vault and are never returned by the API.

See `documentation/ENDPOINTS.md` for the full API reference, and
`documentation/TROUBLESHOOTING.md` for a symptom-by-symptom operations guide.

## Connect AI apps over a Cloudflare Tunnel

Only the MCP gateway is ever public. The web app stays on `127.0.0.1:8080`;
the tunnel points at Nginx's second listener (`nginx:8081`, configured in
`docker/nginx/public.conf`), which serves `/mcp`, `/oauth/*`,
`/.well-known/oauth-*` and `/approve/*` and returns 404 for every other path.

```text
AI app -> https://muse-mcp.example.com -> Cloudflare Tunnel -> nginx:8081 -> Express (/mcp, /oauth, /approve)
Browser -> http://localhost:8080 (loopback only) -> nginx:80 -> Express /api, GoTrue /auth/v1, PostgREST /rest/v1
```

1. Create a named tunnel and route your hostname to it (with `cloudflared`
   logged in via `cloudflared tunnel login`):

   ```bash
   cloudflared tunnel create muse-mcp
   # --config /dev/null keeps ~/.cloudflared/config.yml from routing DNS to another tunnel
   cloudflared --config /dev/null tunnel route dns --overwrite-dns muse-mcp muse-mcp.example.com
   cloudflared --config /dev/null tunnel token muse-mcp
   ```

2. Put the hostname and token in `.env`:

   ```dotenv
   MCP_PUBLIC_URL=https://muse-mcp.example.com
   CLOUDFLARE_TUNNEL_TOKEN=<token from the last command>
   ```

3. Start the connector. It passes `--url http://nginx:8081` itself, so a
   CLI-created tunnel needs no dashboard ingress rule:

   ```bash
   docker compose --profile named-tunnel up -d
   ```

   For a throwaway `*.trycloudflare.com` URL instead, use
   `docker compose --profile tunnel up -d`.

4. In your AI app, add the connector URL `https://muse-mcp.example.com/mcp`.
   Settings → Connected apps shows copy-ready snippets for Claude, ChatGPT,
   Claude Code, Cursor and Gemini CLI.

Do not open inbound ports `80`, `443`, `3002`, `5432`, `6333` or `8080` for
Muse. See [documentation/MCP.md](documentation/MCP.md) for the dashboard-based
setup, client configs and troubleshooting.

## Verify a deployment

```bash
docker compose ps --format "table {{.Name}}\t{{.Status}}"   # db, server & nginx healthy
curl -s http://localhost:8080/health                         # {"ok":true} through Nginx
npm test                                                     # server + client test suites
scripts/test_mcp_public.sh https://muse-mcp.example.com      # public gateway exposes only MCP routes
```

`test_mcp_public.sh` checks that the public hostname answers `/mcp` with a 401
and an OAuth challenge, serves the OAuth metadata, and blocks the web app,
`/api`, `/auth/v1`, `/rest/v1` and `/uploads`. `scripts/test_mcp_e2e.sh` runs a
full MCP session against a token.

---
