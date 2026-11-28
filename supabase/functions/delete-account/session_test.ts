// Tests for session.ts: JWT payload decoding and the session's sign-in time.

import { assertEquals, assertRejects } from "@std/assert";

import { AiError } from "../_shared/errors.ts";
import { authenticateSession, bearerToken, decodeJwtPayload, sessionAuthTimeMs } from "./session.ts";

function base64Url(text: string): string {
  const bytes = new TextEncoder().encode(text);
  return btoa(String.fromCharCode(...bytes)).replace(/=+$/, "").replace(/\+/g, "-").replace(/\//g, "_");
}

function jwt(payload: unknown): string {
  return `${base64Url(JSON.stringify({ alg: "HS256", typ: "JWT" }))}.${base64Url(JSON.stringify(payload))}.sig`;
}

function request(authorization?: string): Request {
  const headers = new Headers();
  if (authorization !== undefined) headers.set("Authorization", authorization);
  return new Request("http://localhost/functions/v1/delete-account", { method: "POST", headers });
}

Deno.test("decodeJwtPayload reads the payload, including base64url characters and UTF-8", () => {
  // This payload encodes with both "-" and "_" and needs padding that base64url drops.
  const payload = { sub: "user-1", amr: [{ method: "otp", timestamp: 1 }], note: "??? ~~~ Jürgen 🥑" };
  assertEquals(decodeJwtPayload(jwt(payload)), payload);
  const encoded = jwt(payload).split(".")[1];
  assertEquals([encoded.includes("-"), encoded.includes("_"), encoded.length % 4 !== 0], [true, true, true]);
});

Deno.test("decodeJwtPayload is null for anything but a three-part token with a JSON object payload", () => {
  const header = base64Url("{}");
  for (
    const token of [
      "",
      "abc",
      "a.b",
      "a.b.c.d",
      `${header}..sig`,
      `${header}.***.sig`,
      `${header}.${base64Url("not json")}.sig`,
      `${header}.${base64Url("[1,2]")}.sig`,
      `${header}.${base64Url("null")}.sig`,
      `${header}.${base64Url('"text"')}.sig`,
      // A length that leaves one character over is not base64.
      `${header}.${base64Url("{}")}AB.sig`,
    ]
  ) {
    assertEquals(decodeJwtPayload(token), null, token);
  }
});

Deno.test("sessionAuthTimeMs is the latest amr timestamp in ms", () => {
  assertEquals(sessionAuthTimeMs({ amr: [{ method: "oauth", timestamp: 1_764_331_200 }] }), 1_764_331_200_000);
  assertEquals(
    sessionAuthTimeMs({
      amr: [
        { method: "password", timestamp: 100 },
        { method: "otp", timestamp: 300 },
        { method: "totp", timestamp: 200 },
      ],
    }),
    300_000,
  );
});

Deno.test("sessionAuthTimeMs ignores token_refresh and entries without a usable timestamp", () => {
  assertEquals(
    sessionAuthTimeMs({ amr: [{ method: "oauth", timestamp: 100 }, { method: "token_refresh", timestamp: 900 }] }),
    100_000,
  );
  assertEquals(
    sessionAuthTimeMs({
      amr: [
        { method: "otp", timestamp: "900" },
        { method: "otp", timestamp: null },
        { method: "otp", timestamp: Number.NaN },
        { method: "otp", timestamp: -5 },
        { method: "otp" },
        "otp",
        null,
        { method: "oauth", timestamp: 100 },
      ],
    }),
    100_000,
  );
});

Deno.test("sessionAuthTimeMs is null without a sign-in entry", () => {
  for (
    const payload of [
      null,
      {},
      { amr: null },
      { amr: "otp" },
      { amr: {} },
      { amr: [] },
      { amr: [{ method: "token_refresh", timestamp: 900 }] },
      { amr: [{ method: "otp", timestamp: "900" }] },
    ]
  ) {
    assertEquals(sessionAuthTimeMs(payload), null, JSON.stringify(payload));
  }
});

Deno.test("bearerToken matches the header like getUserId does", () => {
  assertEquals(bearerToken(request("Bearer abc.def.ghi")), "abc.def.ghi");
  assertEquals(bearerToken(request("bearer abc ")), "abc");
  for (const header of [undefined, "", "Basic abc", "Bearer", "Bearer   ", "Bearer a b"]) {
    assertEquals(bearerToken(request(header)), null, String(header));
  }
});

Deno.test("authenticateSession verifies first, then reads amr from the same token", async () => {
  const token = jwt({ sub: "user-1", amr: [{ method: "otp", timestamp: 500 }] });
  const seen: string[] = [];
  const session = await authenticateSession(request(`Bearer ${token}`), (req) => {
    seen.push(req.headers.get("Authorization") ?? "");
    return Promise.resolve("user-1");
  });
  assertEquals(seen, [`Bearer ${token}`]);
  assertEquals(session, { userId: "user-1", sessionAuthAtMs: 500_000 });
});

Deno.test("authenticateSession passes the verifier's error on and decodes nothing", async () => {
  const err = await assertRejects(
    () => authenticateSession(request("Bearer x"), () => Promise.reject(new AiError("unauthorized"))),
    AiError,
  );
  assertEquals(err.code, "unauthorized");
});

Deno.test("authenticateSession gives no sign-in time for a payload of another user or without amr", async () => {
  const foreign = jwt({ sub: "user-2", amr: [{ method: "otp", timestamp: 500 }] });
  const ok = () => Promise.resolve("user-1");
  const none = { userId: "user-1", sessionAuthAtMs: null };
  assertEquals(await authenticateSession(request(`Bearer ${foreign}`), ok), none);
  assertEquals(await authenticateSession(request(`Bearer ${jwt({ sub: "user-1" })}`), ok), none);
  assertEquals(await authenticateSession(request("Bearer opaque"), ok), none);
});
