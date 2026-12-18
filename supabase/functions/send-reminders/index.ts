// Lil Dipper: send due reminder pushes (Web Push, no payload).
//
// Runs every 5 minutes (pg_cron + pg_net, see supabase/README.md). It asks the
// database which browser subscriptions have a reminder time in the current
// window; the SQL function marks them sent as it returns them, so repeated or
// unauthenticated calls can't cause duplicate notifications. Each push is
// empty: the service worker on the phone decides what the notification says.
//
// Secrets (Edge Functions -> Secrets): VAPID_PRIVATE_JWK, the JSON Web Key from
// supabase/.env.vapid. SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY are provided
// by the platform.

const SUBJECT = "mailto:noreply@lildipper.co.uk";
// Cron runs every 5 minutes; a 10 minute window means one missed or late run
// doesn't lose a reminder (each time of day is still sent only once).
const WINDOW_MINUTES = 10;
const TTL_SECONDS = 60 * 60; // a reminder older than an hour isn't worth showing

// Browsers' push services only (the database enforces the same list).
const PUSH_HOST = /^(fcm\.googleapis\.com|web\.push\.apple\.com|[a-z0-9-]+\.push\.services\.mozilla\.com|[a-z0-9-]+\.notify\.windows\.com)$/;

type Jwk = { kty: string; crv: string; d: string; x: string; y: string };

const b64url = (bytes: Uint8Array) =>
  btoa(String.fromCharCode(...bytes)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
const b64urlDecode = (s: string) =>
  Uint8Array.from(atob(s.replace(/-/g, "+").replace(/_/g, "/") + "===".slice((s.length + 3) % 4)), (c) =>
    c.charCodeAt(0)
  );
const utf8 = (s: string) => new TextEncoder().encode(s);

export async function vapidKeys(jwk: Jwk) {
  const key = await crypto.subtle.importKey(
    "jwk",
    { kty: "EC", crv: "P-256", d: jwk.d, x: jwk.x, y: jwk.y, ext: false },
    { name: "ECDSA", namedCurve: "P-256" },
    false,
    ["sign"],
  );
  // Uncompressed public point: 0x04 || X || Y.
  const pub = new Uint8Array(65);
  pub[0] = 4;
  pub.set(b64urlDecode(jwk.x), 1);
  pub.set(b64urlDecode(jwk.y), 33);
  return { key, publicKey: b64url(pub) };
}

/// RFC 8292 VAPID JWT (ES256) for the push service's origin.
export async function vapidJwt(key: CryptoKey, audience: string, now = Date.now()) {
  const header = b64url(utf8(JSON.stringify({ typ: "JWT", alg: "ES256" })));
  const claims = b64url(utf8(JSON.stringify({
    aud: audience,
    exp: Math.floor(now / 1000) + 12 * 60 * 60,
    sub: SUBJECT,
  })));
  const input = `${header}.${claims}`;
  const sig = new Uint8Array(
    await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, key, utf8(input)),
  );
  return `${input}.${b64url(sig)}`;
}

/// One empty push. Returns the push service's HTTP status.
export async function sendEmptyPush(endpoint: string, key: CryptoKey, publicKey: string) {
  const url = new URL(endpoint);
  if (url.protocol !== "https:" || !PUSH_HOST.test(url.hostname)) throw new Error("not a push service");
  const jwt = await vapidJwt(key, url.origin);
  const r = await fetch(endpoint, {
    method: "POST",
    headers: {
      TTL: String(TTL_SECONDS),
      Urgency: "normal",
      Authorization: `vapid t=${jwt}, k=${publicKey}`,
      "Content-Length": "0",
    },
    redirect: "manual",
  });
  await r.body?.cancel();
  return r.status;
}

async function rpc(name: string, body: unknown) {
  const url = Deno.env.get("SUPABASE_URL")!;
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  const r = await fetch(`${url}/rest/v1/rpc/${name}`, {
    method: "POST",
    headers: {
      apikey: serviceKey,
      Authorization: `Bearer ${serviceKey}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify(body),
  });
  if (!r.ok) {
    await r.body?.cancel();
    throw new Error(`${name} failed with ${r.status}`); // no response body in logs
  }
  return r.status === 204 ? null : await r.json();
}

Deno.serve(async () => {
  try {
    await sendDue();
  } catch (e) {
    console.error(`send-reminders: ${(e as Error).message}`);
  }
  // Nothing for callers to learn: always an empty 204.
  return new Response(null, { status: 204 });
});

async function sendDue() {
  const jwk = JSON.parse(Deno.env.get("VAPID_PRIVATE_JWK") ?? "null") as Jwk | null;
  if (!jwk) throw new Error("VAPID_PRIVATE_JWK is not set");
  const { key, publicKey } = await vapidKeys(jwk);

  const due = (await rpc("claim_due_push_subscriptions", { window_minutes: WINDOW_MINUTES })) as {
    id: string;
    endpoint: string;
  }[];
  let sent = 0, dropped = 0, failed = 0;
  await Promise.all(due.map(async (s) => {
    try {
      const status = await sendEmptyPush(s.endpoint, key, publicKey);
      if (status === 404 || status === 410) {
        await rpc("drop_push_subscription", { sub: s.id });
        dropped++;
      } else if (status >= 200 && status < 300) {
        sent++;
      } else {
        failed++;
        console.error(`push failed with ${status}`); // no endpoint in logs
      }
    } catch (_) {
      failed++;
    }
  }));
  // Counts only: no endpoints or user ids in the logs.
  console.log(`send-reminders: due=${due.length} sent=${sent} dropped=${dropped} failed=${failed}`);
}
