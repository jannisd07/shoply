// Tests for fcm.ts: the FCM message shape (unchanged from before G8), error
// code parsing, the service-account JWT, the access-token cache and the send
// results. fetch is a fake; the RSA key is generated per run. No network.

import { assert, assertEquals, assertFalse, assertRejects } from "@std/assert";

import {
  buildFcmMessage,
  createFcmClient,
  DEFAULT_PROJECT_ID,
  FCM_SCOPE,
  FcmAuthError,
  fcmErrorCode,
  type FirebaseConfig,
  firebaseConfigFromEnv,
  OAUTH_URL,
} from "./fcm.ts";

const pair = await crypto.subtle.generateKey(
  { name: "RSASSA-PKCS1-v1_5", modulusLength: 2048, publicExponent: new Uint8Array([1, 0, 1]), hash: "SHA-256" },
  true,
  ["sign", "verify"],
) as CryptoKeyPair;
const pkcs8 = new Uint8Array(await crypto.subtle.exportKey("pkcs8", pair.privateKey));
const PEM = `-----BEGIN PRIVATE KEY-----\n${
  btoa(String.fromCharCode(...pkcs8)).match(/.{1,64}/g)!.join("\n")
}\n-----END PRIVATE KEY-----\n`;

const CONFIG: FirebaseConfig = { projectId: "demo-project", clientEmail: "push@demo.iam.gserviceaccount.com", privateKey: PEM };
const DEVICE = "fcm:device-token-SECRET";

interface Call {
  url: string;
  init: RequestInit;
}

function fakeFetch(answer: (call: Call, index: number) => Response | Promise<Response>) {
  const calls: Call[] = [];
  const fn = ((input: RequestInfo | URL, init?: RequestInit) => {
    const call = { url: String(input), init: init ?? {} };
    calls.push(call);
    return Promise.resolve(answer(call, calls.length - 1));
  }) as typeof fetch;
  return { fn, calls };
}

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { "content-type": "application/json" } });

function decodePart(part: string): Record<string, unknown> {
  const b64 = part.replace(/-/g, "+").replace(/_/g, "/");
  return JSON.parse(atob(b64 + "=".repeat((4 - (b64.length % 4)) % 4)));
}

function bytesOf(part: string): Uint8Array<ArrayBuffer> {
  const b64 = part.replace(/-/g, "+").replace(/_/g, "/");
  const binary = atob(b64 + "=".repeat((4 - (b64.length % 4)) % 4));
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
  return bytes;
}

Deno.test("the FCM message keeps the pre-G8 shape", () => {
  const notification = { title: "Milch", body: "wurde hinzugefügt" };
  assertEquals(buildFcmMessage(DEVICE, notification, { type: "item_added" }), {
    message: {
      token: DEVICE,
      notification,
      data: { type: "item_added" },
      apns: {
        headers: { "apns-priority": "10", "apns-push-type": "alert" },
        payload: {
          aps: { alert: notification, sound: "default", badge: 1, "content-available": 1, "mutable-content": 1 },
        },
      },
      android: {
        priority: "high",
        notification: { sound: "default", default_vibrate_timings: true, default_light_settings: true },
      },
    },
  });
});

Deno.test("fcmErrorCode reads the FcmError detail, then the status", () => {
  const unregistered = {
    error: {
      code: 404,
      message: "Requested entity was not found.",
      status: "NOT_FOUND",
      details: [
        { "@type": "type.googleapis.com/google.rpc.BadRequest" },
        { "@type": "type.googleapis.com/google.firebase.fcm.v1.FcmError", errorCode: "UNREGISTERED" },
      ],
    },
  };
  assertEquals(fcmErrorCode(unregistered), "UNREGISTERED");
  assertEquals(fcmErrorCode({ error: { code: 400, status: "INVALID_ARGUMENT" } }), "INVALID_ARGUMENT");
  assertEquals(fcmErrorCode({ error: { code: 500 } }), null);
  assertEquals(fcmErrorCode(null), null);
  assertEquals(fcmErrorCode("<html>"), null);
});

Deno.test("firebaseConfigFromEnv needs email and key, turns \\n into line breaks, defaults the project", () => {
  const env = (values: Record<string, string>) => (name: string) => values[name];
  assertEquals(firebaseConfigFromEnv(env({})), null);
  assertEquals(firebaseConfigFromEnv(env({ FIREBASE_CLIENT_EMAIL: "a@b" })), null);
  assertEquals(firebaseConfigFromEnv(env({ FIREBASE_PRIVATE_KEY: "k" })), null);
  assertEquals(
    firebaseConfigFromEnv(env({ FIREBASE_CLIENT_EMAIL: " a@b ", FIREBASE_PRIVATE_KEY: "line1\\nline2" })),
    { projectId: DEFAULT_PROJECT_ID, clientEmail: "a@b", privateKey: "line1\nline2" },
  );
  assertEquals(
    firebaseConfigFromEnv(env({ FIREBASE_CLIENT_EMAIL: "a@b", FIREBASE_PRIVATE_KEY: "k", FIREBASE_PROJECT_ID: "p" }))
      ?.projectId,
    "p",
  );
});

Deno.test("without secrets accessToken rejects with FcmAuthError and calls nothing", async () => {
  const fake = fakeFetch(() => json({}));
  const client = createFcmClient(null, { fetch: fake.fn });
  await assertRejects(() => client.accessToken(), FcmAuthError);
  assertEquals(fake.calls.length, 0);
});

Deno.test("accessToken signs an RS256 service-account JWT and caches the token until a minute before expiry", async () => {
  let nowMs = 1_800_000_000_000;
  const fake = fakeFetch((_, i) => json({ access_token: `ya29.token-${i}`, expires_in: 3600 }));
  const client = createFcmClient(CONFIG, { fetch: fake.fn, now: () => nowMs });

  const [a, b] = await Promise.all([client.accessToken(), client.accessToken()]);
  assertEquals([a, b], ["ya29.token-0", "ya29.token-0"]);
  assertEquals(fake.calls.length, 1, "parallel calls share one exchange");

  const call = fake.calls[0];
  assertEquals(call.url, OAUTH_URL);
  const form = new URLSearchParams(call.init.body as URLSearchParams);
  assertEquals(form.get("grant_type"), "urn:ietf:params:oauth:grant-type:jwt-bearer");
  const [header, payload, signature] = form.get("assertion")!.split(".");
  assertEquals(decodePart(header), { alg: "RS256", typ: "JWT" });
  const nowS = nowMs / 1000;
  assertEquals(decodePart(payload), {
    iss: CONFIG.clientEmail,
    sub: CONFIG.clientEmail,
    aud: OAUTH_URL,
    iat: nowS,
    exp: nowS + 3600,
    scope: FCM_SCOPE,
  });
  assert(
    await crypto.subtle.verify(
      "RSASSA-PKCS1-v1_5",
      pair.publicKey,
      bytesOf(signature),
      new TextEncoder().encode(`${header}.${payload}`),
    ),
    "signature verifies with the public key",
  );

  nowMs += 3500 * 1000;
  assertEquals(await client.accessToken(), "ya29.token-0");
  assertEquals(fake.calls.length, 1);

  nowMs += 60 * 1000;
  assertEquals(await client.accessToken(), "ya29.token-1");
  assertEquals(fake.calls.length, 2);
});

Deno.test("a failed exchange is an FcmAuthError without Google's text, and is retried next time", async () => {
  const fake = fakeFetch((_, i) =>
    i === 0
      ? json({ error: "invalid_grant", error_description: "Invalid JWT Signature for push@demo" }, 400)
      : json({ access_token: "ya29.ok", expires_in: 3600 })
  );
  const client = createFcmClient(CONFIG, { fetch: fake.fn });
  const err = await assertRejects(() => client.accessToken(), FcmAuthError);
  assertFalse(err.message.includes("push@demo"));
  assertFalse(err.message.includes("invalid_grant"));
  assertEquals(await client.accessToken(), "ya29.ok");
});

Deno.test("a network error or a bad key is an FcmAuthError", async () => {
  const down = createFcmClient(CONFIG, { fetch: (() => Promise.reject(new TypeError("dns"))) as typeof fetch });
  await assertRejects(() => down.accessToken(), FcmAuthError);
  const fake = fakeFetch(() => json({ access_token: "x" }));
  const badKey = createFcmClient({ ...CONFIG, privateKey: "-----BEGIN PRIVATE KEY-----\nAAAA\n-----END PRIVATE KEY-----" }, {
    fetch: fake.fn,
  });
  await assertRejects(() => badKey.accessToken(), FcmAuthError);
  assertEquals(fake.calls.length, 0);
});

Deno.test("send posts the message to the project's endpoint and reads FCM's answer", async () => {
  const fake = fakeFetch((_, i) => {
    if (i === 0) return json({ name: "projects/demo-project/messages/1" });
    if (i === 1) {
      return json({
        error: {
          code: 404,
          status: "NOT_FOUND",
          details: [{ "@type": "type.googleapis.com/google.firebase.fcm.v1.FcmError", errorCode: "UNREGISTERED" }],
        },
      }, 404);
    }
    return new Response("<html>bad gateway</html>", { status: 502 });
  });
  const client = createFcmClient(CONFIG, { fetch: fake.fn });
  const notification = { title: "t", body: "b" };

  assertEquals(await client.send("ya29.a", DEVICE, notification, { k: "v" }), { ok: true });
  assertEquals(fake.calls[0].url, "https://fcm.googleapis.com/v1/projects/demo-project/messages:send");
  const headers = new Headers(fake.calls[0].init.headers);
  assertEquals(headers.get("authorization"), "Bearer ya29.a");
  assertEquals(headers.get("content-type"), "application/json");
  assertEquals(JSON.parse(fake.calls[0].init.body as string), buildFcmMessage(DEVICE, notification, { k: "v" }));

  assertEquals(await client.send("ya29.a", DEVICE, notification, {}), { ok: false, status: 404, code: "UNREGISTERED" });
  assertEquals(await client.send("ya29.a", DEVICE, notification, {}), { ok: false, status: 502, code: null });
});

Deno.test("a 401 from FCM drops the cached access token", async () => {
  const fake = fakeFetch((call, i) => {
    if (call.url === OAUTH_URL) return json({ access_token: `ya29.token-${i}`, expires_in: 3600 });
    return json({ error: { code: 401, status: "UNAUTHENTICATED" } }, 401);
  });
  const client = createFcmClient(CONFIG, { fetch: fake.fn });
  const first = await client.accessToken();
  assertEquals(await client.send(first, DEVICE, {}, {}), { ok: false, status: 401, code: "UNAUTHENTICATED" });
  const second = await client.accessToken();
  assert(first !== second, "a new token after the 401");
});
