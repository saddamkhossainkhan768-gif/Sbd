-- SBD ভয়েস মেসেজ
-- messages.audio_path: voice-messages বাকেটে অডিওর পথ (<uid>/<timestamp>.m4a)
-- messages.audio_duration_ms: রেকর্ডিংয়ের দৈর্ঘ্য (মিলিসেকেন্ড)
alter table public.messages add column if not exists audio_path text;
alter table public.messages add column if not exists audio_duration_ms int;

-- body-র শর্ত শিথিল: ছবি বা ভয়েস থাকলে body খালি থাকতে পারে,
-- তবে সর্বোচ্চ ৪০০০ অক্ষর থাকবে, আর কিছু ছাড়া খালি মেসেজ যাবে না।
alter table public.messages drop constraint if exists messages_body_check;
alter table public.messages drop constraint if exists messages_body_image_check;
alter table public.messages drop constraint if exists messages_body_media_check;
alter table public.messages add constraint messages_body_media_check
  check (
    char_length(body) <= 4000
    and (char_length(body) >= 1 or image_path is not null or audio_path is not null)
  );

-- ভয়েস মেসেজের জন্য private বাকেট (signed URL দিয়ে শোনা হয়)
insert into storage.buckets (id, name, public)
values ('voice-messages', 'voice-messages', false)
on conflict (id) do nothing;

-- নিজের ফোল্ডারে (<uid>/...) আপলোড করা যাবে
drop policy if exists "users can upload own voice messages" on storage.objects;
create policy "users can upload own voice messages"
  on storage.objects for insert to authenticated
  with check (
    bucket_id = 'voice-messages'
    and (storage.foldername(name))[1] = auth.uid()::text
  );

-- লগইন করা ব্যবহারকারী অডিও পড়তে পারবে (signed URL-এর জন্য select দরকার)।
-- দ্রষ্টব্য: chat-images-এর মতোই আপাতত authenticated-read; শুধু অংশগ্রহণকারী
-- পড়তে পারবে এমন storage RLS পরে শক্ত করা হবে (জানা follow-up)।
-- বাকেট private, তাই লগইন বা signed URL ছাড়া বাইরে থেকে শোনা যাবে না।
drop policy if exists "signed-in users can read voice messages" on storage.objects;
create policy "signed-in users can read voice messages"
  on storage.objects for select to authenticated
  using (bucket_id = 'voice-messages');
