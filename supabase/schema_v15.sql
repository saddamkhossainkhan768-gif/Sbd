-- SBD hardening ধাপ ২-এর বাকি অংশ (2026-12-22):
-- ক) ব্লক কার্যকর করা policy থেকে trigger-এ সরানো (is_blocked() সরাসরি
--    ডাকার অনুমতি দিলে কে কাকে ব্লক করেছে জানা যেত)।
-- খ) গোপনীয়তা: ফোন নাম্বার গোপন টেবিলে, ছবি কে দেখবে তার সেটিং।
-- গ) স্প্যাম সীমা: মেসেজ/কল/গ্রুপ বানানোর হার সীমিত।

-- ---------- ক) ব্লক trigger ----------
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
  );

drop policy if exists "caller can start calls" on public.calls;
create policy "caller can start calls" on public.calls
  for insert to authenticated
  with check (caller_id = auth.uid());

drop policy if exists "users can start conversations" on public.conversations;
create policy "users can start conversations" on public.conversations
  for insert to authenticated
  with check (auth.uid() = created_by
              or auth.uid() = user_one or auth.uid() = user_two);

create or replace function public.guard_blocked_message() returns trigger
language plpgsql security definer set search_path = public as $$
declare c record;
begin
  select is_group, user_one, user_two into c
  from public.conversations where id = new.conversation_id;
  if found and not c.is_group and c.user_one is not null
     and c.user_two is not null
     and public.is_blocked(c.user_one, c.user_two) then
    raise exception 'blocked' using errcode = 'P0001';
  end if;
  return new;
end $$;
drop trigger if exists messages_guard_blocked on public.messages;
create trigger messages_guard_blocked before insert on public.messages
  for each row execute function public.guard_blocked_message();

create or replace function public.guard_blocked_call() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if public.is_blocked(new.caller_id, new.callee_id) then
    raise exception 'blocked' using errcode = 'P0001';
  end if;
  return new;
end $$;
drop trigger if exists calls_guard_blocked on public.calls;
create trigger calls_guard_blocked before insert on public.calls
  for each row execute function public.guard_blocked_call();

create or replace function public.guard_blocked_conversation() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if not new.is_group and new.user_one is not null and new.user_two is not null
     and public.is_blocked(new.user_one, new.user_two) then
    raise exception 'blocked' using errcode = 'P0001';
  end if;
  return new;
end $$;
drop trigger if exists conversations_guard_blocked on public.conversations;
create trigger conversations_guard_blocked before insert on public.conversations
  for each row execute function public.guard_blocked_conversation();

-- ---------- খ) গোপনীয়তা ----------
-- ফোন নাম্বার গোপন টেবিলে (user_tokens-এর মতোই, শুধু নিজের সারি)।
create table if not exists public.user_phones (
  user_id uuid primary key references public.profiles (id) on delete cascade,
  phone text unique,
  updated_at timestamptz not null default now()
);
alter table public.user_phones enable row level security;
drop policy if exists "users manage own phone" on public.user_phones;
create policy "users manage own phone" on public.user_phones
  for all to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid());

insert into public.user_phones (user_id, phone)
select id, phone from public.profiles where phone is not null
on conflict (user_id) do update set phone = excluded.phone;

-- নাম্বার দিয়ে লগইন এখন গোপন টেবিল থেকে।
create or replace function public.resolve_login_email(identifier text)
returns text
language sql stable security definer set search_path = public, auth
as $$
  select u.email
  from public.profiles p
  join auth.users u on u.id = p.id
  left join public.user_phones ph on ph.user_id = p.id
  where lower(p.username) = lower(trim(identifier))
     or (ph.phone is not null and ph.phone = public.normalize_phone(identifier))
  limit 1;
$$;
revoke all on function public.resolve_login_email(text) from public;
grant execute on function public.resolve_login_email(text)
  to anon, authenticated;

alter table public.profiles drop column if exists phone;

-- ছবি কে দেখতে পারবে: everyone / contacts / nobody।
-- contacts = যাদের সঙ্গে কথোপকথন (১:১ বা গ্রুপ) আছে।
alter table public.profiles
  add column if not exists privacy_photo text not null default 'everyone'
  check (privacy_photo in ('everyone', 'contacts', 'nobody'));

-- avatar_url সরাসরি পড়া বন্ধ; get_profiles() RPC গোপনীয়তা মেনে দেয়।
revoke select (avatar_url) on public.profiles from anon, authenticated;

create or replace function public.get_profiles(ids uuid[])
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
  from public.profiles p
  where p.id = any(ids);
$$;
revoke all on function public.get_profiles(uuid[]) from public, anon;
grant execute on function public.get_profiles(uuid[]) to authenticated;

-- ---------- গ) স্প্যাম সীমা ----------
-- মেসেজ: একজন ব্যবহারকারী মিনিটে সর্বোচ্চ ৩০টি।
create or replace function public.guard_message_rate() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if (select count(*) from public.messages
      where sender_id = new.sender_id
        and created_at > now() - interval '1 minute') >= 30 then
    raise exception 'rate_limit_messages' using errcode = 'P0001';
  end if;
  return new;
end $$;
drop trigger if exists messages_guard_rate on public.messages;
create trigger messages_guard_rate before insert on public.messages
  for each row execute function public.guard_message_rate();

-- কল: একই জনকে ঘণ্টায় সর্বোচ্চ ১০টি কল।
create or replace function public.guard_call_rate() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if (select count(*) from public.calls
      where caller_id = new.caller_id and callee_id = new.callee_id
        and created_at > now() - interval '1 hour') >= 10 then
    raise exception 'rate_limit_calls' using errcode = 'P0001';
  end if;
  return new;
end $$;
drop trigger if exists calls_guard_rate on public.calls;
create trigger calls_guard_rate before insert on public.calls
  for each row execute function public.guard_call_rate();

-- গ্রুপ: দিনে সর্বোচ্চ ১০টি নতুন গ্রুপ।
create or replace function public.guard_group_rate() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.is_group and new.created_by is not null
     and (select count(*) from public.conversations
          where is_group and created_by = new.created_by
            and created_at > now() - interval '1 day') >= 10 then
    raise exception 'rate_limit_groups' using errcode = 'P0001';
  end if;
  return new;
end $$;
drop trigger if exists conversations_guard_rate on public.conversations;
create trigger conversations_guard_rate before insert on public.conversations
  for each row execute function public.guard_group_rate();
