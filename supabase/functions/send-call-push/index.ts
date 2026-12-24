// SBD ধাপ ঙ: নতুন কল (ভয়েস/ভিডিও) এলে প্রাপকের ফোনে FCM পাঠায়।
// ভিডিও কল হলে (ডাটাবেসে is_video) নোটিফিকেশনে "ভিডিও কল" লেখা থাকে।
//
// ডাক পায় pg_net trigger থেকে (calls টেবিলে INSERT হলে,
// supabase/schema_v8.sql)। দরকারি env vars (Supabase secrets):
//   FIREBASE_SERVICE_ACCOUNT — Firebase service-account JSON (পুরো ফাইলটা)
//   SBD_WEBHOOK_SECRET — গোপন চাবি; trigger-কে "x-sbd-webhook-secret"
//     হেডারে এই একই মান পাঠাতে হয়, না মিললে 401 ফেরত যায়। payload-এর
//     record বিশ্বাস করা হয় না — শুধু id নিয়ে ডাটাবেস থেকে আসল কলটা
//     যাচাই করে পড়া হয় (ringing না হলে বা ২ মিনিটের পুরোনো হলে বাদ)।
//   SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY — Edge Function-এ এমনিতেই থাকে
// FCM টোকেন থাকে user_tokens টেবিলে (user_id, fcm_token)।
//
// নোটিফিকেশন high priority, data-তে type=incoming_call ও call_id থাকে,
// যাতে অ্যাপ খুললেই/চাপ দিলেই ইনকামিং কল পর্দা দেখানো যায়।

import { createClient } from "jsr:@supabase/supabase-js@2";

// payload থেকে শুধু record.id নেওয়া হয়; বাকি সব ডাটাবেস থেকে পড়া হয়,
// যাতে ভুয়া payload দিয়ে অন্যের নামে কলের নোটিফিকেশন পাঠানো না যায়।
// ভিডিও কিনা সেটাও ডাটাবেসের is_video থেকেই জানা হয়।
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
// (send-push ফাংশনের মতোই)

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
    if (payload.type !== "INSERT" || payload.table !== "calls") {
      return new Response("ignored", { status: 200 });
    }

    // payload বিশ্বাস না করে id দিয়ে আসল কলটা ডাটাবেস থেকে পড়া হয়।
    // কল না থাকলে, আর ringing না থাকলে (ধরা/কাটা/মিসড হয়ে গেলে) বা
    // ২ মিনিটের বেশি পুরোনো হলে নোটিফিকেশন পাঠানো হয় না।
    const { data: call, error: callError } = await supabase
      .from("calls")
      .select("id, caller_id, callee_id, conversation_id, status, is_video, created_at")
      .eq("id", payload.record?.id ?? "")
      .maybeSingle();
    const callAgeMs = call
      ? Date.now() - Date.parse(call.created_at)
      : Number.NaN;
    if (
      callError || !call || call.status !== "ringing" ||
      !(callAgeMs <= 2 * 60 * 1000)
    ) {
      return new Response("ignored", { status: 200 });
    }
    const callId = call.id as string;
    const caller_id = call.caller_id as string;
    const callee_id = call.callee_id as string;
    const conversation_id = call.conversation_id as string | null;
    const isVideo = call.is_video === true;

    // v1.13.0 সেটিংস: কল নোটিফিকেশন বন্ধ থাকলে পুশ যাবে না।
    // অ্যাপ খোলা থাকলে realtime-এ কল তবু বাজবে।
    const { data: calleeSettings } = await supabase
      .from("user_settings")
      .select("notify_calls, language")
      .eq("user_id", callee_id)
      .maybeSingle();
    if (calleeSettings?.notify_calls === false) {
      return new Response("notifications off", { status: 200 });
    }

    const [{ data: calleeToken }, { data: caller }] = await Promise.all([
      supabase.from("user_tokens").select("fcm_token")
        .eq("user_id", callee_id).maybeSingle(),
      supabase.from("profiles").select("display_name, avatar_url")
        .eq("id", caller_id).single(),
    ]);
    const token = calleeToken?.fcm_token;
    if (!token) {
      // প্রাপকের ফোন নিবন্ধিত নেই (পুরোনো সংস্করণ/লগআউট) — কিছু করার নেই।
      return new Response("no fcm token", { status: 200 });
    }

    const serviceAccount = JSON.parse(
      Deno.env.get("FIREBASE_SERVICE_ACCOUNT")!,
    );
    const accessToken = await getAccessToken(serviceAccount);
    const callerName = caller?.display_name?.trim() || "SBD";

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
            token,
            notification: (() => {
              // v1.20.0: প্রাপকের অ্যাপের ভাষা অনুযায়ী; না থাকলে বাংলা।
              const lang = (calleeSettings?.language as string | null) ??
                "bn";
              if (lang === "en") {
                return {
                  title: isVideo ? "SBD video call" : "SBD call",
                  body: isVideo
                    ? `${callerName} is video calling`
                    : `${callerName} is calling`,
                };
              }
              if (lang === "ar") {
                return {
                  title: isVideo ? "مكالمة فيديو SBD" : "مكالمة SBD",
                  body: isVideo
                    ? `${callerName} يتصل بك بالفيديو`
                    : `${callerName} يتصل بك`,
                };
              }
              return {
                title: isVideo ? "SBD ভিডিও কল" : "SBD কল",
                body: isVideo
                  ? `${callerName} ভিডিও কল করছেন`
                  : `${callerName} কল করছেন`,
              };
            })(),
            data: {
              type: "incoming_call",
              call_id: callId,
              is_video: isVideo ? "true" : "false",
              caller_id,
              caller_name: callerName,
              caller_avatar_url: caller?.avatar_url ?? "",
              conversation_id: conversation_id ?? "",
            },
            android: {
              priority: "high",
              // কল ৪৫ সেকেন্ডে missed হয়ে যায়, তাই পুরোনো
              // নোটিফিকেশন দেরিতে পৌঁছে লাভ নেই।
              ttl: "45s",
              notification: {
                channel_id: "sbd_calls",
                // একই কলের নোটিফিকেশন একটাই থাকবে।
                tag: `call_${callId}`,
              },
            },
          },
        }),
      },
    );
    if (!res.ok) {
      const detail = await res.text();
      // টোকেন অচল হলে user_tokens থেকে মুছে দেওয়া হয়, যাতে বারবার
      // ব্যর্থ না হয়। টোকেনটাও মিলিয়ে মোছা হয়, যাতে এর মধ্যে নতুন
      // টোকেন নিবন্ধিত হয়ে থাকলে সেটা মুছে না যায়।
      if (
        detail.includes("UNREGISTERED") ||
        detail.includes("INVALID_ARGUMENT")
      ) {
        await supabase.from("user_tokens").delete()
          .eq("user_id", callee_id)
          .eq("fcm_token", token);
      }
      return new Response(`fcm failed: ${res.status}`, { status: 200 });
    }
    return new Response("sent", { status: 200 });
  } catch (err) {
    console.error(err);
    // Trigger যেন বারবার retry না করে, তাই 200-ই ফেরত দেওয়া হয়।
    return new Response(
      `error: ${err instanceof Error ? err.message : String(err)}`,
      { status: 200 },
    );
  }
});
