-- SBD v1.20.0: ভয়েস waveform, push-এর ভাষা, রিপোর্ট অ্যাডমিন।
-- messages.audio_waveform: রেকর্ডের সময়ের amplitude নমুনা
-- (কমা-আলাদা ০-১০০ সংখ্যা, সর্বোচ্চ ৬০টি বার)। পুরনো মেসেজে null।
-- user_settings.language: অ্যাপের ভাষা (bn/en/ar); send-push ও
-- send-call-push এই ভাষায় নোটিফিকেশন পাঠায়, না থাকলে বাংলা।
-- reports: অ্যাডমিন (username 'saddam', uid নিচে বসানো) সব রিপোর্ট
-- পড়তে ও মুছতে পারে; অন্যরা আগের মতো শুধু নিজের পাঠানো রিপোর্ট দেখে।

alter table public.messages add column if not exists audio_waveform text;
alter table public.messages drop constraint if exists messages_audio_waveform_check;
alter table public.messages add constraint messages_audio_waveform_check
  check (audio_waveform is null
         or (char_length(audio_waveform) <= 300
             and audio_waveform ~ '^[0-9]+(,[0-9]+)*$'));

-- update guard: waveform-ও বদলানো যাবে না (শুধু read_at)।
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

alter table public.user_settings
  add column if not exists language text not null default 'bn'
  check (language in ('bn', 'en', 'ar'));

-- অ্যাডমিন: profiles-এ username='saddam' যাচাই করে তার uid বসানো
-- হয়েছে (ea6cdcba-87ca-4d07-a740-caec9596f261)। username বদলালেও
-- অধিকার এই অ্যাকাউন্টেই থাকবে, অন্য কেউ পাবে না।
drop policy if exists "admin can view all reports" on public.reports;
create policy "admin can view all reports" on public.reports
  for select to authenticated
  using (auth.uid() = 'ea6cdcba-87ca-4d07-a740-caec9596f261'::uuid);
drop policy if exists "admin can delete reports" on public.reports;
create policy "admin can delete reports" on public.reports
  for delete to authenticated
  using (auth.uid() = 'ea6cdcba-87ca-4d07-a740-caec9596f261'::uuid);
