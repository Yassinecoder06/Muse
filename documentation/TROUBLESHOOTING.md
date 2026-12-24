# Muse troubleshooting

Last reviewed: **2026-08-14**. This is the consolidated troubleshooting guide
for the current Muse stack. It replaces the old host-Nginx notes and combines
the historical entries that were previously split across `TROUBLESHOOTING.md`
and `t.md`.

## Start with the right checks

Run these from the repository root before changing configuration:

```bash
docker compose ps
docker compose logs --tail 100 server db migrate nginx
docker compose exec -T server node -e "fetch('http://127.0.0.1:3002/health').then(r => r.json()).then(console.log)"
curl -s http://localhost:8080/health
curl -sI http://localhost:8080/ | head -n 1
```

`http://localhost:5174` is the Vite development UI. `http://localhost:8080`
is the Docker Nginx gateway used by deployment. Do not expect an edit made in
Vite to appear at `:8080` until the gateway is rebuilt.

## Muse does not start: "your data is still in the old Supabase database"

You updated from Muse 1.1 or older. Nothing is lost: run
`./scripts/move_from_supabase.sh` once (README → Updating from Muse 1.1 or older).

## Passkey setup, sign-in, or new-device unlock fails

### “The relying party ID is invalid” or browser refuses to create a passkey

WebAuthn is bound to the browser origin. In production, serve Muse over HTTPS,
set `WEBAUTHN_RP_ID` to the hostname only, and include the exact browser origin
in `WEBAUTHN_ORIGINS`:

```dotenv
PUBLIC_URL=https://notes.example.com
WEBAUTHN_RP_ID=notes.example.com
WEBAUTHN_ORIGINS=https://notes.example.com
MUSE_SESSION_SECRET=<at-least-32-random-characters>
```

For local development, `localhost` is allowed with HTTP and the supplied
example uses `WEBAUTHN_RP_ID=localhost`. Rebuild/restart the server after
changing environment values:

```bash
docker compose up -d --build server nginx
```

### “This recovery key does not unlock this Muse vault”

The AES recovery key is distinct from the passkey and Ollama API key. Paste the
original 32-byte Base64URL recovery key exactly; do not create a new one on the
new device. Muse cannot reset or retrieve this key. If an existing device is
still unlocked, keep it available and copy its saved recovery key from the
user’s safe backup—not from Muse, because Muse does not retain raw keys.

### Passkey accepted but Muse still shows the sign-in page

Confirm the browser accepts cookies for the exact `PUBLIC_URL` origin and that
the reverse proxy forwards `/api/auth/passkeys/*` without caching. Delete stale
`muse_session` cookies, retry the passkey flow, and inspect the server logs for
an RP ID/origin mismatch. A passkey needs a valid `MUSE_SESSION_SECRET` to
issue the HttpOnly application session.

### Legacy migration is paused or does not start

Keep `VAULT_LEGACY_MIGRATION=enabled`, retain the original
`DATA_ENCRYPTION_KEY`, and apply migration 008 before deploying the vault UI.
The migration is additive: a failure leaves legacy rows unchanged. Check the
status and encrypted-record counts with the queries in
`SECURITY_AND_MIGRATION.md`, then unlock the vault again to retry. Do not purge
legacy notes, images, documents, reports, jobs, or vectors automatically.

## Host-run development Express exits before port 3002 opens

**Observed:** 2026-08-04; verified current 2026-08-14

### Symptoms

This fails:

```bash
curl -s http://localhost:3002/health
```

### Cause and resolution

Muse is developed on Node 22. Use it, then
reinstall or rebuild dependencies that were installed under an older runtime:

```bash
nvm install 22
nvm alias default 22
node --version
npm install
```

`ECONNREFUSED` for port 5432 means the API cannot reach the database: publish
its port and set the `PG…` values as README → Quick start describes.

If the port is occupied (`EADDRINUSE`), keep only one `npm run dev` process:

```bash
ss -ltnp | grep ':3002'
curl -s http://localhost:3002/health
```

## The API crashes with missing environment variables

**Observed:** 2026-08-04 and 2026-08-11

### Symptoms

The server logs a Zod error for `DATA_ENCRYPTION_KEY`, or Compose says
`Set POSTGRES_PASSWORD in .env`.

### Resolution

Muse reads one repository-root `.env`; Express loads it explicitly and Vite
uses it through `client/vite.config.ts`. `.env.example` lists every value.

Restart Vite after changing `VITE_*` variables. Rebuild Nginx after changing
`PUBLIC_URL`, browser variables, frontend code, or Nginx configuration:

```bash
docker compose up -d --build nginx
```

After a server build, rebuild and restart the Compose service:

```bash
docker compose up -d --build server nginx
```

## Docker Nginx gateway is stale or unavailable

**Observed:** 2026-08-14

### Symptoms

`http://localhost:8080` serves an old frontend, returns an error, or `/api`
cannot reach Express.

### Resolution

Nginx is a Compose service—not a host `systemd` Nginx site. Its configuration
is `docker/nginx/default.conf`; it listens only on `127.0.0.1:8080` and proxies
`/api` and `/uploads` to the internal `server` Compose service.

```bash
docker compose up -d --build nginx
docker compose logs --tail 100 nginx
curl -sI http://localhost:8080/ | head -n 1
```

If port 8080 is taken, find and stop or reconfigure the process that owns it:

```bash
ss -ltnp | grep ':8080'
```

The old instructions that installed a host Nginx service, modified home-folder
permissions, or edited `/etc/nginx/sites-*` no longer apply.

## Notes show `v1:...` ciphertext instead of your text

**Observed:** 2026-08-19

### Symptoms

Notes display strings that start with `v1:` instead of the real title or
content, or the server logs "Muse could not decrypt a stored value".

### Cause

User text is encrypted with AES-256-GCM using `DATA_ENCRYPTION_KEY` from the
root `.env` (see README → Encryption at rest). This error appears when a
request is served by a process with a **different or missing key** — most
commonly a stale host-run instance or a second deployment sharing the same
database — or when the key was rotated without re-encrypting the data.

### Resolution

- Every server that reads the database must run with the **same**
  `DATA_ENCRYPTION_KEY`. Check that the process serving the request is the
  current build — rebuild and restart the Compose server after a code change:
  `docker compose up -d --build server`.
- Verify the key is present: `grep '^DATA_ENCRYPTION_KEY=' .env`.
- If the key genuinely changed, the data cannot be decrypted; restore the key
  or restore the database from a backup taken with that key. There is no
  other recovery path — this is by design.
- After enabling encryption on an existing database, run the idempotent
  backfill so legacy plaintext rows are encrypted too:

  ```bash
  cd server && npx tsx src/scripts/backfill-encrypt.ts
  ```

## Notes return HTTP 500

**Observed:** 2026-08-04

The usual cause is a restarting database. Check it before changing the frontend:

```bash
docker compose ps db server
docker compose logs --tail 100 db server migrate
curl -s http://localhost:8080/health
```

## Rewrite loses images, or images disappear after an edit

**Observed:** 2026-08-07

Images are stored in Postgres and note HTML uses `/api/images/<uuid>`. The
current rewrite path replaces image tags with markers before calling the model,
then restores the original tags. The editor also flushes pending autosave before
enqueuing an AI job and sanitizes approved image URLs correctly.

If legacy notes still point at `/uploads/...`, keep the Express legacy static
route and avoid deleting `server/uploads` until those notes are migrated.

## Docker server cannot reach a local model server, or search indexing fails

### Symptoms

The server logs `Ollama embedding request failed`, `fetch failed`,
`ENOTFOUND`, or `ECONNREFUSED` for port `11434`. Notes may still save, but
their search vectors are not created or updated.

### Cause

`localhost` inside the Compose `server` container is the container itself, not
the host running Ollama. Muse maps `host.docker.internal` to Docker's host
gateway and uses it as the server container's embedding endpoint. A typo such
as `docker.host.internal` will not resolve. Host Ollama also binds to
`127.0.0.1` by default, which rejects connections from the Docker bridge.

### Resolution

Keep host development and Docker settings separate in the root `.env`:

```dotenv
# Used by npm-run development on the host.
OLLAMA_EMBEDDING_BASE_URL=http://localhost:11434
# Used only by the Compose server container.
OLLAMA_EMBEDDING_BASE_URL_DOCKER=http://host.docker.internal:11434
```

Confirm the exact host-gateway IP seen by the current container:

```bash
docker compose exec -T server getent hosts host.docker.internal
```

If the address resolves but the connection is refused, the model server only
listens on `127.0.0.1`. Make it listen on `0.0.0.0` (llama.cpp:
`--host 0.0.0.0`, Ollama: `OLLAMA_HOST=0.0.0.0`) and check again. The same
applies to any server added in **Settings → AI providers**, where `localhost`
means the machine running Docker:

```bash
docker compose exec -T server node -e "fetch('http://host.docker.internal:8080/v1/models').then(r => console.log(r.status))"
```

Expect `200`. A firewall on the host can also block this. Listening on
`0.0.0.0` opens the server to your network, so set an API key on it if others
share that network.

## Research reports show `Fetch failed`

### Cause

Research generation and local embeddings use different Ollama connections.
Research requires the signed-in user's **Ollama Cloud API key** in Muse
Settings; the local embedding endpoint does not replace that key. The research
pipeline runs only from Dashboard → **Research**, not from Ask Muse/chat.

### Resolution

1. Open Muse at `http://localhost:8080` and save an Ollama Cloud API key in
   **Settings**.
2. Create a new report through Dashboard → **Research**.
3. Inspect `docker compose logs --tail 100 server` for the upstream request
   error if the job fails.

## A research source document cannot be uploaded or has no usable text

Research accepts at most five explicitly selected files per run: PDF, DOCX,
Markdown/text, or CSV. Each file must be no larger than 10 MB. The Nginx
gateway permits 11 MB so that Express can apply this exact limit.

- A file-type mismatch, an invalid PDF/DOCX signature, an oversized file, or
  an unsupported extension is rejected before it reaches the AI queue.
- Scanned/image-only PDFs have no embedded text; Muse does not perform OCR, so
  upload an OCR'd PDF or a text export instead.
- The original file binary is intentionally not retained. Muse stores only its
  extracted text, privately tied to the signed-in user, for the selected run.

If a valid document still fails, inspect `docker compose logs --tail 100
server`. The error names the affected parsing step; removing that file leaves
the rest of the research workflow available.

## Research appears to pause between stages

The report is intentionally generated as eight sequential stages: web research,
extraction, analysis, critical reasoning, recommendations, structure, writing,
and quality control. The Research dialog updates after each completed stage.
An in-depth report can therefore take longer than the previous single-pass
generator, especially with large source documents or a busy Ollama Cloud model.
The job remains inspectable at `GET /api/ai/jobs/:id`, and the saved stage
artifacts are available at `GET /api/ai/jobs/:id/artifacts` after completion.

## Research creates an empty note

**Observed:** 2026-08-10

The research worker accepts tool arguments returned as either an object or a
JSON string, replies to every tool call, and makes a final no-tools attempt if
needed. An empty result should now fail the job visibly rather than create an
empty note. Check the job's `error` and server log:

```bash
docker compose logs --tail 100 --no-log-prefix 2>/dev/null || true
```

