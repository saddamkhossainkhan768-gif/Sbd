-- SBD schema v17 (2026-12-23): মোবাইল নাম্বার দিয়ে কন্টাক্ট খোঁজা।
-- find_user_by_phone(phone) RPC: হুবহু নাম্বার মিললেই পাবলিক প্রোফাইল
-- (id, display_name, username, avatar_url) ফেরত দেয়; নাম্বার কখনোই
-- ফেরত যায় না। ছবির গোপনীয়তা get_profiles()-এর নিয়মেই মানা হয়।
-- যেকোনো দিক থেকে ব্লক থাকলে খালি ফলাফল (ব্লক হয়েছে কিনা জানা যায় না)।
-- শুধু লগইন-করা ব্যবহারকারী ডাকতে পারে; নাম্বার normalize করা হয়
-- (+880/+966/স্থানীয় আকার সবই চলে)।

create or replace function public.find_user_by_phone(p_phone text)
returns table (id uuid, display_name text, username text, avatar_url text)
language sql stable security definer set search_path = public as $$
  select p.id, p.display_name, p.username,
    case
      when p.id = auth.uid() then p.avatar_url
      when p.privacy_photo = 'everyone' then p.avatar_url
      when p.privacy_photo = 'contacts' and exists (
        select 1 from public.conversations c
        where (c.user_one = p.id and c.user_two = auth.uid())
           or (c.user_two = p.id and c.user_one = auth.uid())
           or (c.is_group
               and exists (select 1 from public.conversation_participants a
                           where a.conversation_id = c.id and a.user_id = p.id)
               and exists (select 1 from public.conversation_participants b
                           where b.conversation_id = c.id and b.user_id = auth.uid()))
      ) then p.avatar_url
      else null
    end
  from public.user_phones ph
  join public.profiles p on p.id = ph.user_id
  where ph.phone is not null
    and ph.phone = public.normalize_phone(p_phone)
    and auth.uid() is not null
    and not public.is_blocked(auth.uid(), p.id);
$$;
revoke all on function public.find_user_by_phone(text) from public, anon;
grant execute on function public.find_user_by_phone(text) to authenticated;

-- ---------- সংরক্ষিত কন্টাক্ট (অ্যাপের ভিতরে) ----------
create table if not exists public.contacts (
  owner_id uuid not null references public.profiles (id) on delete cascade,
  contact_id uuid not null references public.profiles (id) on delete cascade,
  nickname text check (nickname is null or char_length(trim(nickname)) between 1 and 60),
  created_at timestamptz not null default now(),
  primary key (owner_id, contact_id),
  check (owner_id <> contact_id)
);
alter table public.contacts enable row level security;
drop policy if exists "users manage own contacts" on public.contacts;
create policy "users manage own contacts" on public.contacts
  for all to authenticated
  using (owner_id = auth.uid())
  with check (owner_id = auth.uid() and contact_id <> auth.uid());
