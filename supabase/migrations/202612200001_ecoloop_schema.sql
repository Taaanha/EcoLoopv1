-- Supabase/PostgreSQL schema. Private rows are owner-only; community views expose totals only.
create extension if not exists pgcrypto;

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create table if not exists public.waste_records (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  category text not null check (category in ('Organic','Recyclable','Non-recyclable')),
  weight_kg numeric(10,2) not null check (weight_kg > 0),
  description text not null default '',
  image_path text,
  co2e_avoided_kg numeric(10,2) not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create table if not exists public.food_rescue_records (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  weight_kg numeric(10,2) not null check (weight_kg > 0),
  description text not null default '',
  co2e_avoided_kg numeric(10,2) not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create table if not exists public.impact_metrics (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  metric_month date not null,
  diverted_kg numeric(12,2) not null default 0,
  rescued_kg numeric(12,2) not null default 0,
  estimated_co2e_kg numeric(12,2) not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(user_id, metric_month)
);
create index if not exists waste_records_user_created_idx on public.waste_records(user_id, created_at desc);
create index if not exists rescue_records_user_created_idx on public.food_rescue_records(user_id, created_at desc);
create index if not exists impact_metrics_month_idx on public.impact_metrics(metric_month desc);

alter table public.profiles enable row level security;
alter table public.waste_records enable row level security;
alter table public.food_rescue_records enable row level security;
alter table public.impact_metrics enable row level security;
create policy "profiles select own" on public.profiles for select using (auth.uid() = id);
create policy "profiles insert own" on public.profiles for insert with check (auth.uid() = id);
create policy "profiles update own" on public.profiles for update using (auth.uid() = id) with check (auth.uid() = id);
create policy "waste own rows" on public.waste_records for all using (auth.uid() = user_id) with check (auth.uid() = user_id);
create policy "rescue own rows" on public.food_rescue_records for all using (auth.uid() = user_id) with check (auth.uid() = user_id);
create policy "impact own rows" on public.impact_metrics for all using (auth.uid() = user_id) with check (auth.uid() = user_id);

-- This view has no user identifiers or descriptions, only month-level community totals.
create or replace view public.community_monthly_aggregates with (security_invoker = false) as
select date_trunc('month', created_at)::date as month,
       round(sum(weight_kg), 2) as diverted_kg,
       round(sum(co2e_avoided_kg), 2) as estimated_co2e_kg,
       count(*) as contributions
from public.waste_records group by 1;
grant select on public.community_monthly_aggregates to anon, authenticated;
