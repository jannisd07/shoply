// Contract tests for POST /functions/v1/delete-account (package F9): every row
// of the response table, the order auth -> body -> reauth -> Apple exchange ->
// RPC -> storage -> Apple revoke, storage chunks and retries, and log hygiene.
// Everything outside the handler is injected; no network.

import { assertEquals } from "@std/assert";

import { type AuthClientFactory, getUserId } from "../_shared/auth.ts";
import { type AppleIdentityClaims, AppleTokenError, type AppleTokens } from "./apple.ts";
import { type AuthUser, createHandler, FRESH_WINDOW_MS, FUTURE_SKEW_MS, STORAGE_CHUNK } from "./handler.ts";

const NOW = new Date("2026-11-28T12:00:00Z");
const NOW_S = NOW.getTime() / 1000;
// Distinctive values: none of them may ever show up in a log line.
const UID = "5f1c2d3e-7a8b-4c9d-8e0f-1a2b3c4d5e6f";
const APPLE_SUB = "001234.5f1c2d3eapplesub.0042";
const EMAIL = "person.secret@example.com";
const IDENTITY_TOKEN = "eyJhbGciOiJSUzI1NiJ9.identity-token-secret.sig";
const AUTH_CODE = "c0de-secret-authorization-code";
const REFRESH = "r-secret-refresh-token";
const ACCESS = "a-secret-access-token";
const JWT = "good-jwt-secret";

function msAgo(ms: number): string {
  return new Date(NOW.getTime() - ms).toISOString();
}

function appleUser(lastSignIn = msAgo(30 * 60_000)) {
  return {
    email: EMAIL,
    last_sign_in_at: lastSignIn,
    identities: [{ provider: "apple", id: APPLE_SUB, identity_data: { sub: APPLE_SUB, email: EMAIL } }],
  };
}

function googleUser(lastSignIn = msAgo(60_000)) {
  return {
    email: EMAIL,
    last_sign_in_at: lastSignIn,
    identities: [{ provider: "google", id: "google-1", identity_data: { sub: "google-1", email: EMAIL } }],
  };
}

const DELETED = {
  storage: [
    { bucket: "meal-photos", name: `${UID}/meal_1.jpg` },
    { bucket: "profile-pictures", name: `${UID}/avatar_1.jpg` },
    { bucket: "recipe-images", name: `recipes/${UID}/cake.jpg` },
  ],
  lists_deleted: 1,
  lists_handed_over: 1,
  lists_left: 2,
  recipes_deleted: 3,
  trips_deleted: 4,
};

/** null: Apple secrets not set. */
type AppleTokensOption = null | { exchange?: AppleTokens | Error; revokeFails?: boolean };

interface HarnessOptions {
  auth?: "ok" | "rejected" | "anonymous" | "down";
  /** The admin lookup's answer; "fail" rejects. */
  user?: AuthUser | null | "fail";
  /** What the identity token verifies to, or the error it throws. */
  appleClaims?: AppleIdentityClaims | Error;
  appleTokens?: AppleTokensOption;
  rpc?: { data?: unknown; error?: unknown } | Error;
  /** True makes that storage call fail; attempt counts per chunk from 1. */
  storageFails?: (bucket: string, paths: string[], attempt: number) => boolean;
}

function harness(opts: HarnessOptions = {}) {
  const events: string[] = [];
  const logs: string[] = [];
  const rpcCalls: Array<{ fn: string; args: Record<string, unknown> }> = [];
  const storageCalls: Array<{ bucket: string; paths: string[] }> = [];
  const lookups: string[] = [];
  const verifies: Array<{ token: string; now: Date }> = [];
  const exchanges: string[] = [];
  const revokes: Array<{ token: string; hint: string }> = [];
  const attempts = new Map<string, number>();

  const authFactory: AuthClientFactory = (_url, _key, options) => {
    events.push("auth");
    const auth = options.global.headers.Authorization === `Bearer ${JWT}` ? opts.auth ?? "ok" : "rejected";
    const results = {
      ok: { data: { user: { id: UID } }, error: null },
      anonymous: { data: { user: { id: UID, is_anonymous: true } }, error: null },
      rejected: { data: { user: null }, error: { name: "AuthApiError", status: 401 } },
      down: { data: { user: null }, error: { name: "AuthRetryableFetchError" } },
    };
    return { auth: { getUser: () => Promise.resolve(results[auth]) } };
  };

  const appleSecrets: AppleTokensOption = opts.appleTokens === undefined ? {} : opts.appleTokens;
  const handle = createHandler({
    authenticate: (req) => getUserId(req, { url: "http://supabase.test", anonKey: "anon", createClient: authFactory }),
    getAuthUser: (userId) => {
      events.push("lookup");
      lookups.push(userId);
      if (opts.user === "fail") return Promise.reject(new Error(`lookup of ${UID} failed`));
      return Promise.resolve(opts.user === undefined ? appleUser() : opts.user);
    },
    verifyAppleIdentityToken: (token, now) => {
      events.push("verify");
      verifies.push({ token, now });
      const claims = opts.appleClaims ?? { sub: APPLE_SUB, iat: NOW_S - 30 };
      return claims instanceof Error ? Promise.reject(claims) : Promise.resolve(claims);
    },
    appleTokens: appleSecrets === null ? null : {
      exchangeCode: (code) => {
        events.push("exchange");
        exchanges.push(code);
        const result = appleSecrets.exchange ?? { refreshToken: REFRESH, accessToken: ACCESS };
        return result instanceof Error ? Promise.reject(result) : Promise.resolve(result);
      },
      revokeToken: (token, hint) => {
        events.push(`revoke:${hint}`);
        revokes.push({ token, hint });
        return appleSecrets.revokeFails
          ? Promise.reject(new Error(`revoke of ${token} failed`))
          : Promise.resolve();
      },
    },
    rpc: (fn, args) => {
      events.push("rpc");
      rpcCalls.push({ fn, args });
      const answer = opts.rpc ?? { data: DELETED, error: null };
      if (answer instanceof Error) return Promise.reject(answer);
      return Promise.resolve({ data: answer.data ?? null, error: answer.error ?? null });
    },
    removeStorage: (bucket, paths) => {
      events.push(`storage:${bucket}:${paths.length}`);
      storageCalls.push({ bucket, paths });
      const key = `${bucket}|${paths[0]}`;
      const attempt = (attempts.get(key) ?? 0) + 1;
      attempts.set(key, attempt);
      return opts.storageFails?.(bucket, paths, attempt)
        ? Promise.reject(new Error(`could not remove ${paths.join(",")}`))
        : Promise.resolve();
    },
    now: () => NOW,
    log: (line) => logs.push(line),
  });
  return { handle, events, logs, rpcCalls, storageCalls, lookups, verifies, exchanges, revokes };
}

function post(body: unknown, authorization: string | null = `Bearer ${JWT}`): Request {
  const headers = new Headers({ "content-type": "application/json" });
  if (authorization !== null) headers.set("Authorization", authorization);
  return new Request("http://localhost/functions/v1/delete-account", {
    method: "POST",
    headers,
    body: typeof body === "string" ? body : JSON.stringify(body),
  });
}

const APPLE_BODY = { method: "apple", apple_identity_token: IDENTITY_TOKEN, apple_authorization_code: AUTH_CODE };

async function bodyOf(res: Response): Promise<Record<string, unknown>> {
  assertEquals(res.headers.get("content-type"), "application/json");
  assertEquals(res.headers.get("access-control-allow-origin"), "*");
  return await res.json();
}

async function assertFailure(res: Response, status: number, error: string) {
  assertEquals(res.status, status);
  assertEquals(await bodyOf(res), { ok: false, error });
}

async function assertDeleted(res: Response) {
  assertEquals(res.status, 200);
  assertEquals(await bodyOf(res), { ok: true });
}

// --- 405 and OPTIONS ---

Deno.test("OPTIONS answers the CORS preflight without auth", async () => {
  const h = harness();
  const res = await h.handle(new Request("http://localhost/functions/v1/delete-account", { method: "OPTIONS" }));
  assertEquals(res.status, 200);
  assertEquals(res.headers.get("access-control-allow-methods"), "POST, OPTIONS");
  await res.body?.cancel();
  assertEquals(h.events, []);
});

Deno.test("405 method_not_allowed for anything but POST, before auth", async () => {
  for (const method of ["GET", "PUT", "PATCH", "DELETE"]) {
    const h = harness();
    const res = await h.handle(
      new Request("http://localhost/functions/v1/delete-account", {
        method,
        headers: { Authorization: `Bearer ${JWT}` },
      }),
    );
    assertEquals(res.headers.get("allow"), "POST, OPTIONS", method);
    await assertFailure(res, 405, "method_not_allowed");
    assertEquals(h.events, [], method);
  }
});

// --- 401 ---

Deno.test("401 unauthorized without a bearer token: no auth lookup, nothing deleted", async () => {
  const h = harness();
  await assertFailure(await h.handle(post({ method: "google" }, null)), 401, "unauthorized");
  assertEquals(h.events, []);
});

Deno.test("401 unauthorized for a rejected JWT, before the body is read", async () => {
  const h = harness();
  await assertFailure(await h.handle(post("{not json", "Bearer expired")), 401, "unauthorized");
  assertEquals(h.events, ["auth"]);
});

Deno.test("401 unauthorized for an anonymous user", async () => {
  const h = harness({ auth: "anonymous" });
  await assertFailure(await h.handle(post({ method: "google" })), 401, "unauthorized");
  assertEquals(h.events, ["auth"]);
});

Deno.test("401 unauthorized when the token's account no longer exists", async () => {
  const h = harness({ user: null });
  await assertFailure(await h.handle(post({ method: "google" })), 401, "unauthorized");
  assertEquals(h.rpcCalls, []);
});

// --- 400 ---

Deno.test("400 bad_request for a body that is not a JSON object", async () => {
  for (const body of ["{nope", "", "[]", "null", '"google"', "42"]) {
    const h = harness();
    await assertFailure(await h.handle(post(body)), 400, "bad_request");
    assertEquals(h.events, ["auth"], JSON.stringify(body));
  }
});

Deno.test("400 bad_request for a missing or unknown method, also inherited object keys", async () => {
  const bodies: unknown[] = [
    {},
    { method: null },
    { method: 5 },
    { method: "" },
    { method: "Apple" },
    { method: "password" },
    { method: "__proto__" },
    { method: "toString" },
    { method: "constructor" },
  ];
  for (const body of bodies) {
    const h = harness();
    await assertFailure(await h.handle(post(body)), 400, "bad_request");
    assertEquals(h.events, ["auth"], JSON.stringify(body));
  }
});

Deno.test("400 bad_request for apple without a usable identity token or with a non-string code", async () => {
  const bodies: unknown[] = [
    { method: "apple" },
    { method: "apple", apple_identity_token: "" },
    { method: "apple", apple_identity_token: 42 },
    { method: "apple", apple_identity_token: null, apple_authorization_code: AUTH_CODE },
    { method: "apple", apple_identity_token: IDENTITY_TOKEN, apple_authorization_code: 42 },
    { method: "apple", apple_identity_token: IDENTITY_TOKEN, apple_authorization_code: { code: AUTH_CODE } },
  ];
  for (const body of bodies) {
    const h = harness();
    await assertFailure(await h.handle(post(body)), 400, "bad_request");
    assertEquals(h.events, ["auth"], JSON.stringify(body));
  }
});

Deno.test("400 bad_request for a body over 64 KB, declared or streamed; just under passes", async () => {
  const declared = harness();
  const req = new Request("http://localhost/functions/v1/delete-account", {
    method: "POST",
    headers: { Authorization: `Bearer ${JWT}`, "content-length": String(64 * 1024 + 1) },
    body: JSON.stringify({ method: "google" }),
  });
  await assertFailure(await declared.handle(req), 400, "bad_request");
  assertEquals(declared.rpcCalls, []);

  const streamed = harness({ user: googleUser() });
  await assertFailure(
    await streamed.handle(post({ method: "google", pad: "x".repeat(64 * 1024) })),
    400,
    "bad_request",
  );
  assertEquals(streamed.rpcCalls, []);

  const under = harness({ user: googleUser() });
  await assertDeleted(await under.handle(post({ method: "google", pad: "x".repeat(60 * 1024) })));
});

// --- 403 google / email ---

Deno.test("403 reauth_required when the last sign-in is too old, missing or unreadable", async () => {
  const lastSignIns: Array<string | null | undefined> = [
    msAgo(FRESH_WINDOW_MS + 1000),
    msAgo(24 * 60 * 60_000),
    null,
    undefined,
    "yesterday",
    msAgo(-(FUTURE_SKEW_MS + 1000)),
  ];
  for (const method of ["google", "email"]) {
    for (const lastSignIn of lastSignIns) {
      const h = harness({ user: { last_sign_in_at: lastSignIn, identities: [] } });
      await assertFailure(await h.handle(post({ method })), 403, "reauth_required");
      assertEquals(h.rpcCalls, [], `${method} ${lastSignIn}`);
      assertEquals(h.storageCalls, []);
    }
  }
});

Deno.test("200 for google/email inside the window, at its edge, and within the future skew", async () => {
  const lastSignIns = [
    msAgo(0),
    msAgo(9 * 60_000),
    msAgo(FRESH_WINDOW_MS),
    msAgo(-(FUTURE_SKEW_MS - 1000)),
    // GoTrue writes microseconds.
    "2026-11-28T11:58:00.123456Z",
  ];
  for (const method of ["google", "email"]) {
    for (const lastSignIn of lastSignIns) {
      const h = harness({ user: { last_sign_in_at: lastSignIn, identities: [] } });
      await assertDeleted(await h.handle(post({ method })));
      assertEquals(h.rpcCalls.length, 1, `${method} ${lastSignIn}`);
    }
  }
});

Deno.test("any fresh sign-in counts for google/email, whatever the account's provider", async () => {
  // An email-code confirmation on a Google account, and a Google one on an Apple account.
  const email = harness({ user: googleUser(msAgo(60_000)) });
  await assertDeleted(await email.handle(post({ method: "email" })));
  const google = harness({ user: appleUser(msAgo(60_000)) });
  await assertDeleted(await google.handle(post({ method: "google", apple_identity_token: 5 })));
  assertEquals(google.verifies, []);
  assertEquals(google.exchanges, []);
});

// --- 403 apple ---

Deno.test("403 reauth_required for apple on an account without Apple identity, token not even checked", async () => {
  for (const user of [googleUser(), { last_sign_in_at: msAgo(0), identities: null }, { last_sign_in_at: msAgo(0) }]) {
    const h = harness({ user });
    await assertFailure(await h.handle(post(APPLE_BODY)), 403, "reauth_required");
    assertEquals(h.verifies, []);
    assertEquals(h.exchanges, []);
    assertEquals(h.rpcCalls, []);
  }
});

Deno.test("403 reauth_required for an invalid Apple identity token: no exchange, no RPC", async () => {
  for (const error of [new AppleTokenError("invalid"), new Error("anything else")]) {
    const h = harness({ appleClaims: error });
    await assertFailure(await h.handle(post(APPLE_BODY)), 403, "reauth_required");
    assertEquals(h.verifies, [{ token: IDENTITY_TOKEN, now: NOW }]);
    assertEquals(h.exchanges, []);
    assertEquals(h.rpcCalls, []);
  }
});

Deno.test("403 reauth_required when the Apple token belongs to another Apple id", async () => {
  const h = harness({ appleClaims: { sub: "000999.someone-else.0001", iat: NOW_S - 30 } });
  await assertFailure(await h.handle(post(APPLE_BODY)), 403, "reauth_required");
  assertEquals(h.exchanges, []);
  assertEquals(h.rpcCalls, []);
});

Deno.test("403 reauth_required when the Apple token is older than 10 minutes or from the future", async () => {
  for (const iat of [NOW_S - 601, NOW_S - 3600, NOW_S + 61]) {
    const h = harness({ appleClaims: { sub: APPLE_SUB, iat } });
    await assertFailure(await h.handle(post(APPLE_BODY)), 403, "reauth_required");
    assertEquals(h.rpcCalls, [], String(iat));
  }
});

Deno.test("200 for apple at the window's edges; the Supabase sign-in time does not matter", async () => {
  for (const iat of [NOW_S, NOW_S - 600, NOW_S + 59]) {
    // The account last signed in to Supabase days ago: only the Apple token counts.
    const h = harness({ user: appleUser(msAgo(3 * 24 * 60 * 60_000)), appleClaims: { sub: APPLE_SUB, iat } });
    await assertDeleted(await h.handle(post(APPLE_BODY)));
    assertEquals(h.rpcCalls.length, 1, String(iat));
  }
});

Deno.test("the account's Apple id falls back to the identity id when identity_data has no sub", async () => {
  const variants: Array<Record<string, unknown> | undefined> = [undefined, {}, { sub: 17 }, { sub: "" }];
  for (const identity_data of variants) {
    const identities = [{ provider: "apple", id: APPLE_SUB, identity_data }];
    const h = harness({ user: { last_sign_in_at: null, identities } });
    await assertDeleted(await h.handle(post(APPLE_BODY)));
  }
});

// --- 500 ---

Deno.test("500 delete_failed when the auth server is down", async () => {
  const h = harness({ auth: "down" });
  await assertFailure(await h.handle(post({ method: "google" })), 500, "delete_failed");
  assertEquals(h.events, ["auth"]);
});

Deno.test("500 delete_failed when the user lookup fails: nothing deleted", async () => {
  const h = harness({ user: "fail" });
  await assertFailure(await h.handle(post({ method: "google" })), 500, "delete_failed");
  assertEquals(h.lookups, [UID]);
  assertEquals(h.rpcCalls, []);
});

Deno.test("500 delete_failed when Apple's keys cannot be loaded: no exchange, no RPC", async () => {
  const h = harness({ appleClaims: new AppleTokenError("unavailable") });
  await assertFailure(await h.handle(post(APPLE_BODY)), 500, "delete_failed");
  assertEquals(h.exchanges, []);
  assertEquals(h.rpcCalls, []);
});

Deno.test("500 delete_failed when the RPC returns an error or rejects: no storage, no revoke", async () => {
  const failures = [{ error: { message: `delete of ${UID} failed`, code: "P0001" } }, new Error(`timeout for ${UID}`)];
  for (const rpc of failures) {
    const h = harness({ rpc });
    await assertFailure(await h.handle(post(APPLE_BODY)), 500, "delete_failed");
    assertEquals(h.events, ["auth", "lookup", "verify", "exchange", "rpc"]);
    assertEquals(h.storageCalls, []);
    assertEquals(h.revokes, []);
  }
});

// --- 200 and the order of steps ---

Deno.test("200 apple: auth, lookup, verify, exchange, RPC, storage per bucket, then revoke", async () => {
  const h = harness();
  await assertDeleted(await h.handle(post(APPLE_BODY)));
  assertEquals(h.events, [
    "auth",
    "lookup",
    "verify",
    "exchange",
    "rpc",
    "storage:meal-photos:1",
    "storage:profile-pictures:1",
    "storage:recipe-images:1",
    "revoke:refresh_token",
  ]);
  assertEquals(h.lookups, [UID]);
  assertEquals(h.exchanges, [AUTH_CODE]);
  assertEquals(h.rpcCalls, [{ fn: "delete_account", args: { p_user_id: UID } }]);
  assertEquals(h.storageCalls, [
    { bucket: "meal-photos", paths: [`${UID}/meal_1.jpg`] },
    { bucket: "profile-pictures", paths: [`${UID}/avatar_1.jpg`] },
    { bucket: "recipe-images", paths: [`recipes/${UID}/cake.jpg`] },
  ]);
  assertEquals(h.revokes, [{ token: REFRESH, hint: "refresh_token" }]);
});

Deno.test("200 google: no Apple step at all", async () => {
  const h = harness({ user: googleUser() });
  await assertDeleted(await h.handle(post({ method: "google" })));
  assertEquals(h.events, [
    "auth",
    "lookup",
    "rpc",
    "storage:meal-photos:1",
    "storage:profile-pictures:1",
    "storage:recipe-images:1",
  ]);
  assertEquals(h.verifies, []);
  assertEquals(h.exchanges, []);
  assertEquals(h.revokes, []);
});

Deno.test("revoke falls back to the access token when Apple sent no refresh token", async () => {
  const h = harness({ appleTokens: { exchange: { accessToken: ACCESS } } });
  await assertDeleted(await h.handle(post(APPLE_BODY)));
  assertEquals(h.revokes, [{ token: ACCESS, hint: "access_token" }]);
});

Deno.test("a failed code exchange does not block the deletion; nothing is revoked", async () => {
  const h = harness({ appleTokens: { exchange: new Error(`invalid_grant for ${AUTH_CODE}`) } });
  await assertDeleted(await h.handle(post(APPLE_BODY)));
  assertEquals(h.rpcCalls.length, 1);
  assertEquals(h.revokes, []);
  assertEquals(h.logs.includes("[delete-account] apple_exchange=failed"), true);
  assertEquals(h.logs.includes("[delete-account] apple_revoke=skipped reason=exchange_failed"), true);
});

Deno.test("an exchange without any token deletes and skips the revoke", async () => {
  const h = harness({ appleTokens: { exchange: {} } });
  await assertDeleted(await h.handle(post(APPLE_BODY)));
  assertEquals(h.revokes, []);
  assertEquals(h.logs.includes("[delete-account] apple_revoke=skipped reason=no_token"), true);
});

Deno.test("without the Apple secrets: no exchange, no revoke, apple_revoke=skipped", async () => {
  const h = harness({ appleTokens: null });
  await assertDeleted(await h.handle(post(APPLE_BODY)));
  assertEquals(h.events.includes("exchange"), false);
  assertEquals(h.revokes, []);
  assertEquals(h.rpcCalls.length, 1);
  assertEquals(h.logs.includes("[delete-account] apple_revoke=skipped reason=no_config"), true);
});

Deno.test("apple without an authorization code: deletes, no exchange, revoke skipped", async () => {
  for (const code of [undefined, null, ""]) {
    const h = harness();
    await assertDeleted(
      await h.handle(post({ method: "apple", apple_identity_token: IDENTITY_TOKEN, apple_authorization_code: code })),
    );
    assertEquals(h.exchanges, []);
    assertEquals(h.revokes, []);
    assertEquals(h.logs.includes("[delete-account] apple_revoke=skipped reason=no_code"), true);
  }
});

Deno.test("a failed revoke still answers 200", async () => {
  const h = harness({ appleTokens: { revokeFails: true } });
  await assertDeleted(await h.handle(post(APPLE_BODY)));
  assertEquals(h.revokes.length, 1);
  assertEquals(h.logs.includes("[delete-account] apple_revoke=failed"), true);
});

// --- storage ---

function names(prefix: string, count: number): string[] {
  return Array.from({ length: count }, (_, i) => `${prefix}/${String(i).padStart(3, "0")}.jpg`);
}

function storageResult(buckets: Record<string, string[]>) {
  return {
    ...DELETED,
    storage: Object.entries(buckets).flatMap(([bucket, list]) => list.map((name) => ({ bucket, name }))),
  };
}

Deno.test("storage goes per bucket in chunks of 100", async () => {
  const profile = names(UID, 250);
  const meals = names(UID, 3);
  const h = harness({
    user: googleUser(),
    rpc: { data: storageResult({ "meal-photos": meals, "profile-pictures": profile }) },
  });
  await assertDeleted(await h.handle(post({ method: "google" })));
  assertEquals(STORAGE_CHUNK, 100);
  assertEquals(h.storageCalls, [
    { bucket: "meal-photos", paths: meals },
    { bucket: "profile-pictures", paths: profile.slice(0, 100) },
    { bucket: "profile-pictures", paths: profile.slice(100, 200) },
    { bucket: "profile-pictures", paths: profile.slice(200) },
  ]);
  assertEquals(h.logs.includes("[delete-account] storage objects=253 leftover=0"), true);
});

Deno.test("a failed chunk is retried once; a second failure counts as leftover, the rest goes on", async () => {
  const profile = names(UID, 250);
  const onceFailing = harness({
    user: googleUser(),
    rpc: { data: storageResult({ "profile-pictures": profile }) },
    storageFails: (_bucket, paths, attempt) => paths[0] === profile[100] && attempt === 1,
  });
  await assertDeleted(await onceFailing.handle(post({ method: "google" })));
  assertEquals(onceFailing.storageCalls.map((c) => c.paths[0]), [profile[0], profile[100], profile[100], profile[200]]);
  assertEquals(onceFailing.logs.includes("[delete-account] storage objects=250 leftover=0"), true);

  const alwaysFailing = harness({
    user: googleUser(),
    rpc: { data: storageResult({ "profile-pictures": profile }) },
    storageFails: (_bucket, paths) => paths[0] === profile[100],
  });
  await assertDeleted(await alwaysFailing.handle(post({ method: "google" })));
  // Exactly one retry, then the next chunk.
  assertEquals(alwaysFailing.storageCalls.map((c) => c.paths[0]), [
    profile[0],
    profile[100],
    profile[100],
    profile[200],
  ]);
  assertEquals(alwaysFailing.logs.includes("[delete-account] storage objects=250 leftover=100"), true);
});

Deno.test("storage that keeps failing everywhere still answers 200 and revokes", async () => {
  const h = harness({ storageFails: () => true });
  await assertDeleted(await h.handle(post(APPLE_BODY)));
  assertEquals(h.storageCalls.length, 6);
  assertEquals(h.logs.includes("[delete-account] storage objects=3 leftover=3"), true);
  assertEquals(h.revokes.length, 1);
  // Revoke comes after storage.
  assertEquals(h.events.at(-1), "revoke:refresh_token");
});

Deno.test("only the three listed buckets are touched; duplicates and broken entries are dropped", async () => {
  const data = {
    ...DELETED,
    storage: [
      { bucket: "list-backgrounds", name: "lists/shared.jpg" },
      { bucket: "profile-pictures", name: `${UID}/avatar_1.jpg` },
      { bucket: "profile-pictures", name: `${UID}/avatar_1.jpg` },
      { bucket: "profile-pictures", name: "" },
      { bucket: 5, name: "x" },
      "garbage",
      null,
    ],
  };
  const h = harness({ user: googleUser(), rpc: { data } });
  await assertDeleted(await h.handle(post({ method: "google" })));
  assertEquals(h.storageCalls, [{ bucket: "profile-pictures", paths: [`${UID}/avatar_1.jpg`] }]);
  assertEquals(h.logs.includes("[delete-account] storage objects=1 leftover=0 skipped=1"), true);
});

Deno.test("an RPC result without a storage list still answers 200", async () => {
  for (const data of [null, {}, { storage: "nope" }, []]) {
    const h = harness({ user: googleUser(), rpc: { data } });
    await assertDeleted(await h.handle(post({ method: "google" })));
    assertEquals(h.storageCalls, [], JSON.stringify(data));
    assertEquals(h.logs.includes("[delete-account] storage=unreadable"), true);
  }
});

Deno.test("an empty storage list removes nothing", async () => {
  const h = harness({ user: googleUser(), rpc: { data: { ...DELETED, storage: [] } } });
  await assertDeleted(await h.handle(post({ method: "google" })));
  assertEquals(h.storageCalls, []);
  assertEquals(h.logs.includes("[delete-account] storage objects=0 leftover=0"), true);
});

// --- logs ---

Deno.test("logs carry fixed words and counts only: no user id, email, token, code or path", async () => {
  const scenarios: Array<[HarnessOptions, unknown, string | null]> = [
    [{}, APPLE_BODY, `Bearer ${JWT}`],
    [{ storageFails: () => true, appleTokens: { revokeFails: true } }, APPLE_BODY, `Bearer ${JWT}`],
    [{ appleTokens: { exchange: new Error(`bad ${AUTH_CODE}`) } }, APPLE_BODY, `Bearer ${JWT}`],
    [{ appleClaims: new AppleTokenError("invalid") }, APPLE_BODY, `Bearer ${JWT}`],
    [{ appleClaims: { sub: "000999.other", iat: NOW_S } }, APPLE_BODY, `Bearer ${JWT}`],
    [{ appleClaims: new AppleTokenError("unavailable") }, APPLE_BODY, `Bearer ${JWT}`],
    [{ rpc: { error: { message: `no ${UID}` } } }, APPLE_BODY, `Bearer ${JWT}`],
    [{ rpc: new Error(`boom ${UID} ${EMAIL}`) }, { method: "google" }, `Bearer ${JWT}`],
    [{ user: "fail" }, { method: "email" }, `Bearer ${JWT}`],
    [{ user: googleUser(msAgo(FRESH_WINDOW_MS * 3)) }, { method: "google" }, `Bearer ${JWT}`],
    // Counts that are not numbers must not be echoed.
    [
      { user: googleUser(), rpc: { data: { ...DELETED, lists_deleted: UID, trips_deleted: EMAIL } } },
      { method: "google" },
      `Bearer ${JWT}`,
    ],
    [{}, { method: "apple", apple_identity_token: 1, apple_authorization_code: AUTH_CODE }, `Bearer ${JWT}`],
    [{}, APPLE_BODY, "Bearer some-other-secret-jwt"],
  ];
  const lines: string[] = [];
  const original = { log: console.log, warn: console.warn, error: console.error };
  const keep = (...args: unknown[]) => lines.push(args.map(String).join(" "));
  Object.assign(console, { log: keep, warn: keep, error: keep });
  try {
    for (const [opts, body, authorization] of scenarios) {
      const h = harness(opts);
      const res = await h.handle(post(body, authorization));
      await res.body?.cancel();
      lines.push(...h.logs);
    }
  } finally {
    Object.assign(console, original);
  }
  assertEquals(lines.length >= scenarios.length, true);
  const secrets = [
    UID,
    APPLE_SUB,
    "5f1c2d3e",
    EMAIL,
    IDENTITY_TOKEN,
    AUTH_CODE,
    REFRESH,
    ACCESS,
    JWT,
    "some-other-secret-jwt",
    "avatar",
    "meal_1",
    "cake",
    "000999",
  ];
  for (const line of lines) {
    assertEquals(line.startsWith("[delete-account] "), true, line);
    for (const secret of secrets) assertEquals(line.includes(secret), false, `${secret} in: ${line}`);
  }
  const echoed = "[delete-account] rpc=ok lists_deleted=? lists_handed_over=1 lists_left=2 recipes_deleted=3 " +
    "trips_deleted=?";
  assertEquals(lines.includes(echoed), true);
});

Deno.test("a successful run logs each step once, in order", async () => {
  const h = harness();
  await assertDeleted(await h.handle(post(APPLE_BODY)));
  assertEquals(h.logs, [
    "[delete-account] reauth=ok method=apple",
    "[delete-account] apple_exchange=ok",
    "[delete-account] rpc=ok lists_deleted=1 lists_handed_over=1 lists_left=2 recipes_deleted=3 trips_deleted=4",
    "[delete-account] storage objects=3 leftover=0",
    "[delete-account] apple_revoke=ok",
    "[delete-account] done status=200",
  ]);
});
