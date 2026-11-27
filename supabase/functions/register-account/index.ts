// Registration creates a new password identity. Existing users are never updated or confirmed.
const origin = Deno.env.get("SUPABASE_URL")!;
const secret = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || JSON.parse(Deno.env.get("SUPABASE_SECRET_KEYS") || "{}").default;
const encode = new TextEncoder();
const key = crypto.subtle.importKey("raw", encode.encode(secret), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);

function reply(status: number, body: Record<string, unknown>) {
  return Response.json(body, { status, headers: { "Cache-Control": "no-store" } });
}

async function digest(value: string) {
  const bytes = new Uint8Array(await crypto.subtle.sign("HMAC", await key, encode.encode(value)));
  return Array.from(bytes, (byte) => byte.toString(16).padStart(2, "0")).join("");
}

async function admin(path: string, value: unknown) {
  const headers: Record<string, string> = { apikey: secret, "Content-Type": "application/json" };
  if (!secret.startsWith("sb_secret_")) headers.Authorization = "Bearer " + secret;
  return await fetch(origin + path, {
    method: "POST", headers, body: JSON.stringify(value), signal: AbortSignal.timeout(10000), redirect: "error",
  });
}

Deno.serve(async (request) => {
  if (request.method !== "POST") return reply(405, { message: "Use POST." });
  if (!request.headers.get("content-type")?.includes("application/json")) return reply(415, { message: "Send a JSON registration." });
  try {
    const reader = request.body?.getReader();
    if (!reader) return reply(400, { message: "Enter an email and password." });
    const decoder = new TextDecoder();
    let body = "";
    let length = 0;
    while (true) {
      const chunk = await reader.read();
      if (chunk.done) break;
      length += chunk.value.byteLength;
      if (length > 8192) {
        await reader.cancel();
        return reply(413, { message: "The registration is too large." });
      }
      body += decoder.decode(chunk.value, { stream: true });
    }
    let form;
    try { form = JSON.parse(body + decoder.decode()); }
    catch { return reply(400, { message: "Enter an email and password." }); }
    const email = typeof form?.email === "string" ? form.email.trim().toLowerCase() : "";
    const password = form?.password;
    if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email) || email.length > 254) {
      return reply(422, { message: "Enter a valid email address." });
    }
    if (typeof password !== "string" || password.length < 6 || encode.encode(password).length > 72) {
      return reply(422, { message: "Use a password with at least 6 characters and at most 72 bytes." });
    }
    if (form?.data?.consent !== true || form.data.agreement_revision !== "2026-11-27") {
      return reply(422, { message: "Accept the Terms of Use and Privacy Policy." });
    }
    const ip = request.headers.get("cf-connecting-ip") || request.headers.get("x-real-ip") ||
      request.headers.get("x-forwarded-for")?.split(",").at(-1)?.trim() || "unknown";
    const limit = await admin("/rest/v1/rpc/gigi_allow_registration", {
      ip_digest: await digest("ip/" + ip), email_digest: await digest("email/" + email),
    });
    if (!limit.ok) return reply(503, { message: "Registration is temporarily unavailable." });
    if ((await limit.json()) !== true) return reply(429, { message: "Too many attempts. Try again later." });

    const result = await admin("/auth/v1/admin/users", {
      email, password, email_confirm: true, user_metadata: { agreement_revision: "2026-11-27", consent: true },
    });
    const account = await result.json();
    if (!result.ok) {
      if (account.code === "email_exists" || account.error_code === "email_exists" || account.error_code === "user_already_exists" || result.status === 422) {
        return reply(422, { message: "Unable to create this account. Check your details or try signing in." });
      }
      return reply(503, { message: "Registration is temporarily unavailable." });
    }
    if (!account.id || account.email?.toLowerCase() !== email || !account.email_confirmed_at) {
      return reply(502, { message: "The account could not be confirmed." });
    }
    return reply(201, { id: account.id, email: account.email });
  } catch {
    return reply(503, { message: "Registration is temporarily unavailable." });
  }
});
