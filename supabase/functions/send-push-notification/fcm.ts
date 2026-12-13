// FCM HTTP v1 for `send-push-notification`: the Google OAuth access token of
// the Firebase service account (cached per isolate) and one send per device
// token. Taken over from the pre-G8 index.ts; the message shape (apns and
// android parts) is unchanged.
//
// Nothing here logs. Errors carry fixed words and HTTP statuses only, never a
// token, a key or Google's error text.

export const DEFAULT_PROJECT_ID = "shoply-92f28";
export const OAUTH_URL = "https://oauth2.googleapis.com/token";
export const FCM_SCOPE = "https://www.googleapis.com/auth/firebase.messaging";
/** Per OAuth or send call, so a hanging Google endpoint cannot hold the request. */
export const FCM_TIMEOUT_MS = 10_000;
/** Refresh this long before Google's expiry, so a token never runs out mid-request. */
const REFRESH_MARGIN_S = 60;
const DEFAULT_LIFETIME_S = 3600;

export interface FirebaseConfig {
  projectId: string;
  clientEmail: string;
  /** PKCS#8 PEM. */
  privateKey: string;
}

/** Already cleaned by the handler: strings only, cut to length. */
export interface PushNotification {
  title?: string;
  body?: string;
}

/** FCM only accepts string values in `data`. */
export type PushData = Record<string, string>;

export type FcmSendResult =
  | { ok: true }
  | { ok: false; status: number; code: string | null };

export interface FcmSender {
  /** Throws FcmAuthError when the secrets are missing or the exchange fails. */
  accessToken(): Promise<string>;
  /** FCM's answer for one device token; rejects only when the request itself fails (network, timeout). */
  send(accessToken: string, token: string, notification: PushNotification, data: PushData): Promise<FcmSendResult>;
}

/** Missing Firebase secrets or a failed OAuth exchange; the handler answers 500 without details. */
export class FcmAuthError extends Error {
  constructor(message: string) {
    super(message);
    this.name = "FcmAuthError";
  }
}

/** Null when FIREBASE_CLIENT_EMAIL or FIREBASE_PRIVATE_KEY is not set. */
export function firebaseConfigFromEnv(
  env: (name: string) => string | undefined = (name) => Deno.env.get(name),
): FirebaseConfig | null {
  const clientEmail = env("FIREBASE_CLIENT_EMAIL")?.trim();
  // The dashboard stores the key with literal "\n"; PEM needs real line breaks.
  const privateKey = env("FIREBASE_PRIVATE_KEY")?.replace(/\\n/g, "\n");
  if (!clientEmail || !privateKey) return null;
  const projectId = env("FIREBASE_PROJECT_ID")?.trim() || DEFAULT_PROJECT_ID;
  return { projectId, clientEmail, privateKey };
}

/** The FCM v1 request body, the same as before G8. */
export function buildFcmMessage(token: string, notification: PushNotification, data: PushData) {
  return {
    message: {
      token,
      notification,
      data,
      // iOS: high priority and an alert push type are required for reliable delivery.
      apns: {
        headers: {
          "apns-priority": "10",
          "apns-push-type": "alert",
        },
        payload: {
          aps: {
            alert: notification,
            sound: "default",
            badge: 1,
            "content-available": 1,
            "mutable-content": 1,
          },
        },
      },
      android: {
        priority: "high",
        notification: {
          sound: "default",
          default_vibrate_timings: true,
          default_light_settings: true,
        },
      },
    },
  };
}

function asRecord(value: unknown): Record<string, unknown> | null {
  return typeof value === "object" && value !== null && !Array.isArray(value)
    ? value as Record<string, unknown>
    : null;
}

/**
 * FCM's error code from an error body: the `errorCode` of the FcmError detail
 * (UNREGISTERED, INVALID_ARGUMENT, QUOTA_EXCEEDED, ...), else the gRPC status
 * (NOT_FOUND, ...). Null when the body says neither.
 */
export function fcmErrorCode(body: unknown): string | null {
  const error = asRecord(asRecord(body)?.error);
  if (!error) return null;
  const details = Array.isArray(error.details) ? error.details : [];
  for (const detail of details) {
    const code = asRecord(detail)?.errorCode;
    if (typeof code === "string" && code.length > 0) return code;
  }
  return typeof error.status === "string" && error.status.length > 0 ? error.status : null;
}

function base64UrlFromBytes(bytes: Uint8Array): string {
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

function base64UrlJson(value: unknown): string {
  return base64UrlFromBytes(new TextEncoder().encode(JSON.stringify(value)));
}

function pemToArrayBuffer(pem: string): ArrayBuffer {
  const b64 = pem
    .replace(/-----BEGIN PRIVATE KEY-----/, "")
    .replace(/-----END PRIVATE KEY-----/, "")
    .replace(/\s/g, "");
  const binary = atob(b64);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
  return bytes.buffer;
}

/** The service-account JWT Google exchanges for an access token (RS256). */
export async function signServiceAccountJwt(config: FirebaseConfig, nowS: number): Promise<string> {
  const header = base64UrlJson({ alg: "RS256", typ: "JWT" });
  const payload = base64UrlJson({
    iss: config.clientEmail,
    sub: config.clientEmail,
    aud: OAUTH_URL,
    iat: nowS,
    exp: nowS + DEFAULT_LIFETIME_S,
    scope: FCM_SCOPE,
  });
  const unsigned = `${header}.${payload}`;
  const key = await crypto.subtle.importKey(
    "pkcs8",
    pemToArrayBuffer(config.privateKey),
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const signature = await crypto.subtle.sign("RSASSA-PKCS1-v1_5", key, new TextEncoder().encode(unsigned));
  return `${unsigned}.${base64UrlFromBytes(new Uint8Array(signature))}`;
}

export interface FcmClientOptions {
  fetch?: typeof fetch;
  /** Milliseconds since the epoch. */
  now?: () => number;
  timeoutMs?: number;
}

/**
 * One client per isolate: edge isolates serve many requests, so the access
 * token (valid 1 h) is cached in the closure and shared by parallel requests.
 */
export function createFcmClient(config: FirebaseConfig | null, options: FcmClientOptions = {}): FcmSender {
  const doFetch = options.fetch ?? fetch;
  const nowS = () => Math.floor((options.now?.() ?? Date.now()) / 1000);
  const timeoutMs = options.timeoutMs ?? FCM_TIMEOUT_MS;
  let cached: { token: string; exp: number } | null = null;
  let pending: Promise<string> | null = null;

  async function exchange(cfg: FirebaseConfig): Promise<string> {
    const issuedAt = nowS();
    let assertion: string;
    try {
      assertion = await signServiceAccountJwt(cfg, issuedAt);
    } catch {
      throw new FcmAuthError("could not sign the service account JWT");
    }

    let res: Response;
    try {
      res = await doFetch(OAUTH_URL, {
        method: "POST",
        headers: { "Content-Type": "application/x-www-form-urlencoded" },
        body: new URLSearchParams({
          grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
          assertion,
        }),
        signal: AbortSignal.timeout(timeoutMs),
      });
    } catch {
      throw new FcmAuthError("oauth request failed");
    }
    const body = asRecord(await res.json().catch(() => null));
    const token = body?.access_token;
    if (!res.ok || typeof token !== "string" || token.length === 0) {
      throw new FcmAuthError(`oauth exchange failed (HTTP ${res.status})`);
    }
    const expiresIn = typeof body?.expires_in === "number" && body.expires_in > 0
      ? body.expires_in
      : DEFAULT_LIFETIME_S;
    cached = { token, exp: issuedAt + expiresIn };
    return token;
  }

  return {
    accessToken(): Promise<string> {
      if (!config) return Promise.reject(new FcmAuthError("firebase secrets missing"));
      if (cached && cached.exp - REFRESH_MARGIN_S > nowS()) return Promise.resolve(cached.token);
      // Parallel requests on a cold isolate share one exchange.
      pending ??= exchange(config).finally(() => {
        pending = null;
      });
      return pending;
    },

    async send(accessToken, token, notification, data): Promise<FcmSendResult> {
      const projectId = encodeURIComponent(config?.projectId ?? DEFAULT_PROJECT_ID);
      const res = await doFetch(`https://fcm.googleapis.com/v1/projects/${projectId}/messages:send`, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "Authorization": `Bearer ${accessToken}`,
        },
        body: JSON.stringify(buildFcmMessage(token, notification, data)),
        signal: AbortSignal.timeout(timeoutMs),
      });
      if (res.ok) {
        await res.body?.cancel();
        return { ok: true };
      }
      // A revoked access token: fetch a new one on the next request.
      if (res.status === 401) cached = null;
      const body = await res.json().catch(() => null);
      return { ok: false, status: res.status, code: fcmErrorCode(body) };
    },
  };
}
