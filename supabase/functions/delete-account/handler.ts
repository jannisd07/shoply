// Request handling of the `delete-account` function (package F9), with every
// outside effect injected so the contract can be tested without network.
//
// POST {method: "apple"|"google"|"email", apple_identity_token?, apple_nonce?, apple_authorization_code?}
// Authorization: Bearer <user JWT>
// 200 {ok: true}                              account deleted (DB + auth user in one transaction)
// 400 {ok: false, error: "bad_request"}        no JSON, over 64 KB, unknown method, apple without token or nonce
// 401 {ok: false, error: "unauthorized"}       missing/invalid/anonymous JWT
// 403 {ok: false, error: "reauth_required"}    session sign-in not fresh / Apple token not valid for this account
// 405 {ok: false, error: "method_not_allowed"} anything but POST (OPTIONS: CORS preflight)
// 500 {ok: false, error: "delete_failed"}      lookup or RPC failed; nothing was deleted
//
// Order: auth -> body -> reauth -> RPC delete_account -> 200. Then, in the
// background: Apple code exchange + revoke, then storage removal. Nothing is
// deleted before the reauth check passed, and the single-use Apple code is
// only spent once the account is gone. The answer goes out right after the
// RPC, so a slow Storage or Apple call can never turn a deletion into an
// error the app would read as "nothing was deleted".
//
// Freshness (10 min, 60 s skew into the future):
// - google/email: the sign-in time of the calling session (JWT `amr`, see session.ts).
// - apple: the identity token's `iat`; its `sub` must be the account's Apple id
//   and its `nonce` the SHA-256 hex of the `apple_nonce` the app sends.
//
// Logs are fixed words and counts only: never user ids, emails, names,
// tokens, codes, nonces or storage paths, and never an outside error message.

import { preflightResponse } from "../_shared/cors.ts";
import { AiError } from "../_shared/errors.ts";
import {
  type AppleIdentityClaims,
  appleNonceHash,
  AppleTokenError,
  type AppleTokenHint,
  type AppleTokens,
} from "./apple.ts";
import { jsonResponse, MAX_BODY_BYTES, readJsonBody } from "./http.ts";
import type { CallerSession } from "./session.ts";

/** The app proceeds within 5 minutes; 10 leave room for the confirmation alert. */
export const FRESH_WINDOW_MS = 10 * 60 * 1000;
export const FUTURE_SKEW_MS = 60 * 1000;
export const STORAGE_CHUNK = 100;
/** Per Storage or Apple call, so the background clean-up always ends. */
export const STEP_TIMEOUT_MS = 10_000;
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

/** The parts of the admin user lookup the check reads (`last_sign_in_at` is not one of them). */
export interface AuthUser {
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
  /** The verified caller and the session's sign-in time; throws AiError (unauthorized / provider_error). */
  authenticate(req: Request): Promise<CallerSession>;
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
  /**
   * Keeps the clean-up running after the response (EdgeRuntime.waitUntil).
   * The task never rejects. Default: let it run.
   */
  background?: (task: Promise<void>) => void;
  /** Timeout per Storage or Apple call; default STEP_TIMEOUT_MS. */
  stepTimeoutMs?: number;
  now?: () => Date;
  log?: (line: string) => void;
}

type DeleteRequest =
  | { method: "google" | "email" }
  | { method: "apple"; identityToken: string; nonce: string; authorizationCode: string | null };

interface Prepared {
  userId: string;
  request: DeleteRequest;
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

function nonEmptyString(value: unknown): string | null {
  return typeof value === "string" && value.length > 0 ? value : null;
}

/** Null for anything the contract calls bad_request. */
function parseRequest(body: unknown): DeleteRequest | null {
  const fields = asRecord(body);
  if (!fields) return null;
  const method = fields.method;
  // An array lookup, so "__proto__" or "toString" can never pass as a method.
  if (typeof method !== "string" || !METHODS.includes(method)) return null;
  if (method !== "apple") return { method: method as "google" | "email" };

  const token = nonEmptyString(fields.apple_identity_token);
  const nonce = nonEmptyString(fields.apple_nonce);
  if (token === null || nonce === null) return null;
  const code = fields.apple_authorization_code;
  let authorizationCode: string | null = null;
  if (typeof code === "string") authorizationCode = code.length > 0 ? code : null;
  else if (code !== undefined && code !== null) return null;
  return { method: "apple", identityToken: token, nonce, authorizationCode };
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

/** Rejects after `ms`; the timer is cleared as soon as `work` settles. */
function withTimeout<T>(work: PromiseLike<T>, ms: number): Promise<T> {
  let timer: ReturnType<typeof setTimeout> | undefined;
  const timeout = new Promise<never>((_, reject) => {
    timer = setTimeout(() => reject(new Error("timed out")), ms);
  });
  return Promise.race([Promise.resolve(work), timeout]).finally(() => clearTimeout(timer));
}

export function createHandler(deps: HandlerDeps): (req: Request) => Promise<Response> {
  const now = deps.now ?? (() => new Date());
  const log = deps.log ?? ((line: string) => console.log(line));
  const say = (step: string) => log(`[delete-account] ${step}`);
  const stepTimeoutMs = deps.stepTimeoutMs ?? STEP_TIMEOUT_MS;
  const background = deps.background ?? ((_task: Promise<void>) => {});

  /** Reauth for the request; a Response when it must stop here. */
  async function checkReauth(request: DeleteRequest, session: CallerSession): Promise<Response | null> {
    let user: AuthUser | null;
    try {
      user = await deps.getAuthUser(session.userId);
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
      // The calling session must itself be a fresh sign-in. Its provider does
      // not matter: the app signs in again with the account's own method
      // (Google, or an email code) right before this call, which starts a new
      // session, and holding a session that new is the proof. A sign-in on
      // another device or a token refresh does not make this session fresh.
      if (session.sessionAuthAtMs === null) return required("no_amr");
      if (!isFresh(session.sessionAuthAtMs, at)) return required("stale");
      say(`reauth=ok method=${request.method}`);
      return null;
    }

    // Apple re-confirms without a new Supabase session, so the signed identity
    // token is the proof: issued for this request (nonce), for this account's
    // Apple identity (sub), and recently (iat).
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
    if (claims.nonce === null || claims.nonce !== await appleNonceHash(request.nonce)) {
      return required("nonce_mismatch");
    }
    if (!isFresh(claims.iat * 1000, at)) return required("token_stale");
    say("reauth=ok method=apple");
    return null;
  }

  async function prepare(req: Request): Promise<Response | Prepared> {
    let session: CallerSession;
    try {
      session = await deps.authenticate(req);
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

    const denied = await checkReauth(request, session);
    if (denied) return denied;
    return { userId: session.userId, request };
  }

  /** Exchange and revoke, only after the RPC: the code is single-use. Never throws. */
  async function revokeApple(request: DeleteRequest): Promise<void> {
    if (request.method !== "apple") return;
    const apple = deps.appleTokens;
    if (!apple) return say("apple_revoke=skipped reason=no_config");
    if (!request.authorizationCode) return say("apple_revoke=skipped reason=no_code");

    let tokens: AppleTokens;
    try {
      tokens = await withTimeout(apple.exchangeCode(request.authorizationCode), stepTimeoutMs);
    } catch {
      say("apple_exchange=failed");
      return say("apple_revoke=skipped reason=exchange_failed");
    }
    const target: { token: string; hint: AppleTokenHint } | null = tokens.refreshToken
      ? { token: tokens.refreshToken, hint: "refresh_token" }
      : tokens.accessToken
      ? { token: tokens.accessToken, hint: "access_token" }
      : null;
    if (!target) {
      say("apple_exchange=no_token");
      return say("apple_revoke=skipped reason=no_token");
    }
    say("apple_exchange=ok");
    try {
      await withTimeout(apple.revokeToken(target.token, target.hint), stepTimeoutMs);
      say("apple_revoke=ok");
    } catch {
      say("apple_revoke=failed");
    }
  }

  /** Removes the listed objects per bucket in chunks, each retried once. Never throws. */
  async function removeStorage(result: unknown): Promise<void> {
    const objects = storageOf(result);
    if (!objects) return say("storage=unreadable");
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
        await withTimeout(deps.removeStorage(bucket, paths), stepTimeoutMs);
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

  /** Apple first: its code expires minutes after the sign-in, storage has no deadline. */
  async function cleanUp(result: unknown, request: DeleteRequest): Promise<void> {
    try {
      await revokeApple(request);
    } catch {
      say("apple_revoke=failed");
    }
    try {
      await removeStorage(result);
    } catch {
      say("storage=failed");
    }
    say("cleanup=done");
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

    // The account is gone: answer now, clean up behind the response.
    const response = jsonResponse({ ok: true });
    say("respond status=200");
    try {
      background(cleanUp(result, prepared.request));
    } catch {
      say("background=failed");
    }
    return response;
  };
}
