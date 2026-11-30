import { AppStoreServerAPIClient, Environment, SignedDataVerifier } from "npm:@apple/app-store-server-library@3.1.0";
import { createPrivateKey } from "node:crypto";
import { appleRoot } from "./apple-root.ts";

const bundleID = "app.gigi.dance";
const origin = Deno.env.get("SUPABASE_URL")!;
const secret = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ||
  JSON.parse(Deno.env.get("SUPABASE_SECRET_KEYS") || "{}").default;
const uuid = /^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;
const reply = (status: number, body: unknown) =>
  Response.json(body, { status, headers: { "Cache-Control": "no-store" } });

function appleServices(environment: Environment) {
  const key = Deno.env.get("GIGI_IAP_PRIVATE_KEY")?.replace(/\\n/g, "\n");
  const keyID = Deno.env.get("GIGI_IAP_KEY_ID");
  const issuer = Deno.env.get("GIGI_IAP_ISSUER_ID");
  const appleID = Number(Deno.env.get("GIGI_APP_APPLE_ID"));
  if (!key || !keyID || !issuer || !uuid.test(issuer) ||
      (environment === Environment.PRODUCTION && (!Number.isSafeInteger(appleID) || appleID <= 0)) ||
      createPrivateKey(key).asymmetricKeyType !== "ec") throw new Error("Store configuration unavailable");
  return {
    client: new AppStoreServerAPIClient(key, keyID, issuer, bundleID, environment),
    verifier: new SignedDataVerifier([appleRoot], true, environment, bundleID, appleID || undefined),
  };
}

Deno.serve(async (request) => {
  if (request.method !== "POST") return reply(405, { message: "Use POST." });
  const bearer = request.headers.get("Authorization");
  if (!bearer?.startsWith("Bearer ")) return reply(401, { message: "Sign in to continue." });
  try {
    const input = await request.json().catch(() => null);
    if (!input || typeof input.productID !== "string" || !/^[a-z]{16}$/.test(input.productID) ||
        !["prepare", "deliver"].includes(input.action) ||
        (input.action === "deliver" && (typeof input.transactionID !== "string" || !/^[0-9]{1,32}$/.test(input.transactionID)))) {
      return reply(400, { message: "Invalid coin order." });
    }
    const identity = await fetch(origin + "/auth/v1/user", {
      headers: { apikey: secret, Authorization: bearer }, redirect: "error", signal: AbortSignal.timeout(10000),
    });
    if (!identity.ok) return reply(identity.status >= 500 ? 503 : 401, { message: "Unable to verify this account." });
    const user = await identity.json();
    if (!uuid.test(user.id)) return reply(401, { message: "Unable to verify this account." });
    const member = user.id.toLowerCase();
    // Only an operator can assign Sandbox to a dedicated test account.
    const environment = user.app_metadata?.gigi_store_environment ?? Environment.PRODUCTION;
    if (environment !== Environment.PRODUCTION && environment !== Environment.SANDBOX) {
      return reply(409, { message: "Wallet environment unavailable." });
    }
    const { client, verifier } = appleServices(environment);
    const delivery = input.action === "deliver";
    if (delivery) {
      const lookup = await client.getTransactionInfo(input.transactionID);
      if (!lookup.signedTransactionInfo) return reply(409, { message: "Purchase verification pending." });
      const tx = await verifier.verifyAndDecodeTransaction(lookup.signedTransactionInfo);
      if (tx.bundleId !== bundleID || tx.environment !== environment ||
          tx.transactionId !== input.transactionID || tx.productId !== input.productID ||
          tx.appAccountToken?.toLowerCase() !== member || tx.quantity !== 1 ||
          tx.type !== "Consumable" || tx.inAppOwnershipType !== "PURCHASED" ||
          tx.revocationDate != null || tx.revocationReason != null ||
          !Number.isSafeInteger(tx.purchaseDate) || tx.purchaseDate! <= 0 || tx.purchaseDate! > Date.now() + 60000) {
        return reply(409, { message: "Purchase verification pending." });
      }
    }
    const headers: Record<string, string> = { apikey: secret, "Content-Type": "application/json" };
    if (!secret.startsWith("sb_secret_")) headers.Authorization = "Bearer " + secret;
    const ack = await fetch(origin + "/rest/v1/rpc/gigi_coin_order", {
      method: "POST", headers, redirect: "error", signal: AbortSignal.timeout(15000),
      body: JSON.stringify({ member_id: member, pack_id: input.productID, store_environment: environment,
        apple_transaction: delivery ? input.transactionID : null }),
    });
    if (!ack.ok) return reply(409, { message: "Wallet unavailable." });
    return reply(200, await ack.json());
  } catch {
    return reply(503, { message: "Coin purchases are temporarily unavailable." });
  }
});
