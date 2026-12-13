// Request handling of `send-push-notification` (package G8), with every
// outside effect injected so the contract can be tested without network.
//
// POST, Authorization: Bearer <user JWT> (OPTIONS: CORS preflight)
//
// New (G8 builds): {"user_ids": [uuid, ...], "notification": {title?, body?}, "data"?: {...}}
//   200 {sent, skipped, removed, failed, not_allowed}   one count per distinct recipient
//   400 {error: "user_ids invalid"}                     not an array, 0 or over 100 entries, an entry not a UUID
//   skipped also counts recipients whose token is withheld by the shared-token lock (below)
// Old (builds before G8): {"token": "<FCM token>", "notification", "data"}
//   200 {success: true}
//   403 {error: "Recipient not allowed"}                token unknown, its owner shares no list with the caller,
//                                                       or the shared-token lock withholds it
//   410 {error: "Token invalid", shouldRemove: true}    FCM said UNREGISTERED (token deleted here) or INVALID_ARGUMENT
//   4xx/5xx {error: "FCM send failed", code}            any other FCM error, with FCM's status
// Both:
//   400 {error: "Recipients required"}                  neither user_ids nor token (also: body not JSON or over 64 KB)
//   401 {error: "Unauthorized"}                         no bearer token, or not a valid user session
//   405 {error: "Method not allowed"}
//   500 {error: "Internal error"}                       Firebase secrets missing, OAuth failed, database or auth down
//
// This function never answers "FCM token required". That 400 is what the
// functions deployed before G8 say to a call without `token`, and it is how
// the app recognises them and falls back to sending per token.
//
// Who may be notified: the caller, and every person who shares a list with
// the caller (owner via shopping_lists.owner_id or a list_members row, on
// either side). Checked for all recipients at once with two queries.
//
// Rating path (user_ids form only, decision D2 of G8 review round 2): every
// request with data.type "recipe_rating" goes this way and nowhere else, even
// when the recipient shares a list with the caller. It is the push to a
// recipe's author after a first rating (recipe_service.dart rateRecipe):
// 1. exactly one recipient, not the caller, and data.recipeId a UUID;
// 2. (service role) that recipe's author_id is the recipient, and the caller's
//    recipe_ratings row for it was created at most 10 minutes ago (not more
//    than 60 s in the future);
// 3. a row (recipe_id, rater_id) is inserted into recipe_rating_pushes BEFORE
//    sending, so one rater notifies one author once per recipe, even with two
//    calls at the same time. 23505 (already there) logs
//    rating_check=already_sent; any other error, also the table not existing
//    yet (42P01 / PGRST205), logs rating_check=failed. A send that fails after
//    the insert is not retried.
// Anything failing in 1-3 counts as not_allowed (200, not 500; a failed token
// read or OAuth later is still 500, as in the user_ids form). Title and
// body are built here in the recipient's users.language ('en' English, else
// German) from the rater's display_name (trimmed, 60 chars; empty or with an
// '@' -> "Jemand"/"Someone"), the recipe name (80 chars) and the rating
// (clamped to 1-5 stars); the client's title and body are ignored and FCM gets
// data {type, recipeId} only. A failed name/language lookup falls back to the
// defaults in German and still sends.
//
// Shared-token lock (G8 follow-up after the security review, 13.12.2026):
// until stage 2 (d) every account can read every users.fcm_token and write
// any value into its own row, and the caller may always notify themselves.
// So a token that sits in more than one users row is never sent to: such a
// row cannot prove it is the device's real owner. Checked with the service
// role over ALL rows holding the token (not only the recipients'), in blocks
// of TOKEN_CHECK_CHUNK tokens; in the old form the owner lookup already is
// that list. A block that fails, or may have been cut at PostgREST's
// max-rows (count: "exact" above the rows returned; without a count,
// HOLDER_ROW_CAP rows or more), fails closed for its own tokens only: they
// count as skipped (logged holder_check_failed=), the other blocks' tokens
// are delivered. A token that is not a plain FCM token (FCM_TOKEN: letters,
// digits, '_', '-', ':', at most MAX_TOKEN_CHARS) is not sent either, so a variant of a foreign token
// (a trailing space, say) cannot slip past the exact-match check. Both count
// as skipped in the answer and separately in the log (shared_token=,
// bad_token=); the old form answers 403.
// Accepted cost: a device on which two accounts were signed in and the first
// still holds the token gets no pushes until one of them gives it up; the
// app clears its token before signing out (SupabaseService.signOut).
// Not covered: a token held by no row any more (signed out, master switch
// off) is still a valid FCM token; whoever harvested it before can write it
// into their own row as its only holder. Stage 2 (d) stops the harvesting;
// already harvested tokens stay usable until the app deletes its FCM token
// on sign-out (OPEN-ISSUES).
//
// Cleaning: notification keeps only string title (200 code points) and body
// (1000); data must be a flat object, every value becomes a string (numbers
// and booleans via String, everything else as JSON), null values are dropped,
// at most 30 keys.
//
// Logs are fixed words, counts and FCM error codes only: never tokens, user
// ids, titles, texts or data values.

import type { FcmSender, FcmSendResult, PushData, PushNotification } from "./fcm.ts";
import { FcmAuthError } from "./fcm.ts";
import { jsonResponse, MAX_BODY_BYTES, preflightResponse, readJsonBody } from "./http.ts";

export const MAX_USER_IDS = 100;
export const MAX_TITLE_CHARS = 200;
export const MAX_BODY_CHARS = 1000;
export const MAX_DATA_KEYS = 30;
/** `data.type` of the push to a recipe's author after a first rating. */
export const RECIPE_RATING_TYPE = "recipe_rating";
/** A rating older than this sends nothing: the push belongs to the moment of rating. */
export const RATING_WINDOW_MS = 10 * 60 * 1000;
/** Tolerated clock difference between database and function; a later created_at is refused. */
export const CLOCK_SKEW_MS = 60 * 1000;
/** One row per (recipe, rater) whose rating push went out (stage 1 migration of G8). */
export const RATING_MARKER_TABLE = "recipe_rating_pushes";
export const MAX_RATER_CHARS = 60;
/** Tokens per holder-check query, so the PostgREST URL stays short (FCM tokens are about 160 characters). */
export const TOKEN_CHECK_CHUNK = 20;
/** Supabase's default PostgREST max-rows; without an exact count a holder block this long may be cut and fails closed. */
export const HOLDER_ROW_CAP = 1000;
/** FCM registration tokens are about 160 characters; a longer value is never sent to. */
export const MAX_TOKEN_CHARS = 512;

/** What an FCM registration token looks like; anything else is never sent to. */
const FCM_TOKEN = new RegExp(`^[A-Za-z0-9_:-]{1,${MAX_TOKEN_CHARS}}$`);
export const MAX_RECIPE_NAME_CHARS = 80;

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
/** FCM codes are upper-case words; anything else is logged as "other". */
const LOGGABLE_CODE = /^[A-Z][A-Z0-9_]{0,63}$/;

/** What a PostgREST query resolves to (the parts the handler reads). */
export interface DbResult {
  data: unknown;
  error: unknown;
  /** The total number of matching rows, with select(..., { count: "exact" }). */
  count?: number | null;
}

/** The slice of the supabase-js query builder the handler uses. */
export interface DbQuery extends PromiseLike<DbResult> {
  eq(column: string, value: string): DbQuery;
  in(column: string, values: readonly string[]): DbQuery;
}

export interface DbTable {
  select(columns: string, options?: { count: "exact" }): DbQuery;
  update(values: Record<string, unknown>): DbQuery;
  insert(values: Record<string, unknown>): DbQuery;
}

/** Service-role access (bypasses RLS): permission checks, token read and cleanup, rating marker. */
export interface Db {
  from(table: string): DbTable;
}

export interface HandlerDeps {
  /**
   * The caller's user id for a bearer token, null when it is not a valid user
   * session. Throws when the auth server cannot answer (the handler answers 500).
   */
  authenticate(jwt: string): Promise<string | null>;
  db: Db;
  fcm: FcmSender;
  now?: () => Date;
  log?: (line: string) => void;
}

/** A query failed; the handler answers 500 without details. */
class DbError extends Error {
  constructor(message: string) {
    super(message);
    this.name = "DbError";
  }
}

type PushRequest =
  | { kind: "user_ids"; userIds: string[]; notification: PushNotification; data: PushData }
  | { kind: "token"; token: string; notification: PushNotification; data: PushData }
  | { kind: "user_ids_invalid" }
  | { kind: "no_recipients" };

type Outcome = "sent" | "removed" | "failed";

interface Counts {
  sent: number;
  skipped: number;
  removed: number;
  failed: number;
  not_allowed: number;
}

function asRecord(value: unknown): Record<string, unknown> | null {
  return typeof value === "object" && value !== null && !Array.isArray(value)
    ? value as Record<string, unknown>
    : null;
}

/** Cuts by code points, so an emoji is never split in half. */
function truncate(text: string, max: number): string {
  if (text.length <= max) return text;
  const chars = Array.from(text);
  return chars.length <= max ? text : chars.slice(0, max).join("");
}

export function cleanNotification(value: unknown): PushNotification {
  const fields = asRecord(value);
  const notification: PushNotification = {};
  if (!fields) return notification;
  if (typeof fields.title === "string") notification.title = truncate(fields.title, MAX_TITLE_CHARS);
  if (typeof fields.body === "string") notification.body = truncate(fields.body, MAX_BODY_CHARS);
  return notification;
}

function dataValue(value: unknown): string {
  if (typeof value === "string") return value;
  if (typeof value === "number" || typeof value === "boolean") return String(value);
  return JSON.stringify(value);
}

export function cleanData(value: unknown): PushData {
  const fields = asRecord(value);
  if (!fields) return {};
  const entries: Array<[string, string]> = [];
  for (const [key, entry] of Object.entries(fields)) {
    if (entry === null || entry === undefined) continue;
    if (entries.length >= MAX_DATA_KEYS) break;
    entries.push([key, dataValue(entry)]);
  }
  // fromEntries defines own properties, so a "__proto__" key stays a plain key.
  return Object.fromEntries(entries);
}

export type RatingLanguage = "de" | "en";

/** 'en' (any case, surrounding spaces) is English; everything else, also missing, is German. */
export function ratingLanguage(value: unknown): RatingLanguage {
  return typeof value === "string" && value.trim().toLowerCase() === "en" ? "en" : "de";
}

/** The rater's display name for the text, or null for the fallback (empty, or an email address). */
export function raterName(value: unknown): string | null {
  if (typeof value !== "string") return null;
  const name = value.trim();
  if (name.length === 0 || name.includes("@")) return null;
  return truncate(name, MAX_RATER_CHARS).trimEnd();
}

/** Whole stars from 1 to 5; a value that is not a number counts as 1. */
export function clampRating(value: unknown): number {
  const rating = typeof value === "number" ? value : Number(value);
  if (!Number.isFinite(rating)) return 1;
  return Math.min(5, Math.max(1, Math.round(rating)));
}

/** Title and body of the rating push, built only from database values. */
export function buildRatingNotification(
  language: RatingLanguage,
  rater: string | null,
  recipeName: unknown,
  rating: unknown,
): PushNotification {
  const recipe = typeof recipeName === "string" ? truncate(recipeName.trim(), MAX_RECIPE_NAME_CHARS).trimEnd() : "";
  const stars = clampRating(rating);
  const starText = "⭐".repeat(stars);
  if (language === "en") {
    return { title: "New rating", body: `${rater ?? "Someone"} rated "${recipe}" ${starText} (${stars}/5)` };
  }
  return { title: "Neue Bewertung", body: `${rater ?? "Jemand"} hat „${recipe}“ bewertet: ${starText} (${stars}/5)` };
}

/** Distinct lower-case ids, or null when the list breaks the contract. */
function parseUserIds(value: unknown): string[] | null {
  if (!Array.isArray(value) || value.length < 1 || value.length > MAX_USER_IDS) return null;
  const ids = new Set<string>();
  for (const entry of value) {
    if (typeof entry !== "string" || !UUID.test(entry)) return null;
    ids.add(entry.toLowerCase());
  }
  return [...ids];
}

function parseRequest(body: unknown): PushRequest {
  const fields = asRecord(body);
  if (!fields) return { kind: "no_recipients" };
  const notification = cleanNotification(fields.notification);
  const data = cleanData(fields.data);
  // user_ids decides the form, even next to a token: G8 builds never send both.
  if (Object.hasOwn(fields, "user_ids")) {
    const userIds = parseUserIds(fields.user_ids);
    return userIds ? { kind: "user_ids", userIds, notification, data } : { kind: "user_ids_invalid" };
  }
  if (typeof fields.token === "string" && fields.token.length > 0) {
    return { kind: "token", token: fields.token, notification, data };
  }
  return { kind: "no_recipients" };
}

function bearerToken(req: Request): string | null {
  const match = /^Bearer\s+(\S+)\s*$/i.exec(req.headers.get("Authorization") ?? "");
  return match ? match[1] : null;
}

function loggableCode(code: string | null): string {
  return code !== null && LOGGABLE_CODE.test(code) ? code : "other";
}

function errorKind(err: unknown): string {
  if (err instanceof FcmAuthError) return "fcm_auth";
  if (err instanceof DbError) return "db";
  return "unexpected";
}

async function rows(query: PromiseLike<DbResult>, what: string): Promise<Record<string, unknown>[]> {
  let result: DbResult;
  try {
    result = await query;
  } catch {
    throw new DbError(`${what} failed`);
  }
  if (result.error || !Array.isArray(result.data)) throw new DbError(`${what} failed`);
  return result.data.map((row) => asRecord(row) ?? {});
}

function idOf(value: unknown): string | null {
  return typeof value === "string" && value.length > 0 ? value.toLowerCase() : null;
}

const unauthorized = () => jsonResponse({ error: "Unauthorized" }, 401);
const internalError = () => jsonResponse({ error: "Internal error" }, 500);

export function createHandler(deps: HandlerDeps): (req: Request) => Promise<Response> {
  const log = deps.log ?? ((line: string) => console.log(line));
  const say = (line: string) => log(`[send-push-notification] ${line}`);
  const now = deps.now ?? (() => new Date());
  const { db, fcm } = deps;

  /** True for a created_at within the rating window (a date in the future beyond the skew is refused). */
  function isFreshRating(createdAt: unknown): boolean {
    const created = typeof createdAt === "string" ? Date.parse(createdAt) : NaN;
    const at = now().getTime();
    return Number.isFinite(created) && at - created <= RATING_WINDOW_MS && created - at <= CLOCK_SKEW_MS;
  }

  /**
   * Step 2 of the rating path: the recipe's name and the caller's rating when
   * the recipient wrote the recipe and the rating is fresh, else null. Throws
   * DbError when a query fails.
   */
  async function checkRating(
    callerId: string,
    recipient: string,
    recipeId: string,
  ): Promise<{ recipeName: unknown; rating: unknown } | null> {
    const [recipes, ratings] = await Promise.all([
      rows(db.from("recipes").select("name, author_id").eq("id", recipeId), "recipe"),
      rows(db.from("recipe_ratings").select("rating, created_at").eq("recipe_id", recipeId).eq("user_id", callerId), "rating"),
    ]);
    const recipe = recipes.find((row) => idOf(row.author_id) === recipient);
    const rating = ratings.find((row) => isFreshRating(row.created_at));
    return recipe && rating ? { recipeName: recipe.name, rating: rating.rating } : null;
  }

  /** Step 3: claims the one push per (recipe, rater). Never throws. */
  async function claimRatingPush(recipeId: string, callerId: string): Promise<"ok" | "already_sent" | "failed"> {
    try {
      const { error } = await db.from(RATING_MARKER_TABLE).insert({ recipe_id: recipeId, rater_id: callerId });
      if (!error) return "ok";
      // 23505: the row exists, this rater already notified this author.
      return asRecord(error)?.code === "23505" ? "already_sent" : "failed";
    } catch {
      return "failed";
    }
  }

  /** Step 4: the text in the recipient's language; lookups are cosmetic, so failures fall back. */
  async function ratingText(callerId: string, recipient: string, recipeName: unknown, rating: unknown) {
    let language: RatingLanguage = "de";
    let rater: string | null = null;
    try {
      const users = await rows(
        db.from("users").select("id, display_name, language").in("id", [callerId, recipient]),
        "names",
      );
      rater = raterName(users.find((row) => idOf(row.id) === callerId)?.display_name);
      language = ratingLanguage(users.find((row) => idOf(row.id) === recipient)?.language);
    } catch {
      say("rating_text=fallback");
    }
    return buildRatingNotification(language, rater, recipeName, rating);
  }

  /** The rating path (see the header). Answers like the user_ids form; only a failed token read or OAuth is 500. */
  async function sendRatingPush(callerId: string, userIds: string[], data: PushData): Promise<Response> {
    const denied = (reason: "denied" | "already_sent" | "failed") => {
      say(`rating_check=${reason}`);
      return deliverTo("recipe_rating", userIds.length, new Set(), {}, {});
    };
    const recipient = userIds[0];
    const recipeId = data.recipeId;
    if (userIds.length !== 1 || recipient === callerId || typeof recipeId !== "string" || !UUID.test(recipeId)) {
      return denied("denied");
    }
    const recipe = recipeId.toLowerCase();

    let checked: Awaited<ReturnType<typeof checkRating>>;
    try {
      checked = await checkRating(callerId, recipient, recipe);
    } catch {
      return denied("failed");
    }
    if (!checked) return denied("denied");

    // Before sending: of two calls at the same time only one gets the row.
    const claim = await claimRatingPush(recipe, callerId);
    if (claim !== "ok") return denied(claim);
    say("rating_check=allowed");

    const notification = await ratingText(callerId, recipient, checked.recipeName, checked.rating);
    return deliverTo("recipe_rating", 1, new Set([recipient]), notification, {
      type: RECIPE_RATING_TYPE,
      recipeId: recipe,
    });
  }

  /** The ids among `others` that share at least one list with the caller (two queries, run together). */
  async function sharingWith(callerId: string, others: string[]): Promise<Set<string>> {
    const shared = new Set<string>();
    if (others.length === 0) return shared;
    const everyone = [callerId, ...others];
    const [members, owned] = await Promise.all([
      rows(db.from("list_members").select("list_id, user_id").in("user_id", everyone), "members"),
      rows(db.from("shopping_lists").select("id, owner_id").in("owner_id", everyone), "lists"),
    ]);

    const listsOf = new Map<string, Set<string>>();
    const add = (user: string | null, list: string | null) => {
      if (!user || !list) return;
      const lists = listsOf.get(user) ?? new Set<string>();
      lists.add(list);
      listsOf.set(user, lists);
    };
    for (const row of members) add(idOf(row.user_id), idOf(row.list_id));
    for (const row of owned) add(idOf(row.owner_id), idOf(row.id));

    const callerLists = listsOf.get(callerId);
    if (!callerLists) return shared;
    for (const other of others) {
      for (const list of listsOf.get(other) ?? []) {
        if (callerLists.has(list)) {
          shared.add(other);
          break;
        }
      }
    }
    return shared;
  }

  /** Clears the token only where it is still the same one (a new sign-in may have replaced it). */
  async function clearToken(userIds: string[], token: string): Promise<boolean> {
    try {
      const { error } = await db.from("users").update({ fcm_token: null }).in("id", userIds).eq("fcm_token", token);
      return !error;
    } catch {
      return false;
    }
  }

  /** One send for one device token and what it means for the people behind it. */
  async function deliver(
    accessToken: string,
    token: string,
    userIds: string[],
    notification: PushNotification,
    data: PushData,
  ): Promise<{ outcome: Outcome; code: string | null }> {
    const result: FcmSendResult = await fcm.send(accessToken, token, notification, data);
    if (result.ok) return { outcome: "sent", code: null };
    if (result.code === "UNREGISTERED") {
      if (await clearToken(userIds, token)) return { outcome: "removed", code: result.code };
      say("cleanup=failed");
      return { outcome: "failed", code: result.code };
    }
    // INVALID_ARGUMENT can also mean a bad payload, so the token stays.
    return { outcome: "failed", code: result.code };
  }

  async function sendToUsers(callerId: string, request: Extract<PushRequest, { kind: "user_ids" }>) {
    const { userIds, notification, data } = request;
    if (data.type === RECIPE_RATING_TYPE) return await sendRatingPush(callerId, userIds, data);
    const others = userIds.filter((id) => id !== callerId);
    const allowed = new Set(await sharingWith(callerId, others));
    if (others.length < userIds.length) allowed.add(callerId);
    return await deliverTo("user_ids", userIds.length, allowed, notification, data);
  }

  /**
   * Every users row holding one of `tokens`, as token -> ids (service role, so
   * rows outside the recipients count too), and the tokens whose block could
   * not be checked: the block failed, or PostgREST may have cut it at its
   * max-rows (more rows counted than returned), which could hide a second
   * holder. Those fail closed in the caller; the other blocks still count.
   */
  async function holdersOf(
    tokens: string[],
  ): Promise<{ holders: Map<string, Set<string>>; unchecked: Set<string> }> {
    const blocks: string[][] = [];
    for (let i = 0; i < tokens.length; i += TOKEN_CHECK_CHUNK) blocks.push(tokens.slice(i, i + TOKEN_CHECK_CHUNK));
    const found = await Promise.all(blocks.map(holderBlock));
    const holders = new Map<string, Set<string>>();
    const unchecked = new Set<string>();
    found.forEach((rowsOfBlock, i) => {
      if (rowsOfBlock === null) {
        for (const token of blocks[i]) unchecked.add(token);
        return;
      }
      for (const row of rowsOfBlock) {
        const id = idOf(row.id);
        const token = row.fcm_token;
        if (!id || typeof token !== "string") continue;
        const ids = holders.get(token) ?? new Set<string>();
        ids.add(id);
        holders.set(token, ids);
      }
    });
    return { holders, unchecked };
  }

  /** The rows of one holder block, or null when it failed or may be cut. */
  async function holderBlock(block: string[]): Promise<Record<string, unknown>[] | null> {
    let result: DbResult;
    try {
      result = await db.from("users").select("id, fcm_token", { count: "exact" }).in("fcm_token", block);
    } catch {
      return null;
    }
    if (result.error || !Array.isArray(result.data)) return null;
    const cut = typeof result.count === "number"
      ? result.count > result.data.length
      : result.data.length >= HOLDER_ROW_CAP;
    if (cut) return null;
    return result.data.map((row) => asRecord(row) ?? {});
  }

  /**
   * Reads the tokens of `allowed`, sends once per device and answers with the
   * counts; everyone of the `recipients` outside `allowed` is not_allowed.
   */
  async function deliverTo(
    mode: string,
    recipients: number,
    allowed: Set<string>,
    notification: PushNotification,
    data: PushData,
  ): Promise<Response> {
    const counts: Counts = { sent: 0, skipped: 0, removed: 0, failed: 0, not_allowed: recipients - allowed.size };
    // Parts of skipped, logged on their own: the shared-token lock (see the header).
    const withheld = { shared: 0, bad: 0, unchecked: 0 };
    const errors = new Map<string, number>();
    const report = () => {
      const codes = [...errors].sort(([a], [b]) => a.localeCompare(b)).map(([code, n]) => `${code}:${n}`).join(",");
      say(
        `mode=${mode} recipients=${recipients} sent=${counts.sent} skipped=${counts.skipped} ` +
          `removed=${counts.removed} failed=${counts.failed} not_allowed=${counts.not_allowed} ` +
          `shared_token=${withheld.shared} bad_token=${withheld.bad}` +
          (withheld.unchecked ? ` holder_check_failed=${withheld.unchecked}` : "") +
          (codes ? ` fcm_errors=${codes}` : ""),
      );
      return jsonResponse(counts, 200);
    };
    if (allowed.size === 0) return report();

    const byToken = new Map<string, string[]>();
    const users = await rows(db.from("users").select("id, fcm_token").in("id", [...allowed]), "tokens");
    for (const row of users) {
      const id = idOf(row.id);
      const token = row.fcm_token;
      if (!id || !allowed.has(id) || typeof token !== "string" || token.length === 0) continue;
      const ids = byToken.get(token) ?? [];
      if (!ids.includes(id)) ids.push(id);
      byToken.set(token, ids);
    }
    let withToken = 0;
    for (const ids of byToken.values()) withToken += ids.length;
    counts.skipped = allowed.size - withToken;

    for (const [token, ids] of byToken) {
      if (FCM_TOKEN.test(token)) continue;
      withheld.bad += ids.length;
      byToken.delete(token);
    }
    if (byToken.size > 0) {
      // Fail closed per block: a token whose block could not be checked is not sent.
      const { holders, unchecked } = await holdersOf([...byToken.keys()]);
      for (const [token, ids] of byToken) {
        if (unchecked.has(token)) {
          withheld.unchecked += ids.length;
          byToken.delete(token);
          continue;
        }
        const holding = new Set([...(holders.get(token) ?? []), ...ids]);
        if (holding.size <= 1) continue;
        withheld.shared += ids.length;
        byToken.delete(token);
      }
    }
    counts.skipped += withheld.shared + withheld.bad + withheld.unchecked;
    if (byToken.size === 0) return report();

    const accessToken = await fcm.accessToken();
    const groups = [...byToken];
    const results = await Promise.allSettled(
      groups.map(([token, ids]) => deliver(accessToken, token, ids, notification, data)),
    );
    results.forEach((result, i) => {
      const people = groups[i][1].length;
      const { outcome, code } = result.status === "fulfilled"
        ? result.value
        : { outcome: "failed" as const, code: "NETWORK" };
      counts[outcome] += people;
      if (outcome !== "sent") {
        const key = loggableCode(code);
        errors.set(key, (errors.get(key) ?? 0) + 1);
      }
    });
    return report();
  }

  /** The pre-G8 contract, kept for old builds; same permission rule. */
  async function sendToToken(callerId: string, request: Extract<PushRequest, { kind: "token" }>) {
    const { token, notification, data } = request;
    if (!FCM_TOKEN.test(token)) {
      say("mode=token result=bad_token");
      return jsonResponse({ error: "Recipient not allowed" }, 403);
    }
    // Every row holding the token (service role), so this is also the shared-token check.
    const owners = [
      ...new Set(
        (await rows(db.from("users").select("id").eq("fcm_token", token), "token owner"))
          .map((row) => idOf(row.id))
          .filter((id): id is string => id !== null),
      ),
    ];
    if (owners.length > 1) {
      say("mode=token result=shared_token");
      return jsonResponse({ error: "Recipient not allowed" }, 403);
    }
    const allowed = owners.includes(callerId) || (await sharingWith(callerId, owners)).size > 0;
    if (!allowed) {
      say("mode=token result=not_allowed");
      return jsonResponse({ error: "Recipient not allowed" }, 403);
    }

    const accessToken = await fcm.accessToken();
    const result = await fcm.send(accessToken, token, notification, data);
    if (result.ok) {
      say("mode=token result=sent");
      return jsonResponse({ success: true }, 200);
    }
    const code = loggableCode(result.code);
    if (result.code === "UNREGISTERED") {
      const cleared = await clearToken(owners, token);
      say(`mode=token result=removed${cleared ? "" : " cleanup=failed"}`);
      return jsonResponse({ error: "Token invalid", shouldRemove: true }, 410);
    }
    if (result.code === "INVALID_ARGUMENT") {
      say(`mode=token result=invalid code=${code}`);
      return jsonResponse({ error: "Token invalid", shouldRemove: true }, 410);
    }
    say(`mode=token result=failed status=${result.status} code=${code}`);
    const status = result.status >= 400 && result.status <= 599 ? result.status : 502;
    return jsonResponse({ error: "FCM send failed", code: code === "other" ? null : code }, status);
  }

  async function handlePost(req: Request): Promise<Response> {
    const jwt = bearerToken(req);
    if (!jwt) {
      say("auth=missing");
      return unauthorized();
    }
    const caller = await deps.authenticate(jwt);
    const callerId = idOf(caller);
    if (!callerId) {
      say("auth=invalid");
      return unauthorized();
    }

    let body: unknown = null;
    try {
      body = await readJsonBody(req, MAX_BODY_BYTES);
    } catch {
      say("body=unreadable");
    }
    const request = parseRequest(body);
    switch (request.kind) {
      case "user_ids_invalid":
        say("body=user_ids_invalid");
        return jsonResponse({ error: "user_ids invalid" }, 400);
      case "no_recipients":
        say("body=no_recipients");
        return jsonResponse({ error: "Recipients required" }, 400);
      case "user_ids":
        return await sendToUsers(callerId, request);
      case "token":
        return await sendToToken(callerId, request);
    }
  }

  return async (req) => {
    if (req.method === "OPTIONS") return preflightResponse();
    if (req.method !== "POST") {
      say("http_method=not_allowed");
      return jsonResponse({ error: "Method not allowed" }, 405, { Allow: "POST, OPTIONS" });
    }
    try {
      return await handlePost(req);
    } catch (err) {
      say(`error=${errorKind(err)}`);
      return internalError();
    }
  };
}
