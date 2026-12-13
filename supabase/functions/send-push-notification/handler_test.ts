// Contract tests for POST /functions/v1/send-push-notification (package G8):
// both request forms, the permission rule (self, owner_id and list_members on
// either side), counting, token cleanup with its "still the same token"
// condition, cleaning of notification and data, the 500 paths, and log
// hygiene. Auth, database and FCM are fakes; no network.

import { assert, assertEquals, assertFalse } from "@std/assert";

import { FcmAuthError, type FcmSendResult, type PushData, type PushNotification } from "./fcm.ts";
import {
  buildRatingNotification,
  clampRating,
  createHandler,
  HOLDER_ROW_CAP,
  MAX_TOKEN_CHARS,
  type Db,
  type DbQuery,
  type DbResult,
  type DbTable,
  MAX_BODY_CHARS,
  MAX_DATA_KEYS,
  MAX_TITLE_CHARS,
  MAX_USER_IDS,
  raterName,
  RATING_WINDOW_MS,
  ratingLanguage,
} from "./handler.ts";

// --- Fixture: people, lists, tokens. Every value is distinctive, so a log line that leaks one is caught. ---

const CALLER = "11111111-1111-4111-8111-111111111111";
/** Member of L1, which the caller owns (caller via owner_id, partner via list_members). */
const MEMBER = "22222222-2222-4222-8222-222222222222";
/** Owner of L2, where the caller is a member (caller via list_members, partner via owner_id). */
const OWNER = "33333333-3333-4333-8333-333333333333";
/** Both are members of L4, owned by someone else. */
const CO_MEMBER = "44444444-4444-4444-8444-444444444444";
/** Member of L1 without a token. */
const NO_TOKEN = "55555555-5555-4555-8555-555555555555";
/** Member of L1 whose token FCM no longer knows. */
const DEAD = "66666666-6666-4666-8666-666666666666";
/** Member of L1 whose send FCM rejects as INVALID_ARGUMENT. */
const BAD = "77777777-7777-4777-8777-777777777777";
/** Owns L3, member of L5: nothing in common with the caller. */
const STRANGER = "88888888-8888-4888-8888-888888888888";
const L4_OWNER = "99999999-9999-4999-8999-999999999999";
/** Member of L1 without a users row. */
const GHOST = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa";
/** On no list, no users row. */
const UNKNOWN = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb";
/** Wrote RECIPE; shares no list with the caller. */
const AUTHOR = "dddddddd-dddd-4ddd-8ddd-dddddddddddd";

const L1 = "c0000001-0000-4000-8000-000000000001";
const L2 = "c0000002-0000-4000-8000-000000000002";
const L3 = "c0000003-0000-4000-8000-000000000003";
const L4 = "c0000004-0000-4000-8000-000000000004";
const L5 = "c0000005-0000-4000-8000-000000000005";
const RECIPE = "e0000001-0000-4000-8000-000000000001";
/** Written by the stranger. */
const RECIPE_2 = "e0000002-0000-4000-8000-000000000002";
/** Written by MEMBER, a list partner of the caller. */
const RECIPE_M = "e0000003-0000-4000-8000-000000000003";
const RATER_NAME = "Rita Rater-SECRET";
const RECIPE_NAME = "Apfelkuchen-SECRET";
const STARS5 = "⭐⭐⭐⭐⭐";

const NOW = new Date("2026-12-13T01:00:00Z");
/** PostgREST's timestamptz format, microseconds included. */
function minutesAgo(minutes: number): string {
  return new Date(NOW.getTime() - minutes * 60_000).toISOString().replace("Z", "123+00:00");
}

const T_CALLER = "fcm:caller-device-SECRET-aaa";
const T_MEMBER = "fcm:member-device-SECRET-bbb";
const T_OWNER = "fcm:owner-device-SECRET-ccc";
const T_CO_MEMBER = "fcm:co-member-device-SECRET-ddd";
const T_DEAD = "fcm:dead-device-SECRET-eee";
const T_BAD = "fcm:bad-device-SECRET-fff";
const T_STRANGER = "fcm:stranger-device-SECRET-ggg";
const T_NEW = "fcm:fresh-device-SECRET-hhh";
const T_AUTHOR = "fcm:author-device-SECRET-iii";

const JWT = "eyJhbGciOiJIUzI1NiJ9.caller-session-SECRET.sig";
const ACCESS_TOKEN = "ya29.google-access-SECRET";
const TITLE = "Titel-SECRET Einkauf";
const TEXT = "Text-SECRET Milch wurde hinzugefügt";
const DATA_VALUE = "data-value-SECRET";

const UNREGISTERED: FcmSendResult = { ok: false, status: 404, code: "UNREGISTERED" };
const INVALID_ARGUMENT: FcmSendResult = { ok: false, status: 400, code: "INVALID_ARGUMENT" };
const QUOTA: FcmSendResult = { ok: false, status: 429, code: "QUOTA_EXCEEDED" };

type Row = Record<string, unknown>;
type Tables = Record<string, Row[]>;

function fixture(): Tables {
  return {
    users: [
      { id: CALLER, fcm_token: T_CALLER, email: "caller@example.com", display_name: RATER_NAME, language: "de" },
      { id: MEMBER, fcm_token: T_MEMBER, display_name: "Mia", language: "de" },
      { id: OWNER, fcm_token: T_OWNER },
      { id: CO_MEMBER, fcm_token: T_CO_MEMBER },
      { id: NO_TOKEN, fcm_token: null },
      { id: DEAD, fcm_token: T_DEAD },
      { id: BAD, fcm_token: T_BAD },
      { id: STRANGER, fcm_token: T_STRANGER },
      { id: L4_OWNER, fcm_token: "" },
      { id: AUTHOR, fcm_token: T_AUTHOR, display_name: "Anna Autorin", language: "de" },
    ],
    shopping_lists: [
      { id: L1, owner_id: CALLER },
      { id: L2, owner_id: OWNER },
      { id: L3, owner_id: STRANGER },
      { id: L4, owner_id: L4_OWNER },
      { id: L5, owner_id: L4_OWNER },
    ],
    // No owner rows on purpose: owner_id alone must count.
    list_members: [
      { list_id: L1, user_id: MEMBER, role: "member" },
      { list_id: L1, user_id: NO_TOKEN, role: "member" },
      { list_id: L1, user_id: DEAD, role: "member" },
      { list_id: L1, user_id: BAD, role: "member" },
      { list_id: L1, user_id: GHOST, role: "member" },
      { list_id: L2, user_id: CALLER, role: "member" },
      { list_id: L4, user_id: CALLER, role: "member" },
      { list_id: L4, user_id: CO_MEMBER, role: "member" },
      { list_id: L5, user_id: STRANGER, role: "member" },
    ],
    recipes: [
      { id: RECIPE, author_id: AUTHOR, name: RECIPE_NAME },
      { id: RECIPE_2, author_id: STRANGER, name: "Suppe" },
      { id: RECIPE_M, author_id: MEMBER, name: "Linsensuppe" },
    ],
    // The caller rated RECIPE two minutes ago; the stranger rated it an hour ago.
    recipe_ratings: [
      { id: "f0000001-0000-4000-8000-000000000001", recipe_id: RECIPE, user_id: CALLER, rating: 5, created_at: minutesAgo(2) },
      { id: "f0000002-0000-4000-8000-000000000002", recipe_id: RECIPE, user_id: STRANGER, rating: 3, created_at: minutesAgo(60) },
      { id: "f0000003-0000-4000-8000-000000000003", recipe_id: RECIPE_M, user_id: CALLER, rating: 4, created_at: minutesAgo(1) },
    ],
    // Stage 1 creates it; tests that delete it play the time between owner steps (a) and (b).
    recipe_rating_pushes: [],
  };
}

// --- Fake PostgREST: eq/in filters, select with columns, update, insert with a unique key. ---

interface Filter {
  op: "eq" | "in";
  column: string;
  value: unknown;
}

interface Executed {
  table: string;
  op: "select" | "update" | "insert";
  columns?: string;
  /** select(..., { count: "exact" }) */
  countExact?: boolean;
  values?: Row;
  filters: Filter[];
}

class FakeDb implements Db {
  readonly tables: Tables;
  readonly executed: Executed[] = [];
  readonly failing = new Set<string>();
  /** Order of database calls and FCM sends (the harness adds "fcm:send"). */
  readonly events: string[] = [];
  /** Primary keys that answer an insert of an existing row with 23505. */
  readonly uniqueKeys: Record<string, string[]> = { recipe_rating_pushes: ["recipe_id", "rater_id"] };
  /** An error for one particular query (undefined: run it). */
  failWith?: (spec: Executed) => unknown;
  /** Runs right before an update (a write racing the cleanup). */
  beforeUpdate?: () => void;
  /** PostgREST's max-rows: a select returns at most this many rows (the exact count stays). */
  maxRows?: number;

  constructor(tables: Tables) {
    this.tables = tables;
  }

  from(table: string): DbTable {
    return {
      select: (columns, options) =>
        this.query({ table, op: "select", columns, countExact: options?.count === "exact", filters: [] }),
      update: (values) => this.query({ table, op: "update", values, filters: [] }),
      insert: (values) => this.query({ table, op: "insert", values, filters: [] }),
    };
  }

  inserts(): Executed[] {
    return this.executed.filter((q) => q.op === "insert");
  }

  user(id: string): Row | undefined {
    return this.tables.users.find((row) => row.id === id);
  }

  updates(): Executed[] {
    return this.executed.filter((q) => q.op === "update");
  }

  private query(spec: Executed): DbQuery {
    const query: DbQuery = {
      eq: (column, value) => {
        spec.filters.push({ op: "eq", column, value });
        return query;
      },
      in: (column, values) => {
        spec.filters.push({ op: "in", column, value: [...values] });
        return query;
      },
      then: (onFulfilled, onRejected) => Promise.resolve().then(() => this.run(spec)).then(onFulfilled, onRejected),
    };
    return query;
  }

  private run(spec: Executed): DbResult {
    this.executed.push(spec);
    this.events.push(`${spec.op}:${spec.table}`);
    if (spec.op === "update") this.beforeUpdate?.();
    const injected = this.failWith?.(spec);
    if (injected !== undefined) return { data: null, error: injected };
    if (this.failing.has(spec.table)) return { data: null, error: { message: "relation unavailable" } };
    if (!(spec.table in this.tables)) {
      return { data: null, error: { code: "PGRST205", message: "Could not find the table in the schema cache" } };
    }
    const rows = this.tables[spec.table];
    if (spec.op === "insert") {
      const key = this.uniqueKeys[spec.table] ?? [];
      if (key.length > 0 && rows.some((row) => key.every((c) => row[c] === spec.values?.[c]))) {
        return { data: null, error: { code: "23505", message: "duplicate key value violates unique constraint" } };
      }
      rows.push({ ...spec.values, sent_at: NOW.toISOString() });
      return { data: null, error: null };
    }
    const matches = (row: Row) =>
      spec.filters.every((f) => f.op === "eq" ? row[f.column] === f.value : (f.value as unknown[]).includes(row[f.column]));
    if (spec.op === "update") {
      for (const row of rows) if (matches(row)) Object.assign(row, spec.values);
      return { data: null, error: null };
    }
    const columns = (spec.columns ?? "").split(",").map((c) => c.trim());
    const found = rows.filter(matches);
    return {
      data: found.slice(0, this.maxRows ?? found.length).map((row) =>
        Object.fromEntries(columns.map((c) => [c, row[c] ?? null]))
      ),
      error: null,
      ...(spec.countExact ? { count: found.length } : {}),
    };
  }
}

// --- Harness ---

interface HarnessOptions {
  auth?: "ok" | "invalid" | "down";
  oauth?: "ok" | "fail";
  /** FCM's answer per device token; default success. "throw": the request itself fails. */
  fcm?: Record<string, FcmSendResult | "throw">;
  failTables?: string[];
  /** Use the default logger (console.log) instead of the injected one. */
  consoleLog?: boolean;
  /** Replaces the caller's own users.fcm_token (a token written into the own row). */
  ownRowToken?: string;
  /** The shared-token holder check (users by fcm_token) fails. */
  failHolderCheck?: boolean;
}

interface Sent {
  accessToken: string;
  token: string;
  notification: PushNotification;
  data: PushData;
}

function harness(opts: HarnessOptions = {}) {
  const db = new FakeDb(fixture());
  for (const table of opts.failTables ?? []) db.failing.add(table);
  if (opts.ownRowToken !== undefined) db.user(CALLER)!.fcm_token = opts.ownRowToken;
  if (opts.failHolderCheck) {
    db.failWith = (q) =>
      q.table === "users" && q.op === "select" && q.filters.some((f) => f.column === "fcm_token")
        ? { message: "statement timeout" }
        : undefined;
  }
  const logs: string[] = [];
  const authCalls: string[] = [];
  const sends: Sent[] = [];
  const state = { oauthCalls: 0 };

  const handler = createHandler({
    authenticate: (jwt) => {
      authCalls.push(jwt);
      if (opts.auth === "down") return Promise.reject(new Error(`auth down for ${jwt}`));
      return Promise.resolve(jwt === JWT && opts.auth !== "invalid" ? CALLER : null);
    },
    db,
    fcm: {
      accessToken: () => {
        state.oauthCalls++;
        return opts.oauth === "fail"
          ? Promise.reject(new FcmAuthError("oauth exchange failed (HTTP 400)"))
          : Promise.resolve(ACCESS_TOKEN);
      },
      send: (accessToken, token, notification, data) => {
        db.events.push("fcm:send");
        sends.push({ accessToken, token, notification, data });
        const answer = opts.fcm?.[token] ?? { ok: true };
        return answer === "throw" ? Promise.reject(new Error(`network error for ${token}`)) : Promise.resolve(answer);
      },
    },
    now: () => NOW,
    log: opts.consoleLog ? undefined : (line) => logs.push(line),
  });
  return { handler, db, logs, authCalls, sends, state };
}

function post(body: unknown, authorization: string | null = `Bearer ${JWT}`): Request {
  const headers = new Headers({ "content-type": "application/json" });
  if (authorization !== null) headers.set("Authorization", authorization);
  return new Request("http://localhost/functions/v1/send-push-notification", {
    method: "POST",
    headers,
    body: typeof body === "string" ? body : JSON.stringify(body),
  });
}

function toUsers(userIds: unknown, extra: Record<string, unknown> = {}): Request {
  return post({ user_ids: userIds, notification: { title: TITLE, body: TEXT }, data: { type: "item_added" }, ...extra });
}

async function bodyOf(res: Response): Promise<Record<string, unknown>> {
  assertEquals(res.headers.get("content-type"), "application/json");
  assertEquals(res.headers.get("access-control-allow-origin"), "*");
  return await res.json();
}

async function assertError(res: Response, status: number, error: string) {
  assertEquals(res.status, status);
  assertEquals(await bodyOf(res), { error });
}

function counts(sent: number, skipped: number, removed: number, failed: number, notAllowed: number) {
  return { sent, skipped, removed, failed, not_allowed: notAllowed };
}

const sentTokens = (h: ReturnType<typeof harness>) => h.sends.map((s) => s.token).sort();

// --- Method, auth ---

Deno.test("OPTIONS answers the CORS preflight without auth", async () => {
  const h = harness();
  const res = await h.handler(new Request("http://localhost/x", { method: "OPTIONS" }));
  assertEquals(res.status, 200);
  assertEquals(res.headers.get("access-control-allow-methods"), "POST, OPTIONS");
  assertEquals(res.headers.get("access-control-allow-headers"), "authorization, x-client-info, apikey, content-type");
  await res.body?.cancel();
  assertEquals(h.authCalls, []);
});

Deno.test("anything but POST is 405", async () => {
  for (const method of ["GET", "PUT", "DELETE"]) {
    const h = harness();
    const res = await h.handler(new Request("http://localhost/x", { method, headers: { Authorization: `Bearer ${JWT}` } }));
    await assertError(res, 405, "Method not allowed");
    assertEquals(h.authCalls, []);
  }
});

Deno.test("no bearer token is 401 without an auth lookup", async () => {
  for (const authorization of [null, "", "Basic abc", "Bearer ", "Bearer two words"]) {
    const h = harness();
    const res = await h.handler(post({ user_ids: [MEMBER] }, authorization));
    await assertError(res, 401, "Unauthorized");
    assertEquals(h.authCalls, []);
    assertEquals(h.sends, []);
  }
});

Deno.test("a JWT that is not a valid user session is 401 and nothing is read", async () => {
  const h = harness({ auth: "invalid" });
  await assertError(await h.handler(toUsers([MEMBER])), 401, "Unauthorized");
  assertEquals(h.authCalls, [JWT]);
  assertEquals(h.db.executed, []);
  assertEquals(h.sends, []);
});

Deno.test("an unreachable auth server is 500 without details", async () => {
  const h = harness({ auth: "down" });
  await assertError(await h.handler(toUsers([MEMBER])), 500, "Internal error");
  assertEquals(h.db.executed, []);
});

// --- Validation ---

Deno.test("user_ids that break the contract are 400 user_ids invalid, before any read", async () => {
  const tooMany = Array.from({ length: MAX_USER_IDS + 1 }, (_, i) => `00000000-0000-4000-8000-${String(i).padStart(12, "0")}`);
  const cases: unknown[] = [
    [],
    tooMany,
    "not-an-array",
    MEMBER,
    null,
    { 0: MEMBER },
    ["not-a-uuid"],
    [MEMBER, "not-a-uuid"],
    [123],
    [MEMBER, null],
    [`${MEMBER} `],
    ["22222222222242228222222222222222"],
  ];
  for (const userIds of cases) {
    const h = harness();
    const res = await h.handler(toUsers(userIds));
    await assertError(res, 400, "user_ids invalid");
    assertEquals(h.db.executed, [], `no read for ${JSON.stringify(userIds)}`);
    assertEquals(h.sends, []);
  }
});

Deno.test("exactly 100 user_ids are accepted", async () => {
  const ids = Array.from({ length: MAX_USER_IDS }, (_, i) => `00000000-0000-4000-8000-${String(i).padStart(12, "0")}`);
  const h = harness();
  const res = await h.handler(toUsers(ids));
  assertEquals(res.status, 200);
  assertEquals(await bodyOf(res), counts(0, 0, 0, 0, MAX_USER_IDS));
});

Deno.test("user_ids decides the form even next to a token", async () => {
  const h = harness();
  const bad = await h.handler(post({ user_ids: [], token: T_MEMBER }));
  await assertError(bad, 400, "user_ids invalid");
  const good = await h.handler(post({ user_ids: [MEMBER], token: T_STRANGER }));
  assertEquals(await bodyOf(good), counts(1, 0, 0, 0, 0));
  assertEquals(sentTokens(h), [T_MEMBER]);
});

Deno.test("neither user_ids nor token is 400 Recipients required, never the old function's text", async () => {
  const bodies: unknown[] = [
    {},
    { notification: { title: TITLE } },
    { token: "" },
    { token: 42 },
    [],
    null,
    "not json at all {",
    "",
  ];
  for (const body of bodies) {
    const h = harness();
    const res = await h.handler(post(body));
    assertEquals(res.status, 400);
    const json = await bodyOf(res);
    assertEquals(json, { error: "Recipients required" }, `body ${JSON.stringify(body)}`);
    assertFalse(JSON.stringify(json).includes("FCM token required"));
    assertEquals(h.db.executed, []);
  }
});

Deno.test("a body over 64 KB is refused like a missing one", async () => {
  const h = harness();
  const res = await h.handler(toUsers([MEMBER], { padding: "x".repeat(70 * 1024) }));
  await assertError(res, 400, "Recipients required");
  assertEquals(h.sends, []);
});

Deno.test("no answer of the new function ever says FCM token required", async () => {
  const requests: Array<[HarnessOptions, () => Request]> = [
    [{}, () => toUsers([MEMBER])],
    [{}, () => toUsers([])],
    [{}, () => post({})],
    [{}, () => post({ user_ids: null })],
    [{ oauth: "fail" }, () => toUsers([MEMBER])],
    [{ failTables: ["users"] }, () => toUsers([MEMBER])],
    [{}, () => post({ token: T_STRANGER })],
  ];
  for (const [opts, request] of requests) {
    const res = await harness(opts).handler(request());
    assertFalse((await res.text()).includes("FCM token required"));
  }
});

// --- New form: who may be notified ---

Deno.test("the caller may notify themselves", async () => {
  const h = harness();
  const res = await h.handler(toUsers([CALLER]));
  assertEquals(await bodyOf(res), counts(1, 0, 0, 0, 0));
  assertEquals(sentTokens(h), [T_CALLER]);
  assertEquals(h.sends[0].accessToken, ACCESS_TOKEN);
});

Deno.test("list partners are allowed via list_members and via owner_id, on either side", async () => {
  const h = harness();
  const res = await h.handler(toUsers([MEMBER, OWNER, CO_MEMBER]));
  assertEquals(res.status, 200);
  assertEquals(await bodyOf(res), counts(3, 0, 0, 0, 0));
  assertEquals(sentTokens(h), [T_CO_MEMBER, T_MEMBER, T_OWNER].sort());
});

Deno.test("strangers are not_allowed and their tokens are never read", async () => {
  const h = harness();
  const res = await h.handler(toUsers([STRANGER, UNKNOWN, MEMBER]));
  assertEquals(await bodyOf(res), counts(1, 0, 0, 0, 2));
  assertEquals(sentTokens(h), [T_MEMBER]);
  const tokenRead = h.db.executed.find((q) => q.table === "users" && q.op === "select");
  assertEquals(tokenRead?.filters, [{ op: "in", column: "id", value: [MEMBER] }]);
});

Deno.test("only strangers: 200 with counts, no token read, no OAuth, no send", async () => {
  const h = harness();
  const res = await h.handler(toUsers([STRANGER]));
  assertEquals(await bodyOf(res), counts(0, 0, 0, 0, 1));
  assertFalse(h.db.executed.some((q) => q.table === "users"));
  assertEquals(h.state.oauthCalls, 0);
  assertEquals(h.sends, []);
});

Deno.test("a caller without lists may only notify themselves", async () => {
  const h = harness();
  h.db.tables.shopping_lists = h.db.tables.shopping_lists.filter((l) => l.owner_id !== CALLER);
  h.db.tables.list_members = h.db.tables.list_members.filter((m) => m.user_id !== CALLER);
  const res = await h.handler(toUsers([CALLER, MEMBER, OWNER]));
  assertEquals(await bodyOf(res), counts(1, 0, 0, 0, 2));
  assertEquals(sentTokens(h), [T_CALLER]);
});

Deno.test("the permission check takes two queries, whatever the number of recipients", async () => {
  const h = harness();
  await h.handler(toUsers([MEMBER, OWNER, CO_MEMBER, STRANGER, NO_TOKEN, DEAD, BAD, CALLER]));
  // Not counted: the token read and the holder check on users that follow it.
  const reads = h.db.executed.filter((q) => q.op === "select" && q.table !== "users");
  assertEquals(reads.map((q) => q.table).sort(), ["list_members", "shopping_lists"]);
  const members = reads.find((q) => q.table === "list_members")!;
  assertEquals(members.filters.length, 1);
  assertEquals(members.filters[0].column, "user_id");
  assertEquals((members.filters[0].value as string[]).length, 8);
  assertEquals(reads.find((q) => q.table === "shopping_lists")!.filters[0].column, "owner_id");
});

Deno.test("duplicates, in any case, count and send once", async () => {
  const h = harness();
  const res = await h.handler(toUsers([MEMBER, MEMBER.toUpperCase(), MEMBER, CALLER, CALLER.toUpperCase()]));
  assertEquals(await bodyOf(res), counts(2, 0, 0, 0, 0));
  assertEquals(sentTokens(h), [T_CALLER, T_MEMBER].sort());
});

Deno.test("allowed people without a token, or without a users row, are skipped", async () => {
  const h = harness();
  const res = await h.handler(toUsers([NO_TOKEN, GHOST, MEMBER]));
  assertEquals(await bodyOf(res), counts(1, 2, 0, 0, 0));
  assertEquals(sentTokens(h), [T_MEMBER]);
});

Deno.test("all allowed but no token at all: no OAuth call", async () => {
  const h = harness();
  const res = await h.handler(toUsers([NO_TOKEN]));
  assertEquals(await bodyOf(res), counts(0, 1, 0, 0, 0));
  assertEquals(h.state.oauthCalls, 0);
});

Deno.test("two accounts holding one device token get nothing, counted as skipped for both", async () => {
  const h = harness();
  h.db.user(OWNER)!.fcm_token = T_MEMBER;
  const res = await h.handler(toUsers([MEMBER, OWNER, CO_MEMBER]));
  assertEquals(await bodyOf(res), counts(1, 2, 0, 0, 0));
  assertEquals(sentTokens(h), [T_CO_MEMBER]);
  assert(h.logs.some((l) => l.includes(" skipped=2 ") && l.includes(" shared_token=2 ")));
});

// --- Shared-token lock (G8 follow-up after the security review) ---

Deno.test("shared token: a foreign token in the caller's own row is not delivered", async () => {
  const h = harness();
  h.db.user(CALLER)!.fcm_token = T_STRANGER;
  const res = await h.handler(toUsers([CALLER]));
  assertEquals(await bodyOf(res), counts(0, 1, 0, 0, 0));
  assertEquals(h.sends, []);
  assertEquals(h.state.oauthCalls, 0);
  assertEquals(h.db.user(STRANGER)!.fcm_token, T_STRANGER);
  assert(h.logs.some((l) => l.includes("mode=user_ids recipients=1 sent=0 skipped=1 ") && l.includes(" shared_token=1 ")));
});

Deno.test("shared token: a foreign token in a second own account (the 'partner') is not delivered", async () => {
  const h = harness();
  // MEMBER plays the attacker's second account on the caller's list L1.
  h.db.user(MEMBER)!.fcm_token = T_STRANGER;
  const res = await h.handler(toUsers([MEMBER, OWNER]));
  assertEquals(await bodyOf(res), counts(1, 1, 0, 0, 0));
  assertEquals(sentTokens(h), [T_OWNER]);
});

Deno.test("shared token: the caller's own token alone in its row is delivered", async () => {
  const h = harness();
  const res = await h.handler(toUsers([CALLER]));
  assertEquals(await bodyOf(res), counts(1, 0, 0, 0, 0));
  assertEquals(sentTokens(h), [T_CALLER]);
  const check = h.db.executed.find((q) => q.table === "users" && q.filters.some((f) => f.column === "fcm_token"));
  assertEquals(check?.filters, [{ op: "in", column: "fcm_token", value: [T_CALLER] }]);
});

Deno.test("shared token: partners with their own tokens are delivered", async () => {
  const h = harness();
  const res = await h.handler(toUsers([MEMBER, OWNER, CO_MEMBER, CALLER]));
  assertEquals(await bodyOf(res), counts(4, 0, 0, 0, 0));
  assertEquals(sentTokens(h), [T_CALLER, T_CO_MEMBER, T_MEMBER, T_OWNER].sort());
  assert(h.logs.some((l) => l.includes(" shared_token=0 bad_token=0")));
});

Deno.test("shared token: the holder check reads every row with the token, not only the recipients'", async () => {
  const h = harness();
  // A row outside the recipients and outside any list holds the partner's token.
  h.db.tables.users.push({ id: UNKNOWN, fcm_token: T_MEMBER });
  const res = await h.handler(toUsers([MEMBER]));
  assertEquals(await bodyOf(res), counts(0, 1, 0, 0, 0));
  assertEquals(h.sends, []);
});

Deno.test("shared token: a failed holder check withholds its tokens (skipped, 200), nothing is sent", async () => {
  for (const [request, recipients] of [[() => toUsers([CALLER, MEMBER]), 2], [() => ratingPush([AUTHOR]), 1]] as const) {
    const h = harness();
    h.db.failWith = (q) =>
      q.table === "users" && q.op === "select" && q.filters.some((f) => f.column === "fcm_token")
        ? { message: "statement timeout" }
        : undefined;
    const res = await h.handler(request());
    assertEquals(await bodyOf(res), counts(0, recipients, 0, 0, 0));
    assertEquals(h.sends, []);
    assertEquals(h.state.oauthCalls, 0);
    assert(h.logs.some((l) => l.includes(` holder_check_failed=${recipients}`)));
  }
});

Deno.test("shared token: one failed holder block withholds only its own tokens, the others are delivered", async () => {
  const h = harness();
  const ids: string[] = [];
  for (let i = 0; i < 25; i++) {
    const id = `d0000000-0000-4000-8000-${String(i).padStart(12, "0")}`;
    ids.push(id);
    h.db.tables.users.push({ id, fcm_token: `fcm:many-${i}` });
    h.db.tables.list_members.push({ list_id: L1, user_id: id, role: "member" });
  }
  // The second block (tokens 20-24) fails; the first block's 20 still go out.
  h.db.failWith = (q) =>
    q.table === "users" && q.op === "select" &&
      q.filters.some((f) => f.column === "fcm_token" && (f.value as string[]).includes("fcm:many-24"))
      ? { message: "statement timeout" }
      : undefined;
  const res = await h.handler(toUsers(ids));
  assertEquals(await bodyOf(res), counts(20, 5, 0, 0, 0));
  assertEquals(sentTokens(h).length, 20);
  assertFalse(sentTokens(h).some((t) => ["fcm:many-20", "fcm:many-24"].includes(t)));
  assert(h.logs.some((l) => l.includes(" holder_check_failed=5")));
});

Deno.test("shared token: the holder check goes in blocks of at most 20 tokens", async () => {
  const h = harness();
  const ids: string[] = [];
  for (let i = 0; i < 45; i++) {
    const id = `d0000000-0000-4000-8000-${String(i).padStart(12, "0")}`;
    ids.push(id);
    h.db.tables.users.push({ id, fcm_token: `fcm:many-${i}` });
    h.db.tables.list_members.push({ list_id: L1, user_id: id, role: "member" });
  }
  const res = await h.handler(toUsers(ids));
  assertEquals(await bodyOf(res), counts(45, 0, 0, 0, 0));
  const checks = h.db.executed.filter((q) => q.table === "users" && q.filters.some((f) => f.column === "fcm_token"));
  assertEquals(checks.map((q) => (q.filters[0].value as string[]).length), [20, 20, 5]);
});

Deno.test("shared token: a holder block cut at max-rows (exact count above the rows) withholds its tokens", async () => {
  const h = harness();
  // A second own account holds a junk token that many rows share, so the
  // cut answer could leave out the victim's row holding the other token.
  h.db.maxRows = 50;
  h.db.user(MEMBER)!.fcm_token = "fcm:junk";
  for (let i = 0; i < 60; i++) h.db.tables.users.push({ id: `junk-${i}`, fcm_token: "fcm:junk" });
  h.db.tables.users.push({ id: UNKNOWN, fcm_token: T_CALLER });
  assertEquals(await bodyOf(await h.handler(toUsers([CALLER, MEMBER]))), counts(0, 2, 0, 0, 0));
  assertEquals(h.sends, []);
  const check = h.db.executed.find((q) => q.table === "users" && q.filters.some((f) => f.column === "fcm_token"));
  assert(check?.countExact, "the holder check asks for the exact count");
});

Deno.test("shared token: without a count a block of HOLDER_ROW_CAP rows still fails closed", async () => {
  const h = harness();
  h.db.user(MEMBER)!.fcm_token = "fcm:junk";
  for (let i = 0; i < HOLDER_ROW_CAP; i++) h.db.tables.users.push({ id: `junk-${i}`, fcm_token: "fcm:junk" });
  const plain = h.db.from.bind(h.db);
  // A PostgREST that ignores the count option.
  h.db.from = (table) => {
    const t = plain(table);
    return { ...t, select: (columns) => t.select(columns) };
  };
  assertEquals(await bodyOf(await h.handler(toUsers([CALLER, MEMBER]))), counts(0, 2, 0, 0, 0));
  assertEquals(h.sends, []);
});

Deno.test("shared token: a token longer than MAX_TOKEN_CHARS is not delivered", async () => {
  const h = harness();
  h.db.user(CALLER)!.fcm_token = "x".repeat(MAX_TOKEN_CHARS + 1);
  assertEquals(await bodyOf(await h.handler(toUsers([CALLER, MEMBER]))), counts(1, 1, 0, 0, 0));
  assertEquals(sentTokens(h), [T_MEMBER]);
  const ok = harness();
  ok.db.user(CALLER)!.fcm_token = "x".repeat(MAX_TOKEN_CHARS);
  assertEquals(await bodyOf(await ok.handler(toUsers([CALLER]))), counts(1, 0, 0, 0, 0));
});

Deno.test("shared token: a token that is not a plain FCM token is not delivered", async () => {
  for (const token of [`${T_STRANGER} `, ` ${T_STRANGER}`, `${T_STRANGER}\n`, "fcm:a/b", "x".repeat(4097)]) {
    const h = harness();
    h.db.user(CALLER)!.fcm_token = token;
    const res = await h.handler(toUsers([CALLER, MEMBER]));
    assertEquals(await bodyOf(res), counts(1, 1, 0, 0, 0), JSON.stringify(token));
    assertEquals(sentTokens(h), [T_MEMBER]);
    assert(h.logs.some((l) => l.includes(" shared_token=0 bad_token=1")));
  }
});

Deno.test("shared token: a rating push to an author whose token is shared is skipped, the marker stays", async () => {
  const h = harness();
  h.db.user(STRANGER)!.fcm_token = T_AUTHOR;
  assertEquals(await bodyOf(await h.handler(ratingPush([AUTHOR]))), counts(0, 1, 0, 0, 0));
  assertEquals(h.sends, []);
  assertEquals(markers(h).length, 1);
});

Deno.test("old form: a foreign token written into the caller's own row is 403 and nothing is sent", async () => {
  const h = harness();
  h.db.user(CALLER)!.fcm_token = T_STRANGER;
  await assertError(await h.handler(post({ token: T_STRANGER })), 403, "Recipient not allowed");
  assertEquals(h.sends, []);
  assertEquals(h.state.oauthCalls, 0);
  assert(h.logs.includes("[send-push-notification] mode=token result=shared_token"));
});

Deno.test("old form: a token held by two partners is 403 as well", async () => {
  const h = harness();
  h.db.user(OWNER)!.fcm_token = T_MEMBER;
  await assertError(await h.handler(post({ token: T_MEMBER })), 403, "Recipient not allowed");
  assertEquals(h.sends, []);
});

Deno.test("old form: a token that is not a plain FCM token is 403 before any read", async () => {
  const h = harness();
  h.db.user(CALLER)!.fcm_token = `${T_STRANGER} `;
  await assertError(await h.handler(post({ token: `${T_STRANGER} ` })), 403, "Recipient not allowed");
  assertEquals(h.sends, []);
  assertEquals(h.db.executed, []);
  assert(h.logs.includes("[send-push-notification] mode=token result=bad_token"));
});

// --- New form: FCM outcomes and cleanup ---

Deno.test("UNREGISTERED counts as removed and clears the token only where it is still the same", async () => {
  const h = harness({ fcm: { [T_DEAD]: UNREGISTERED } });
  const res = await h.handler(toUsers([DEAD, MEMBER]));
  assertEquals(await bodyOf(res), counts(1, 0, 1, 0, 0));
  assertEquals(h.db.user(DEAD)!.fcm_token, null);
  assertEquals(h.db.user(MEMBER)!.fcm_token, T_MEMBER);
  const [update] = h.db.updates();
  assertEquals(update.table, "users");
  assertEquals(update.values, { fcm_token: null });
  assertEquals(update.filters, [
    { op: "in", column: "id", value: [DEAD] },
    { op: "eq", column: "fcm_token", value: T_DEAD },
  ]);
});

Deno.test("UNREGISTERED does not clear a token the person replaced in the meantime", async () => {
  const h = harness({ fcm: { [T_DEAD]: UNREGISTERED } });
  h.db.beforeUpdate = () => {
    h.db.user(DEAD)!.fcm_token = T_NEW;
  };
  const res = await h.handler(toUsers([DEAD]));
  assertEquals(await bodyOf(res), counts(0, 0, 1, 0, 0));
  assertEquals(h.db.user(DEAD)!.fcm_token, T_NEW);
});

Deno.test("a shared device token is never sent, so it is never cleared either", async () => {
  const h = harness({ fcm: { [T_DEAD]: UNREGISTERED } });
  h.db.user(MEMBER)!.fcm_token = T_DEAD;
  const res = await h.handler(toUsers([DEAD, MEMBER]));
  assertEquals(await bodyOf(res), counts(0, 2, 0, 0, 0));
  assertEquals(h.sends, []);
  assertEquals(h.db.updates(), []);
  assertEquals(h.db.user(DEAD)!.fcm_token, T_DEAD);
});

Deno.test("a failed cleanup counts as failed", async () => {
  const h = harness({ fcm: { [T_DEAD]: UNREGISTERED } });
  h.db.beforeUpdate = () => h.db.failing.add("users");
  const res = await h.handler(toUsers([DEAD]));
  assertEquals(await bodyOf(res), counts(0, 0, 0, 1, 0));
});

Deno.test("INVALID_ARGUMENT counts as failed and keeps the token", async () => {
  const h = harness({ fcm: { [T_BAD]: INVALID_ARGUMENT } });
  const res = await h.handler(toUsers([BAD]));
  assertEquals(await bodyOf(res), counts(0, 0, 0, 1, 0));
  assertEquals(h.db.updates(), []);
  assertEquals(h.db.user(BAD)!.fcm_token, T_BAD);
});

Deno.test("other FCM errors and failed requests count as failed, the rest still goes out", async () => {
  const h = harness({ fcm: { [T_MEMBER]: QUOTA, [T_OWNER]: "throw", [T_DEAD]: UNREGISTERED, [T_BAD]: INVALID_ARGUMENT } });
  const res = await h.handler(toUsers([CALLER, MEMBER, OWNER, CO_MEMBER, NO_TOKEN, DEAD, BAD, STRANGER, GHOST]));
  assertEquals(res.status, 200);
  // 9 recipients: sent caller + co-member, skipped no-token + ghost, removed dead,
  // failed member (quota) + owner (network) + bad, not_allowed stranger.
  assertEquals(await bodyOf(res), counts(2, 2, 1, 3, 1));
  assertEquals(h.sends.length, 6);
  assertEquals(h.state.oauthCalls, 1);
  assertEquals(h.db.updates().length, 1);
});

// --- Cleaning notification and data ---

Deno.test("data values become strings, null values go, nested values become JSON", async () => {
  const h = harness();
  await h.handler(post({
    user_ids: [MEMBER],
    notification: { title: TITLE, body: TEXT },
    data: {
      type: "item_added",
      list_id: L1,
      count: 3,
      price: 1.5,
      urgent: true,
      done: false,
      nothing: null,
      nested: { a: 1, b: [true, "x"] },
      list: [1, 2],
      empty: "",
      ["__proto__"]: "kept as a key",
    },
  }));
  const data = h.sends[0].data;
  assertEquals(data, {
    type: "item_added",
    list_id: L1,
    count: "3",
    price: "1.5",
    urgent: "true",
    done: "false",
    nested: '{"a":1,"b":[true,"x"]}',
    list: "[1,2]",
    empty: "",
    ["__proto__"]: "kept as a key",
  });
  assertEquals(Object.getPrototypeOf(data), Object.prototype);
  for (const value of Object.values(data)) assertEquals(typeof value, "string");
});

Deno.test("data keeps at most 30 keys, counted after dropping nulls", async () => {
  const data: Record<string, unknown> = { a_null: null, b_null: null };
  for (let i = 0; i < 40; i++) data[`k${String(i).padStart(2, "0")}`] = i;
  const h = harness();
  await h.handler(post({ user_ids: [MEMBER], data }));
  const sent = h.sends[0].data;
  assertEquals(Object.keys(sent).length, MAX_DATA_KEYS);
  assertEquals(Object.keys(sent)[0], "k00");
  assertEquals(sent.k29, "29");
  assertFalse("k30" in sent);
  assertFalse("a_null" in sent);
});

Deno.test("data that is not a flat object becomes {}", async () => {
  for (const data of [[1, 2], "text", 7, true, null, undefined]) {
    const h = harness();
    await h.handler(post({ user_ids: [MEMBER], data }));
    assertEquals(h.sends[0].data, {}, `data ${JSON.stringify(data)}`);
  }
});

Deno.test("title and body are cut to 200 and 1000 characters, other fields dropped", async () => {
  const h = harness();
  const longTitle = "T".repeat(MAX_TITLE_CHARS + 50);
  const longBody = "B".repeat(MAX_BODY_CHARS + 500);
  await h.handler(post({
    user_ids: [MEMBER],
    notification: { title: longTitle, body: longBody, image: "https://example.com/x.png", sound: "x" },
  }));
  assertEquals(h.sends[0].notification, { title: "T".repeat(MAX_TITLE_CHARS), body: "B".repeat(MAX_BODY_CHARS) });
});

Deno.test("cutting never splits an emoji", async () => {
  const h = harness();
  const title = "🛒".repeat(MAX_TITLE_CHARS + 1);
  await h.handler(post({ user_ids: [MEMBER], notification: { title, body: "🥛 ok" } }));
  const sentTitle = h.sends[0].notification.title!;
  assertEquals(Array.from(sentTitle).length, MAX_TITLE_CHARS);
  assertEquals(sentTitle, "🛒".repeat(MAX_TITLE_CHARS));
  assertEquals(h.sends[0].notification.body, "🥛 ok");
});

Deno.test("non-string title or body, or no notification object, are dropped", async () => {
  const cases: Array<[unknown, PushNotification]> = [
    [{ title: 5, body: { x: 1 } }, {}],
    [{ title: TITLE, body: null }, { title: TITLE }],
    ["just text", {}],
    [undefined, {}],
    [["a"], {}],
  ];
  for (const [notification, expected] of cases) {
    const h = harness();
    await h.handler(post({ user_ids: [MEMBER], notification }));
    assertEquals(h.sends[0].notification, expected);
  }
});

// --- Old form (builds before G8) ---

Deno.test("old form: a partner's token is sent, 200 success, with cleaned payload", async () => {
  const h = harness();
  const res = await h.handler(post({
    token: T_MEMBER,
    notification: { title: "x".repeat(300), body: TEXT, extra: "drop" },
    data: { list_id: L1, count: 2, gone: null },
  }));
  assertEquals(res.status, 200);
  assertEquals(await bodyOf(res), { success: true });
  assertEquals(h.sends.length, 1);
  assertEquals(h.sends[0].token, T_MEMBER);
  assertEquals(h.sends[0].notification, { title: "x".repeat(MAX_TITLE_CHARS), body: TEXT });
  assertEquals(h.sends[0].data, { list_id: L1, count: "2" });
});

Deno.test("old form: the caller's own token and partners via owner_id or shared membership are allowed", async () => {
  for (const token of [T_CALLER, T_OWNER, T_CO_MEMBER]) {
    const h = harness();
    const res = await h.handler(post({ token, notification: { title: TITLE } }));
    assertEquals(await bodyOf(res), { success: true });
  }
});

Deno.test("old form: a stranger's or an unknown token is 403 and nothing is sent", async () => {
  for (const token of [T_STRANGER, "fcm:unknown-SECRET"]) {
    const h = harness();
    await assertError(await h.handler(post({ token })), 403, "Recipient not allowed");
    assertEquals(h.sends, []);
    assertEquals(h.state.oauthCalls, 0);
  }
});

Deno.test("old form: UNREGISTERED is 410 shouldRemove and clears the token server-side", async () => {
  const h = harness({ fcm: { [T_DEAD]: UNREGISTERED } });
  const res = await h.handler(post({ token: T_DEAD }));
  assertEquals(res.status, 410);
  assertEquals(await bodyOf(res), { error: "Token invalid", shouldRemove: true });
  assertEquals(h.db.user(DEAD)!.fcm_token, null);
  assertEquals(h.db.updates()[0].filters, [
    { op: "in", column: "id", value: [DEAD] },
    { op: "eq", column: "fcm_token", value: T_DEAD },
  ]);
});

Deno.test("old form: UNREGISTERED keeps a token replaced in the meantime", async () => {
  const h = harness({ fcm: { [T_DEAD]: UNREGISTERED } });
  h.db.beforeUpdate = () => {
    h.db.user(DEAD)!.fcm_token = T_NEW;
  };
  const res = await h.handler(post({ token: T_DEAD }));
  assertEquals(res.status, 410);
  await res.body?.cancel();
  assertEquals(h.db.user(DEAD)!.fcm_token, T_NEW);
});

Deno.test("old form: INVALID_ARGUMENT is 410 shouldRemove without a deletion", async () => {
  const h = harness({ fcm: { [T_BAD]: INVALID_ARGUMENT } });
  const res = await h.handler(post({ token: T_BAD }));
  assertEquals(res.status, 410);
  assertEquals(await bodyOf(res), { error: "Token invalid", shouldRemove: true });
  assertEquals(h.db.updates(), []);
  assertEquals(h.db.user(BAD)!.fcm_token, T_BAD);
});

Deno.test("old form: other FCM errors keep FCM's status and code", async () => {
  const h = harness({ fcm: { [T_MEMBER]: QUOTA } });
  const res = await h.handler(post({ token: T_MEMBER }));
  assertEquals(res.status, 429);
  assertEquals(await bodyOf(res), { error: "FCM send failed", code: "QUOTA_EXCEEDED" });
});

Deno.test("old form: an FCM code that is not a plain code is answered as null", async () => {
  const h = harness({ fcm: { [T_MEMBER]: { ok: false, status: 500, code: "weird <code>" } } });
  const res = await h.handler(post({ token: T_MEMBER }));
  assertEquals(res.status, 500);
  assertEquals(await bodyOf(res), { error: "FCM send failed", code: null });
});

// --- New form: the rating path ---

function ratingPush(userIds: unknown, data: Record<string, unknown> = { type: "recipe_rating", recipeId: RECIPE }) {
  return post({ user_ids: userIds, notification: { title: "New Rating!", body: TEXT }, data });
}

const ratingQueries = (h: ReturnType<typeof harness>) =>
  h.db.executed.filter((q) => q.table === "recipes" || q.table === "recipe_ratings");

const markers = (h: ReturnType<typeof harness>) => h.db.tables.recipe_rating_pushes ?? [];

const germanBody = (rater: string, recipe: string, stars: number) =>
  `${rater} hat „${recipe}“ bewertet: ${"⭐".repeat(stars)} (${stars}/5)`;

Deno.test("rating: sent once with German text from the database; client text and extra data are dropped", async () => {
  const h = harness();
  const res = await h.handler(ratingPush([AUTHOR], { type: "recipe_rating", recipeId: RECIPE, extra: DATA_VALUE }));
  assertEquals(await bodyOf(res), counts(1, 0, 0, 0, 0));
  assertEquals(sentTokens(h), [T_AUTHOR]);
  assertEquals(h.sends[0].notification, { title: "Neue Bewertung", body: germanBody(RATER_NAME, RECIPE_NAME, 5) });
  assertEquals(h.sends[0].data, { type: "recipe_rating", recipeId: RECIPE });
  assertEquals(markers(h).map(({ recipe_id, rater_id }) => ({ recipe_id, rater_id })), [
    { recipe_id: RECIPE, rater_id: CALLER },
  ]);
  const [recipe, rating] = ["recipes", "recipe_ratings"].map((t) => ratingQueries(h).find((q) => q.table === t)!);
  assertEquals(recipe.filters, [{ op: "eq", column: "id", value: RECIPE }]);
  assertEquals(rating.filters, [
    { op: "eq", column: "recipe_id", value: RECIPE },
    { op: "eq", column: "user_id", value: CALLER },
  ]);
  assert(h.logs.some((l) => l.endsWith("rating_check=allowed")));
  assert(h.logs.some((l) => l.includes("mode=recipe_rating recipients=1 sent=1")));
});

Deno.test("rating: English when the recipient's language is en", async () => {
  for (const language of ["en", " EN "]) {
    const h = harness();
    h.db.user(AUTHOR)!.language = language;
    await h.handler(ratingPush([AUTHOR]));
    assertEquals(h.sends[0].notification, { title: "New rating", body: `${RATER_NAME} rated "${RECIPE_NAME}" ${STARS5} (5/5)` });
  }
  for (const language of ["fr", null, "", "english"]) {
    const h = harness();
    h.db.user(AUTHOR)!.language = language;
    await h.handler(ratingPush([AUTHOR]));
    assertEquals(h.sends[0].notification.title, "Neue Bewertung", `language ${JSON.stringify(language)}`);
  }
});

Deno.test("rating: a second call for the same recipe and rater is not_allowed (23505)", async () => {
  const h = harness();
  assertEquals(await bodyOf(await h.handler(ratingPush([AUTHOR]))), counts(1, 0, 0, 0, 0));
  assertEquals(await bodyOf(await h.handler(ratingPush([AUTHOR]))), counts(0, 0, 0, 0, 1));
  assertEquals(h.sends.length, 1);
  assertEquals(markers(h).length, 1);
  assert(h.logs.some((l) => l.endsWith("rating_check=already_sent")));
});

Deno.test("rating: two calls at the same time send once", async () => {
  const h = harness();
  const responses = await Promise.all([h.handler(ratingPush([AUTHOR])), h.handler(ratingPush([AUTHOR]))]);
  const bodies = await Promise.all(responses.map((r) => bodyOf(r)));
  assertEquals(bodies.map((b) => b.sent).sort(), [0, 1]);
  assertEquals(h.sends.length, 1);
});

Deno.test("rating: without the marker table nothing is sent and the answer is 200", async () => {
  for (const error of [undefined, { code: "42P01", message: "relation does not exist" }]) {
    const h = harness();
    if (error) h.db.failWith = (q) => (q.op === "insert" ? error : undefined);
    else delete h.db.tables.recipe_rating_pushes;
    const res = await h.handler(ratingPush([AUTHOR]));
    assertEquals(res.status, 200);
    assertEquals(await bodyOf(res), counts(0, 0, 0, 0, 1));
    assertEquals(h.sends, []);
    assertEquals(h.state.oauthCalls, 0);
    assert(h.logs.some((l) => l.endsWith("rating_check=failed")));
  }
});

Deno.test("rating: the marker is written before the FCM call and stays when the send fails", async () => {
  for (const answer of [QUOTA, "throw" as const, UNREGISTERED]) {
    const h = harness({ fcm: { [T_AUTHOR]: answer } });
    const res = await h.handler(ratingPush([AUTHOR]));
    const expected = answer === UNREGISTERED ? counts(0, 0, 1, 0, 0) : counts(0, 0, 0, 1, 0);
    assertEquals(await bodyOf(res), expected);
    const order = h.db.events.filter((e) => e === "insert:recipe_rating_pushes" || e === "fcm:send");
    assertEquals(order, ["insert:recipe_rating_pushes", "fcm:send"]);
    assertEquals(markers(h).length, 1, "the marker stays");
    // Not retried: the next call is already_sent.
    assertEquals(await bodyOf(await h.handler(ratingPush([AUTHOR]))), counts(0, 0, 0, 0, 1));
    assertEquals(h.sends.length, 1);
  }
});

Deno.test("rating: an author without a token is skipped and the marker stays", async () => {
  const h = harness();
  h.db.user(AUTHOR)!.fcm_token = null;
  assertEquals(await bodyOf(await h.handler(ratingPush([AUTHOR]))), counts(0, 1, 0, 0, 0));
  assertEquals(markers(h).length, 1);
});

Deno.test("rating: a display name that is empty or an email address falls back", async () => {
  for (const name of ["rita@example.com", "  ", "", null, 42]) {
    const h = harness();
    h.db.user(CALLER)!.display_name = name;
    await h.handler(ratingPush([AUTHOR]));
    assertEquals(h.sends[0].notification.body, germanBody("Jemand", RECIPE_NAME, 5), `name ${JSON.stringify(name)}`);
  }
  const h = harness();
  h.db.user(CALLER)!.display_name = "a@b";
  h.db.user(AUTHOR)!.language = "en";
  await h.handler(ratingPush([AUTHOR]));
  assertEquals(h.sends[0].notification.body, `Someone rated "${RECIPE_NAME}" ${STARS5} (5/5)`);
});

Deno.test("rating: long names are cut to 60 and 80 characters, spaces trimmed", async () => {
  const h = harness();
  h.db.user(CALLER)!.display_name = `  ${"R".repeat(59)} ${"x".repeat(40)}  `;
  h.db.tables.recipes[0].name = ` ${"K".repeat(120)} `;
  await h.handler(ratingPush([AUTHOR]));
  assertEquals(h.sends[0].notification.body, germanBody("R".repeat(59), "K".repeat(80), 5));
});

Deno.test("rating: the rating is clamped to 1-5 stars", async () => {
  const cases: Array<[unknown, number]> = [[9, 5], [0, 1], [-3, 1], [3.6, 4], ["2", 2], [null, 1], ["x", 1]];
  for (const [rating, stars] of cases) {
    const h = harness();
    h.db.tables.recipe_ratings[0].rating = rating;
    await h.handler(ratingPush([AUTHOR]));
    assertEquals(h.sends[0].notification.body, germanBody(RATER_NAME, RECIPE_NAME, stars), `rating ${JSON.stringify(rating)}`);
  }
});

Deno.test("rating: a failed name or language lookup falls back to German and still sends", async () => {
  const h = harness();
  h.db.user(AUTHOR)!.language = "en";
  h.db.failWith = (q) => (q.table === "users" && q.columns?.includes("display_name") ? { message: "timeout" } : undefined);
  const res = await h.handler(ratingPush([AUTHOR]));
  assertEquals(await bodyOf(res), counts(1, 0, 0, 0, 0));
  assertEquals(h.sends[0].notification, { title: "Neue Bewertung", body: germanBody("Jemand", RECIPE_NAME, 5) });
  assert(h.logs.some((l) => l.endsWith("rating_text=fallback")));
});

Deno.test("rating: a list partner's recipe_rating also takes the rating path", async () => {
  // MEMBER shares L1 with the caller and wrote RECIPE_M, which the caller rated a minute ago.
  const h = harness();
  const res = await h.handler(ratingPush([MEMBER], { type: "recipe_rating", recipeId: RECIPE_M }));
  assertEquals(await bodyOf(res), counts(1, 0, 0, 0, 0));
  assertEquals(h.sends[0].notification, { title: "Neue Bewertung", body: germanBody(RATER_NAME, "Linsensuppe", 4) });
  assertEquals(h.sends[0].data, { type: "recipe_rating", recipeId: RECIPE_M });
  assertFalse(h.db.executed.some((q) => q.table === "list_members" || q.table === "shopping_lists"));
  // A partner who did not write the recipe gets nothing, list or not.
  const h2 = harness();
  assertEquals(await bodyOf(await h2.handler(ratingPush([MEMBER]))), counts(0, 0, 0, 0, 1));
  assertEquals(h2.sends, []);
});

Deno.test("rating: upper-case recipeId and recipient id work, the marker uses lower case", async () => {
  const h = harness();
  const res = await h.handler(ratingPush([AUTHOR.toUpperCase()], { type: "recipe_rating", recipeId: RECIPE.toUpperCase() }));
  assertEquals(await bodyOf(res), counts(1, 0, 0, 0, 0));
  assertEquals(markers(h)[0].recipe_id, RECIPE);
  assertEquals(h.sends[0].data.recipeId, RECIPE);
});

Deno.test("rating: a rating older than 10 minutes, or dated in the future, is not_allowed", async () => {
  for (const minutes of [11, 60 * 24, -5]) {
    const h = harness();
    h.db.tables.recipe_ratings[0].created_at = minutesAgo(minutes);
    assertEquals(await bodyOf(await h.handler(ratingPush([AUTHOR]))), counts(0, 0, 0, 0, 1), `${minutes} min`);
    assertEquals(h.sends, []);
    assertEquals(h.db.inserts(), [], "no marker for a denied push");
  }
  const h = harness();
  h.db.tables.recipe_ratings[0].created_at = minutesAgo(RATING_WINDOW_MS / 60_000 - 0.5);
  assertEquals(await bodyOf(await h.handler(ratingPush([AUTHOR]))), counts(1, 0, 0, 0, 0));
});

Deno.test("rating: without the caller's own rating it is not_allowed", async () => {
  const h = harness();
  h.db.tables.recipe_ratings = h.db.tables.recipe_ratings.filter((r) => r.user_id !== CALLER);
  assertEquals(await bodyOf(await h.handler(ratingPush([AUTHOR]))), counts(0, 0, 0, 0, 1));
  assertEquals(h.sends, []);
  assertEquals(h.db.inserts(), []);
});

Deno.test("rating: a recipient who is not the recipe's author is not_allowed", async () => {
  const h = harness();
  assertEquals(await bodyOf(await h.handler(ratingPush([STRANGER]))), counts(0, 0, 0, 0, 1));
  // The stranger's own recipe, but the caller never rated it.
  const h2 = harness();
  const res = await h2.handler(ratingPush([STRANGER], { type: "recipe_rating", recipeId: RECIPE_2 }));
  assertEquals(await bodyOf(res), counts(0, 0, 0, 0, 1));
  assertEquals(h.sends.concat(h2.sends), []);
  assertEquals(h.db.inserts().concat(h2.db.inserts()), []);
});

Deno.test("rating: two recipients or the caller as recipient are not_allowed without a lookup", async () => {
  const cases: Array<[string[], number]> = [[[AUTHOR, MEMBER], 2], [[CALLER], 1], [[AUTHOR, CALLER], 2]];
  for (const [userIds, notAllowed] of cases) {
    const h = harness();
    const res = await h.handler(ratingPush(userIds));
    assertEquals(res.status, 200);
    assertEquals(await bodyOf(res), counts(0, 0, 0, 0, notAllowed));
    assertEquals(ratingQueries(h), []);
    assertEquals(h.sends, []);
  }
});

Deno.test("rating: a missing or invalid recipeId is not_allowed without a lookup", async () => {
  for (const recipeId of [undefined, "", "not-a-uuid", 123, `${RECIPE} `, [RECIPE]]) {
    const h = harness();
    const res = await h.handler(ratingPush([AUTHOR], { type: "recipe_rating", recipeId }));
    assertEquals(await bodyOf(res), counts(0, 0, 0, 0, 1), `recipeId ${JSON.stringify(recipeId)}`);
    assertEquals(ratingQueries(h), []);
  }
});

Deno.test("rating: another data.type with the same rows takes the normal path (author is no partner)", async () => {
  for (const data of [{ type: "item_added", recipeId: RECIPE }, { recipeId: RECIPE }, { type: "Recipe_Rating", recipeId: RECIPE }]) {
    const h = harness();
    assertEquals(await bodyOf(await h.handler(ratingPush([AUTHOR], data))), counts(0, 0, 0, 0, 1));
    assertEquals(ratingQueries(h), []);
    assertEquals(h.db.inserts(), []);
  }
});

Deno.test("rating: a failed recipe or rating lookup is not_allowed with 200, not 500", async () => {
  for (const table of ["recipes", "recipe_ratings"]) {
    const h = harness({ failTables: [table] });
    const res = await h.handler(ratingPush([AUTHOR]));
    assertEquals(res.status, 200);
    assertEquals(await bodyOf(res), counts(0, 0, 0, 0, 1));
    assert(h.logs.some((l) => l.endsWith("rating_check=failed")));
    assertEquals(h.db.inserts(), []);
  }
});

Deno.test("rating: the old token form has no rating path", async () => {
  const h = harness();
  const res = await h.handler(post({ token: T_AUTHOR, data: { type: "recipe_rating", recipeId: RECIPE } }));
  await assertError(res, 403, "Recipient not allowed");
  assertEquals(ratingQueries(h), []);
  assertEquals(h.db.inserts(), []);
});

Deno.test("rating text helpers: language, name, stars", () => {
  assertEquals(ratingLanguage("en"), "en");
  assertEquals(ratingLanguage("de"), "de");
  assertEquals(ratingLanguage(undefined), "de");
  assertEquals(raterName("  Rita  "), "Rita");
  assertEquals(raterName("x@y"), null);
  assertEquals(raterName("🙂".repeat(70)), "🙂".repeat(60));
  assertEquals(clampRating(5), 5);
  assertEquals(clampRating(Infinity), 1);
  assertEquals(buildRatingNotification("de", null, null, 3), {
    title: "Neue Bewertung",
    body: "Jemand hat „“ bewertet: ⭐⭐⭐ (3/5)",
  });
  assertEquals(buildRatingNotification("en", "Rita", "Soup", 1), { title: "New rating", body: 'Rita rated "Soup" ⭐ (1/5)' });
});

// --- 500 paths ---

Deno.test("missing Firebase secrets or a failed OAuth exchange are 500 without details", async () => {
  for (const request of [() => toUsers([MEMBER]), () => post({ token: T_MEMBER })]) {
    const h = harness({ oauth: "fail" });
    const res = await h.handler(request());
    assertEquals(res.status, 500);
    assertEquals(await res.text(), JSON.stringify({ error: "Internal error" }));
    assertEquals(h.sends, []);
  }
});

Deno.test("old form: a failed FCM request is 500 without details", async () => {
  const h = harness({ fcm: { [T_MEMBER]: "throw" } });
  await assertError(await h.handler(post({ token: T_MEMBER })), 500, "Internal error");
});

Deno.test("a failed database read is 500, never a silent not_allowed", async () => {
  for (const table of ["list_members", "shopping_lists", "users"]) {
    const h = harness({ failTables: [table] });
    await assertError(await h.handler(toUsers([MEMBER])), 500, "Internal error");
    assertEquals(h.sends, []);
  }
  const h = harness({ failTables: ["users"] });
  await assertError(await h.handler(post({ token: T_MEMBER })), 500, "Internal error");
});

// --- Logs ---

const SECRETS = [
  CALLER,
  MEMBER,
  OWNER,
  CO_MEMBER,
  NO_TOKEN,
  DEAD,
  BAD,
  STRANGER,
  GHOST,
  AUTHOR,
  RECIPE,
  RECIPE_M,
  RATER_NAME,
  RECIPE_NAME,
  "Anna Autorin",
  "Linsensuppe",
  "Neue Bewertung",
  L1,
  L2,
  T_CALLER,
  T_MEMBER,
  T_OWNER,
  T_CO_MEMBER,
  T_DEAD,
  T_BAD,
  T_STRANGER,
  T_AUTHOR,
  JWT,
  ACCESS_TOKEN,
  "SECRET",
  "caller@example.com",
];

function assertClean(lines: string[]) {
  assert(lines.length > 0, "expected log lines");
  for (const line of lines) {
    for (const secret of SECRETS) {
      assertFalse(line.toLowerCase().includes(secret.toLowerCase()), `log line leaks a value: ${line}`);
    }
  }
}

/** Every console channel, so a stray console.error is caught too. */
async function captureConsole(run: () => Promise<void>): Promise<string[]> {
  const lines: string[] = [];
  const methods = ["log", "error", "warn", "info", "debug"] as const;
  const originals = methods.map((m) => console[m]);
  for (const m of methods) {
    console[m] = (...args: unknown[]) => {
      lines.push(args.map((a) => (typeof a === "string" ? a : Deno.inspect(a))).join(" "));
    };
  }
  try {
    await run();
  } finally {
    methods.forEach((m, i) => (console[m] = originals[i]));
  }
  return lines;
}

Deno.test("logs carry counts and FCM codes only: no tokens, ids, titles or texts", async () => {
  const lines = await captureConsole(async () => {
    const scenarios: Array<[HarnessOptions, Request]> = [
      [
        { fcm: { [T_MEMBER]: QUOTA, [T_OWNER]: "throw", [T_DEAD]: UNREGISTERED, [T_BAD]: INVALID_ARGUMENT } },
        toUsers([CALLER, MEMBER, OWNER, CO_MEMBER, NO_TOKEN, DEAD, BAD, STRANGER, GHOST], {
          data: { secret: DATA_VALUE },
        }),
      ],
      [{}, post({ token: T_STRANGER, notification: { title: TITLE, body: TEXT } })],
      [{ fcm: { [T_DEAD]: UNREGISTERED } }, post({ token: T_DEAD, notification: { title: TITLE } })],
      [{ fcm: { [T_BAD]: INVALID_ARGUMENT } }, post({ token: T_BAD })],
      [{ fcm: { [T_MEMBER]: { ok: false, status: 400, code: `${T_MEMBER} injected` } } }, post({ token: T_MEMBER })],
      [{ fcm: { [T_MEMBER]: "throw" } }, post({ token: T_MEMBER })],
      [{ oauth: "fail" }, toUsers([MEMBER])],
      [{ auth: "down" }, toUsers([MEMBER])],
      [{ auth: "invalid" }, toUsers([MEMBER])],
      [{ failTables: ["users"] }, toUsers([MEMBER])],
      [{}, toUsers(["not-a-uuid", MEMBER])],
      [{}, post({ notification: { title: TITLE } })],
      [{}, ratingPush([AUTHOR])],
      [{}, ratingPush([STRANGER])],
      [{ failTables: ["recipe_ratings"] }, ratingPush([AUTHOR])],
      [{ fcm: { [T_AUTHOR]: QUOTA } }, ratingPush([AUTHOR])],
      [{}, ratingPush([MEMBER], { type: "recipe_rating", recipeId: RECIPE_M })],
      [{ ownRowToken: T_STRANGER }, toUsers([CALLER, MEMBER])],
      [{ ownRowToken: T_STRANGER }, post({ token: T_STRANGER, notification: { title: TITLE, body: TEXT } })],
      [{ ownRowToken: `${T_STRANGER} ` }, toUsers([CALLER])],
      [{ ownRowToken: `${T_STRANGER} ` }, post({ token: `${T_STRANGER} ` })],
      [{ failHolderCheck: true }, toUsers([CALLER, MEMBER])],
    ];
    for (const [opts, request] of scenarios) {
      const h = harness({ ...opts, consoleLog: true });
      const res = await h.handler(request);
      assertFalse((await res.text()).includes("SECRET"), "no secret in any response body");
    }
  });
  assertClean(lines);
  const summary = lines.find((l) => l.includes("mode=user_ids recipients=9"));
  assertEquals(
    summary,
    "[send-push-notification] mode=user_ids recipients=9 sent=2 skipped=2 removed=1 failed=3 not_allowed=1 " +
      "shared_token=0 bad_token=0 fcm_errors=INVALID_ARGUMENT:1,NETWORK:1,QUOTA_EXCEEDED:1,UNREGISTERED:1",
  );
  assert(lines.some((l) => l.includes("mode=token result=failed status=400 code=other")));
  assert(lines.some((l) => l.includes("error=fcm_auth")));
  assert(lines.some((l) => l.includes("error=db")));
  assert(lines.some((l) => l.includes("mode=user_ids recipients=2 sent=1 skipped=1 ") && l.includes(" shared_token=1 ")));
  assert(lines.some((l) => l.includes("mode=token result=shared_token")));
  assert(lines.some((l) => l.includes("mode=token result=bad_token")));
  assert(lines.some((l) => l.includes(" shared_token=0 bad_token=1")));
});
