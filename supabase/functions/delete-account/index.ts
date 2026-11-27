const origin = Deno.env.get("SUPABASE_URL")!;
const secret = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || JSON.parse(Deno.env.get("SUPABASE_SECRET_KEYS") || "{}").default;

function reply(status: number, body: Record<string, unknown>) {
  return Response.json(body, { status, headers: { "Cache-Control": "no-store" } });
}

async function api(path: string, method: string, authorization?: string, body?: unknown) {
  const headers: Record<string, string> = { apikey: secret, "Content-Type": "application/json" };
  if (authorization) headers.Authorization = authorization;
  else if (!secret.startsWith("sb_secret_")) headers.Authorization = "Bearer " + secret;
  return await fetch(origin + path, {
    method, headers, body: body === undefined ? undefined : JSON.stringify(body),
    redirect: "error", signal: AbortSignal.timeout(15000),
  });
}

Deno.serve(async (request) => {
  if (request.method !== "POST") return reply(405, { message: "Use POST." });
  const authorization = request.headers.get("Authorization");
  if (!authorization?.startsWith("Bearer ")) return reply(401, { message: "Sign in to delete your account." });
  try {
    const confirmation = await request.json().catch(() => null);
    if (confirmation?.confirm !== true) return reply(400, { message: "Confirm that you want to delete your account." });
    if (Object.keys(confirmation).some((key) => key !== "confirm")) {
      return reply(400, { message: "Only your signed-in account can be deleted." });
    }
    const identity = await api("/auth/v1/user", "GET", authorization);
    if (!identity.ok) return reply(identity.status === 401 || identity.status === 403 ? 401 : 503, { message: "Unable to verify this account." });
    const user = await identity.json();
    if (!/^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(user.id)) return reply(401, { message: "Unable to verify this account." });

    // Refuse new writes and hide the account while deletion is retried after an interruption.
    const started = await api("/rest/v1/rpc/gigi_prepare_deletion", "POST", undefined, { member_id: user.id });
    if (!started.ok) return reply(503, { message: "Unable to start account deletion." });
    const prefix = user.id + "/";
    for (let batch = 0; batch < 60; batch++) {
      const listed = await api("/storage/v1/object/list/gigi-media", "POST", undefined,
        { prefix: user.id, limit: 100, offset: 0, sortBy: { column: "name", order: "asc" } });
      if (!listed.ok) break;
      const files = await listed.json();
      if (!Array.isArray(files)) break;
      if (!files.length) {
        const deleted = await api("/auth/v1/admin/users/" + user.id, "DELETE", undefined, { should_soft_delete: false });
        if (deleted.ok) return reply(200, { deleted: true });
        break;
      }
      if (files.some((file) => !file.id || typeof file.name !== "string" || file.name.includes("/"))) break;
      const removed = await api("/storage/v1/object/gigi-media", "DELETE", undefined,
        { prefixes: files.map((file) => prefix + file.name) });
      if (!removed.ok) break;
    }
    return reply(503, { message: "Account deletion is incomplete. Try again to finish." });
  } catch {
    return reply(503, { message: "Account deletion is incomplete. Try again to finish." });
  }
});
