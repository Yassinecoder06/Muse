-- Muse's tables. Later changes go in new files (002_….sql); the one-shot
-- `migrate` service applies each file once, in order.

CREATE TABLE public.ai_jobs (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    note_id uuid,
    type text NOT NULL,
    payload jsonb DEFAULT '{}'::jsonb NOT NULL,
    status text DEFAULT 'queued'::text NOT NULL,
    attempts integer DEFAULT 0 NOT NULL,
    error text,
    result jsonb,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    started_at timestamp with time zone,
    finished_at timestamp with time zone,
    CONSTRAINT ai_jobs_status_check CHECK ((status = ANY (ARRAY['queued'::text, 'processing'::text, 'complete'::text, 'failed'::text]))),
    CONSTRAINT ai_jobs_type_check CHECK ((type = ANY (ARRAY['organize'::text, 'summary'::text, 'tasks'::text, 'title'::text, 'tags'::text, 'rewrite'::text, 'ask_note'::text, 'ask_search'::text, 'research'::text])))
);

CREATE FUNCTION public.claim_next_ai_job() RETURNS SETOF public.ai_jobs
    LANGUAGE sql
    AS $$
  with next_job as (
    select id from public.ai_jobs where status = 'queued' order by created_at for update skip locked limit 1
  )
  update public.ai_jobs set status = 'processing', attempts = attempts + 1, started_at = now()
  where id = (select id from next_job) returning *;
$$;

CREATE FUNCTION public.get_ai_daily_usage(p_user_id uuid, p_provider text DEFAULT 'gemini'::text) RETURNS json
    LANGUAGE plpgsql
    AS $$
declare
  v_today_start timestamptz := date_trunc('day', now() at time zone 'UTC');
  v_req_count integer := 0;
  v_prompt_tokens bigint := 0;
  v_candidate_tokens bigint := 0;
  v_total_tokens bigint := 0;
  v_models_json json;
begin
  select
    coalesce(count(*), 0),
    coalesce(sum(prompt_tokens), 0),
    coalesce(sum(candidate_tokens), 0),
    coalesce(sum(total_tokens), 0)
  into v_req_count, v_prompt_tokens, v_candidate_tokens, v_total_tokens
  from public.ai_usage_logs
  where user_id = p_user_id
    and provider = p_provider
    and created_at >= v_today_start;

  select coalesce(json_agg(row_to_json(m)), '[]'::json)
  into v_models_json
  from (
    select
      model as name,
      count(*)::integer as requests,
      coalesce(sum(total_tokens), 0)::bigint as tokens
    from public.ai_usage_logs
    where user_id = p_user_id
      and provider = p_provider
      and created_at >= v_today_start
    group by model
    order by requests desc
  ) m;

  return json_build_object(
    'provider', p_provider,
    'requestsToday', v_req_count,
    'dailyLimit', 1500,
    'promptTokens', v_prompt_tokens,
    'candidateTokens', v_candidate_tokens,
    'totalTokens', v_total_tokens,
    'models', v_models_json,
    'resetUtc', (v_today_start + interval '1 day')
  );
end $$;

CREATE FUNCTION public.phone_reminder_changed() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
begin
  update public.phones set ping_at = now() where user_id = coalesce(new.user_id, old.user_id);
  return null;
end $$;

CREATE FUNCTION public.requeue_stuck_ai_jobs() RETURNS integer
    LANGUAGE plpgsql
    AS $$
declare recovered integer;
begin
  update public.ai_jobs set status = 'queued', started_at = null
  where status = 'processing' and started_at < now() - interval '15 minutes';
  get diagnostics recovered = row_count;
  return recovered;
end;
$$;

CREATE FUNCTION public.set_updated_at() RETURNS trigger
    LANGUAGE plpgsql
    AS $$ begin new.updated_at = now(); return new; end; $$;

CREATE FUNCTION public.tasks_track_completion() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
begin
  if new.completed and (tg_op = 'INSERT' or not old.completed) then
    new.completed_at := coalesce(new.completed_at, now());
  elsif not new.completed then
    new.completed_at := null;
  end if;
  return new;
end $$;

CREATE TABLE public.ai_preferences (
    user_id uuid NOT NULL,
    chat jsonb DEFAULT '[]'::jsonb NOT NULL,
    embedding text,
    tts text,
    tts_voice text,
    stt text,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.ai_providers (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    kind text NOT NULL,
    name text NOT NULL,
    base_url text,
    enabled boolean DEFAULT true NOT NULL,
    models jsonb DEFAULT '[]'::jsonb NOT NULL,
    last_fetched_at timestamp with time zone,
    last_error text,
    key_hint text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ai_providers_kind_check CHECK ((kind = ANY (ARRAY['gemini'::text, 'openai'::text, 'anthropic'::text, 'ollama_cloud'::text, 'ollama_local'::text, 'openai_compatible'::text, 'anthropic_compatible'::text])))
);

CREATE TABLE public.ai_usage_logs (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    provider text DEFAULT 'gemini'::text NOT NULL,
    model text NOT NULL,
    task_type text DEFAULT 'general'::text NOT NULL,
    prompt_tokens integer DEFAULT 0 NOT NULL,
    candidate_tokens integer DEFAULT 0 NOT NULL,
    total_tokens integer DEFAULT 0 NOT NULL,
    created_at timestamp with time zone DEFAULT now()
);

CREATE TABLE public.app_owner (
    id smallint DEFAULT 1 NOT NULL,
    passphrase_hash text NOT NULL,
    session_salt text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT app_owner_id_check CHECK ((id = 1))
);

CREATE TABLE public.chat_messages (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    session_id uuid NOT NULL,
    user_id uuid NOT NULL,
    role text NOT NULL,
    content text DEFAULT ''::text NOT NULL,
    tool_calls jsonb DEFAULT '[]'::jsonb,
    tool_results jsonb DEFAULT '[]'::jsonb,
    action_cards jsonb DEFAULT '[]'::jsonb,
    sources jsonb DEFAULT '[]'::jsonb,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT chat_messages_role_check CHECK ((role = ANY (ARRAY['user'::text, 'assistant'::text, 'system'::text, 'tool'::text])))
);

CREATE TABLE public.chat_sessions (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    title text DEFAULT 'New Conversation'::text NOT NULL,
    context_type text DEFAULT 'general'::text NOT NULL,
    context_id uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.events (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    note_id uuid,
    title text NOT NULL,
    description text DEFAULT ''::text,
    start_time timestamp with time zone NOT NULL,
    end_time timestamp with time zone,
    all_day boolean DEFAULT false NOT NULL,
    location text DEFAULT ''::text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    reminder_at timestamp with time zone,
    reminder_minutes_before integer,
    reminder_ring boolean DEFAULT false NOT NULL,
    repeat text,
    snoozed_until timestamp with time zone,
    CONSTRAINT events_reminder_minutes_before_check CHECK (((reminder_minutes_before IS NULL) OR ((reminder_minutes_before >= 0) AND (reminder_minutes_before <= 43200))))
);

CREATE TABLE public.images (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    note_id uuid,
    mime text NOT NULL,
    size integer NOT NULL,
    data text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.mcp_activity (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    client_id text NOT NULL,
    tool text NOT NULL,
    risk text NOT NULL,
    target text,
    summary text NOT NULL,
    outcome text NOT NULL,
    status text DEFAULT 'completed'::text NOT NULL,
    undo_id uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT mcp_activity_outcome_check CHECK ((outcome = ANY (ARRAY['ok'::text, 'error'::text, 'pending_approval'::text])))
);

CREATE TABLE public.mcp_approvals (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    client_id text NOT NULL,
    tool text NOT NULL,
    target text,
    args jsonb DEFAULT '{}'::jsonb NOT NULL,
    summary text NOT NULL,
    status text DEFAULT 'pending'::text NOT NULL,
    result jsonb,
    expires_at timestamp with time zone DEFAULT (now() + '01:00:00'::interval) NOT NULL,
    decided_at timestamp with time zone,
    execution_started_at timestamp with time zone,
    executed_at timestamp with time zone,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT mcp_approvals_status_check CHECK ((status = ANY (ARRAY['pending'::text, 'approved'::text, 'denied'::text, 'executed'::text, 'failed'::text, 'expired'::text])))
);

CREATE TABLE public.mcp_auth_codes (
    code_hash text NOT NULL,
    user_id uuid NOT NULL,
    client_id text NOT NULL,
    redirect_uri text NOT NULL,
    scopes text[] NOT NULL,
    code_challenge text NOT NULL,
    state text,
    approval_mode text NOT NULL,
    expires_at timestamp with time zone NOT NULL,
    consumed_at timestamp with time zone,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.mcp_clients (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid,
    client_id text NOT NULL,
    client_secret_hash text,
    name text NOT NULL,
    redirect_uris jsonb DEFAULT '[]'::jsonb NOT NULL,
    scopes text[] DEFAULT '{}'::text[] NOT NULL,
    approval_mode text,
    remembered boolean DEFAULT false NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    last_used_at timestamp with time zone,
    CONSTRAINT mcp_clients_approval_mode_check CHECK ((approval_mode = ANY (ARRAY['trust'::text, 'minimal'::text, 'standard'::text])))
);

CREATE TABLE public.mcp_settings (
    user_id uuid NOT NULL,
    default_mode text DEFAULT 'minimal'::text NOT NULL,
    timezone text DEFAULT 'UTC'::text NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT mcp_settings_default_mode_check CHECK ((default_mode = ANY (ARRAY['trust'::text, 'minimal'::text, 'standard'::text])))
);

CREATE TABLE public.mcp_tokens (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    client_id text NOT NULL,
    token_hash text NOT NULL,
    type text NOT NULL,
    scopes text[] DEFAULT '{}'::text[] NOT NULL,
    expires_at timestamp with time zone,
    revoked_at timestamp with time zone,
    family_id uuid DEFAULT gen_random_uuid() NOT NULL,
    replaced_by uuid,
    label text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    last_used_at timestamp with time zone,
    CONSTRAINT mcp_tokens_type_check CHECK ((type = ANY (ARRAY['pat'::text, 'oauth_access'::text, 'oauth_refresh'::text])))
);

CREATE TABLE public.mcp_undo (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    client_id text NOT NULL,
    tool text NOT NULL,
    item_type text NOT NULL,
    target_id text,
    snapshot jsonb NOT NULL,
    expires_at timestamp with time zone DEFAULT (now() + '7 days'::interval) NOT NULL,
    used_at timestamp with time zone,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.note_tags (
    note_id uuid NOT NULL,
    tag_id uuid NOT NULL
);

CREATE TABLE public.notes (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    title text DEFAULT ''::text NOT NULL,
    content text DEFAULT ''::text NOT NULL,
    summary text,
    favorite boolean DEFAULT false NOT NULL,
    archived boolean DEFAULT false NOT NULL,
    deleted_at timestamp with time zone,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    kind text DEFAULT 'note'::text NOT NULL,
    vault_record_id uuid,
    vault_migrated_at timestamp with time zone,
    specialized jsonb,
    CONSTRAINT notes_kind_check CHECK ((kind = ANY (ARRAY['note'::text, 'research'::text, 'specialized'::text])))
);

CREATE TABLE public.phones (
    user_id uuid NOT NULL,
    name text DEFAULT ''::text NOT NULL,
    seen_at timestamp with time zone DEFAULT now() NOT NULL,
    ping_at timestamp with time zone
);

CREATE TABLE public.report_metadata (
    note_id uuid NOT NULL,
    job_id uuid NOT NULL,
    user_id uuid NOT NULL,
    report_type text NOT NULL,
    objective text DEFAULT ''::text NOT NULL,
    audience text DEFAULT ''::text NOT NULL,
    instructions text DEFAULT ''::text NOT NULL,
    output_format text DEFAULT 'html'::text NOT NULL,
    plan jsonb DEFAULT '{}'::jsonb NOT NULL,
    quality jsonb DEFAULT '{}'::jsonb NOT NULL,
    revision_count integer DEFAULT 0 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT report_metadata_output_format_check CHECK ((output_format = ANY (ARRAY['html'::text, 'pdf'::text, 'docx'::text])))
);

CREATE TABLE public.report_stage_runs (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    job_id uuid NOT NULL,
    user_id uuid NOT NULL,
    skill text NOT NULL,
    execution_time_ms integer DEFAULT 0 NOT NULL,
    input_size integer DEFAULT 0 NOT NULL,
    output_size integer DEFAULT 0 NOT NULL,
    status text NOT NULL,
    error text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT report_stage_runs_status_check CHECK ((status = ANY (ARRAY['complete'::text, 'failed'::text, 'skipped'::text])))
);

CREATE TABLE public.research_artifacts (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    job_id uuid NOT NULL,
    user_id uuid NOT NULL,
    stage text NOT NULL,
    content text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT research_artifacts_stage_check CHECK ((stage = ANY (ARRAY['planning'::text, 'skill_selection'::text, 'research'::text, 'extraction'::text, 'analysis'::text, 'data_analysis'::text, 'critical_reasoning'::text, 'financial_analysis'::text, 'recommendations'::text, 'visualization'::text, 'structure'::text, 'writing'::text, 'citation_management'::text, 'quality_control'::text, 'revision'::text])))
);

CREATE TABLE public.research_documents (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    filename text NOT NULL,
    mime text NOT NULL,
    size integer NOT NULL,
    content text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    scan_status text DEFAULT 'clean'::text NOT NULL,
    scan_notes text DEFAULT ''::text NOT NULL,
    CONSTRAINT research_documents_content_check CHECK (((char_length(content) > 0) AND (char_length(content) <= 60000))),
    CONSTRAINT research_documents_filename_check CHECK (((char_length(filename) >= 1) AND (char_length(filename) <= 255))),
    CONSTRAINT research_documents_scan_status_check CHECK ((scan_status = ANY (ARRAY['clean'::text, 'flagged'::text]))),
    CONSTRAINT research_documents_size_check CHECK (((size > 0) AND (size <= 10485760)))
);

CREATE TABLE public.specialized_templates (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    title text NOT NULL,
    description text,
    fields jsonb DEFAULT '[]'::jsonb NOT NULL,
    ai_instruction text,
    color text DEFAULT 'blue'::text,
    sync_with_calendar boolean DEFAULT false,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.tags (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    name text NOT NULL
);

CREATE TABLE public.tasks (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    note_id uuid,
    text text NOT NULL,
    completed boolean DEFAULT false NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    due_date date,
    due_time time without time zone,
    priority text DEFAULT 'medium'::text,
    reminder_at timestamp with time zone,
    reminder_minutes_before integer,
    completed_at timestamp with time zone,
    reminder_ring boolean DEFAULT false NOT NULL,
    repeat text,
    snoozed_until timestamp with time zone,
    last_done date,
    CONSTRAINT tasks_reminder_minutes_before_check CHECK (((reminder_minutes_before IS NULL) OR ((reminder_minutes_before >= 0) AND (reminder_minutes_before <= 43200))))
);

CREATE TABLE public.user_memories (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    fact text NOT NULL,
    category text DEFAULT 'general'::text NOT NULL,
    source_session_id uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT user_memories_category_check CHECK ((category = ANY (ARRAY['preference'::text, 'project'::text, 'personal'::text, 'goal'::text, 'general'::text])))
);

CREATE TABLE public.user_vaults (
    user_id uuid NOT NULL,
    vault_check_ciphertext text,
    encryption_version integer DEFAULT 2 NOT NULL,
    setup_completed_at timestamp with time zone,
    migration_status text DEFAULT 'legacy'::text NOT NULL,
    migration_verified_at timestamp with time zone,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT user_vaults_migration_status_check CHECK ((migration_status = ANY (ARRAY['legacy'::text, 'copying'::text, 'verified'::text, 'failed'::text])))
);

CREATE TABLE public.vault_records (
    id uuid NOT NULL,
    user_id uuid NOT NULL,
    record_type text NOT NULL,
    ciphertext text NOT NULL,
    encryption_version integer DEFAULT 2 NOT NULL,
    revision integer DEFAULT 1 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    deleted_at timestamp with time zone,
    CONSTRAINT vault_records_record_type_check CHECK ((record_type = ANY (ARRAY['note'::text, 'template'::text, 'research_document'::text, 'research_artifact'::text, 'report_metadata'::text, 'attachment'::text]))),
    CONSTRAINT vault_records_revision_check CHECK ((revision > 0))
);

CREATE TABLE public.webauthn_challenges (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid,
    purpose text NOT NULL,
    challenge_hash text NOT NULL,
    expires_at timestamp with time zone NOT NULL,
    used_at timestamp with time zone,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT webauthn_challenges_purpose_check CHECK ((purpose = ANY (ARRAY['registration'::text, 'authentication'::text])))
);

CREATE TABLE public.webauthn_credentials (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    credential_id text NOT NULL,
    public_key text NOT NULL,
    counter bigint DEFAULT 0 NOT NULL,
    transports jsonb DEFAULT '[]'::jsonb NOT NULL,
    device_type text,
    backed_up boolean DEFAULT false NOT NULL,
    name text DEFAULT 'Passkey'::text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    last_used_at timestamp with time zone,
    revoked_at timestamp with time zone,
    CONSTRAINT webauthn_credentials_counter_check CHECK ((counter >= 0))
);

alter table public.ai_jobs
    ADD CONSTRAINT ai_jobs_pkey PRIMARY KEY (id);

alter table public.ai_preferences
    ADD CONSTRAINT ai_preferences_pkey PRIMARY KEY (user_id);

alter table public.ai_providers
    ADD CONSTRAINT ai_providers_pkey PRIMARY KEY (id);

alter table public.ai_usage_logs
    ADD CONSTRAINT ai_usage_logs_pkey PRIMARY KEY (id);

alter table public.app_owner
    ADD CONSTRAINT app_owner_pkey PRIMARY KEY (id);

alter table public.chat_messages
    ADD CONSTRAINT chat_messages_pkey PRIMARY KEY (id);

alter table public.chat_sessions
    ADD CONSTRAINT chat_sessions_pkey PRIMARY KEY (id);

alter table public.events
    ADD CONSTRAINT events_pkey PRIMARY KEY (id);

alter table public.images
    ADD CONSTRAINT images_pkey PRIMARY KEY (id);

alter table public.mcp_activity
    ADD CONSTRAINT mcp_activity_pkey PRIMARY KEY (id);

alter table public.mcp_approvals
    ADD CONSTRAINT mcp_approvals_pkey PRIMARY KEY (id);

alter table public.mcp_auth_codes
    ADD CONSTRAINT mcp_auth_codes_pkey PRIMARY KEY (code_hash);

alter table public.mcp_clients
    ADD CONSTRAINT mcp_clients_client_id_key UNIQUE (client_id);

alter table public.mcp_clients
    ADD CONSTRAINT mcp_clients_pkey PRIMARY KEY (id);

alter table public.mcp_settings
    ADD CONSTRAINT mcp_settings_pkey PRIMARY KEY (user_id);

alter table public.mcp_tokens
    ADD CONSTRAINT mcp_tokens_pkey PRIMARY KEY (id);

alter table public.mcp_tokens
    ADD CONSTRAINT mcp_tokens_token_hash_key UNIQUE (token_hash);

alter table public.mcp_undo
    ADD CONSTRAINT mcp_undo_pkey PRIMARY KEY (id);

alter table public.note_tags
    ADD CONSTRAINT note_tags_pkey PRIMARY KEY (note_id, tag_id);

alter table public.notes
    ADD CONSTRAINT notes_pkey PRIMARY KEY (id);

alter table public.phones
    ADD CONSTRAINT phones_pkey PRIMARY KEY (user_id);

alter table public.report_metadata
    ADD CONSTRAINT report_metadata_pkey PRIMARY KEY (note_id);

alter table public.report_stage_runs
    ADD CONSTRAINT report_stage_runs_pkey PRIMARY KEY (id);

alter table public.research_artifacts
    ADD CONSTRAINT research_artifacts_job_id_stage_key UNIQUE (job_id, stage);

alter table public.research_artifacts
    ADD CONSTRAINT research_artifacts_pkey PRIMARY KEY (id);

alter table public.research_documents
    ADD CONSTRAINT research_documents_pkey PRIMARY KEY (id);

alter table public.specialized_templates
    ADD CONSTRAINT specialized_templates_pkey PRIMARY KEY (id);

alter table public.tags
    ADD CONSTRAINT tags_pkey PRIMARY KEY (id);

alter table public.tags
    ADD CONSTRAINT tags_user_id_name_key UNIQUE (user_id, name);

alter table public.tasks
    ADD CONSTRAINT tasks_pkey PRIMARY KEY (id);

alter table public.user_memories
    ADD CONSTRAINT user_memories_pkey PRIMARY KEY (id);

alter table public.user_vaults
    ADD CONSTRAINT user_vaults_pkey PRIMARY KEY (user_id);

alter table public.vault_records
    ADD CONSTRAINT vault_records_pkey PRIMARY KEY (id);

alter table public.webauthn_challenges
    ADD CONSTRAINT webauthn_challenges_pkey PRIMARY KEY (id);

alter table public.webauthn_credentials
    ADD CONSTRAINT webauthn_credentials_credential_id_key UNIQUE (credential_id);

alter table public.webauthn_credentials
    ADD CONSTRAINT webauthn_credentials_pkey PRIMARY KEY (id);

CREATE UNIQUE INDEX ai_jobs_one_active_per_user ON public.ai_jobs USING btree (user_id) WHERE (status = ANY (ARRAY['queued'::text, 'processing'::text]));

CREATE INDEX ai_jobs_queue_idx ON public.ai_jobs USING btree (status, created_at) WHERE (status = 'queued'::text);

CREATE INDEX ai_jobs_user_status_idx ON public.ai_jobs USING btree (user_id, status, created_at DESC);

CREATE INDEX ai_providers_user_idx ON public.ai_providers USING btree (user_id, created_at);

CREATE INDEX chat_messages_session_idx ON public.chat_messages USING btree (session_id, created_at);

CREATE INDEX chat_messages_user_idx ON public.chat_messages USING btree (user_id, created_at DESC);

CREATE INDEX chat_sessions_user_updated_idx ON public.chat_sessions USING btree (user_id, updated_at DESC);

CREATE INDEX events_reminder_idx ON public.events USING btree (reminder_at) WHERE (reminder_at IS NOT NULL);

CREATE INDEX events_user_start_idx ON public.events USING btree (user_id, start_time);

CREATE INDEX idx_ai_usage_user_created ON public.ai_usage_logs USING btree (user_id, created_at DESC);

CREATE INDEX images_note_idx ON public.images USING btree (note_id);

CREATE INDEX images_user_idx ON public.images USING btree (user_id);

CREATE INDEX mcp_activity_user_idx ON public.mcp_activity USING btree (user_id, created_at DESC);

CREATE INDEX mcp_approvals_user_idx ON public.mcp_approvals USING btree (user_id, status, created_at DESC);

CREATE INDEX mcp_codes_expiry_idx ON public.mcp_auth_codes USING btree (expires_at);

CREATE INDEX mcp_tokens_family_idx ON public.mcp_tokens USING btree (family_id);

CREATE INDEX mcp_tokens_user_idx ON public.mcp_tokens USING btree (user_id, created_at DESC);

CREATE INDEX mcp_undo_user_idx ON public.mcp_undo USING btree (user_id, expires_at);

CREATE INDEX notes_user_favorite_idx ON public.notes USING btree (user_id) WHERE favorite;

CREATE INDEX notes_user_kind_updated_at_idx ON public.notes USING btree (user_id, kind, updated_at DESC);

CREATE INDEX notes_user_updated_at_idx ON public.notes USING btree (user_id, updated_at DESC);

CREATE UNIQUE INDEX notes_vault_record_id_unique ON public.notes USING btree (vault_record_id) WHERE (vault_record_id IS NOT NULL);

CREATE INDEX report_stage_runs_job_created_idx ON public.report_stage_runs USING btree (job_id, created_at);

CREATE INDEX research_artifacts_job_stage_idx ON public.research_artifacts USING btree (job_id, stage);

CREATE INDEX research_documents_user_created_at_idx ON public.research_documents USING btree (user_id, created_at DESC);

CREATE INDEX specialized_templates_user_idx ON public.specialized_templates USING btree (user_id, updated_at DESC);

CREATE INDEX tasks_reminder_idx ON public.tasks USING btree (reminder_at) WHERE (reminder_at IS NOT NULL);

CREATE INDEX tasks_user_completed_at_idx ON public.tasks USING btree (user_id, completed_at) WHERE (completed_at IS NOT NULL);

CREATE INDEX tasks_user_due_date_idx ON public.tasks USING btree (user_id, due_date);

CREATE INDEX tasks_user_note_idx ON public.tasks USING btree (user_id, note_id);

CREATE INDEX tasks_user_reminder_idx ON public.tasks USING btree (user_id, reminder_at) WHERE (reminder_at IS NOT NULL);

CREATE INDEX user_memories_user_idx ON public.user_memories USING btree (user_id, updated_at DESC);

CREATE INDEX vault_records_user_type_updated_idx ON public.vault_records USING btree (user_id, record_type, updated_at DESC);

CREATE INDEX webauthn_challenges_active_idx ON public.webauthn_challenges USING btree (expires_at) WHERE (used_at IS NULL);

CREATE INDEX webauthn_credentials_user_active_idx ON public.webauthn_credentials USING btree (user_id, created_at DESC) WHERE (revoked_at IS NULL);

CREATE TRIGGER ai_providers_set_updated_at BEFORE UPDATE ON public.ai_providers FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

CREATE TRIGGER app_owner_set_updated_at BEFORE UPDATE ON public.app_owner FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

CREATE TRIGGER chat_sessions_set_updated_at BEFORE UPDATE ON public.chat_sessions FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

CREATE TRIGGER events_phone_delete AFTER DELETE ON public.events FOR EACH ROW WHEN ((old.reminder_at IS NOT NULL)) EXECUTE FUNCTION public.phone_reminder_changed();

CREATE TRIGGER events_phone_insert AFTER INSERT ON public.events FOR EACH ROW WHEN ((new.reminder_at IS NOT NULL)) EXECUTE FUNCTION public.phone_reminder_changed();

CREATE TRIGGER events_phone_update AFTER UPDATE ON public.events FOR EACH ROW WHEN ((((old.reminder_at IS NOT NULL) OR (new.reminder_at IS NOT NULL)) AND ((((((old.reminder_at IS DISTINCT FROM new.reminder_at) OR (old.reminder_ring IS DISTINCT FROM new.reminder_ring)) OR (old.start_time IS DISTINCT FROM new.start_time)) OR (old.title IS DISTINCT FROM new.title)) OR (old.repeat IS DISTINCT FROM new.repeat)) OR (old.snoozed_until IS DISTINCT FROM new.snoozed_until)))) EXECUTE FUNCTION public.phone_reminder_changed();

CREATE TRIGGER events_set_updated_at BEFORE UPDATE ON public.events FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

CREATE TRIGGER notes_set_updated_at BEFORE UPDATE ON public.notes FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

CREATE TRIGGER specialized_templates_set_updated_at BEFORE UPDATE ON public.specialized_templates FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

CREATE TRIGGER tasks_phone_delete AFTER DELETE ON public.tasks FOR EACH ROW WHEN ((old.reminder_at IS NOT NULL)) EXECUTE FUNCTION public.phone_reminder_changed();

CREATE TRIGGER tasks_phone_insert AFTER INSERT ON public.tasks FOR EACH ROW WHEN ((new.reminder_at IS NOT NULL)) EXECUTE FUNCTION public.phone_reminder_changed();

CREATE TRIGGER tasks_phone_update AFTER UPDATE ON public.tasks FOR EACH ROW WHEN ((((old.reminder_at IS NOT NULL) OR (new.reminder_at IS NOT NULL)) AND (((((((old.reminder_at IS DISTINCT FROM new.reminder_at) OR (old.reminder_ring IS DISTINCT FROM new.reminder_ring)) OR (old.completed IS DISTINCT FROM new.completed)) OR (old.text IS DISTINCT FROM new.text)) OR (old.repeat IS DISTINCT FROM new.repeat)) OR (old.snoozed_until IS DISTINCT FROM new.snoozed_until)) OR (old.due_date IS DISTINCT FROM new.due_date)))) EXECUTE FUNCTION public.phone_reminder_changed();

CREATE TRIGGER tasks_track_completion BEFORE INSERT OR UPDATE OF completed ON public.tasks FOR EACH ROW EXECUTE FUNCTION public.tasks_track_completion();

CREATE TRIGGER user_memories_set_updated_at BEFORE UPDATE ON public.user_memories FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

CREATE TRIGGER user_vaults_set_updated_at BEFORE UPDATE ON public.user_vaults FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

CREATE TRIGGER vault_records_set_updated_at BEFORE UPDATE ON public.vault_records FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

alter table public.ai_jobs
    ADD CONSTRAINT ai_jobs_note_id_fkey FOREIGN KEY (note_id) REFERENCES public.notes(id) ON DELETE CASCADE;

alter table public.chat_messages
    ADD CONSTRAINT chat_messages_session_id_fkey FOREIGN KEY (session_id) REFERENCES public.chat_sessions(id) ON DELETE CASCADE;

alter table public.events
    ADD CONSTRAINT events_note_id_fkey FOREIGN KEY (note_id) REFERENCES public.notes(id) ON DELETE SET NULL;

alter table public.images
    ADD CONSTRAINT images_note_id_fkey FOREIGN KEY (note_id) REFERENCES public.notes(id) ON DELETE SET NULL;

alter table public.note_tags
    ADD CONSTRAINT note_tags_note_id_fkey FOREIGN KEY (note_id) REFERENCES public.notes(id) ON DELETE CASCADE;

alter table public.note_tags
    ADD CONSTRAINT note_tags_tag_id_fkey FOREIGN KEY (tag_id) REFERENCES public.tags(id) ON DELETE CASCADE;

alter table public.report_metadata
    ADD CONSTRAINT report_metadata_job_id_fkey FOREIGN KEY (job_id) REFERENCES public.ai_jobs(id) ON DELETE CASCADE;

alter table public.report_metadata
    ADD CONSTRAINT report_metadata_note_id_fkey FOREIGN KEY (note_id) REFERENCES public.notes(id) ON DELETE CASCADE;

alter table public.report_stage_runs
    ADD CONSTRAINT report_stage_runs_job_id_fkey FOREIGN KEY (job_id) REFERENCES public.ai_jobs(id) ON DELETE CASCADE;

alter table public.research_artifacts
    ADD CONSTRAINT research_artifacts_job_id_fkey FOREIGN KEY (job_id) REFERENCES public.ai_jobs(id) ON DELETE CASCADE;

alter table public.tasks
    ADD CONSTRAINT tasks_note_id_fkey FOREIGN KEY (note_id) REFERENCES public.notes(id) ON DELETE CASCADE;

alter table public.user_memories
    ADD CONSTRAINT user_memories_source_session_id_fkey FOREIGN KEY (source_session_id) REFERENCES public.chat_sessions(id) ON DELETE SET NULL;

-- Provider keys, encrypted by the server with DATA_ENCRYPTION_KEY.
alter table public.ai_providers add column api_key text;

-- One embedding per note and embedding model, for search by meaning.
create table public.note_vectors (
    note_id uuid not null references public.notes(id) on delete cascade,
    model text not null,
    user_id uuid not null,
    vector real[] not null,
    primary key (note_id, model)
);
create index note_vectors_user_idx on public.note_vectors (user_id, model);
