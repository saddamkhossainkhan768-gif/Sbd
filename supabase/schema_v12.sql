-- SBD নিরাপত্তা ঠিক (2026-12-22 পুরো চেকের ১-৫ নম্বর):
-- ১) পুশ ফাংশনে গোপন চাবি (trigger header-এ পাঠায়),
-- ২) নিজে নিজে গ্রুপে ঢোকা বন্ধ, ৩) ছবি/ভয়েস শুধু অংশগ্রহণকারী,
-- ৪) FCM টোকেন আলাদা গোপন টেবিলে, ৫) update-এ কলাম বদল আটকানো।
-- গোপন চাবির মান এই ফাইলে নেই; app_secrets টেবিলে আলাদাভাবে বসানো হয়।

-- ---------- ৪) FCM টোকেনের গোপন টেবিল ----------
create table if not exists public.user_tokens (
  user_id uuid primary key references public.profiles (id) on delete cascade,
  fcm_token text,
  updated_at timestamptz not null default now()
);
alter table public.user_tokens enable row level security;
drop policy if exists "users manage own token" on public.user_tokens;
create policy "users manage own token" on public.user_tokens
  for all to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid());
-- পুরোনো টোকেন সরিয়ে আনা (profiles.fcm_token পরে ফেলে দেওয়া হবে)।
insert into public.user_tokens (user_id, fcm_token)
select id, fcm_token from public.profiles where fcm_token is not null
on conflict (user_id) do update set fcm_token = excluded.fcm_token;

-- ---------- ১) ওয়েবহুক গোপন চাবি ----------
create table if not exists public.app_secrets (
  name text primary key,
  value text not null
);
alter table public.app_secrets enable row level security;
revoke all on public.app_secrets from anon, authenticated;

create or replace function public.webhook_secret() returns text
language sql stable security definer set search_path = public as $$
  select value from public.app_secrets where name = 'webhook_secret';
$$;
revoke all on function public.webhook_secret() from public, anon, authenticated;

create or replace function public.notify_send_push() returns trigger
language plpgsql security definer set search_path = public, extensions as $$
begin
  perform net.http_post(
    url := 'https://boqtdvxjuxpwyrdajvvo.supabase.co/functions/v1/send-push',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'x-sbd-webhook-secret', coalesce(public.webhook_secret(), '')),
    body := jsonb_build_object('type','INSERT','table','messages','record', to_jsonb(new))
  );
  return new;
end $$;

create or replace function public.notify_send_call_push() returns trigger
language plpgsql security definer set search_path = public, extensions as $$
begin
  perform net.http_post(
    url := 'https://boqtdvxjuxpwyrdajvvo.supabase.co/functions/v1/send-call-push',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'x-sbd-webhook-secret', coalesce(public.webhook_secret(), '')),
    body := jsonb_build_object('type', 'INSERT', 'table', 'calls', 'record', to_jsonb(new))
  );
  return new;
end $$;

-- ---------- ২) নিজে নিজে কথোপকথনে যোগ বন্ধ ----------
-- শুধু গ্রুপের তৈরি-করনেওয়ালা সদস্য যোগ করতে পারবে।
-- ১:১-এর অংশগ্রহণকারী trigger (security definer) দিয়ে যোগ হয়।
drop policy if exists "creator can add members" on public.conversation_participants;
create policy "creator can add members" on public.conversation_participants
  for insert to authenticated
  with check (exists (
    select 1 from public.conversations c
    where c.id = conversation_participants.conversation_id
      and c.created_by = auth.uid()
  ));

-- ---------- ৩) ছবি/ভয়েস শুধু অংশগ্রহণকারী পড়তে পারবে ----------
create or replace function public.can_read_media(object_name text, is_audio boolean)
returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1
    from public.messages m
    join public.conversations c on c.id = m.conversation_id
    where (case when is_audio then m.audio_path else m.image_path end) = object_name
      and (
        m.sender_id = auth.uid()
        or auth.uid() in (c.user_one, c.user_two)
        or exists (
          select 1 from public.conversation_participants p
          where p.conversation_id = m.conversation_id and p.user_id = auth.uid()
        )
      )
  );
$$;

drop policy if exists "signed-in users can read chat images" on storage.objects;
create policy "participants can read chat images" on storage.objects
  for select to authenticated
  using (bucket_id = 'chat-images'
    and ((storage.foldername(name))[1] = (auth.uid())::text
         or public.can_read_media(name, false)));

drop policy if exists "signed-in users can read voice messages" on storage.objects;
create policy "participants can read voice messages" on storage.objects
  for select to authenticated
  using (bucket_id = 'voice-messages'
    and ((storage.foldername(name))[1] = (auth.uid())::text
         or public.can_read_media(name, true)));

-- ---------- ৫) update-এ কলাম বদল আটকানো ----------
-- auth.uid() null হলে (service role / সার্ভার) ছাড়; অ্যাপ থেকে শুধু
-- নির্দিষ্ট কলামই বদলানো যাবে।
create or replace function public.guard_message_update() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then return new; end if;
  if new.id <> old.id or new.conversation_id <> old.conversation_id
     or new.sender_id <> old.sender_id or new.body is distinct from old.body
     or new.created_at <> old.created_at
     or new.image_path is distinct from old.image_path
     or new.audio_path is distinct from old.audio_path
     or new.audio_duration_ms is distinct from old.audio_duration_ms then
    raise exception 'message content cannot be changed';
  end if;
  if new.read_at is null then
    raise exception 'read_at cannot be cleared';
  end if;
  return new;
end $$;
drop trigger if exists messages_guard_update on public.messages;
create trigger messages_guard_update before update on public.messages
  for each row execute function public.guard_message_update();

create or replace function public.guard_conversation_update() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then return new; end if;
  if new.id <> old.id or new.created_at <> old.created_at
     or new.is_group <> old.is_group
     or new.user_one is distinct from old.user_one
     or new.user_two is distinct from old.user_two
     or new.created_by is distinct from old.created_by then
    raise exception 'only conversation title can be changed';
  end if;
  return new;
end $$;
drop trigger if exists conversations_guard_update on public.conversations;
create trigger conversations_guard_update before update on public.conversations
  for each row execute function public.guard_conversation_update();

create or replace function public.guard_call_update() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then return new; end if;
  if new.id <> old.id or new.caller_id <> old.caller_id
     or new.callee_id <> old.callee_id
     or new.conversation_id is distinct from old.conversation_id
     or new.created_at <> old.created_at or new.is_video <> old.is_video then
    raise exception 'call identity cannot be changed';
  end if;
  if old.status in ('rejected', 'ended', 'missed')
     and (new.status <> old.status
          or new.answered_at is distinct from old.answered_at
          or new.ended_at is distinct from old.ended_at) then
    raise exception 'finished call cannot be changed';
  end if;
  if old.status = 'accepted' and new.status not in ('accepted', 'ended') then
    raise exception 'invalid call status change';
  end if;
  if new.answered_at is distinct from old.answered_at
     and not (old.answered_at is null and new.status = 'accepted') then
    raise exception 'answered_at can only be set when accepting';
  end if;
  if new.ended_at is distinct from old.ended_at
     and new.status not in ('rejected', 'ended', 'missed') then
    raise exception 'ended_at only for finished calls';
  end if;
  return new;
end $$;
drop trigger if exists calls_guard_update on public.calls;
create trigger calls_guard_update before update on public.calls
  for each row execute function public.guard_call_update();

create or replace function public.guard_participant_update() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then return new; end if;
  if new.conversation_id <> old.conversation_id
     or new.user_id <> old.user_id or new.joined_at <> old.joined_at then
    raise exception 'only last_read_at can be changed';
  end if;
  return new;
end $$;
drop trigger if exists participants_guard_update on public.conversation_participants;
create trigger participants_guard_update before update on public.conversation_participants
  for each row execute function public.guard_participant_update();

create or replace function public.guard_profile_update() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then return new; end if;
  if new.id <> old.id or new.created_at <> old.created_at
     or new.username <> old.username then
    raise exception 'profile identity cannot be changed';
  end if;
  return new;
end $$;
drop trigger if exists profiles_guard_update on public.profiles;
create trigger profiles_guard_update before update on public.profiles
  for each row execute function public.guard_profile_update();

-- ---------- পুরোনো call_signals পরিষ্কার ----------
delete from public.call_signals where created_at < now() - interval '7 days';
create or replace function public.cleanup_call_signals() returns void
language sql security definer set search_path = public as $$
  delete from public.call_signals where created_at < now() - interval '7 days';
$$;
revoke all on function public.cleanup_call_signals() from public, anon, authenticated;
