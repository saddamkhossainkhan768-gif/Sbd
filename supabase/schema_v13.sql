-- SBD schema v13 (2026-12-22): নাম্বার/ইউজারনেম দিয়ে লগইন।
-- profiles.phone (ঐচ্ছিক, অনন্য, canonical +880.../+966... আকারে),
-- resolve_login_email(identifier) RPC: ইউজারনেম বা ফোন নাম্বার থেকে ইমেইল।
-- নোট: এটা নাম্বার+পাসওয়ার্ড লগইন, SMS OTP নয় (SMS-এর জন্য পেইড
-- প্রোভাইডার লাগবে, এখন বসানো হয়নি)।

alter table public.profiles
  add column if not exists phone text;

create unique index if not exists profiles_phone_unique
  on public.profiles (phone) where phone is not null;

-- ফোন নাম্বার canonical আকারে আনা: স্পেস/ড্যাশ বাদ, 00 -> +,
-- বাংলাদেশ 01... -> +880..., সৌদি 05... -> +966...।
create or replace function public.normalize_phone(raw text)
returns text
language plpgsql immutable
as $$
declare
  d text;
begin
  if raw is null then return null; end if;
  d := regexp_replace(raw, '[^0-9+]', '', 'g');
  if d like '00%' then d := '+' || substring(d from 3); end if;
  if d like '+%' then
    return '+' || regexp_replace(substring(d from 2), '[^0-9]', '', 'g');
  end if;
  if d ~ '^01[0-9]{9}$' then return '+880' || substring(d from 2); end if;
  if d ~ '^8801[0-9]{9}$' then return '+' || d; end if;
  if d ~ '^05[0-9]{8}$' then return '+966' || substring(d from 2); end if;
  if d ~ '^9665[0-9]{8}$' then return '+' || d; end if;
  return d;
end $$;

-- লগইনের জন্য: ইউজারনেম বা ফোন নাম্বার দিলে সেই অ্যাকাউন্টের ইমেইল।
-- শুধু হুবহু মিললে ফেরত দেয়। anon-ও ডাকতে পারে (লগইনের আগে দরকার)।
-- Tradeoff: কেউ ইউজারনেম/নাম্বার জানলে ইমেইলটা জানতে পারে
-- (enumeration) — পাসওয়ার্ড ছাড়া ঢোকা যায় না, তবু docs-এ লেখা আছে।
create or replace function public.resolve_login_email(identifier text)
returns text
language sql stable security definer set search_path = public, auth
as $$
  select u.email
  from public.profiles p
  join auth.users u on u.id = p.id
  where lower(p.username) = lower(trim(identifier))
     or (p.phone is not null and p.phone = public.normalize_phone(identifier))
  limit 1;
$$;

revoke all on function public.resolve_login_email(text) from public;
grant execute on function public.resolve_login_email(text)
  to anon, authenticated;
