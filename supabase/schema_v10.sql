-- SBD ভিডিও কল: calls টেবিলে is_video পতাকা।
-- ভয়েস কলে false (আগের মতোই), ভিডিও কলে true।
-- send-call-push এই পতাকা দেখে নোটিফিকেশনের লেখা বদলায়।

alter table public.calls
  add column if not exists is_video boolean not null default false;
