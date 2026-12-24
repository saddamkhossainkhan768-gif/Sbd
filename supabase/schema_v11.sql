-- SBD কল হিস্টোরি: কল ধরার সময় (answered_at) রাখা হয়, যাতে
-- কথা বলার দৈর্ঘ্য = ended_at - answered_at হিসাব করা যায়।
-- প্রাপক কল ধরলেই অ্যাপ answered_at বসায়। পুরোনো কলে এটা null
-- থাকবে, তখন হিস্টোরিতে দৈর্ঘ্যের জায়গায় "—" দেখায়।
-- ৬০ সেকেন্ডের বেশি পুরোনো ringing কল অ্যাপ হিস্টোরি খোলার সময়
-- missed করে দেয় (RLS: কলের দুই পক্ষই update করতে পারে)।

alter table public.calls
  add column if not exists answered_at timestamptz;
