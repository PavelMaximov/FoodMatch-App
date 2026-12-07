-- Server-managed final choice; client roles never read private partner votes.
create table public.pair_decisions (
  session_id uuid primary key references public.couple_sessions(id) on delete cascade,
  state jsonb not null,
  updated_at timestamptz not null default now()
);
alter table public.pair_decisions enable row level security;
revoke all on public.pair_decisions from public, anon, authenticated;
