// Request handling of the `delete-account` function (package F9), with every
// outside effect injected so the contract can be tested without network.
//
// POST {method: "apple"|"google"|"email", apple_identity_token?, apple_authorization_code?}
// Authorization: Bearer <user JWT>
// 200 {ok: true}                              account deleted (DB + auth user in one transaction)
// 400 {ok: false, error: "bad_request"}        no JSON, over 64 KB, unknown method, apple without token
// 401 {ok: false, error: "unauthorized"}       missing/invalid/anonymous JWT
// 403 {ok: false, error: "reauth_required"}    sign-in not fresh / Apple token not valid for this account
// 405 {ok: false, error: "method_not_allowed"} anything but POST (OPTIONS: CORS preflight)
// 500 {ok: false, error: "delete_failed"}      lookup or RPC failed; nothing was deleted
//
// Order: auth -> body -> reauth -> (Apple: code exchange) -> RPC
// delete_account -> storage removal -> Apple revoke -> 200. Nothing is
// deleted before the reauth check passed. Once the RPC succeeded the answer
// is 200 whatever the best-effort steps after it do.
//
// Logs are fixed words and counts only: never user ids, emails, names,
// tokens, codes or storage paths, and never an outside error message.

import { preflightResponse } from "../_shared/cors.ts";
import { AiError } from "../_shared/errors.ts";
import { jsonResponse, readJsonBody } from "../_shared/http.ts";
import { type AppleIdentityClaims, AppleTokenError, type AppleTokenHint, type AppleTokens } from "./apple.ts";

export const MAX_BODY_BYTES = 64 * 1024;
/** The app proceeds within 5 minutes; 10 leave room for the confirmation alert. */
export const FRESH_WINDOW_MS = 10 * 60 * 1000;
export const FUTURE_SKEW_MS = 60 * 1000;
export const STORAGE_CHUNK = 100;
/**
 * The buckets delete_account lists. list-backgrounds is never touched: a list
 * handed over to another member may still show the image.
 */
export const STORAGE_BUCKETS: ReadonlySet<string> = new Set(["profile-pictures", "meal-photos", "recipe-images"]);

export type DeleteErrorCode =
  | "bad_request"
  | "unauthorized"
  | "reauth_required"
  | "method_not_allowed"
  | "delete_failed";

const STATUS: Readonly<Record<DeleteErrorCode, number>> = {
  bad_request: 400,
  unauthorized: 401,
  reauth_required: 403,
  method_not_allowed: 405,
  delete_failed: 500,
};

export type SignInMethod = "apple" | "google" | "email";
const METHODS: readonly string[] = ["apple", "google", "email"];

/** The parts of a Supabase auth identity the check reads. */
export interface AuthIdentity {
  provider: string;
  id?: string;
  identity_data?: Record<string, unknown>;
}

/** The parts of the admin user lookup the check reads. */
export interface AuthUser {
  last_sign_in_at?: string | null;
  identities?: readonly AuthIdentity[] | null;
}

export interface AppleTokenService {
  exchangeCode(code: string): Promise<AppleTokens>;
  revokeToken(token: string, hint: AppleTokenHint): Promise<void>;
}

export interface StorageObject {
  bucket: string;
  name: string;
}

export interface HandlerDeps {
  /** The caller's user id; throws AiError (unauthorized / provider_error). */
  authenticate(req: Request): Promise<string>;
  /** Admin lookup; null when the user does not exist, throws when the lookup fails. */
  getAuthUser(userId: string): Promise<AuthUser | null>;
  /** Verified claims; throws AppleTokenError (invalid -> 403, unavailable -> 500). */
  verifyAppleIdentityToken(token: string, now: Date): Promise<AppleIdentityClaims>;
  /** Null when the Apple secrets are not set: no code exchange, no revoke. */
  appleTokens: AppleTokenService | null;
  /** The service-role client's rpc. */
  rpc(fn: string, args: Record<string, unknown>): PromiseLike<{ data: unknown; error: unknown }>;
  /** Removes up to STORAGE_CHUNK objects of one bucket; throws when the Storage API fails. */
  removeStorage(bucket: string, paths: string[]): Promise<void>;
  now?: () => Date;
  log?: (line: string) => void;
}

type DeleteRequest =
  | { method: "google" | "email" }
  | { method: "apple"; identityToken: string; authorizationCode: string | null };

/** What the revoke step will do; decided before the RPC because the code is single-use and short-lived. */
type RevokePlan =
  | { kind: "revoke"; token: string; hint: AppleTokenHint }
  | { kind: "skip"; reason: "no_config" | "no_code" | "exchange_failed" | "no_token" }
  | { kind: "none" };

interface Prepared {
  userId: string;
  revoke: RevokePlan;
}

const RPC_COUNTS = ["lists_deleted", "lists_handed_over", "lists_left", "recipes_deleted", "trips_deleted"] as const;

function failure(code: DeleteErrorCode, headers: Record<string, string> = {}): Response {
  return jsonResponse({ ok: false, error: code }, STATUS[code], headers);
}

function asRecord(value: unknown): Record<string, unknown> | null {
  return typeof value === "object" && value !== null && !Array.isArray(value)
    ? value as Record<string, unknown>
    : null;
}

/** Null for anything the contract calls bad_request. */
function parseRequest(body: unknown): DeleteRequest | null {
  const fields = asRecord(body);
  if (!fields) return null;
  const method = fields.method;
  // An array lookup, so "__proto__" or "toString" can never pass as a method.
  if (typeof method !== "string" || !METHODS.includes(method)) return null;
  if (method !== "apple") return { method: method as "google" | "email" };

  const token = fields.apple_identity_token;
  if (typeof token !== "string" || token.length === 0) return null;
  const code = fields.apple_authorization_code;
  let authorizationCode: string | null = null;
  if (typeof code === "string") authorizationCode = code.length > 0 ? code : null;
  else if (code !== undefined && code !== null) return null;
  return { method: "apple", identityToken: token, authorizationCode };
}

function parseTime(value: unknown): number | null {
  if (typeof value !== "string") return null;
  const ms = Date.parse(value);
  return Number.isFinite(ms) ? ms : null;
}

function isFresh(atMs: number, now: Date): boolean {
  const age = now.getTime() - atMs;
  return age <= FRESH_WINDOW_MS && age >= -FUTURE_SKEW_MS;
}

/** Apple user ids of the account, read the way the app reads them. */
function appleSubjects(identities: AuthUser["identities"]): string[] {
  const subjects: string[] = [];
  for (const identity of identities ?? []) {
    if (identity.provider !== "apple") continue;
    const sub = identity.identity_data?.sub;
    const id = typeof sub === "string" && sub.length > 0 ? sub : identity.id;
    if (typeof id === "string" && id.length > 0) subjects.push(id);
  }
  return subjects;
}

/** Valid entries of the RPC's `storage` list, or null when the list is missing. */
function storageOf(result: unknown): StorageObject[] | null {
  const storage = asRecord(result)?.storage;
  if (!Array.isArray(storage)) return null;
  const objects: StorageObject[] = [];
  for (const entry of storage) {
    const fields = asRecord(entry);
    const bucket = fields?.bucket;
    const name = fields?.name;
    if (typeof bucket === "string" && typeof name === "string" && name.length > 0) objects.push({ bucket, name });
  }
  return objects;
}

/** Numbers only, so nothing from the result but counts can reach a log line. */
function countsOf(result: unknown): string {
  const fields = asRecord(result) ?? {};
  return RPC_COUNTS.map((key) => {
    const value = fields[key];
    return `${key}=${typeof value === "number" && Number.isFinite(value) ? value : "?"}`;
  }).join(" ");
}

export function createHandler(deps: HandlerDeps): (req: Request) => Promise<Response> {
  const now = deps.now ?? (() => new Date());
  const log = deps.log ?? ((line: string) => console.log(line));
  const say = (step: string) => log(`[delete-account] ${step}`);

  /** Reauth for the request; a Response when it must stop here. */
  async function checkReauth(request: DeleteRequest, userId: string): Promise<Response | null> {
    let user: AuthUser | null;
    try {
      user = await deps.getAuthUser(userId);
    } catch {
      say("lookup=failed");
      return failure("delete_failed");
    }
    if (!user) {
      // Only a deletion racing this request gets here: the token's account is gone.
      say("lookup=not_found");
      return failure("unauthorized");
    }
    const at = now();
    const required = (reason: string) => {
      say(`reauth=required reason=${reason}`);
      return failure("reauth_required");
    };

    if (request.method !== "apple") {
      // Any fresh sign-in counts, whatever its provider: the app signs in again
      // with the account's own method (Google, or an email code) right before
      // this call, and a sign-in of any kind inside the window proves the
      // person holds the account now. A matching provider would add nothing.
      const signedIn = parseTime(user.last_sign_in_at);
      if (signedIn === null) return required("no_sign_in");
      if (!isFresh(signedIn, at)) return required("stale");
      say(`reauth=ok method=${request.method}`);
      return null;
    }

    // Apple re-confirms without a new Supabase sign-in, so the signed identity
    // token is the proof, and it must belong to this account's Apple identity.
    const subjects = appleSubjects(user.identities);
    if (subjects.length === 0) return required("no_apple_identity");
    let claims: AppleIdentityClaims;
    try {
      claims = await deps.verifyAppleIdentityToken(request.identityToken, at);
    } catch (err) {
      if (err instanceof AppleTokenError && err.kind === "unavailable") {
        say("apple_keys=unavailable");
        return failure("delete_failed");
      }
      return required("token_invalid");
    }
    if (!subjects.includes(claims.sub)) return required("apple_mismatch");
    if (!isFresh(claims.iat * 1000, at)) return required("token_stale");
    say("reauth=ok method=apple");
    return null;
  }

  /** Exchanges the code before the RPC: Apple's codes are single-use and expire within minutes. */
  async function planRevoke(request: DeleteRequest): Promise<RevokePlan> {
    if (request.method !== "apple") return { kind: "none" };
    if (!deps.appleTokens) return { kind: "skip", reason: "no_config" };
    if (!request.authorizationCode) return { kind: "skip", reason: "no_code" };
    let tokens: AppleTokens;
    try {
      tokens = await deps.appleTokens.exchangeCode(request.authorizationCode);
    } catch {
      // Revoking is best effort; it never blocks the deletion.
      say("apple_exchange=failed");
      return { kind: "skip", reason: "exchange_failed" };
    }
    if (tokens.refreshToken) {
      say("apple_exchange=ok");
      return { kind: "revoke", token: tokens.refreshToken, hint: "refresh_token" };
    }
    if (tokens.accessToken) {
      say("apple_exchange=ok");
      return { kind: "revoke", token: tokens.accessToken, hint: "access_token" };
    }
    say("apple_exchange=no_token");
    return { kind: "skip", reason: "no_token" };
  }

  async function prepare(req: Request): Promise<Response | Prepared> {
    let userId: string;
    try {
      userId = await deps.authenticate(req);
    } catch (err) {
      if (err instanceof AiError && err.code === "unauthorized") {
        say("auth=unauthorized");
        return failure("unauthorized");
      }
      say("auth=unavailable");
      return failure("delete_failed");
    }

    let request: DeleteRequest | null;
    try {
      request = parseRequest(await readJsonBody(req, MAX_BODY_BYTES));
    } catch {
      request = null;
    }
    if (!request) {
      say("body=bad_request");
      return failure("bad_request");
    }

    const denied = await checkReauth(request, userId);
    if (denied) return denied;
    return { userId, revoke: await planRevoke(request) };
  }

  /** Removes the listed objects per bucket in chunks, each retried once. Never throws. */
  async function removeStorage(result: unknown): Promise<void> {
    const objects = storageOf(result);
    if (!objects) {
      say("storage=unreadable");
      return;
    }
    const byBucket = new Map<string, Set<string>>();
    let skipped = 0;
    for (const { bucket, name } of objects) {
      if (!STORAGE_BUCKETS.has(bucket)) {
        skipped++;
        continue;
      }
      const names = byBucket.get(bucket) ?? new Set<string>();
      names.add(name);
      byBucket.set(bucket, names);
    }

    const attempt = async (bucket: string, paths: string[]): Promise<boolean> => {
      try {
        await deps.removeStorage(bucket, paths);
        return true;
      } catch {
        return false;
      }
    };
    let total = 0;
    let leftover = 0;
    for (const [bucket, names] of byBucket) {
      const paths = [...names];
      total += paths.length;
      for (let i = 0; i < paths.length; i += STORAGE_CHUNK) {
        const chunk = paths.slice(i, i + STORAGE_CHUNK);
        if (!(await attempt(bucket, chunk)) && !(await attempt(bucket, chunk))) leftover += chunk.length;
      }
    }
    say(`storage objects=${total} leftover=${leftover}${skipped > 0 ? ` skipped=${skipped}` : ""}`);
  }

  async function revoke(plan: RevokePlan): Promise<void> {
    if (plan.kind === "none") return;
    if (plan.kind === "skip" || !deps.appleTokens) {
      say(`apple_revoke=skipped reason=${plan.kind === "skip" ? plan.reason : "no_config"}`);
      return;
    }
    try {
      await deps.appleTokens.revokeToken(plan.token, plan.hint);
      say("apple_revoke=ok");
    } catch {
      say("apple_revoke=failed");
    }
  }

  return async (req) => {
    if (req.method === "OPTIONS") return preflightResponse();
    if (req.method !== "POST") {
      say("http_method=not_allowed");
      return failure("method_not_allowed", { Allow: "POST, OPTIONS" });
    }

    let prepared: Prepared;
    try {
      const outcome = await prepare(req);
      if (outcome instanceof Response) return outcome;
      prepared = outcome;
    } catch {
      say("prepare=failed");
      return failure("delete_failed");
    }

    let result: unknown;
    try {
      const { data, error } = await deps.rpc("delete_account", { p_user_id: prepared.userId });
      if (error) throw new Error("rpc returned an error");
      result = data;
    } catch {
      // One transaction: a failed RPC rolled back, nothing is deleted.
      say("rpc=failed");
      return failure("delete_failed");
    }
    say(`rpc=ok ${countsOf(result)}`);

    // The account is gone from here on: what follows is best effort and the answer stays 200.
    try {
      await removeStorage(result);
      await revoke(prepared.revoke);
    } catch {
      say("cleanup=failed");
    }
    say("done status=200");
    return jsonResponse({ ok: true });
  };
}
