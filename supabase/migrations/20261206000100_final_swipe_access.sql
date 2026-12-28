-- Pair identity survives session replacement. No client-controlled unlock writes.
create table public.final_swipe_rounds (
 id uuid primary key,
 session_id uuid references public.couple_sessions(id) on delete set null,
 original_session_id uuid not null,
 pair_key text not null,
 member_ids uuid[] not null check(cardinality(member_ids)=2),
 state jsonb not null,
 access_source text not null check(access_source in ('premium','rewarded')),
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now()
);
create unique index final_swipe_active_session_idx on public.final_swipe_rounds(session_id) where state->>'status'='voting';
create index final_swipe_resume_idx on public.final_swipe_rounds using gin(member_ids);
create table public.final_swipe_rewards (
 id uuid primary key default gen_random_uuid(),
 pair_key text not null,
 user_id uuid not null references public.profiles(id) on delete cascade,
 session_id uuid not null,
 week_start date not null,
 expires_at timestamptz not null,
 verified_at timestamptz,
 consumed_round_id uuid unique references public.final_swipe_rounds(id),
 provider_event_id text unique,
 created_at timestamptz not null default now()
);
create index final_swipe_reward_quota_idx on public.final_swipe_rewards(pair_key,week_start) where verified_at is not null;
alter table public.final_swipe_rounds enable row level security;
alter table public.final_swipe_rewards enable row level security;
revoke all on public.final_swipe_rounds, public.final_swipe_rewards from public, anon, authenticated;
