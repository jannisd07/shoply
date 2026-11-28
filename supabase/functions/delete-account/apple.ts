// Sign in with Apple pieces of `delete-account`: the identity token as the
// proof of a fresh sign-in, and the code exchange plus token revoke Apple
// expects when an account is deleted (guideline 5.1.1(v)).
//
// Secrets, all three or none: APPLE_TEAM_ID, APPLE_KEY_ID and
// APPLE_PRIVATE_KEY (the "Sign in with Apple" key, the .p8 file as PKCS#8
// PEM). APPLE_BUNDLE_ID defaults to com.dominik.shoply. The identity token
// check needs no secret; without the three only exchange and revoke are
// skipped.
//
// Nothing here logs. Errors carry fixed messages, never a token, code or key.

import {
  createRemoteJWKSet,
  errors,
  importPKCS8,
  type JWTPayload,
  type JWTVerifyGetKey,
  jwtVerify,
  type KeyLike,
  SignJWT,
} from "jose";

export const APPLE_ISSUER = "https://appleid.apple.com";
export const APPLE_KEYS_URL = "https://appleid.apple.com/auth/keys";
export const APPLE_TOKEN_URL = "https://appleid.apple.com/auth/token";
export const APPLE_REVOKE_URL = "https://appleid.apple.com/auth/revoke";
export const DEFAULT_BUNDLE_ID = "com.dominik.shoply";
/** Apple accepts up to six months; one request needs a few seconds. */
export const CLIENT_SECRET_TTL_S = 300;
/** Same skew the handler allows for `iat`, here applied to `exp`. */
const CLOCK_TOLERANCE_S = 60;
const REQUEST_TIMEOUT_MS = 10_000;

export interface AppleIdentityClaims {
  sub: string;
  /** Seconds since the epoch. */
  iat: number;
  /** The nonce the app passed to Apple (the SHA-256 hex of its raw nonce), null when absent. */
  nonce: string | null;
}

/**
 * `invalid`: the token proves nothing (signature, issuer, audience, expiry,
 * claims). `unavailable`: Apple's keys could not be loaded, which says
 * nothing about the token.
 */
export type AppleTokenErrorKind = "invalid" | "unavailable";

export class AppleTokenError extends Error {
  readonly kind: AppleTokenErrorKind;

  constructor(kind: AppleTokenErrorKind) {
    super(`apple identity token ${kind}`);
    this.name = "AppleTokenError";
    this.kind = kind;
  }
}

export interface VerifyAppleTokenOptions {
  audience: string;
  now: Date;
  /** Apple's published keys unless a test passes a local set. */
  jwks?: JWTVerifyGetKey;
}

let appleKeys: JWTVerifyGetKey | undefined;

/** One cached key set per isolate; jose refetches it when Apple rotates a key. */
function remoteAppleKeys(): JWTVerifyGetKey {
  return (appleKeys ??= createRemoteJWKSet(new URL(APPLE_KEYS_URL)));
}

/** jose codes for a key endpoint that timed out, answered non-200 or sent no key set. */
const KEYS_UNAVAILABLE = new Set(["ERR_JWKS_TIMEOUT", "ERR_JWKS_INVALID", "ERR_JOSE_GENERIC"]);

export async function verifyAppleIdentityToken(
  token: string,
  options: VerifyAppleTokenOptions,
): Promise<AppleIdentityClaims> {
  let payload: JWTPayload;
  try {
    const result = await jwtVerify(token, options.jwks ?? remoteAppleKeys(), {
      issuer: APPLE_ISSUER,
      audience: options.audience,
      // Apple signs identity tokens with RS256 only; anything else is forged.
      algorithms: ["RS256"],
      currentDate: options.now,
      clockTolerance: CLOCK_TOLERANCE_S,
    });
    payload = result.payload;
  } catch (err) {
    // A network failure while loading the keys surfaces as a plain TypeError.
    const unavailable = !(err instanceof errors.JOSEError) || KEYS_UNAVAILABLE.has(err.code);
    throw new AppleTokenError(unavailable ? "unavailable" : "invalid");
  }
  const { sub, iat, exp, nonce } = payload;
  // jose only checks the time claims that are present; a token without them would never age.
  if (typeof sub !== "string" || sub.length === 0 || typeof iat !== "number" || typeof exp !== "number") {
    throw new AppleTokenError("invalid");
  }
  return { sub, iat, nonce: typeof nonce === "string" && nonce.length > 0 ? nonce : null };
}

/**
 * Lowercase hex SHA-256 of the raw nonce, the form the app hands Apple
 * (`sha256.convert(utf8.encode(raw)).toString()`), so it equals the token's
 * `nonce` claim only for the request that asked Apple for this token.
 */
export async function appleNonceHash(rawNonce: string): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(rawNonce));
  return Array.from(new Uint8Array(digest), (byte) => byte.toString(16).padStart(2, "0")).join("");
}

export interface AppleConfig {
  teamId: string;
  keyId: string;
  /** PKCS#8 PEM, normalized by appleConfigFromEnv. */
  privateKeyPem: string;
  /** The bundle id: native Sign in with Apple issues codes for it. */
  clientId: string;
}

export interface ClientSecretInput extends AppleConfig {
  now: Date;
}

/** The ES256 JWT Apple wants as `client_secret` on /auth/token and /auth/revoke. */
export async function createAppleClientSecret(input: ClientSecretInput): Promise<string> {
  let key: KeyLike;
  try {
    key = await importPKCS8(input.privateKeyPem, "ES256");
  } catch {
    throw new AppleRequestError("client_secret", null);
  }
  const iat = Math.floor(input.now.getTime() / 1000);
  return await new SignJWT({})
    .setProtectedHeader({ alg: "ES256", kid: input.keyId })
    .setIssuer(input.teamId)
    .setSubject(input.clientId)
    .setAudience(APPLE_ISSUER)
    .setIssuedAt(iat)
    .setExpirationTime(iat + CLIENT_SECRET_TTL_S)
    .sign(key);
}

export type AppleRequestStep = "client_secret" | "token" | "revoke";

export class AppleRequestError extends Error {
  readonly step: AppleRequestStep;
  /** HTTP status from Apple, null when no answer came (or no request was sent). */
  readonly status: number | null;

  constructor(step: AppleRequestStep, status: number | null) {
    super(`apple ${step} failed${status === null ? "" : ` with status ${status}`}`);
    this.name = "AppleRequestError";
    this.step = step;
    this.status = status;
  }
}

export type FetchFn = (url: string, init: RequestInit) => Promise<Response>;

/** Production fetch with a timeout, so a slow Apple cannot hold the function open. */
export const appleFetch: FetchFn = (url, init) =>
  fetch(url, { ...init, signal: AbortSignal.timeout(REQUEST_TIMEOUT_MS) });

export interface AppleTokens {
  refreshToken?: string;
  accessToken?: string;
}

export type AppleTokenHint = "refresh_token" | "access_token";

async function postForm(
  url: string,
  fields: Record<string, string>,
  fetchFn: FetchFn,
  step: AppleRequestStep,
): Promise<Response> {
  let res: Response;
  try {
    res = await fetchFn(url, {
      method: "POST",
      headers: { "Content-Type": "application/x-www-form-urlencoded", Accept: "application/json" },
      body: new URLSearchParams(fields).toString(),
    });
  } catch {
    throw new AppleRequestError(step, null);
  }
  if (!res.ok) {
    await res.body?.cancel();
    throw new AppleRequestError(step, res.status);
  }
  return res;
}

function nonEmptyString(value: unknown): string | undefined {
  return typeof value === "string" && value.length > 0 ? value : undefined;
}

/** Trades the one-time authorization code for Apple tokens (needed for the revoke). */
export async function exchangeAppleCode(
  code: string,
  cfg: AppleConfig,
  fetchFn: FetchFn = appleFetch,
  now: Date = new Date(),
): Promise<AppleTokens> {
  const clientSecret = await createAppleClientSecret({ ...cfg, now });
  const res = await postForm(
    APPLE_TOKEN_URL,
    { client_id: cfg.clientId, client_secret: clientSecret, code, grant_type: "authorization_code" },
    fetchFn,
    "token",
  );
  let body: unknown;
  try {
    body = await res.json();
  } catch {
    throw new AppleRequestError("token", res.status);
  }
  const fields = typeof body === "object" && body !== null ? body as Record<string, unknown> : {};
  const tokens: AppleTokens = {};
  const refreshToken = nonEmptyString(fields.refresh_token);
  const accessToken = nonEmptyString(fields.access_token);
  if (refreshToken) tokens.refreshToken = refreshToken;
  if (accessToken) tokens.accessToken = accessToken;
  return tokens;
}

/** Ends the app's Apple authorization for this person. */
export async function revokeAppleToken(
  token: string,
  hint: AppleTokenHint,
  cfg: AppleConfig,
  fetchFn: FetchFn = appleFetch,
  now: Date = new Date(),
): Promise<void> {
  const clientSecret = await createAppleClientSecret({ ...cfg, now });
  const res = await postForm(
    APPLE_REVOKE_URL,
    { client_id: cfg.clientId, client_secret: clientSecret, token, token_type_hint: hint },
    fetchFn,
    "revoke",
  );
  await res.body?.cancel();
}

export type EnvReader = (name: string) => string | undefined;

const readEnv: EnvReader = (name) => Deno.env.get(name);

/** The audience of identity tokens and the client id for Apple's endpoints. */
export function appleBundleId(env: EnvReader = readEnv): string {
  return env("APPLE_BUNDLE_ID")?.trim() || DEFAULT_BUNDLE_ID;
}

/**
 * Accepts the key as pasted from the .p8 file, with literal "\n" escapes
 * (common when set through a dashboard) or as bare base64.
 */
function normalizePem(raw: string): string {
  const text = raw.replace(/\\n/g, "\n").trim();
  if (text.startsWith("-----BEGIN")) return text;
  return `-----BEGIN PRIVATE KEY-----\n${text.replace(/\s+/g, "")}\n-----END PRIVATE KEY-----`;
}

/** Null unless APPLE_TEAM_ID, APPLE_KEY_ID and APPLE_PRIVATE_KEY are all set. */
export function appleConfigFromEnv(env: EnvReader = readEnv): AppleConfig | null {
  const teamId = env("APPLE_TEAM_ID")?.trim();
  const keyId = env("APPLE_KEY_ID")?.trim();
  const privateKey = env("APPLE_PRIVATE_KEY")?.trim();
  if (!teamId || !keyId || !privateKey) return null;
  return { teamId, keyId, privateKeyPem: normalizePem(privateKey), clientId: appleBundleId(env) };
}
