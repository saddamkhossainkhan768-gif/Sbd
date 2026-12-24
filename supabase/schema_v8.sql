-- SBD ধাপ ঙ: ১:১ ভয়েস কল (WebRTC)
-- calls টেবিলে কলের অবস্থা, call_signals টেবিলে offer/answer/ICE
-- আদান-প্রদান (Realtime দিয়ে)। নতুন কল বসলে pg_net trigger
-- send-call-push Edge Function ডেকে প্রাপকের ফোনে FCM পাঠায়।

create table if not exists public.calls (
  id uuid primary key default gen_random_uuid(),
  caller_id uuid not null references public.profiles (id) on delete cascade,
  callee_id uuid not null references public.profiles (id) on delete cascade,
  conversation_id uuid references public.conversations (id) on delete set null,
  status text not null default 'ringing'
    check (status in ('ringing', 'accepted', 'rejected', 'ended', 'missed')),
  created_at timestamptz not null default now(),
  ended_at timestamptz,
  check (caller_id <> callee_id)
);
create index if not exists calls_callee_created
  on public.calls (callee_id, created_at desc);
create index if not exists calls_caller_created
  on public.calls (caller_id, created_at desc);

create table if not exists public.call_signals (
  id uuid primary key default gen_random_uuid(),
  call_id uuid not null references public.calls (id) on delete cascade,
  from_user uuid not null references public.profiles (id) on delete cascade,
  type text not null check (type in ('offer', 'answer', 'ice')),
  payload jsonb not null,
  created_at timestamptz not null default now()
);
create index if not exists call_signals_call_created
  on public.call_signals (call_id, created_at);

-- RLS recursion এড়াতে security definer helper:
-- ব্যবহারকারী ওই কলের caller বা callee কিনা।
create or replace function public.is_call_party(call uuid)
returns boolean
language sql stable security definer set search_path = public
as $$
  select exists (
    select 1 from public.calls
    where id = call and auth.uid() in (caller_id, callee_id)
  );
$$;

alter table public.calls enable row level security;
alter table public.call_signals enable row level security;

-- calls RLS: শুধু caller/callee দেখতে পারবে; কল শুরু করতে পারবে
-- শুধু caller নিজে; অবস্থা বদলাতে পারবে দুজনের যেকোনো একজন।
drop policy if exists "call parties can view calls" on public.calls;
create policy "call parties can view calls"
  on public.calls for select to authenticated
  using (auth.uid() in (caller_id, callee_id));
drop policy if exists "caller can start calls" on public.calls;
create policy "caller can start calls"
  on public.calls for insert to authenticated
  with check (caller_id = auth.uid());
drop policy if exists "call parties can update calls" on public.calls;
create policy "call parties can update calls"
  on public.calls for update to authenticated
  using (auth.uid() in (caller_id, callee_id))
  with check (auth.uid() in (caller_id, callee_id));

-- call_signals RLS: শুধু কলের দুই পক্ষ পড়তে পারবে,
-- পাঠাতে পারবে শুধু নিজের নামে।
drop policy if exists "call parties can view signals" on public.call_signals;
create policy "call parties can view signals"
  on public.call_signals for select to authenticated
  using (public.is_call_party(call_id));
drop policy if exists "call parties can send signals" on public.call_signals;
create policy "call parties can send signals"
  on public.call_signals for insert to authenticated
  with check (from_user = auth.uid() and public.is_call_party(call_id));

-- Realtime: কল ও সিগন্যাল সঙ্গে সঙ্গে পাওয়া যাবে।
do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public'
      and tablename = 'calls'
  ) then
    alter publication supabase_realtime add table public.calls;
  end if;
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public'
      and tablename = 'call_signals'
  ) then
    alter publication supabase_realtime add table public.call_signals;
  end if;
end $$;

-- নতুন কল এলে প্রাপকের ফোনে FCM পাঠানোর জন্য Edge Function ডাকা হয়।
create extension if not exists pg_net with schema extensions;
create or replace function public.notify_send_call_push() returns trigger
language plpgsql security definer set search_path = public, extensions as $$
begin
  perform net.http_post(
    url := 'https://boqtdvxjuxpwyrdajvvo.supabase.co/functions/v1/send-call-push',
    headers := jsonb_build_object('Content-Type', 'application/json'),
    body := jsonb_build_object('type', 'INSERT', 'table', 'calls', 'record', to_jsonb(new))
  );
  return new;
end $$;
drop trigger if exists calls_send_call_push on public.calls;
create trigger calls_send_call_push after insert on public.calls
for each row execute function public.notify_send_call_push();
