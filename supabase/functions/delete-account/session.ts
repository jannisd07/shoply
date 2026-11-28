// The caller's session for `delete-account`: who calls (checked by
// _shared/auth.ts getUserId against the auth server) and when this session's
// sign-in happened (the JWT's `amr` claim).
//
// Why `amr` and not `auth.users.last_sign_in_at`: last_sign_in_at is
// account-wide (a sign-in on any device counts) and GoTrue may bump it on a
// token refresh, so it proves nothing about the session that asks to delete.
// The `amr` timestamps belong to the session and stay as they were when the
// session is refreshed; a new sign-in (Google id token, email code) starts a
// new session with a fresh entry.

/** What `authenticate` hands the handler. */
export interface CallerSession {
  userId: string;
  /** Latest sign-in of this session in ms since the epoch, null when the token carries none. */
  sessionAuthAtMs: number | null;
}

/** The bearer token, matched exactly like getUserId matches it. */
export function bearerToken(req: Request): string | null {
  const match = /^Bearer\s+(\S+)\s*$/i.exec(req.headers.get("Authorization") ?? "");
  return match ? match[1] : null;
}

function base64UrlToText(part: string): string | null {
  if (part.length === 0 || !/^[A-Za-z0-9_-]+$/.test(part)) return null;
  const base64 = part.replace(/-/g, "+").replace(/_/g, "/").padEnd(Math.ceil(part.length / 4) * 4, "=");
  try {
    const binary = atob(base64);
    const bytes = Uint8Array.from(binary, (char) => char.charCodeAt(0));
    return new TextDecoder("utf-8", { fatal: true }).decode(bytes);
  } catch {
    return null;
  }
}

/**
 * The payload of a compact JWT, without checking the signature. Only for a
 * token the auth server has already accepted. Null unless it is a JSON object.
 */
export function decodeJwtPayload(jwt: string): Record<string, unknown> | null {
  const parts = jwt.split(".");
  if (parts.length !== 3) return null;
  const text = base64UrlToText(parts[1]);
  if (text === null) return null;
  let payload: unknown;
  try {
    payload = JSON.parse(text);
  } catch {
    return null;
  }
  return typeof payload === "object" && payload !== null && !Array.isArray(payload)
    ? payload as Record<string, unknown>
    : null;
}

/**
 * max(amr[].timestamp) in ms over entries with a numeric timestamp, skipping
 * "token_refresh" (a refresh is not a sign-in). Null when there is none.
 */
export function sessionAuthTimeMs(payload: Record<string, unknown> | null): number | null {
  const amr = payload?.amr;
  if (!Array.isArray(amr)) return null;
  let latest: number | null = null;
  for (const entry of amr) {
    if (typeof entry !== "object" || entry === null) continue;
    const { method, timestamp } = entry as Record<string, unknown>;
    if (method === "token_refresh") continue;
    if (typeof timestamp !== "number" || !Number.isFinite(timestamp) || timestamp <= 0) continue;
    if (latest === null || timestamp > latest) latest = timestamp;
  }
  return latest === null ? null : latest * 1000;
}

/**
 * Verifies the caller with `verify` (getUserId: throws AiError), then reads
 * the sign-in time from the same token. A payload whose `sub` is not the
 * verified user gives no sign-in time, so it can never vouch for another account.
 */
export async function authenticateSession(
  req: Request,
  verify: (req: Request) => Promise<string>,
): Promise<CallerSession> {
  const userId = await verify(req);
  const token = bearerToken(req);
  const payload = token === null ? null : decodeJwtPayload(token);
  const sessionAuthAtMs = payload?.sub === userId ? sessionAuthTimeMs(payload) : null;
  return { userId, sessionAuthAtMs };
}
