-- SBD v1.17.0: লগইন সতর্কবার্তা।
-- user_settings.login_alerts (ডিফল্ট চালু): নতুন ডিভাইসে লগইন হলে
-- ইমেইলে সতর্কবার্তা। login_alerts সারি Edge Function service role
-- দিয়ে লেখে; ব্যবহারকারী শুধু নিজের সারি পড়তে পারে।
alter table public.user_settings
  add column if not exists login_alerts boolean not null default true;

create table if not exists public.login_alerts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  device_key text not null,
  device_name text,
  platform text,
  email text,
  status text not null default 'queued'
    check (status in ('queued','sent','failed','skipped')),
  error text,
  created_at timestamptz not null default now(),
  sent_at timestamptz
);
alter table public.login_alerts enable row level security;
drop policy if exists "own login alerts" on public.login_alerts;
create policy "own login alerts" on public.login_alerts
  for select to authenticated using (user_id = auth.uid());
create index if not exists login_alerts_user_created_idx
  on public.login_alerts (user_id, created_at desc);
