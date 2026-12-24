-- SBD ধাপ গ: চ্যাটে ছবি পাঠানো
-- messages.image_path: chat-images বাকেটে ছবির পথ (<uid>/<timestamp>.jpg)
alter table public.messages add column if not exists image_path text;

-- body-র শর্ত শিথিল: ছবি থাকলে body খালি থাকতে পারে (caption ঐচ্ছিক),
-- তবে সর্বোচ্চ ৪০০০ অক্ষর থাকবে, আর ছবি ছাড়া খালি মেসেজ যাবে না।
alter table public.messages drop constraint if exists messages_body_check;
alter table public.messages drop constraint if exists messages_body_image_check;
alter table public.messages add constraint messages_body_image_check
  check (
    char_length(body) <= 4000
    and (char_length(body) >= 1 or image_path is not null)
  );

-- চ্যাটের ছবির জন্য private বাকেট (signed URL দিয়ে দেখা হয়)
insert into storage.buckets (id, name, public)
values ('chat-images', 'chat-images', false)
on conflict (id) do nothing;

-- নিজের ফোল্ডারে (<uid>/...) আপলোড করা যাবে
drop policy if exists "users can upload own chat images" on storage.objects;
create policy "users can upload own chat images"
  on storage.objects for insert to authenticated
  with check (
    bucket_id = 'chat-images'
    and (storage.foldername(name))[1] = auth.uid()::text
  );

-- লগইন করা ব্যবহারকারী ছবি পড়তে পারবে (signed URL-এর জন্য select দরকার)।
-- দ্রষ্টব্য: শুধু কথোপকথনের অংশগ্রহণকারীই পড়তে পারবে এমন storage RLS জটিল,
-- তাই আপাতত authenticated-read রাখা হয়েছে। বাকেট private, তাই লগইন ছাড়া
-- বা signed URL ছাড়া বাইরে থেকে ছবি দেখা যাবে না।
drop policy if exists "signed-in users can read chat images" on storage.objects;
create policy "signed-in users can read chat images"
  on storage.objects for select to authenticated
  using (bucket_id = 'chat-images');
