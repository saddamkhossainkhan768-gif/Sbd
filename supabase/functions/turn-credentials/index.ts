// SBD v1.19.0: Metered TURN credentials for calls.
//
// verify_jwt=true দিয়ে deploy হয় — শুধু লগইন করা ব্যবহারকারী
// ডাকতে পারে। TURN username/password অ্যাপে থাকে না, Edge
// Function secrets-এ থাকে: TURN_USERNAME ও TURN_PASSWORD
// (Metered dashboard থেকে বসানো)। secrets না থাকলে 500,
// তখন অ্যাপ আগের STUN-only পথে কল চালায়।

Deno.serve((req) => {
  const authHeader = req.headers.get("Authorization") ?? "";
  if (!authHeader.startsWith("Bearer ")) {
    return new Response("unauthorized", { status: 401 });
  }
  const username = Deno.env.get("TURN_USERNAME");
  const credential = Deno.env.get("TURN_PASSWORD");
  if (!username || !credential) {
    return Response.json(
      { error: "turn_not_configured" },
      { status: 500 },
    );
  }
  return Response.json({
    iceServers: [
      { urls: "stun:stun.relay.metered.ca:80" },
      {
        urls: "turn:global.relay.metered.ca:80",
        username,
        credential,
      },
      {
        urls: "turn:global.relay.metered.ca:80?transport=tcp",
        username,
        credential,
      },
      {
        urls: "turn:global.relay.metered.ca:443",
        username,
        credential,
      },
      {
        urls: "turns:global.relay.metered.ca:443?transport=tcp",
        username,
        credential,
      },
    ],
  });
});
