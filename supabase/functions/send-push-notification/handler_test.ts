// Contract tests for POST /functions/v1/send-push-notification (package G8):
// both request forms, the permission rule (self, owner_id and list_members on
// either side), counting, token cleanup with its "still the same token"
// condition, cleaning of notification and data, the 500 paths, and log
// hygiene. Auth, database and FCM are fakes; no network.

import { assert, assertEquals, assertFalse } from "@std/assert";

import { FcmAuthError, type FcmSendResult, type PushData, type PushNotification } from "./fcm.ts";
import {
  createHandler,
  type Db,
  type DbQuery,
  type DbResult,
  type DbTable,
  MAX_BODY_CHARS,
  MAX_DATA_KEYS,
  MAX_TITLE_CHARS,
  MAX_USER_IDS,
  RATING_WINDOW_MS,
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
      { id: CALLER, fcm_token: T_CALLER, email: "caller@example.com" },
      { id: MEMBER, fcm_token: T_MEMBER },
      { id: OWNER, fcm_token: T_OWNER },
      { id: CO_MEMBER, fcm_token: T_CO_MEMBER },
      { id: NO_TOKEN, fcm_token: null },
      { id: DEAD, fcm_token: T_DEAD },
      { id: BAD, fcm_token: T_BAD },
      { id: STRANGER, fcm_token: T_STRANGER },
      { id: L4_OWNER, fcm_token: "" },
      { id: AUTHOR, fcm_token: T_AUTHOR },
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
      { id: RECIPE, author_id: AUTHOR, name: "Kuchen" },
      { id: RECIPE_2, author_id: STRANGER, name: "Suppe" },
    ],
    // The caller rated RECIPE two minutes ago; the stranger rated it an hour ago.
    recipe_ratings: [
      { id: "f0000001-0000-4000-8000-000000000001", recipe_id: RECIPE, user_id: CALLER, rating: 5, created_at: minutesAgo(2) },
      { id: "f0000002-0000-4000-8000-000000000002", recipe_id: RECIPE, user_id: STRANGER, rating: 3, created_at: minutesAgo(60) },
    ],
  };
}

// --- Fake PostgREST: eq/in filters, select with columns, update. ---

interface Filter {
  op: "eq" | "in";
  column: string;
  value: unknown;
}

interface Executed {
  table: string;
  op: "select" | "update";
  columns?: string;
  values?: Row;
  filters: Filter[];
}

class FakeDb implements Db {
  readonly tables: Tables;
  readonly executed: Executed[] = [];
  readonly failing = new Set<string>();
  /** Runs right before an update (a write racing the cleanup). */
  beforeUpdate?: () => void;

  constructor(tables: Tables) {
    this.tables = tables;
  }

  from(table: string): DbTable {
    return {
      select: (columns) => this.query({ table, op: "select", columns, filters: [] }),
      update: (values) => this.query({ table, op: "update", values, filters: [] }),
    };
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
    if (spec.op === "update") this.beforeUpdate?.();
    if (this.failing.has(spec.table)) return { data: null, error: { message: "relation unavailable" } };
    const rows = this.tables[spec.table] ?? [];
    const matches = (row: Row) =>
      spec.filters.every((f) => f.op === "eq" ? row[f.column] === f.value : (f.value as unknown[]).includes(row[f.column]));
    if (spec.op === "update") {
      for (const row of rows) if (matches(row)) Object.assign(row, spec.values);
      return { data: null, error: null };
    }
    const columns = (spec.columns ?? "").split(",").map((c) => c.trim());
    return {
      data: rows.filter(matches).map((row) => Object.fromEntries(columns.map((c) => [c, row[c] ?? null]))),
      error: null,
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
  const reads = h.db.executed.filter((q) => q.op === "select");
  assertEquals(reads.map((q) => q.table).sort(), ["list_members", "shopping_lists", "users"]);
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

Deno.test("two accounts on one device get one push, counted for both", async () => {
  const h = harness();
  h.db.user(OWNER)!.fcm_token = T_MEMBER;
  const res = await h.handler(toUsers([MEMBER, OWNER]));
  assertEquals(await bodyOf(res), counts(2, 0, 0, 0, 0));
  assertEquals(sentTokens(h), [T_MEMBER]);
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

Deno.test("UNREGISTERED on a shared device clears it for every account holding it", async () => {
  const h = harness({ fcm: { [T_DEAD]: UNREGISTERED } });
  h.db.user(MEMBER)!.fcm_token = T_DEAD;
  const res = await h.handler(toUsers([DEAD, MEMBER]));
  assertEquals(await bodyOf(res), counts(0, 0, 2, 0, 0));
  assertEquals(h.sends.length, 1);
  assertEquals(h.db.user(DEAD)!.fcm_token, null);
  assertEquals(h.db.user(MEMBER)!.fcm_token, null);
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

// --- New form: the recipe-rating exception ---

function ratingPush(userIds: unknown, data: Record<string, unknown> = { type: "recipe_rating", recipeId: RECIPE }) {
  return post({ user_ids: userIds, notification: { title: "New Rating!", body: TEXT }, data });
}

const ratingQueries = (h: ReturnType<typeof harness>) =>
  h.db.executed.filter((q) => q.table === "recipes" || q.table === "recipe_ratings");

Deno.test("recipe rating: a fresh rating lets the caller notify the recipe's author", async () => {
  const h = harness();
  const res = await h.handler(ratingPush([AUTHOR]));
  assertEquals(await bodyOf(res), counts(1, 0, 0, 0, 0));
  assertEquals(sentTokens(h), [T_AUTHOR]);
  assertEquals(h.sends[0].data, { type: "recipe_rating", recipeId: RECIPE });
  const [recipe, rating] = ["recipes", "recipe_ratings"].map((t) => ratingQueries(h).find((q) => q.table === t)!);
  assertEquals(recipe.filters, [{ op: "eq", column: "id", value: RECIPE }]);
  assertEquals(rating.filters, [
    { op: "eq", column: "recipe_id", value: RECIPE },
    { op: "eq", column: "user_id", value: CALLER },
  ]);
});

Deno.test("recipe rating: an upper-case recipeId and recipient id work too", async () => {
  const h = harness();
  const res = await h.handler(ratingPush([AUTHOR.toUpperCase()], { type: "recipe_rating", recipeId: RECIPE.toUpperCase() }));
  assertEquals(await bodyOf(res), counts(1, 0, 0, 0, 0));
});

Deno.test("recipe rating: a rating older than 10 minutes is not_allowed", async () => {
  for (const minutes of [11, 60 * 24]) {
    const h = harness();
    h.db.tables.recipe_ratings[0].created_at = minutesAgo(minutes);
    const res = await h.handler(ratingPush([AUTHOR]));
    assertEquals(await bodyOf(res), counts(0, 0, 0, 0, 1));
    assertEquals(h.sends, []);
  }
  const h = harness();
  h.db.tables.recipe_ratings[0].created_at = minutesAgo(RATING_WINDOW_MS / 60_000 - 0.5);
  assertEquals(await bodyOf(await h.handler(ratingPush([AUTHOR]))), counts(1, 0, 0, 0, 0));
});

Deno.test("recipe rating: a created_at set into the future is not_allowed", async () => {
  const h = harness();
  h.db.tables.recipe_ratings[0].created_at = minutesAgo(-5);
  assertEquals(await bodyOf(await h.handler(ratingPush([AUTHOR]))), counts(0, 0, 0, 0, 1));
});

Deno.test("recipe rating: without the caller's own rating it is not_allowed", async () => {
  const h = harness();
  h.db.tables.recipe_ratings = h.db.tables.recipe_ratings.filter((r) => r.user_id !== CALLER);
  assertEquals(await bodyOf(await h.handler(ratingPush([AUTHOR]))), counts(0, 0, 0, 0, 1));
  assertEquals(h.sends, []);
});

Deno.test("recipe rating: a recipient who is not the recipe's author is not_allowed", async () => {
  const h = harness();
  assertEquals(await bodyOf(await h.handler(ratingPush([STRANGER]))), counts(0, 0, 0, 0, 1));
  // The stranger's own recipe, but the caller never rated it.
  const h2 = harness();
  const res = await h2.handler(ratingPush([STRANGER], { type: "recipe_rating", recipeId: RECIPE_2 }));
  assertEquals(await bodyOf(res), counts(0, 0, 0, 0, 1));
  assertEquals(h.sends.concat(h2.sends), []);
});

Deno.test("recipe rating: two recipients get no exception and no rating lookup", async () => {
  const h = harness();
  const res = await h.handler(ratingPush([AUTHOR, MEMBER]));
  assertEquals(res.status, 200);
  assertEquals(await bodyOf(res), counts(1, 0, 0, 0, 1));
  assertEquals(sentTokens(h), [T_MEMBER]);
  assertEquals(ratingQueries(h), []);
});

Deno.test("recipe rating: a missing or invalid recipeId is not_allowed without a lookup", async () => {
  for (const recipeId of [undefined, "", "not-a-uuid", 123, `${RECIPE} `, [RECIPE]]) {
    const h = harness();
    const res = await h.handler(ratingPush([AUTHOR], { type: "recipe_rating", recipeId }));
    assertEquals(await bodyOf(res), counts(0, 0, 0, 0, 1), `recipeId ${JSON.stringify(recipeId)}`);
    assertEquals(ratingQueries(h), []);
  }
});

Deno.test("recipe rating: another data.type with the same rows is not_allowed", async () => {
  for (const data of [{ type: "item_added", recipeId: RECIPE }, { recipeId: RECIPE }, { type: "Recipe_Rating", recipeId: RECIPE }]) {
    const h = harness();
    assertEquals(await bodyOf(await h.handler(ratingPush([AUTHOR], data))), counts(0, 0, 0, 0, 1));
    assertEquals(ratingQueries(h), []);
  }
});

Deno.test("recipe rating: a failed lookup is not_allowed with 200, not 500", async () => {
  for (const table of ["recipes", "recipe_ratings"]) {
    const h = harness({ failTables: [table] });
    const res = await h.handler(ratingPush([AUTHOR]));
    assertEquals(res.status, 200);
    assertEquals(await bodyOf(res), counts(0, 0, 0, 0, 1));
    assert(h.logs.some((l) => l.endsWith("rating_check=failed")));
  }
});

Deno.test("recipe rating: recipients already allowed cost no extra query", async () => {
  for (const userIds of [[MEMBER], [CALLER]]) {
    const h = harness();
    const res = await h.handler(ratingPush(userIds));
    assertEquals(await bodyOf(res), counts(1, 0, 0, 0, 0));
    assertEquals(ratingQueries(h), []);
  }
});

Deno.test("recipe rating: the old token form has no exception", async () => {
  const h = harness();
  const res = await h.handler(post({ token: T_AUTHOR, data: { type: "recipe_rating", recipeId: RECIPE } }));
  await assertError(res, 403, "Recipient not allowed");
  assertEquals(ratingQueries(h), []);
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
      "fcm_errors=INVALID_ARGUMENT:1,NETWORK:1,QUOTA_EXCEEDED:1,UNREGISTERED:1",
  );
  assert(lines.some((l) => l.includes("mode=token result=failed status=400 code=other")));
  assert(lines.some((l) => l.includes("error=fcm_auth")));
  assert(lines.some((l) => l.includes("error=db")));
});
