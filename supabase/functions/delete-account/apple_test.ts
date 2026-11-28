// Tests for apple.ts with locally generated keys and a fake fetch; no network.
// Identity tokens are RS256 like Apple's, the client secret is ES256 like the
// .p8 key Apple hands out.

import { assertEquals, assertRejects } from "@std/assert";
import {
  createLocalJWKSet,
  decodeProtectedHeader,
  errors,
  exportJWK,
  exportPKCS8,
  generateKeyPair,
  type JWTVerifyGetKey,
  jwtVerify,
  type KeyLike,
  SignJWT,
} from "jose";

import {
  APPLE_ISSUER,
  APPLE_REVOKE_URL,
  APPLE_TOKEN_URL,
  appleBundleId,
  appleNonceHash,
  type AppleConfig,
  appleConfigFromEnv,
  AppleRequestError,
  AppleTokenError,
  CLIENT_SECRET_TTL_S,
  createAppleClientSecret,
  DEFAULT_BUNDLE_ID,
  exchangeAppleCode,
  type FetchFn,
  revokeAppleToken,
  verifyAppleIdentityToken,
} from "./apple.ts";

const NOW = new Date("2026-11-28T12:00:00Z");
const NOW_S = Math.floor(NOW.getTime() / 1000);
const AUDIENCE = "com.dominik.shoply";
const SUB = "001234.applesubject.0042";
const KID = "apple-test-key";

const appleKeys = await generateKeyPair("RS256");
const strangerKeys = await generateKeyPair("RS256");
const ecIdentityKeys = await generateKeyPair("ES256");
// The stand-in for the .p8 key: extractable so it can be written out as PEM.
const p8Keys = await generateKeyPair("ES256", { extractable: true });
const P8_PEM = await exportPKCS8(p8Keys.privateKey);

const JWKS = createLocalJWKSet({
  keys: [
    { ...(await exportJWK(appleKeys.publicKey)), kid: KID, alg: "RS256", use: "sig" },
    { ...(await exportJWK(ecIdentityKeys.publicKey)), kid: "ec-key", alg: "ES256", use: "sig" },
  ],
});

const CONFIG: AppleConfig = { teamId: "TEAM123456", keyId: "KEY1234567", privateKeyPem: P8_PEM, clientId: AUDIENCE };

const NONCE_CLAIM = "hashed-nonce";

interface TokenOptions {
  sub?: string | null;
  nonce?: unknown;
  iat?: number | null;
  exp?: number | null;
  aud?: string;
  iss?: string;
  kid?: string;
  alg?: "RS256" | "ES256";
  key?: KeyLike;
}

async function identityToken(o: TokenOptions = {}): Promise<string> {
  const extra: Record<string, unknown> = { email: "x@privaterelay.appleid.com" };
  const nonce = o.nonce === undefined ? NONCE_CLAIM : o.nonce;
  if (nonce !== null) extra.nonce = nonce;
  const jwt = new SignJWT(extra)
    .setProtectedHeader({ alg: o.alg ?? "RS256", kid: o.kid ?? KID })
    .setIssuer(o.iss ?? APPLE_ISSUER)
    .setAudience(o.aud ?? AUDIENCE);
  const sub = o.sub === undefined ? SUB : o.sub;
  if (sub !== null) jwt.setSubject(sub);
  const iat = o.iat === undefined ? NOW_S - 30 : o.iat;
  if (iat !== null) jwt.setIssuedAt(iat);
  const exp = o.exp === undefined ? NOW_S + 570 : o.exp;
  if (exp !== null) jwt.setExpirationTime(exp);
  return await jwt.sign(o.key ?? appleKeys.privateKey);
}

function verify(token: string, jwks: JWTVerifyGetKey = JWKS) {
  return verifyAppleIdentityToken(token, { audience: AUDIENCE, now: NOW, jwks });
}

async function assertTokenError(token: string, kind: "invalid" | "unavailable", jwks?: JWTVerifyGetKey) {
  const err = await assertRejects(() => verify(token, jwks), AppleTokenError);
  assertEquals(err.kind, kind);
  // The message never repeats the token.
  assertEquals(err.message.includes(token), false);
}

// --- identity token ---

Deno.test("a valid Apple identity token yields its sub, iat and nonce", async () => {
  assertEquals(await verify(await identityToken()), { sub: SUB, iat: NOW_S - 30, nonce: NONCE_CLAIM });
});

Deno.test("a missing, empty or non-string nonce claim comes back as null", async () => {
  for (const nonce of [null, "", 42]) {
    assertEquals((await verify(await identityToken({ nonce }))).nonce, null, String(nonce));
  }
});

Deno.test("appleNonceHash is the lowercase hex SHA-256 the app sends to Apple", async () => {
  assertEquals(await appleNonceHash("abc"), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad");
  assertEquals(await appleNonceHash(""), "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855");
  // UTF-8, like utf8.encode in the app.
  assertEquals(await appleNonceHash("ü"), "607474ca475a9724d7360aba71a56d5df77e61350e3f724cfa1f46e857e2d85f");
  assertEquals(/^[0-9a-f]{64}$/.test(await appleNonceHash("Nonce-With-UPPER_case.~")), true);
});

Deno.test("verification uses the given clock, not the machine's", async () => {
  // Expired by the real clock long ago or not yet valid: only `now` decides.
  const old = new Date("2020-01-01T00:00:00Z");
  const oldS = old.getTime() / 1000;
  const token = await identityToken({ iat: oldS - 10, exp: oldS + 600 });
  assertEquals(await verifyAppleIdentityToken(token, { audience: AUDIENCE, now: old, jwks: JWKS }), {
    sub: SUB,
    iat: oldS - 10,
    nonce: NONCE_CLAIM,
  });
  await assertTokenError(token, "invalid");
});

Deno.test("wrong audience or issuer is invalid", async () => {
  await assertTokenError(await identityToken({ aud: "com.example.other" }), "invalid");
  await assertTokenError(await identityToken({ iss: "https://evil.example.com" }), "invalid");
});

Deno.test("an expired token is invalid; 60 s of clock skew are tolerated", async () => {
  await assertTokenError(await identityToken({ iat: NOW_S - 700, exp: NOW_S - 61 }), "invalid");
  assertEquals((await verify(await identityToken({ iat: NOW_S - 650, exp: NOW_S - 50 }))).sub, SUB);
});

Deno.test("a token signed by another key, with an unknown kid or a non-RS256 alg is invalid", async () => {
  await assertTokenError(await identityToken({ key: strangerKeys.privateKey }), "invalid");
  await assertTokenError(await identityToken({ kid: "unknown-kid" }), "invalid");
  // ES256 with a matching ES256 key in the set: still refused, Apple only signs RS256.
  const es256 = await identityToken({ alg: "ES256", kid: "ec-key", key: ecIdentityKeys.privateKey });
  await assertTokenError(es256, "invalid");
});

Deno.test("a token without sub, iat or exp is invalid", async () => {
  await assertTokenError(await identityToken({ sub: null }), "invalid");
  await assertTokenError(await identityToken({ sub: "" }), "invalid");
  await assertTokenError(await identityToken({ iat: null }), "invalid");
  await assertTokenError(await identityToken({ exp: null }), "invalid");
});

Deno.test("garbage and tampered tokens are invalid", async () => {
  await assertTokenError("not-a-jwt", "invalid");
  await assertTokenError("a.b.c", "invalid");
  const [header, , signature] = (await identityToken()).split(".");
  const claims = { iss: APPLE_ISSUER, aud: AUDIENCE, sub: "000999.someone", iat: NOW_S, exp: NOW_S + 60 };
  const forged = btoa(JSON.stringify(claims))
    .replace(/=+$/, "").replace(/\+/g, "-").replace(/\//g, "_");
  await assertTokenError(`${header}.${forged}.${signature}`, "invalid");
});

Deno.test("Apple's key endpoint failing is unavailable, not invalid", async () => {
  const token = await identityToken();
  const offline: JWTVerifyGetKey = () => Promise.reject(new TypeError("error sending request"));
  const timedOut: JWTVerifyGetKey = () => Promise.reject(new errors.JWKSTimeout());
  const non200: JWTVerifyGetKey = () =>
    Promise.reject(new errors.JOSEError("Expected 200 OK from the JSON Web Key Set HTTP response"));
  const brokenSet: JWTVerifyGetKey = () => Promise.reject(new errors.JWKSInvalid("JSON Web Key Set malformed"));
  for (const jwks of [offline, timedOut, non200, brokenSet]) await assertTokenError(token, "unavailable", jwks);
});

// --- client secret ---

Deno.test("the client secret is an ES256 JWT for Apple, signed with the .p8 key, valid at most 5 minutes", async () => {
  const secret = await createAppleClientSecret({ ...CONFIG, now: NOW });
  assertEquals(decodeProtectedHeader(secret), { alg: "ES256", kid: CONFIG.keyId });
  const { payload } = await jwtVerify(secret, p8Keys.publicKey, {
    issuer: CONFIG.teamId,
    audience: APPLE_ISSUER,
    subject: AUDIENCE,
    algorithms: ["ES256"],
    currentDate: NOW,
  });
  assertEquals(payload.iat, NOW_S);
  assertEquals(payload.exp, NOW_S + CLIENT_SECRET_TTL_S);
  assertEquals(CLIENT_SECRET_TTL_S <= 300, true);
  assertEquals(Object.keys(payload).sort(), ["aud", "exp", "iat", "iss", "sub"]);
});

Deno.test("an unusable private key fails with a message that does not echo it", async () => {
  const BROKEN_PEM = "-----BEGIN PRIVATE KEY-----\nbm9wZQ==\n-----END PRIVATE KEY-----";
  const err = await assertRejects(
    () => createAppleClientSecret({ ...CONFIG, privateKeyPem: BROKEN_PEM, now: NOW }),
    AppleRequestError,
  );
  assertEquals(err.step, "client_secret");
  assertEquals(err.message.includes("bm9wZQ"), false);
});

// --- code exchange and revoke ---

interface SentRequest {
  url: string;
  method: string | undefined;
  contentType: string | null;
  form: URLSearchParams;
}

function fakeFetch(answer: () => Response | Promise<Response>) {
  const sent: SentRequest[] = [];
  const fetchFn: FetchFn = async (url, init) => {
    sent.push({
      url,
      method: init.method,
      contentType: new Headers(init.headers).get("content-type"),
      form: new URLSearchParams(typeof init.body === "string" ? init.body : ""),
    });
    return await answer();
  };
  return { fetchFn, sent };
}

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), { status, headers: { "content-type": "application/json" } });
}

async function assertClientSecret(secret: string | null) {
  const { payload } = await jwtVerify(secret ?? "", p8Keys.publicKey, {
    issuer: CONFIG.teamId,
    audience: APPLE_ISSUER,
    subject: CONFIG.clientId,
    currentDate: NOW,
  });
  assertEquals(payload.iat, NOW_S);
}

Deno.test("the code exchange posts the four form fields to /auth/token and returns both tokens", async () => {
  const { fetchFn, sent } = fakeFetch(() =>
    json({ access_token: "at-1", refresh_token: "rt-1", id_token: "id", token_type: "Bearer", expires_in: 3600 })
  );
  assertEquals(await exchangeAppleCode("code-1", CONFIG, fetchFn, NOW), { refreshToken: "rt-1", accessToken: "at-1" });
  assertEquals(sent.length, 1);
  const [request] = sent;
  assertEquals(request.url, APPLE_TOKEN_URL);
  assertEquals(request.method, "POST");
  assertEquals(request.contentType, "application/x-www-form-urlencoded");
  assertEquals([...request.form.keys()].sort(), ["client_id", "client_secret", "code", "grant_type"]);
  assertEquals(request.form.get("client_id"), AUDIENCE);
  assertEquals(request.form.get("code"), "code-1");
  assertEquals(request.form.get("grant_type"), "authorization_code");
  await assertClientSecret(request.form.get("client_secret"));
});

Deno.test("an exchange answer without tokens gives an empty result", async () => {
  const { fetchFn } = fakeFetch(() => json({ token_type: "Bearer", refresh_token: "" }));
  assertEquals(await exchangeAppleCode("code-1", CONFIG, fetchFn, NOW), {});
});

Deno.test("a rejected, unreachable or unreadable exchange throws without echoing the code", async () => {
  const cases: Array<[() => Response | Promise<Response>, number | null]> = [
    [() => json({ error: "invalid_grant" }, 400), 400],
    [() => json({ error: "server" }, 503), 503],
    [() => Promise.reject(new TypeError("connection reset")), null],
    [() => new Response("<html>", { status: 200 }), 200],
  ];
  for (const [answer, status] of cases) {
    const { fetchFn } = fakeFetch(answer);
    const err = await assertRejects(() => exchangeAppleCode("secret-code-77", CONFIG, fetchFn, NOW), AppleRequestError);
    assertEquals(err.step, "token");
    assertEquals(err.status, status);
    assertEquals(err.message.includes("secret-code-77"), false);
  }
});

Deno.test("revoke posts the token with its hint to /auth/revoke", async () => {
  for (const hint of ["refresh_token", "access_token"] as const) {
    const { fetchFn, sent } = fakeFetch(() => new Response(null, { status: 200 }));
    await revokeAppleToken("rt-1", hint, CONFIG, fetchFn, NOW);
    assertEquals(sent.length, 1);
    const [request] = sent;
    assertEquals(request.url, APPLE_REVOKE_URL);
    assertEquals(request.method, "POST");
    assertEquals(request.contentType, "application/x-www-form-urlencoded");
    assertEquals([...request.form.keys()].sort(), ["client_id", "client_secret", "token", "token_type_hint"]);
    assertEquals(request.form.get("client_id"), AUDIENCE);
    assertEquals(request.form.get("token"), "rt-1");
    assertEquals(request.form.get("token_type_hint"), hint);
    await assertClientSecret(request.form.get("client_secret"));
  }
});

Deno.test("a failed revoke throws without echoing the token", async () => {
  for (const answer of [() => json({ error: "invalid_client" }, 400), () => Promise.reject(new TypeError("offline"))]) {
    const { fetchFn } = fakeFetch(answer);
    const err = await assertRejects(
      () => revokeAppleToken("secret-refresh-99", "refresh_token", CONFIG, fetchFn, NOW),
      AppleRequestError,
    );
    assertEquals(err.step, "revoke");
    assertEquals(err.message.includes("secret-refresh-99"), false);
  }
});

// --- configuration ---

function envOf(values: Record<string, string>) {
  return (name: string): string | undefined => values[name];
}

const FULL_ENV = { APPLE_TEAM_ID: "TEAM123456", APPLE_KEY_ID: "KEY1234567", APPLE_PRIVATE_KEY: P8_PEM };

Deno.test("no Apple config unless team id, key id and private key are all set", () => {
  assertEquals(appleConfigFromEnv(envOf({})), null);
  for (const missing of Object.keys(FULL_ENV)) {
    const partial: Record<string, string> = { ...FULL_ENV };
    delete partial[missing];
    assertEquals(appleConfigFromEnv(envOf(partial)), null, missing);
    assertEquals(appleConfigFromEnv(envOf({ ...FULL_ENV, [missing]: "   " })), null, `${missing} blank`);
  }
});

Deno.test("the config uses the bundle id as client id, default com.dominik.shoply", () => {
  assertEquals(DEFAULT_BUNDLE_ID, "com.dominik.shoply");
  assertEquals(appleBundleId(envOf({})), "com.dominik.shoply");
  assertEquals(appleBundleId(envOf({ APPLE_BUNDLE_ID: " " })), "com.dominik.shoply");
  assertEquals(appleConfigFromEnv(envOf(FULL_ENV)), { ...CONFIG, privateKeyPem: P8_PEM.trim() });
  const custom = appleConfigFromEnv(envOf({ ...FULL_ENV, APPLE_BUNDLE_ID: "com.example.app" }));
  assertEquals(custom?.clientId, "com.example.app");
});

Deno.test("a private key pasted with \\n escapes or as bare base64 still signs", async () => {
  const escaped = P8_PEM.trim().replace(/\n/g, "\\n");
  const bare = P8_PEM.replace(/-----(BEGIN|END) PRIVATE KEY-----/g, "").replace(/\s+/g, "");
  for (const raw of [escaped, `  ${P8_PEM}\n\n`, bare]) {
    const config = appleConfigFromEnv(envOf({ ...FULL_ENV, APPLE_PRIVATE_KEY: raw }));
    if (!config) throw new Error("config expected");
    const secret = await createAppleClientSecret({ ...config, now: NOW });
    await assertClientSecret(secret);
  }
});
