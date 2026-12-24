-- SBD v1.16.0 নিরাপত্তা: প্রাইভেট avatars, ফাইলের সীমা,
-- অনলাইন/শেষ দেখা গোপনীয়তা, ডিভাইস তালিকা, call_signals পরিষ্কার।

-- ---------- ১) বাকেট: avatars private + আকার/ধরনের সীমা ----------
update storage.buckets set
  public = false,
  file_size_limit = 2097152, -- 2 MB
  allowed_mime_types = array['image/jpeg', 'image/png', 'image/webp']
where id = 'avatars';

update storage.buckets set
  file_size_limit = 10485760, -- 10 MB
  allowed_mime_types = array['image/jpeg', 'image/png', 'image/webp', 'image/gif']
where id = 'chat-images';

update storage.buckets set
  file_size_limit = 10485760, -- 10 MB
  allowed_mime_types = array['audio/mp4', 'audio/x-m4a', 'audio/m4a',
                             'audio/aac', 'audio/mpeg', 'audio/ogg']
where id = 'voice-messages';

-- দুজন ব্যবহারকারীর মধ্যে কথোপকথন (১:১ বা একই গ্রুপ) আছে কিনা।
create or replace function public.is_contact(a uuid, b uuid)
returns boolean language sql stable security definer
set search_path = public as $$
  select exists (
    select 1 from public.conversations c
    where (c.user_one = a and c.user_two = b)
       or (c.user_two = a and c.user_one = b)
       or (c.is_group
           and exists (select 1 from public.conversation_participants x
                       where x.conversation_id = c.id and x.user_id = a)
           and exists (select 1 from public.conversation_participants y
                       where y.conversation_id = c.id and y.user_id = b))
  );
$$;
revoke all on function public.is_contact(uuid, uuid) from public, anon;
grant execute on function public.is_contact(uuid, uuid) to authenticated;

-- ছবি দেখার অনুমতি privacy_photo মেনে (নিজের ছবি সবসময়)।
create or replace function public.can_view_avatar(owner uuid)
returns boolean language sql stable security definer
set search_path = public as $$
  select owner = auth.uid() or exists (
    select 1 from public.profiles p where p.id = owner and (
      p.privacy_photo = 'everyone'
      or (p.privacy_photo = 'contacts'
          and public.is_contact(owner, auth.uid()))
    )
  );
$$;
revoke all on function public.can_view_avatar(uuid) from public, anon;
grant execute on function public.can_view_avatar(uuid) to authenticated;

drop policy if exists "avatar images are publicly readable" on storage.objects;
drop policy if exists "avatars readable per privacy" on storage.objects;
create policy "avatars readable per privacy" on storage.objects
  for select to authenticated
  using (
    bucket_id = 'avatars'
    and public.can_view_avatar(((storage.foldername(name))[1])::uuid)
  );

-- পুরোনো avatar_url (public URL) -> শুধু পথ সংরক্ষণ।
update public.profiles
set avatar_url = regexp_replace(
      split_part(avatar_url, '/storage/v1/object/public/avatars/', 2),
      '\?.*$', '')
where avatar_url like '%/storage/v1/object/public/avatars/%';

-- ---------- ২) অনলাইন / শেষ দেখা ----------
alter table public.profiles
  add column if not exists last_seen_at timestamptz,
  add column if not exists privacy_presence text not null default 'everyone'
    check (privacy_presence in ('everyone', 'contacts', 'nobody'));

-- get_profiles: avatar পথ + গোপনীয়তা মেনে last_seen_at।
drop function if exists public.get_profiles(uuid[]);
create function public.get_profiles(ids uuid[])
returns table (id uuid, display_name text, username text,
               avatar_url text, last_seen_at timestamptz)
language sql stable security definer set search_path = public as $$
  select p.id, p.display_name, p.username,
    case
      when p.id = auth.uid() then p.avatar_url
      when p.privacy_photo = 'everyone' then p.avatar_url
      when p.privacy_photo = 'contacts'
           and public.is_contact(p.id, auth.uid()) then p.avatar_url
      else null
    end,
    case
      when p.id = auth.uid() then p.last_seen_at
      when p.privacy_presence = 'everyone' then p.last_seen_at
      when p.privacy_presence = 'contacts'
           and public.is_contact(p.id, auth.uid()) then p.last_seen_at
      else null
    end
  from public.profiles p
  where p.id = any(ids);
$$;
revoke all on function public.get_profiles(uuid[]) from public, anon;
grant execute on function public.get_profiles(uuid[]) to authenticated;

-- find_user_by_phone: একই নিয়মে last_seen_at যোগ।
drop function if exists public.find_user_by_phone(text);
create function public.find_user_by_phone(p_phone text)
returns table (id uuid, display_name text, username text,
               avatar_url text, last_seen_at timestamptz)
language sql stable security definer set search_path = public as $$
  select p.id, p.display_name, p.username,
    case
      when p.id = auth.uid() then p.avatar_url
      when p.privacy_photo = 'everyone' then p.avatar_url
      when p.privacy_photo = 'contacts'
           and public.is_contact(p.id, auth.uid()) then p.avatar_url
      else null
    end,
    case
      when p.id = auth.uid() then p.last_seen_at
      when p.privacy_presence = 'everyone' then p.last_seen_at
      when p.privacy_presence = 'contacts'
           and public.is_contact(p.id, auth.uid()) then p.last_seen_at
      else null
    end
  from public.profiles p
  join public.user_phones ph on ph.user_id = p.id
  where ph.phone is not null
    and ph.phone = public.normalize_phone(p_phone)
    and auth.uid() is not null
    and not public.is_blocked(auth.uid(), p.id);
$$;
revoke all on function public.find_user_by_phone(text) from public, anon;
grant execute on function public.find_user_by_phone(text) to authenticated;

-- ---------- ৩) ডিভাইস তালিকা ----------
create table if not exists public.user_devices (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  device_key text not null,
  device_name text,
  platform text,
  created_at timestamptz not null default now(),
  last_active_at timestamptz not null default now(),
  unique (user_id, device_key)
);
alter table public.user_devices enable row level security;
drop policy if exists "own devices" on public.user_devices;
create policy "own devices" on public.user_devices
  for all to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid());

-- ---------- ৪) পুরোনো call_signals পরিষ্কার (এখন + প্রতিদিন) ----------
delete from public.call_signals where created_at < now() - interval '7 days';
select cron.unschedule(jobid) from cron.job
  where jobname = 'sbd-cleanup-call-signals';
select cron.schedule(
  'sbd-cleanup-call-signals', '17 3 * * *',
  $$delete from public.call_signals
    where created_at < now() - interval '7 days'$$);
