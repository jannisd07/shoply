// Contract tests for POST /functions/v1/delete-account (package F9): every row
// of the response table, the order auth -> body -> reauth -> RPC -> 200 and
// then, in the background, Apple exchange -> revoke -> storage; storage chunks,
// retries and timeouts, and log hygiene. Everything outside the handler is
// injected; no network.

import { assertEquals } from "@std/assert";

import { type AuthClientFactory, getUserId } from "../_shared/auth.ts";
import { type AppleIdentityClaims, appleNonceHash, AppleTokenError, type AppleTokens } from "./apple.ts";
import { type AuthUser, createHandler, FRESH_WINDOW_MS, FUTURE_SKEW_MS, STORAGE_CHUNK } from "./handler.ts";
import { authenticateSession } from "./session.ts";

const NOW = new Date("2026-11-28T12:00:00Z");
const NOW_S = NOW.getTime() / 1000;
// Distinctive values: none of them may ever show up in a log line.
const UID = "5f1c2d3e-7a8b-4c9d-8e0f-1a2b3c4d5e6f";
const APPLE_SUB = "001234.5f1c2d3eapplesub.0042";
const EMAIL = "person.secret@example.com";
const IDENTITY_TOKEN = "eyJhbGciOiJSUzI1NiJ9.identity-token-secret.sig";
const NONCE = "raw-nonce-secret-Qx7";
const NONCE_HASH = await appleNonceHash(NONCE);
const AUTH_CODE = "c0de-secret-authorization-code";
const REFRESH = "r-secret-refresh-token";
const ACCESS = "a-secret-access-token";

function base64Url(value: unknown): string {
  return btoa(JSON.stringify(value)).replace(/=+$/, "").replace(/\+/g, "-").replace(/\//g, "_");
}

/** A Supabase-shaped access token; the fake auth server accepts the "sig-ok" signature. */
function sessionJwt(amr: unknown, sub = UID): string {
  return `${base64Url({ alg: "HS256", typ: "JWT" })}.${base64Url({ sub, role: "authenticated", amr })}.sig-ok`;
}

function bearer(amr: unknown): string {
  return `Bearer ${sessionJwt(amr)}`;
}

/** A session signed in a minute ago with Google. */
const JWT = sessionJwt([{ method: "oauth", timestamp: NOW_S - 60 }]);
const STALE_AMR = [{ method: "oauth", timestamp: NOW_S - 3600 }];

function msAgo(ms: number): string {
  return new Date(NOW.getTime() - ms).toISOString();
}

/** Lookups still carry last_sign_in_at: the handler must ignore it. */
function appleUser(lastSignIn = msAgo(0)) {
  return {
    email: EMAIL,
    last_sign_in_at: lastSignIn,
    identities: [{ provider: "apple", id: APPLE_SUB, identity_data: { sub: APPLE_SUB, email: EMAIL } }],
  };
}

function googleUser(lastSignIn = msAgo(0)) {
  return {
    email: EMAIL,
    last_sign_in_at: lastSignIn,
    identities: [{ provider: "google", id: "google-1", identity_data: { sub: "google-1", email: EMAIL } }],
  };
}

function claims(overrides: Partial<AppleIdentityClaims> = {}): AppleIdentityClaims {
  return { sub: APPLE_SUB, iat: NOW_S - 30, nonce: NONCE_HASH, ...overrides };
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

/** null: Apple secrets not set. "hang": the call never answers. */
type AppleTokensOption = null | {
  exchange?: AppleTokens | Error | "hang";
  revoke?: "fail" | "hang";
};

interface HarnessOptions {
  auth?: "ok" | "rejected" | "anonymous" | "down";
  /** The admin lookup's answer; "fail" rejects. */
  user?: AuthUser | null | "fail";
  /** What the identity token verifies to, or the error it throws. */
  appleClaims?: AppleIdentityClaims | Error;
  appleTokens?: AppleTokensOption;
  rpc?: { data?: unknown; error?: unknown } | Error;
  /** "fail" rejects, "hang" never answers; attempt counts per chunk from 1. */
  storage?: (bucket: string, paths: string[], attempt: number) => "ok" | "fail" | "hang";
  stepTimeoutMs?: number;
  backgroundThrows?: boolean;
}

const never = <T>() => new Promise<T>(() => {});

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
  const tasks: Promise<void>[] = [];
  const state = { cleanupDone: false };

  const authFactory: AuthClientFactory = (_url, _key, options) => {
    events.push("auth");
    const signed = options.global.headers.Authorization.endsWith(".sig-ok");
    const auth = signed ? opts.auth ?? "ok" : "rejected";
    const results = {
      ok: { data: { user: { id: UID } }, error: null },
      anonymous: { data: { user: { id: UID, is_anonymous: true } }, error: null },
      rejected: { data: { user: null }, error: { name: "AuthApiError", status: 401 } },
      down: { data: { user: null }, error: { name: "AuthRetryableFetchError" } },
    };
    return { auth: { getUser: () => Promise.resolve(results[auth]) } };
  };

  const appleSecrets: AppleTokensOption = opts.appleTokens === undefined ? {} : opts.appleTokens;
  const handler = createHandler({
    authenticate: (req) =>
      authenticateSession(
        req,
        (r) => getUserId(r, { url: "http://supabase.test", anonKey: "anon", createClient: authFactory }),
      ),
    getAuthUser: (userId) => {
      events.push("lookup");
      lookups.push(userId);
      if (opts.user === "fail") return Promise.reject(new Error(`lookup of ${UID} failed`));
      return Promise.resolve(opts.user === undefined ? appleUser() : opts.user);
    },
    verifyAppleIdentityToken: (token, now) => {
      events.push("verify");
      verifies.push({ token, now });
      const verified = opts.appleClaims ?? claims();
      return verified instanceof Error ? Promise.reject(verified) : Promise.resolve(verified);
    },
    appleTokens: appleSecrets === null ? null : {
      exchangeCode: (code) => {
        events.push("exchange");
        exchanges.push(code);
        const result = appleSecrets.exchange ?? { refreshToken: REFRESH, accessToken: ACCESS };
        if (result === "hang") return never<AppleTokens>();
        return result instanceof Error ? Promise.reject(result) : Promise.resolve(result);
      },
      revokeToken: (token, hint) => {
        events.push(`revoke:${hint}`);
        revokes.push({ token, hint });
        if (appleSecrets.revoke === "hang") return never<void>();
        return appleSecrets.revoke === "fail"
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
      const outcome = opts.storage?.(bucket, paths, attempt) ?? "ok";
      if (outcome === "hang") return never<void>();
      return outcome === "fail" ? Promise.reject(new Error(`could not remove ${paths.join(",")}`)) : Promise.resolve();
    },
    background: (task) => {
      tasks.push(task.then(() => {
        state.cleanupDone = true;
      }));
      if (opts.backgroundThrows) throw new Error("waitUntil unavailable");
    },
    stepTimeoutMs: opts.stepTimeoutMs,
    now: () => NOW,
    log: (line) => logs.push(line),
  });

  /** Waits for every background clean-up the handler started. */
  const settled = async () => {
    await Promise.all(tasks);
  };
  /** The response plus the finished clean-up, so assertions see every step. */
  const handle = async (req: Request) => {
    const res = await handler(req);
    await settled();
    return res;
  };
  return {
    handle,
    raw: handler,
    settled,
    state,
    tasks,
    events,
    logs,
    rpcCalls,
    storageCalls,
    lookups,
    verifies,
    exchanges,
    revokes,
  };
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

const APPLE_BODY = {
  method: "apple",
  apple_identity_token: IDENTITY_TOKEN,
  apple_nonce: NONCE,
  apple_authorization_code: AUTH_CODE,
};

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

Deno.test("400 bad_request for apple without a usable identity token, nonce or code", async () => {
  const bodies: unknown[] = [
    { method: "apple" },
    { ...APPLE_BODY, apple_identity_token: undefined },
    { ...APPLE_BODY, apple_identity_token: "" },
    { ...APPLE_BODY, apple_identity_token: 42 },
    { ...APPLE_BODY, apple_identity_token: null },
    { ...APPLE_BODY, apple_nonce: undefined },
    { ...APPLE_BODY, apple_nonce: "" },
    { ...APPLE_BODY, apple_nonce: 42 },
    { ...APPLE_BODY, apple_nonce: null },
    { ...APPLE_BODY, apple_authorization_code: 42 },
    { ...APPLE_BODY, apple_authorization_code: { code: AUTH_CODE } },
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

// --- 403 google / email: the calling session decides ---

Deno.test("403 reauth_required when the session's sign-in is old, missing or only a refresh", async () => {
  const amrs: unknown[] = [
    [{ method: "oauth", timestamp: NOW_S - 601 }],
    [{ method: "otp", timestamp: NOW_S - 24 * 3600 }],
    undefined,
    null,
    [],
    "otp",
    [{ method: "token_refresh", timestamp: NOW_S }],
    [{ method: "otp", timestamp: String(NOW_S) }],
    [{ method: "otp", timestamp: NOW_S + 61 }],
    [{ method: "password", timestamp: NOW_S - 3600 }, { method: "token_refresh", timestamp: NOW_S - 10 }],
  ];
  for (const method of ["google", "email"]) {
    for (const amr of amrs) {
      // The account signed in somewhere just now: that must not help this session.
      const h = harness({ user: googleUser(msAgo(0)) });
      await assertFailure(await h.handle(post({ method }, bearer(amr))), 403, "reauth_required");
      assertEquals(h.rpcCalls, [], `${method} ${JSON.stringify(amr)}`);
      assertEquals(h.storageCalls, []);
    }
  }
});

Deno.test("200 for google/email when the session signed in inside the window", async () => {
  const amrs: unknown[] = [
    [{ method: "oauth", timestamp: NOW_S }],
    [{ method: "otp", timestamp: NOW_S - 540 }],
    [{ method: "otp", timestamp: NOW_S - FRESH_WINDOW_MS / 1000 }],
    [{ method: "oauth", timestamp: NOW_S + FUTURE_SKEW_MS / 1000 - 1 }],
    // A new sign-in on an old session's device: the latest entry counts.
    [{ method: "password", timestamp: NOW_S - 24 * 3600 }, { method: "otp", timestamp: NOW_S - 30 }],
  ];
  for (const method of ["google", "email"]) {
    for (const amr of amrs) {
      // last_sign_in_at is three days old and does not matter either way.
      const h = harness({ user: googleUser(msAgo(3 * 24 * 3600_000)) });
      await assertDeleted(await h.handle(post({ method }, bearer(amr))));
      assertEquals(h.rpcCalls.length, 1, `${method} ${JSON.stringify(amr)}`);
    }
  }
});

Deno.test("a fresh account-wide last_sign_in_at does not stand in for a stale session", async () => {
  // An Apple account choosing email or google cannot skip the check that way.
  for (const method of ["email", "google"]) {
    const h = harness({ user: appleUser(msAgo(0)) });
    await assertFailure(await h.handle(post({ method }, bearer(STALE_AMR))), 403, "reauth_required");
    assertEquals(h.verifies, []);
    assertEquals(h.rpcCalls, []);
  }
  const refreshOnly = harness({ user: appleUser(msAgo(0)) });
  await assertFailure(
    await refreshOnly.handle(post({ method: "google" }, bearer([{ method: "token_refresh", timestamp: NOW_S }]))),
    403,
    "reauth_required",
  );
  assertEquals(refreshOnly.logs.includes("[delete-account] reauth=required reason=no_amr"), true);
});

Deno.test("a fresh session counts whatever the provider; Apple fields are ignored then", async () => {
  // An email code on a Google account, and Google on an Apple account.
  const email = harness({ user: googleUser(msAgo(3600_000)) });
  await assertDeleted(await email.handle(post({ method: "email" })));
  const google = harness({ user: appleUser(msAgo(3600_000)) });
  await assertDeleted(await google.handle(post({ method: "google", apple_identity_token: 5 })));
  assertEquals(google.verifies, []);
  assertEquals(google.exchanges, []);
});

Deno.test("a token whose payload names another user gives no sign-in time", async () => {
  const h = harness({ user: googleUser() });
  const foreign = `Bearer ${sessionJwt([{ method: "otp", timestamp: NOW_S }], "someone-else")}`;
  await assertFailure(await h.handle(post({ method: "google" }, foreign)), 403, "reauth_required");
  assertEquals(h.rpcCalls, []);
});

// --- 403 apple ---

Deno.test("403 reauth_required for apple on an account without Apple identity, token not even checked", async () => {
  const users: AuthUser[] = [googleUser(), { identities: null }, {}];
  for (const user of users) {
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
  const h = harness({ appleClaims: claims({ sub: "000999.someone-else.0001" }) });
  await assertFailure(await h.handle(post(APPLE_BODY)), 403, "reauth_required");
  assertEquals(h.exchanges, []);
  assertEquals(h.rpcCalls, []);
});

Deno.test("403 reauth_required when the token's nonce is not the hash of apple_nonce", async () => {
  const wrong = [null, await appleNonceHash("another-nonce"), NONCE, NONCE_HASH.toUpperCase()];
  for (const nonce of wrong) {
    const h = harness({ appleClaims: claims({ nonce }) });
    await assertFailure(await h.handle(post(APPLE_BODY)), 403, "reauth_required");
    assertEquals(h.rpcCalls, [], String(nonce));
    assertEquals(h.logs.includes("[delete-account] reauth=required reason=nonce_mismatch"), true);
  }
  // The same token sent with another raw nonce fails too.
  const replay = harness();
  await assertFailure(await replay.handle(post({ ...APPLE_BODY, apple_nonce: "guessed" })), 403, "reauth_required");
  assertEquals(replay.rpcCalls, []);
});

Deno.test("403 reauth_required when the Apple token is older than 10 minutes or from the future", async () => {
  for (const iat of [NOW_S - 601, NOW_S - 3600, NOW_S + 61]) {
    const h = harness({ appleClaims: claims({ iat }) });
    await assertFailure(await h.handle(post(APPLE_BODY)), 403, "reauth_required");
    assertEquals(h.rpcCalls, [], String(iat));
  }
});

Deno.test("200 for apple at the window's edges; the Supabase session's age does not matter", async () => {
  for (const iat of [NOW_S, NOW_S - 600, NOW_S + 59]) {
    // Apple re-confirmation starts no Supabase session: only the Apple token counts.
    const h = harness({ user: appleUser(msAgo(3 * 24 * 3600_000)), appleClaims: claims({ iat }) });
    await assertDeleted(await h.handle(post(APPLE_BODY, bearer(STALE_AMR))));
    assertEquals(h.rpcCalls.length, 1, String(iat));
  }
});

Deno.test("the account's Apple id falls back to the identity id when identity_data has no sub", async () => {
  const variants: Array<Record<string, unknown> | undefined> = [undefined, {}, { sub: 17 }, { sub: "" }];
  for (const identity_data of variants) {
    const h = harness({ user: { identities: [{ provider: "apple", id: APPLE_SUB, identity_data }] } });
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

Deno.test("500 delete_failed when the RPC fails: the Apple code stays unused, no storage, no revoke", async () => {
  const failures = [{ error: { message: `delete of ${UID} failed`, code: "P0001" } }, new Error(`timeout for ${UID}`)];
  for (const rpc of failures) {
    const h = harness({ rpc });
    await assertFailure(await h.handle(post(APPLE_BODY)), 500, "delete_failed");
    assertEquals(h.events, ["auth", "lookup", "verify", "rpc"]);
    assertEquals(h.exchanges, []);
    assertEquals(h.storageCalls, []);
    assertEquals(h.revokes, []);
    assertEquals(h.tasks, []);
  }
});

// --- 200 and the order of steps ---

Deno.test("200 apple: auth, lookup, verify, RPC, then exchange, revoke and storage per bucket", async () => {
  const h = harness();
  await assertDeleted(await h.handle(post(APPLE_BODY)));
  assertEquals(h.events, [
    "auth",
    "lookup",
    "verify",
    "rpc",
    "exchange",
    "revoke:refresh_token",
    "storage:meal-photos:1",
    "storage:profile-pictures:1",
    "storage:recipe-images:1",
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

// --- the clean-up runs behind the response ---

Deno.test("the 200 goes out before a clean-up that hangs; the clean-up still ends, by timeout, and logs", async () => {
  const h = harness({
    user: googleUser(),
    storage: () => "hang",
    stepTimeoutMs: 50,
  });
  const res = await h.raw(post({ method: "google" }));
  // The response is out while the first Storage call is still waiting.
  assertEquals(h.state.cleanupDone, false);
  assertEquals(h.tasks.length, 1);
  assertEquals(h.logs.includes("[delete-account] respond status=200"), true);
  assertEquals(h.logs.some((line) => line.includes("cleanup=done")), false);
  await assertDeleted(res);

  await h.settled();
  assertEquals(h.state.cleanupDone, true);
  // Three chunks, each tried twice, each timed out.
  assertEquals(h.storageCalls.length, 6);
  assertEquals(h.logs.includes("[delete-account] storage objects=3 leftover=3"), true);
  assertEquals(h.logs.at(-1), "[delete-account] cleanup=done");
});

Deno.test("Apple calls that hang time out; storage still runs", async () => {
  const exchange = harness({ appleTokens: { exchange: "hang" }, stepTimeoutMs: 20 });
  await assertDeleted(await exchange.handle(post(APPLE_BODY)));
  assertEquals(exchange.revokes, []);
  assertEquals(exchange.logs.includes("[delete-account] apple_exchange=failed"), true);
  assertEquals(exchange.storageCalls.length, 3);

  const revoke = harness({ appleTokens: { revoke: "hang" }, stepTimeoutMs: 20 });
  await assertDeleted(await revoke.handle(post(APPLE_BODY)));
  assertEquals(revoke.logs.includes("[delete-account] apple_revoke=failed"), true);
  assertEquals(revoke.storageCalls.length, 3);
});

Deno.test("a background hook that throws still answers 200 and the clean-up runs", async () => {
  const h = harness({ user: googleUser(), backgroundThrows: true });
  await assertDeleted(await h.handle(post({ method: "google" })));
  assertEquals(h.logs.includes("[delete-account] background=failed"), true);
  assertEquals(h.storageCalls.length, 3);
});

Deno.test("revoke falls back to the access token when Apple sent no refresh token", async () => {
  const h = harness({ appleTokens: { exchange: { accessToken: ACCESS } } });
  await assertDeleted(await h.handle(post(APPLE_BODY)));
  assertEquals(h.revokes, [{ token: ACCESS, hint: "access_token" }]);
});

Deno.test("a failed code exchange does not affect the deletion; nothing is revoked", async () => {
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
    await assertDeleted(await h.handle(post({ ...APPLE_BODY, apple_authorization_code: code })));
    assertEquals(h.exchanges, []);
    assertEquals(h.revokes, []);
    assertEquals(h.logs.includes("[delete-account] apple_revoke=skipped reason=no_code"), true);
  }
});

Deno.test("a failed revoke still answers 200", async () => {
  const h = harness({ appleTokens: { revoke: "fail" } });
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
    storage: (_bucket, paths, attempt) => paths[0] === profile[100] && attempt === 1 ? "fail" : "ok",
  });
  await assertDeleted(await onceFailing.handle(post({ method: "google" })));
  assertEquals(onceFailing.storageCalls.map((c) => c.paths[0]), [profile[0], profile[100], profile[100], profile[200]]);
  assertEquals(onceFailing.logs.includes("[delete-account] storage objects=250 leftover=0"), true);

  const alwaysFailing = harness({
    user: googleUser(),
    rpc: { data: storageResult({ "profile-pictures": profile }) },
    storage: (_bucket, paths) => paths[0] === profile[100] ? "fail" : "ok",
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

Deno.test("storage that keeps failing everywhere still answers 200, after the revoke", async () => {
  const h = harness({ storage: () => "fail" });
  await assertDeleted(await h.handle(post(APPLE_BODY)));
  assertEquals(h.storageCalls.length, 6);
  assertEquals(h.logs.includes("[delete-account] storage objects=3 leftover=3"), true);
  assertEquals(h.revokes.length, 1);
  assertEquals(h.events.indexOf("revoke:refresh_token") < h.events.indexOf("storage:meal-photos:1"), true);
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

Deno.test("logs carry fixed words and counts only: no user id, email, token, nonce, code or path", async () => {
  const fresh = `Bearer ${JWT}`;
  const scenarios: Array<[HarnessOptions, unknown, string | null]> = [
    [{}, APPLE_BODY, fresh],
    [{ storage: () => "fail", appleTokens: { revoke: "fail" } }, APPLE_BODY, fresh],
    [{ storage: () => "hang", appleTokens: { exchange: "hang" }, stepTimeoutMs: 5 }, APPLE_BODY, fresh],
    [{ appleTokens: { exchange: new Error(`bad ${AUTH_CODE}`) } }, APPLE_BODY, fresh],
    [{ appleClaims: new AppleTokenError("invalid") }, APPLE_BODY, fresh],
    [{ appleClaims: claims({ sub: "000999.other" }) }, APPLE_BODY, fresh],
    [{ appleClaims: claims({ nonce: NONCE }) }, APPLE_BODY, fresh],
    [{ appleClaims: new AppleTokenError("unavailable") }, APPLE_BODY, fresh],
    [{ rpc: { error: { message: `no ${UID}` } } }, APPLE_BODY, fresh],
    [{ rpc: new Error(`boom ${UID} ${EMAIL}`) }, { method: "google" }, fresh],
    [{ user: "fail" }, { method: "email" }, fresh],
    [{ user: googleUser() }, { method: "google" }, bearer(STALE_AMR)],
    [{ user: googleUser() }, { method: "google" }, bearer(undefined)],
    // Counts that are not numbers must not be echoed.
    [
      { user: googleUser(), rpc: { data: { ...DELETED, lists_deleted: UID, trips_deleted: EMAIL } } },
      { method: "google" },
      fresh,
    ],
    [{}, { ...APPLE_BODY, apple_identity_token: 1 }, fresh],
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
    NONCE,
    NONCE_HASH,
    AUTH_CODE,
    REFRESH,
    ACCESS,
    JWT,
    JWT.split(".")[1],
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
    "[delete-account] rpc=ok lists_deleted=1 lists_handed_over=1 lists_left=2 recipes_deleted=3 trips_deleted=4",
    "[delete-account] respond status=200",
    "[delete-account] apple_exchange=ok",
    "[delete-account] apple_revoke=ok",
    "[delete-account] storage objects=3 leftover=0",
    "[delete-account] cleanup=done",
  ]);
});
