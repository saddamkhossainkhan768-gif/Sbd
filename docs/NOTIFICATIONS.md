# SBD নোটিফিকেশন (ধাপ খ) — সেটআপ নোট

## যা হয়ে গেছে (2026-12-21)

- Firebase প্রকল্প **SBD CHAT** (`sbd-chat-1e856`), Android অ্যাপ `com.saddam.sbd`
  নিবন্ধিত; `app/android/app/google-services.json` বসানো আছে।
  (প্রথম নিবন্ধনে বড় হাতের `Com.saddam.sbd` হয়েছিল — সেই ক্লায়েন্টটা
  ফাইল থেকে বাদ দেওয়া হয়েছে, Firebase-এ রয়ে গেলেও ক্ষতি নেই।)
- ডাটাবেস: `profiles.fcm_token` কলাম যোগ করা হয়েছে
  (`supabase/schema_v3.sql`, প্রয়োগ ও যাচাই করা)। বিদ্যমান RLS-এই
  ব্যবহারকারী নিজের টোকেন আপডেট করতে পারে।
- অ্যাপ v1.2.0+5: Firebase চালু, অনুমতি চাওয়া (Android 13+),
  লগইনের পর FCM টোকেন `profiles.fcm_token`-এ রাখা, টোকেন বদলালে
  হালনাগাদ, লগআউটে টোকেন মোছা, অ্যাপ খোলা থাকলে লোকাল
  নোটিফিকেশন (`sbd_messages` চ্যানেল), পেছনে/বন্ধ থাকলে FCM নিজেই
  দেখায়। নোটিফিকেশনে চাপ দিলে অ্যাপ খোলে (চ্যাটে সরাসরি যাওয়া
  এখনো নয়)।

## যা বাকি (সার্ভার থেকে পাঠানো চালু করতে)

1. **Service account key (সাদ্দামের কাজ, গাইড লাগবে):**
   Firebase Console → SBD CHAT → ⚙ Project settings → Service accounts →
   **Generate new private key** → JSON ফাইল ডাউনলোড।
   এই ফাইল গোপন — চ্যাটে সাধারণভাবে পাঠানো যাবে না; নিরাপদ পথে
   (secure card) নিতে হবে।
2. **Secret বসানো:** Supabase প্রকল্পে secret `FIREBASE_SERVICE_ACCOUNT`
   = ওই JSON ফাইলের পুরো লেখা। (Management API দিয়ে বসানো যায়।)
3. **Edge Function deploy:** `supabase/functions/send-push/index.ts`
   deploy করতে হবে (Management API / Supabase CLI)। JWT যাচাই বন্ধ
   রাখতে হবে (`verify_jwt: false`), কারণ ডাক আসবে Database Webhook থেকে।
4. **Database Webhook:** Supabase Dashboard → Database → Webhooks →
   নতুন webhook: টেবিল `messages`, ঘটনা `INSERT`, ধরন HTTP POST,
   URL = Edge Function-এর ঠিকানা
   (`https://boqtdvxjuxpwyrdajvvo.supabase.co/functions/v1/send-push`)।
   চাইলে বাড়তি নিরাপত্তায় একটা গোপন header যোগ করা যায় (তখন
   ফাংশনেও যাচাই যোগ করতে হবে)।
5. **পরীক্ষা:** দুই ফোনে v1.2.0 বসিয়ে, এক ফোনে অ্যাপ বন্ধ রেখে
   অন্য ফোন থেকে মেসেজ পাঠিয়ে নোটিফিকেশন আসে কি না দেখা।
   টোকেন বসেছে কি না `profiles.fcm_token` দেখে যাচাই করা যাবে।

## খেয়াল রাখার বিষয়

- প্রাপক পুরোনো সংস্করণে থাকলে বা লগআউট করা থাকলে টোকেন থাকবে না;
  ফাংশন তখন চুপচাপ বাদ দেয়। অচল টোকেন পেলে মুছে দেয়।
- এক ব্যবহারকারীর একটাই টোকেন রাখা হয় (শেষ লগইন করা ফোন)।
  একাধিক ফোনে নোটিফিকেশন চাইলে আলাদা টেবিল লাগবে — পরে।

## হালনাগাদ (2026-12-21 রাত): ধাপ খ সম্পূর্ণ

- Service account key Supabase secret `FIREBASE_SERVICE_ACCOUNT`-এ বসানো,
  Edge Function `send-push` deploy করা (verify_jwt বন্ধ), আর messages INSERT-এ
  pg_net trigger (`supabase/schema_v4.sql`) দিয়ে ডাক পাঠানো হয়।
- দুই ফোনে পরীক্ষিত: অ্যাপ বন্ধ থাকলেও নোটিফিকেশন আসে।

## ধাপ গ: চ্যাটে ছবি (2026-12-21)

- ডাটাবেস (`supabase/schema_v5.sql`, প্রয়োগ ও যাচাই করা):
  `messages.image_path` কলাম; body-র শর্ত শিথিল (ছবি থাকলে body খালি
  থাকতে পারে, সর্বোচ্চ ৪০০০ অক্ষর)। Private বাকেট `chat-images`:
  নিজের ফোল্ডারে (`<uid>/...`) আপলোড, লগইন করা ব্যবহারকারী পড়তে পারে
  (signed URL-এর জন্য)। দ্রষ্টব্য: শুধু অংশগ্রহণকারী পড়তে পারবে এমন
  storage RLS জটিল বলে আপাতত authenticated-read রাখা হয়েছে; বাকেট
  private, তাই signed URL ছাড়া বাইরে থেকে দেখা যাবে না।
- অ্যাপ v1.3.0+6: চ্যাটে ছবির বাটন, গ্যালারি থেকে বেছে (সর্বোচ্চ 1600px,
  quality 80) আপলোড, লেখা থাকলে caption হিসেবে যায়। ছবি signed URL
  (১ ঘণ্টা, ক্যাশসহ) দিয়ে বুদবুদে দেখায়, চাপ দিলে বড় করে (zoomসহ) খোলে।
  চ্যাট তালিকায় "📷 ছবি" preview। ✓/✓✓ আগের মতোই কাজ করে।
- Push: ছবির মেসেজে caption না থাকলে নোটিফিকেশনে "ছবি পাঠিয়েছেন",
  caption থাকলে "📷 caption" দেখায় (Edge Function আবার deploy করা)।

## ধাপ ঘ: গ্রুপ চ্যাট (2026-12-21)

- ডাটাবেস (`supabase/schema_v6.sql`, প্রয়োগ ও যাচাই করা):
  `conversations.is_group/title/created_by`, নতুন
  `conversation_participants` (joined_at, last_read_at), পুরোনো ১:১
  কথোপকথনের participants backfill, ১:১ তৈরি হলে trigger দিয়ে
  participants যোগ (পুরোনো অ্যাপের জন্য), participants-ভিত্তিক RLS
  (`is_participant()` security definer helper)। গ্রুপে
  user_one/user_two null, যাতে পুরোনো সংস্করণে গ্রুপ ১:১ হিসেবে না
  দেখায়। জোড়ার unique index শুধু ১:১-এর জন্য (partial)।
- অ্যাপ v1.4.0+7: চ্যাট তালিকায় গ্রুপ (নাম, গ্রুপ আইকন, প্রেরকের
  নামসহ preview, না-পড়া ব্যাজ), "নতুন গ্রুপ" বাটন থেকে নাম +
  সদস্য বেছে গ্রুপ তৈরি, গ্রুপ চ্যাটে প্রেরকের নাম, শিরোনামে চাপ
  দিলে সদস্য তালিকা, ছবির মেসেজ গ্রুপেও চলে। গ্রুপে ✓✓ নেই;
  পড়া হিসাব `last_read_at` দিয়ে।
- Push: `send-push` এখন প্রেরক ছাড়া সব সদস্যকে পাঠায়, গ্রুপে
  শিরোনাম "গ্রুপের নাম • প্রেরকের নাম"। Deploy করা ও পরীক্ষামূলক
  ডাকে "sent" যাচাই করা।
- বিল্ড নোট: Gradle daemon-এর সরাসরি TCP বন্ধ থাকায় dependency
  স্থানীয় Maven repo `~/workspace/tools/m2/repository` থেকে নেওয়া
  হয় (init script `gradle-home/init.d/mavenlocal.gradle`, ঘাটতি
  artifact `tools/fetch_missing.py` দিয়ে curl-এ আনা)। Wrapper-এর
  https URL বিল্ডের পর ফিরিয়ে দেওয়া হয়েছে।

## ভয়েস মেসেজ (2026-12-22)

- ডাটাবেস (`supabase/schema_v9.sql`, প্রয়োগ ও যাচাই করা):
  `messages.audio_path` + `messages.audio_duration_ms` কলাম; body-র শর্ত
  শিথিল (ছবি বা ভয়েস থাকলে body খালি থাকতে পারে)। Private বাকেট
  `voice-messages`: নিজের ফোল্ডারে (`<uid>/...`) আপলোড, লগইন করা
  ব্যবহারকারী পড়তে পারে (signed URL-এর জন্য)। chat-images-এর মতোই
  শুধু অংশগ্রহণকারী পড়তে পারবে এমন storage RLS পরে শক্ত করা হবে
  (জানা follow-up)।
- অ্যাপ v1.6.0+10: চ্যাটে মাইক বাটন (১:১ ও গ্রুপ), চাপ দিলে রেকর্ড শুরু
  (টাইমার, বাতিল, পাঠান; সর্বোচ্চ ২ মিনিটে নিজে পাঠিয়ে দেয়), AAC/m4a
  (`record` প্যাকেজ), আপলোড `voice-messages/<uid>/<timestamp>.m4a`।
  ভয়েস বুদবুদে play/pause, অগ্রগতি, বাংলা অঙ্কে সময় (`audioplayers`,
  signed URL ক্যাশসহ; একসঙ্গে একটাই বাজে)। চ্যাট তালিকায়
  "🎤 ভয়েস মেসেজ" preview। কল চলাকালে রেকর্ড বন্ধ রাখা হয়, যাতে
  কলের অডিও সেশনের সঙ্গে সংঘর্ষ না হয়।
- Push: ভয়েস মেসেজে নোটিফিকেশনে "🎤 ভয়েস মেসেজ পাঠিয়েছেন"
  (Edge Function `send-push` v6 deploy করা, verify_jwt বন্ধ)।
- বিল্ড নোট: `audioplayers_android` 5.3.0-এর পুরোনো AGP 7.3.1/Kotlin
  1.7.10 classpath স্থানীয় m2-তে নেই বলে pub-cache-এর
  `audioplayers_android-5.3.0/android/build.gradle`-এ AGP 9.2.1 +
  Kotlin 2.3.20 বসিয়ে junit5 প্লাগইন বাদ দেওয়া হয়েছে (শুধু বিল্ডের
  জন্য; `flutter pub get`/cache পরিষ্কার হলে আবার বসাতে হতে পারে)।

## নিরাপত্তা ঠিক v1.10.0 (2026-12-22)

- `send-push` v8 ও `send-call-push` v4: গোপন চাবির header ছাড়া
  401, payload-এর বদলে DB রেকর্ড যাচাই, টোকেন `user_tokens` থেকে।
  ভুয়া আইডি দিয়ে পরীক্ষা: চাবি ছাড়া 401, চাবিসহ "ignored"।

## v1.20.0: push-এর ভাষা
- `user_settings.language` (bn/en/ar, schema_v22): অ্যাপ ভাষা বদলালে ও
  লগইনে সার্ভারে সেভ হয়। send-push (v14) ও send-call-push (v9) প্রাপকের
  ভাষায় লেখা পাঠায়; সারি/ভাষা না থাকলে বাংলা। মেসেজের আসল লেখা
  (caption সহ) আগের মতোই যায়, শুধু তৈরি বাক্যগুলো অনুবাদ হয়।
- দুটো ফাংশনেই webhook-secret ছাড়া 401 যাচাই অটুট (2026-12-24)।
