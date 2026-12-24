-- SBD v1.18.0: এন্ড-টু-এন্ড এনক্রিপশন (১:১ টেক্সট)
-- device_keys: প্রতিটি ব্যবহারকারীর X25519 public key (private key
-- শুধু নিজের ফোনের secure storage-এ থাকে, সার্ভারে কখনো আসে না)।
-- messages.encrypted_body/nonce: AES-GCM ciphertext (base64);
-- এনক্রিপ্টেড মেসেজে body খালি থাকে, সার্ভার শুধু ciphertext দেখে।

create table if not exists public.device_keys (
  user_id uuid primary key references public.profiles (id) on delete cascade,
  public_key text not null check (char_length(public_key) between 40 and 100),
  updated_at timestamptz not null default now()
);
alter table public.device_keys enable row level security;

-- public key সবার জন্য খোলা (এটাই public key-এর কাজ)।
drop policy if exists "public keys are viewable by signed-in users" on public.device_keys;
create policy "public keys are viewable by signed-in users"
  on public.device_keys for select to authenticated using (true);
drop policy if exists "users can insert own public key" on public.device_keys;
create policy "users can insert own public key"
  on public.device_keys for insert to authenticated
  with check (user_id = auth.uid());
drop policy if exists "users can update own public key" on public.device_keys;
create policy "users can update own public key"
  on public.device_keys for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());
drop policy if exists "users can delete own public key" on public.device_keys;
create policy "users can delete own public key"
  on public.device_keys for delete to authenticated
  using (user_id = auth.uid());

alter table public.messages add column if not exists encrypted_body text;
alter table public.messages add column if not exists nonce text;
alter table public.messages
  add column if not exists is_encrypted boolean not null default false;

-- body-র শর্ত: এনক্রিপ্টেড মেসেজে body খালি, encrypted_body থাকে।
alter table public.messages drop constraint if exists messages_body_media_check;
alter table public.messages drop constraint if exists messages_body_media_enc_check;
alter table public.messages add constraint messages_body_media_enc_check
  check (
    char_length(body) <= 4000
    and (char_length(body) >= 1 or image_path is not null
         or audio_path is not null or encrypted_body is not null)
    and (not is_encrypted or (encrypted_body is not null and nonce is not null))
  );

-- update guard: এনক্রিপ্টেড অংশও বদলানো যাবে না (শুধু read_at)।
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
     or new.encrypted_body is distinct from old.encrypted_body
     or new.nonce is distinct from old.nonce
     or new.is_encrypted is distinct from old.is_encrypted then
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
