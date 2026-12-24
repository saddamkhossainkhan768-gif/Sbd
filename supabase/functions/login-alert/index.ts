// SBD v1.17.0: নতুন ডিভাইসে লগইন হলে ইমেইল সতর্কবার্তা।
//
// verify_jwt=true দিয়ে deploy হয়। অ্যাপ ডিভাইস নথিভুক্ত করার
// আগেই এই ফাংশন ডাকে: সার্ভার user_devices-এ দেখে ডিভাইসটি
// নতুন কিনা, নতুন হলে নিজেই নথিভুক্ত করে (যাতে পরের লগইনে
// আবার সতর্কবার্তা না যায়) আর login_alerts-এ সারি রাখে।
// প্রথম ডিভাইসে (আগে কোনো ডিভাইস নেই) সতর্কবার্তা যায় না —
// সেটা সাইনআপের ফোন। সেটিংসে বন্ধ থাকলে skipped।
//
// ইমেইল পাঠানো: Gmail SMTP (smtp.gmail.com:587)। Supabase Auth-এর
// SMTP পাসওয়ার্ড Edge Function থেকে পড়া যায় না, তাই আলাদা secret
// লাগবে: LOGIN_ALERT_SMTP_USER (Gmail ঠিকানা) ও
// LOGIN_ALERT_SMTP_PASS (একই অ্যাপ পাসওয়ার্ড)। secret না থাকলে
// সারি status='queued' থাকে, ইমেইল যায় না — secret বসালেই
// পরের নতুন-ডিভাইস লগইন থেকে পাঠানো শুরু হবে।

import { createClient } from "jsr:@supabase/supabase-js@2";
import { SMTPClient } from "https://deno.land/x/denomailer@1.6.0/mod.ts";

const BN_DIGITS = "০১২৩৪৫৬৭৮৯";
function bn(value: string): string {
  return value.replace(/[0-9]/g, (d) => BN_DIGITS[Number(d)]);
}

function riyadhTime(): string {
  const parts = new Intl.DateTimeFormat("en-GB", {
    timeZone: "Asia/Riyadh",
    day: "2-digit",
    month: "2-digit",
    year: "numeric",
    hour: "2-digit",
    minute: "2-digit",
    hour12: true,
  }).format(new Date());
  return bn(parts);
}

async function sendAlertEmail(
  to: string,
  deviceName: string,
): Promise<boolean> {
  const smtpUser = Deno.env.get("LOGIN_ALERT_SMTP_USER")?.trim();
  // অ্যাপ পাসওয়ার্ড ফাঁকসহ বসানো থাকতে পারে — ফাঁক সরিয়ে নেওয়া হয়।
  const smtpPass = Deno.env.get("LOGIN_ALERT_SMTP_PASS")?.replace(/\s/g, "");
  if (!smtpUser || !smtpPass) return false;
  const client = new SMTPClient({
    connection: {
      hostname: "smtp.gmail.com",
      // Edge Functions-এ 25/587 বন্ধ; 465 (SSL) খোলা।
      port: 465,
      tls: true,
      auth: { username: smtpUser, password: smtpPass },
    },
  });
  await client.send({
    from: `SBD <${smtpUser}>`,
    to,
    subject: "SBD লগইন সতর্কবার্তা — নতুন ডিভাইসে লগইন",
    content:
      `আপনার SBD অ্যাকাউন্টে নতুন ডিভাইসে লগইন হয়েছে।\n\n` +
      `সময়: ${riyadhTime()} (সৌদি আরবের সময়)\n` +
      `ডিভাইস: ${deviceName}\n\n` +
      `এটা আপনি হলে কিছু করতে হবে না।\n` +
      `আপনি না হলে এখনই SBD অ্যাপে পাসওয়ার্ড বদলান এবং ` +
      `সেটিংস থেকে "সব জায়গা থেকে লগআউট" করুন।`,
  });
  await client.close();
  return true;
}

Deno.serve(async (req) => {
  try {
    // v1.21.0: queued সারি পাঠানো — শুধু webhook secret দিয়ে।
    // secret বসানোর আগে জমে থাকা সতর্কবার্তা এভাবে পাঠানো যায়।
    const bodyPeek = await req.clone().json().catch(() => ({}));
    if (bodyPeek?.action === "send_queued") {
      const expected = Deno.env.get("SBD_WEBHOOK_SECRET");
      if (!expected || req.headers.get("x-sbd-webhook-secret") !== expected) {
        return new Response("unauthorized", { status: 401 });
      }
      const supabase = createClient(
        Deno.env.get("SUPABASE_URL")!,
        Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
      );
      const { data: queued } = await supabase
        .from("login_alerts")
        .select("id, device_name, email")
        .eq("status", "queued")
        .order("created_at", { ascending: true })
        .limit(20);
      let sent = 0;
      for (const row of queued ?? []) {
        if (!row.email) continue;
        try {
          const ok = await sendAlertEmail(row.email, row.device_name ?? "Android");
          if (!ok) break;
          await supabase.from("login_alerts")
            .update({ status: "sent", sent_at: new Date().toISOString() })
            .eq("id", row.id);
          sent++;
        } catch (err) {
          await supabase.from("login_alerts")
            .update({ status: "failed", error: String(err).slice(0, 500) })
            .eq("id", row.id);
        }
      }
      return Response.json({ status: "processed", sent });
    }

    const authHeader = req.headers.get("Authorization") ?? "";
    if (!authHeader.startsWith("Bearer ")) {
      return new Response("unauthorized", { status: 401 });
    }
    const supabase = createClient(
      Deno.env.get("SUPABASE_URL")!,
      Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
    );
    const { data: userData, error: userError } = await supabase.auth
      .getUser(authHeader.slice("Bearer ".length));
    const user = userData?.user;
    if (userError || !user) {
      return new Response("unauthorized", { status: 401 });
    }

    const body = await req.json().catch(() => ({}));
    const deviceKey = String(body.device_key ?? "").slice(0, 200);
    const deviceName = String(body.device_name ?? "Android").slice(0, 120);
    const platform = String(body.platform ?? "android").slice(0, 40);
    if (!deviceKey) {
      return Response.json({ status: "ignored" }, { status: 400 });
    }

    const { data: devices } = await supabase
      .from("user_devices")
      .select("device_key")
      .eq("user_id", user.id);
    const known = (devices ?? []).some((d) => d.device_key === deviceKey);
    if (known) return Response.json({ status: "known_device" });
    const isFirstDevice = (devices ?? []).length === 0;

    // নতুন ডিভাইস নথিভুক্ত করা হয় সতর্কবার্তা যাক বা না যাক।
    await supabase.from("user_devices").upsert({
      user_id: user.id,
      device_key: deviceKey,
      device_name: deviceName,
      platform,
      last_active_at: new Date().toISOString(),
    }, { onConflict: "user_id,device_key" });

    if (isFirstDevice) return Response.json({ status: "first_device" });

    const { data: settings } = await supabase
      .from("user_settings")
      .select("login_alerts")
      .eq("user_id", user.id)
      .maybeSingle();
    const enabled = settings?.login_alerts ?? true;

    const { data: alertRow } = await supabase
      .from("login_alerts")
      .insert({
        user_id: user.id,
        device_key: deviceKey,
        device_name: deviceName,
        platform,
        email: user.email ?? null,
        status: enabled ? "queued" : "skipped",
      })
      .select("id")
      .single();

    if (!enabled) return Response.json({ status: "skipped" });
    if (!user.email) return Response.json({ status: "queued" });

    const smtpUser = Deno.env.get("LOGIN_ALERT_SMTP_USER");
    const smtpPass = Deno.env.get("LOGIN_ALERT_SMTP_PASS");
    if (!smtpUser || !smtpPass) {
      return Response.json({
        status: "queued",
        reason: "smtp_not_configured",
      });
    }

    try {
      await sendAlertEmail(user.email, deviceName);
      if (alertRow) {
        await supabase.from("login_alerts")
          .update({ status: "sent", sent_at: new Date().toISOString() })
          .eq("id", alertRow.id);
      }
      return Response.json({ status: "sent" });
    } catch (err) {
      console.error("login alert send failed", err);
      if (alertRow) {
        await supabase.from("login_alerts")
          .update({ status: "failed", error: String(err).slice(0, 500) })
          .eq("id", alertRow.id);
      }
      return Response.json({ status: "failed" });
    }
  } catch (err) {
    console.error(err);
    return new Response("error", { status: 500 });
  }
});
