// SBD ধাপ খ: নতুন মেসেজ এলে প্রাপকের ফোনে পুশ নোটিফিকেশন পাঠায়।
//
// ডাক পায় Supabase Database Webhook থেকে (messages টেবিলে INSERT হলে)।
// দরকারি env vars (Supabase secrets):
//   FIREBASE_SERVICE_ACCOUNT — Firebase service-account JSON (পুরো ফাইলটা)
//   SBD_WEBHOOK_SECRET — গোপন চাবি; Webhook-কে "x-sbd-webhook-secret"
//     হেডারে এই একই মান পাঠাতে হয়, না মিললে 401 ফেরত যায়। payload-এর
//     record বিশ্বাস করা হয় না — শুধু id নিয়ে ডাটাবেস থেকে আসল
//     মেসেজটা যাচাই করে পড়া হয় (১০ মিনিটের পুরোনো হলে বাদ)।
//   SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY — Edge Function-এ এমনিতেই থাকে
// FCM টোকেন থাকে user_tokens টেবিলে (user_id, fcm_token)।
//
// ধাপ ঘ: গ্রুপে প্রেরক ছাড়া সব সদস্যকে পাঠানো হয়।

import { createClient } from "jsr:@supabase/supabase-js@2";

// payload থেকে শুধু record.id নেওয়া হয়; বাকি সব ডাটাবেস থেকে পড়া হয়,
// যাতে ভুয়া payload দিয়ে অন্যের নামে নোটিফিকেশন পাঠানো না যায়।
interface WebhookPayload {
  type: string;
  table: string;
  record: {
    id: string;
  };
}

const supabase = createClient(
  Deno.env.get("SUPABASE_URL")!,
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
);

// গোপন চাবি মেলানো: দৈর্ঘ্য/অক্ষর যেখানেই অমিল হোক, পুরো তুলনাটা
// চালানো হয় (constant-time-এর কাছাকাছি), যাতে সময় মেপে চাবি
// আন্দাজ করা কঠিন হয়। চাবি কখনো log করা হয় না।
function secretMatches(provided: string | null, expected: string | undefined): boolean {
  if (!expected || provided === null) return false;
  const a = new TextEncoder().encode(provided);
  const b = new TextEncoder().encode(expected);
  let diff = a.length ^ b.length;
  const len = Math.max(a.length, b.length);
  for (let i = 0; i < len; i++) {
    diff |= (a[i] ?? 0) ^ (b[i] ?? 0);
  }
  return diff === 0;
}

// ---- Google OAuth2: service account দিয়ে access token ----

function base64UrlEncode(data: string | Uint8Array): string {
  const bytes = typeof data === "string"
    ? new TextEncoder().encode(data)
    : data;
  let binary = "";
  for (const b of bytes) binary += String.fromCharCode(b);
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_")
    .replace(/=+$/, "");
}

async function importPrivateKey(pem: string): Promise<CryptoKey> {
  const der = Uint8Array.from(
    atob(pem.replace(/-----[^-]+-----/g, "").replace(/\s/g, "")),
    (c) => c.charCodeAt(0),
  );
  return await crypto.subtle.importKey(
    "pkcs8",
    der,
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["sign"],
  );
}

let cachedToken: { value: string; expiresAt: number } | null = null;

async function getAccessToken(serviceAccount: {
  client_email: string;
  private_key: string;
}): Promise<string> {
  if (cachedToken && cachedToken.expiresAt > Date.now() + 60_000) {
    return cachedToken.value;
  }
  const now = Math.floor(Date.now() / 1000);
  const header = base64UrlEncode(JSON.stringify({ alg: "RS256", typ: "JWT" }));
  const claims = base64UrlEncode(JSON.stringify({
    iss: serviceAccount.client_email,
    scope: "https://www.googleapis.com/auth/firebase.messaging",
    aud: "https://oauth2.googleapis.com/token",
    iat: now,
    exp: now + 3600,
  }));
  const unsigned = `${header}.${claims}`;
  const key = await importPrivateKey(serviceAccount.private_key);
  const signature = new Uint8Array(
    await crypto.subtle.sign(
      "RSASSA-PKCS1-v1_5",
      key,
      new TextEncoder().encode(unsigned),
    ),
  );
  const jwt = `${unsigned}.${base64UrlEncode(signature)}`;

  const res = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion: jwt,
    }),
  });
  if (!res.ok) {
    throw new Error(`Google token ব্যর্থ: ${res.status} ${await res.text()}`);
  }
  const data = await res.json();
  cachedToken = {
    value: data.access_token,
    expiresAt: Date.now() + data.expires_in * 1000,
  };
  return cachedToken.value;
}

// ---- মূল হ্যান্ডলার ----

Deno.serve(async (req) => {
  // সবার আগে গোপন চাবি যাচাই; env-এ চাবি না থাকলেও 401 (বন্ধ দরজা)।
  if (
    !secretMatches(
      req.headers.get("x-sbd-webhook-secret"),
      Deno.env.get("SBD_WEBHOOK_SECRET"),
    )
  ) {
    return new Response("unauthorized", { status: 401 });
  }
  try {
    const payload = (await req.json()) as WebhookPayload;
    if (payload.type !== "INSERT" || payload.table !== "messages") {
      return new Response("ignored", { status: 200 });
    }

    // payload বিশ্বাস না করে id দিয়ে আসল মেসেজটা ডাটাবেস থেকে পড়া হয়।
    // মেসেজ না থাকলে বা ১০ মিনিটের বেশি পুরোনো হলে (দেরিতে আসা/আবার
    // পাঠানো webhook) নোটিফিকেশন পাঠানো হয় না।
    const { data: message, error: messageError } = await supabase
      .from("messages")
      .select("conversation_id, sender_id, body, image_path, audio_path, is_encrypted, created_at")
      .eq("id", payload.record?.id ?? "")
      .maybeSingle();
    const messageAgeMs = message
      ? Date.now() - Date.parse(message.created_at)
      : Number.NaN;
    if (messageError || !message || !(messageAgeMs <= 10 * 60 * 1000)) {
      return new Response("ignored", { status: 200 });
    }
    const conversation_id = message.conversation_id as string;
    const sender_id = message.sender_id as string;
    const body = (message.body as string | null) ?? "";
    const image_path = message.image_path as string | null;
    const audio_path = message.audio_path as string | null;

    const { data: conversation, error: convError } = await supabase
      .from("conversations")
      .select("user_one, user_two, is_group, title")
      .eq("id", conversation_id)
      .single();
    if (convError || !conversation) {
      return new Response("conversation not found", { status: 200 });
    }

    // প্রাপক: গ্রুপে প্রেরক ছাড়া সব সদস্য; participants না থাকলে
    // পুরোনো ১:১ জোড়ার অন্য জন।
    const { data: participants } = await supabase
      .from("conversation_participants")
      .select("user_id")
      .eq("conversation_id", conversation_id);
    let recipientIds = (participants ?? [])
      .map((row) => row.user_id as string)
      .filter((id) => id !== sender_id);
    if (recipientIds.length === 0 && !conversation.is_group) {
      const other = conversation.user_one === sender_id
        ? conversation.user_two
        : conversation.user_one;
      if (other) recipientIds = [other];
    }
    if (recipientIds.length === 0) {
      return new Response("no recipients", { status: 200 });
    }

    // v1.13.0 সেটিংস: মেসেজ নোটিফিকেশন বন্ধ করে রাখলে পুশ যাবে না।
    // user_settings-এ সারি না থাকলে চালু ধরা হয়।
    const { data: settingsRows } = await supabase
      .from("user_settings")
      .select("user_id, notify_messages, language")
      .in("user_id", recipientIds);
    // v1.20.0: নোটিফিকেশনের ভাষা প্রাপকের অ্যাপের ভাষা অনুযায়ী;
    // সারি/ভাষা না থাকলে বাংলা।
    const languageByUser = new Map(
      (settingsRows ?? []).map((row) => [
        row.user_id as string,
        (row.language as string | null) ?? "bn",
      ]),
    );
    const mutedIds = new Set(
      (settingsRows ?? [])
        .filter((row) => row.notify_messages === false)
        .map((row) => row.user_id as string),
    );
    recipientIds = recipientIds.filter((id) => !mutedIds.has(id));
    if (recipientIds.length === 0) {
      return new Response("notifications off", { status: 200 });
    }

    const [{ data: recipients }, { data: sender }] = await Promise.all([
      supabase.from("user_tokens").select("user_id, fcm_token")
        .in("user_id", recipientIds),
      supabase.from("profiles").select("display_name").eq("id", sender_id)
        .single(),
    ]);
    const targets = (recipients ?? []).filter((r) => r.fcm_token);
    if (targets.length === 0) {
      // কারো ফোন নিবন্ধিত নেই (পুরোনো সংস্করণ/লগআউট) — কিছু করার নেই।
      return new Response("no fcm token", { status: 200 });
    }

    const serviceAccount = JSON.parse(
      Deno.env.get("FIREBASE_SERVICE_ACCOUNT")!,
    );
    const accessToken = await getAccessToken(serviceAccount);
    const senderName = sender?.display_name?.trim() || "SBD";
    // গ্রুপে শিরোনাম: "গ্রুপের নাম • প্রেরকের নাম"।
    const title = conversation.is_group && conversation.title
      ? `${conversation.title} • ${senderName}`
      : senderName;
    // ছবির মেসেজে caption না থাকলে "ছবি পাঠিয়েছেন", ভয়েস মেসেজে
    // "🎤 ভয়েস মেসেজ পাঠিয়েছেন" দেখানো হয়।
    // এনক্রিপ্টেড মেসেজে সার্ভার লেখা জানে না — সাধারণ বার্তা যায়।
    const localizedText = (lang: string): string => {
      // v1.21.0: এনক্রিপ্টেড ছবি/ভয়েসেও শুধু 🔒 ধাঁচের লেখা —
      // caption বা আসল লেখা কখনো push-এ যায় না।
      const raw = message.is_encrypted
        ? (audio_path
          ? (lang === "en"
            ? "🔒 Voice message"
            : lang === "ar"
            ? "🔒 رسالة صوتية"
            : "🔒 ভয়েস মেসেজ")
          : image_path
          ? (lang === "en"
            ? "🔒 Photo"
            : lang === "ar"
            ? "🔒 صورة"
            : "🔒 ছবি")
          : (lang === "en"
            ? "🔒 New message"
            : lang === "ar"
            ? "🔒 رسالة جديدة"
            : "🔒 নতুন মেসেজ"))
        : audio_path
        ? (lang === "en"
          ? "🎤 Sent a voice message"
          : lang === "ar"
          ? "🎤 أرسل رسالة صوتية"
          : "🎤 ভয়েস মেসেজ পাঠিয়েছেন")
        : body.trim()
        ? (image_path ? `📷 ${body}` : body)
        : (image_path
          ? (lang === "en"
            ? "Sent a photo"
            : lang === "ar"
            ? "أرسل صورة"
            : "ছবি পাঠিয়েছেন")
          : body);
      return raw.length > 120 ? `${raw.slice(0, 117)}…` : raw;
    };

    let sentCount = 0;
    let lastFailure = 0;
    for (const target of targets) {
      const res = await fetch(
        `https://fcm.googleapis.com/v1/projects/${serviceAccount.project_id}/messages:send`,
        {
          method: "POST",
          headers: {
            "Authorization": `Bearer ${accessToken}`,
            "Content-Type": "application/json",
          },
          body: JSON.stringify({
            message: {
              token: target.fcm_token,
              notification: {
                title,
                body: localizedText(languageByUser.get(target.user_id) ?? "bn"),
              },
              data: { conversation_id },
              android: {
                priority: "high",
                notification: { channel_id: "sbd_messages" },
              },
            },
          }),
        },
      );
      if (res.ok) {
        sentCount++;
      } else {
        lastFailure = res.status;
        const detail = await res.text();
        // টোকেন অচল হলে user_tokens থেকে মুছে দেওয়া হয়, যাতে বারবার
        // ব্যর্থ না হয়। টোকেনটাও মিলিয়ে মোছা হয়, যাতে এর মধ্যে নতুন
        // টোকেন নিবন্ধিত হয়ে থাকলে সেটা মুছে না যায়।
        if (
          detail.includes("UNREGISTERED") ||
          detail.includes("INVALID_ARGUMENT")
        ) {
          await supabase.from("user_tokens").delete()
            .eq("user_id", target.user_id)
            .eq("fcm_token", target.fcm_token);
        }
      }
    }
    if (sentCount === 0) {
      return new Response(`fcm failed: ${lastFailure}`, { status: 200 });
    }
    return new Response("sent", { status: 200 });
  } catch (err) {
    console.error(err);
    // Webhook যেন বারবার retry না করে, তাই 200-ই ফেরত দেওয়া হয়।
    return new Response(`error: ${err instanceof Error ? err.message : String(err)}`, { status: 200 });
  }
});
