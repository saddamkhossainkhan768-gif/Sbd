-- SBD v1.13.0: সেটিংস সিস্টেম (schema_v16)
-- user_settings: প্রতি ব্যবহারকারীর নোটিফিকেশন পছন্দ।
-- শুধু নিজের সারি দেখা/বদলানো যায় (RLS)। send-push /
-- send-call-push Edge Function service role দিয়ে পড়ে:
-- notify_messages=false হলে মেসেজ পুশ যাবে না,
-- notify_calls=false হলে কলের পুশ যাবে না (অ্যাপ খোলা থাকলে
-- realtime-এ কল তবু বাজবে)। সারি না থাকলে সব চালু ধরা হয়।
-- notify_sound / notify_vibration: অ্যাপ খোলা অবস্থার লোকাল
-- নোটিফিকেশনে খাটে (background FCM চ্যানেলের ডিফল্ট থাকে)।

create table if not exists public.user_settings (
  user_id uuid primary key references public.profiles (id) on delete cascade,
  notify_messages boolean not null default true,
  notify_calls boolean not null default true,
  notify_sound boolean not null default true,
  notify_vibration boolean not null default true,
  updated_at timestamptz not null default now()
);

alter table public.user_settings enable row level security;

drop policy if exists "users can view own settings" on public.user_settings;
create policy "users can view own settings" on public.user_settings
for select to authenticated
using (user_id = auth.uid());

drop policy if exists "users can insert own settings" on public.user_settings;
create policy "users can insert own settings" on public.user_settings
for insert to authenticated
with check (user_id = auth.uid());

drop policy if exists "users can update own settings" on public.user_settings;
create policy "users can update own settings" on public.user_settings
for update to authenticated
using (user_id = auth.uid())
with check (user_id = auth.uid());
