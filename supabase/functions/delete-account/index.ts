// SBD v1.13.0: নিজের অ্যাকাউন্ট মোছা (সেটিংস > বিপদ এলাকা)।
//
// verify_jwt=true দিয়ে deploy হয়: শুধু লগইন-করা ব্যবহারকারী
// ডাকতে পারে, আর মোছা হয় শুধু তার নিজের অ্যাকাউন্টই —
// Authorization হেডারের JWT থেকে user id নেওয়া হয়, body থেকে
// কোনো id বিশ্বাস করা হয় না। অ্যাপ পাসওয়ার্ড আবার যাচাই করে
// (signIn) তারপর এই ফাংশন ডাকে।
//
// auth.admin.deleteUser চালালে profiles থেকে cascade হয়ে
// মেসেজ/কল/টোকেন/সেটিংস সব মুছে যায়।

import { createClient } from "jsr:@supabase/supabase-js@2";

Deno.serve(async (req) => {
  try {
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
    const { error: deleteError } = await supabase.auth.admin.deleteUser(
      user.id,
    );
    if (deleteError) {
      console.error(deleteError);
      return new Response("delete failed", { status: 500 });
    }
    return new Response("deleted", { status: 200 });
  } catch (err) {
    console.error(err);
    return new Response("error", { status: 500 });
  }
});
