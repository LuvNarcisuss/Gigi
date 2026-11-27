import { documents } from "./documents.ts";

// The two versioned routes serve the exact approved PDF bytes and have no write or service credentials.
Deno.serve((request) => {
  if (request.method !== "GET" && request.method !== "HEAD") {
    return new Response(null, { status: 405, headers: { Allow: "GET, HEAD" } });
  }
  const pathname = new URL(request.url).pathname;
  const match = pathname.match(/\/agreements\/2026-11-27\/(terms|privacy)\.pdf$/);
  if (!match) return new Response(null, { status: 404 });
  const name = match[1] as keyof typeof documents;
  const doc = documents[name];
  const headers = {
    "Content-Type": "application/pdf",
    "Content-Disposition": 'inline; filename="' + name + '.pdf"',
    "Cache-Control": "public, max-age=31536000, immutable",
    "ETag": '"' + doc.sha256 + '"',
    "X-Content-Type-Options": "nosniff",
  };
  if (request.headers.get("If-None-Match") === headers.ETag) {
    return new Response(null, { status: 304, headers });
  }
  const bytes = Uint8Array.from(atob(doc.payload), (c) => c.charCodeAt(0));
  return new Response(request.method === "HEAD" ? null : bytes, {
    status: 200, headers: { ...headers, "Content-Length": String(bytes.length) },
  });
});
