-- SBD v1.21.0: গ্রুপ/ছবি/ভয়েস এনক্রিপশন।
-- প্রতি মেসেজে random content key: লেখা/caption ও media ফাইল ওই
-- key দিয়ে AES-256-GCM encrypt হয় (media_nonce আলাদা)।
-- content key প্রতিটি প্রাপকের (প্রেরকসহ) device public key দিয়ে
-- wrap করে message_keys-এ থাকে; RLS-এ প্রত্যেকে শুধু নিজের
-- সারি পড়তে পারে, insert শুধু মেসেজের প্রেরক।
-- encryption_version: 0 plaintext, 1 পুরনো ১:১ লেখা (v1.18),
-- 2 content-key নকশা (v1.21)। পুরনো মেসেজ আগের মতোই পড়া যায়।

alter table public.messages
  add column if not exists encryption_version int not null default 0
  check (encryption_version in (0, 1, 2));
alter table public.messages add column if not exists media_nonce text;
update public.messages set encryption_version = 1
  where is_encrypted and encryption_version = 0;

create table if not exists public.message_keys (
  message_id uuid not null references public.messages (id) on delete cascade,
  recipient_id uuid not null references public.profiles (id) on delete cascade,
  wrapped_key text not null check (char_length(wrapped_key) between 20 and 200),
  nonce text not null check (char_length(nonce) between 10 and 60),
  primary key (message_id, recipient_id)
);
alter table public.message_keys enable row level security;

drop policy if exists "recipients can view own message key" on public.message_keys;
create policy "recipients can view own message key"
  on public.message_keys for select to authenticated
  using (recipient_id = auth.uid());
drop policy if exists "sender can insert message keys" on public.message_keys;
create policy "sender can insert message keys"
  on public.message_keys for insert to authenticated
  with check (exists (
    select 1 from public.messages m
    where m.id = message_id and m.sender_id = auth.uid()
  ));

-- update guard: নতুন কলামও বদলানো যাবে না (শুধু read_at)।
create or replace function public.guard_message_update() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then return new; end if;
  if new.id <> old.id or new.conversation_id <> old.conversation_id
     or new.sender_id <> old.sender_id or new.body is distinct from old.body
     or new.created_at <> old.created_at
     or new.image_path is distinct from old.image_path
     or new.audio_path is distinct from old.audio_path
     or new.audio_duration_ms is distinct from old.audio_duration_ms
     or new.audio_waveform is distinct from old.audio_waveform
     or new.encrypted_body is distinct from old.encrypted_body
     or new.nonce is distinct from old.nonce
     or new.is_encrypted is distinct from old.is_encrypted
     or new.encryption_version is distinct from old.encryption_version
     or new.media_nonce is distinct from old.media_nonce then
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
