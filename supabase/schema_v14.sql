-- SBD hardening ধাপ ২ (2026-12-22): ব্লক/রিপোর্ট।
-- blocks: কে কাকে ব্লক করেছে (শুধু নিজের সারি দেখা/বদলানো যায়)।
-- reports: রিপোর্ট (নিজে বসানো ও নিজেরগুলো দেখা যায়)।
-- কার্যকর করা: ১:১ মেসেজ, কল ও নতুন ১:১ কথোপকথন — যেকোনো দিক থেকে
-- ব্লক থাকলেই বন্ধ। গ্রুপ মেসেজে ব্লক কাজ করে না: একই গ্রুপে থাকলে
-- ব্লক-করা জনের গ্রুপ মেসেজ দেখা যাবে (docs-এ লেখা আছে)।

create table if not exists public.blocks (
  blocker_id uuid not null references public.profiles (id) on delete cascade,
  blocked_id uuid not null references public.profiles (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (blocker_id, blocked_id),
  check (blocker_id <> blocked_id)
);
alter table public.blocks enable row level security;
drop policy if exists "users manage own blocks" on public.blocks;
create policy "users manage own blocks" on public.blocks
  for all to authenticated
  using (blocker_id = auth.uid())
  with check (blocker_id = auth.uid() and blocked_id <> auth.uid());

create table if not exists public.reports (
  id uuid primary key default gen_random_uuid(),
  reporter_id uuid not null references public.profiles (id) on delete cascade,
  reported_id uuid not null references public.profiles (id) on delete cascade,
  reason text not null check (char_length(reason) between 1 and 100),
  details text check (details is null or char_length(details) <= 1000),
  created_at timestamptz not null default now(),
  check (reporter_id <> reported_id)
);
alter table public.reports enable row level security;
drop policy if exists "users can report others" on public.reports;
create policy "users can report others" on public.reports
  for insert to authenticated
  with check (reporter_id = auth.uid() and reported_id <> auth.uid());
drop policy if exists "users can view own reports" on public.reports;
create policy "users can view own reports" on public.reports
  for select to authenticated
  using (reporter_id = auth.uid());

-- দুজনের মধ্যে যেকোনো দিক থেকে ব্লক আছে কিনা।
-- security definer: অন্যের ব্লক সারি সরাসরি দেখা যায় না, তাই policy-র
-- ভেতর থেকে এই ফাংশন দিয়েই যাচাই হয়। অ্যাপ সরাসরি ডাকতে পারে না,
-- যাতে কেউ বুঝতে না পারে তাকে ব্লক করা হয়েছে কিনা।
create or replace function public.is_blocked(a uuid, b uuid)
returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.blocks
    where (blocker_id = a and blocked_id = b)
       or (blocker_id = b and blocked_id = a)
  );
$$;
revoke all on function public.is_blocked(uuid, uuid)
  from public, anon, authenticated;

-- ১:১ মেসেজ: ব্লক থাকলে পাঠানো যাবে না (গ্রুপে প্রযোজ্য নয়)।
drop policy if exists "participants can send messages" on public.messages;
create policy "participants can send messages" on public.messages
  for insert to authenticated
  with check (
    sender_id = auth.uid()
    and (is_participant(conversation_id)
         or exists (
           select 1 from public.conversations c
           where c.id = messages.conversation_id
             and (auth.uid() = c.user_one or auth.uid() = c.user_two)
         ))
    and not exists (
      select 1 from public.conversations c
      where c.id = messages.conversation_id
        and not c.is_group
        and c.user_one is not null and c.user_two is not null
        and public.is_blocked(c.user_one, c.user_two)
    )
  );

-- কল: ব্লক থাকলে নতুন কল শুরু করা যাবে না (দুই দিকেই)।
drop policy if exists "caller can start calls" on public.calls;
create policy "caller can start calls" on public.calls
  for insert to authenticated
  with check (
    caller_id = auth.uid()
    and not public.is_blocked(caller_id, callee_id)
  );

-- নতুন ১:১ কথোপকথন: ব্লক থাকলে বানানো যাবে না।
-- (গ্রুপ বানানো আগের মতোই; সদস্য যোগ করা creator-এর হাতে।)
drop policy if exists "users can start conversations" on public.conversations;
create policy "users can start conversations" on public.conversations
  for insert to authenticated
  with check (
    (auth.uid() = created_by
     or auth.uid() = user_one or auth.uid() = user_two)
    and (is_group
         or user_one is null or user_two is null
         or not public.is_blocked(user_one, user_two))
  );
