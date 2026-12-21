-- Dashboard schema. events = append-only mirror of $CLOZ_HOME/events.jsonl; workers/tasks = state derived from it by ingest.py.
create table if not exists ingest_state (src text primary key, byte_offset bigint not null default 0);
create table if not exists events (
  id bigserial primary key, ts timestamptz not null, type text not null, project text not null,
  worker_id text, task_id text, data jsonb not null);
create index if not exists events_ts on events (ts desc);
create index if not exists events_worker on events (project, worker_id);
create table if not exists workers (
  project text not null, id text not null, run int not null, task_id text not null,
  agent text, profile text, skill text, model text, kind text, feature text, ticket text, branch text, worktree text,
  status text not null, started_at timestamptz, ended_at timestamptz,
  last_event text, last_event_at timestamptz, last_line text, reason text, report text,
  primary key (project, id, run));
create table if not exists tasks (
  project text not null, id text not null, feature text, status text not null, title text,
  created_at timestamptz not null, updated_at timestamptz not null, primary key (project, id));
create table if not exists decisions (
  project text not null, id text not null, worker_id text, title text, urgency text, kind text,
  opened_at timestamptz not null, primary key (project, id));
