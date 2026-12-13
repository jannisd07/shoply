// Supabase Edge Function `send-push-notification` (package G8): sends FCM
// pushes to people the caller shares a list with, and to a recipe's author
// after the caller's first rating of it. Contract, permission rule
// and cleaning: handler.ts. Google OAuth and the FCM message: fcm.ts. This
// file only wires them up.
//
// Contract (POST, Authorization: Bearer <user JWT>):
// - New, G8 builds: {"user_ids": [uuid, ...1-100], "notification": {title, body}, "data": {...}}
//   -> 200 {"sent", "skipped", "removed", "failed", "not_allowed"}. The server
//   checks every recipient (the caller, or someone sharing a list with them),
//   reads the FCM tokens with the service role and deletes a token FCM reports
//   as UNREGISTERED (only while it is still the stored one).
//   Rating rule (G8 review rounds 1-2, decision D2): a request with
//   data.type "recipe_rating" only ever takes the rating path, even between
//   list partners. It needs exactly one recipient (not the caller), a UUID in
//   data.recipeId, that recipe's author_id = the recipient, and the caller's
//   recipe_ratings row for it created at most 10 minutes ago. Then a row
//   (recipe_id, rater_id) goes into recipe_rating_pushes before sending, so a
//   rater notifies an author once per recipe; a row already there, or any
//   other failure, counts as not_allowed (200, never 500). Title and body are
//   built here from database values in the recipient's users.language (en or
//   de, German by default); the client's title and body are ignored and FCM
//   gets data {type, recipeId} only. The old form below has no rating path.
//   Between owner step (a) (deploying this function) and stage 1 (b) (the
//   migration that creates recipe_rating_pushes), rating pushes do not go out
//   because the marker table is missing; everything else works.
// - Old, builds before G8: {"token": "<FCM token>", "notification", "data"}
//   -> 200 {"success": true}, 403 "Recipient not allowed", 410 {"error":
//   "Token invalid", "shouldRemove": true}. Same permission rule.
// - Neither: 400 "Recipients required". Firebase or database trouble: 500
//   "Internal error", never with details.
//
// The app recognises the functions deployed before G8 by their answer to a
// call without `token`: 400 {"error": "FCM token required"}. It then falls
// back to one call per token. This function must never answer that text.
//
// Secrets: FIREBASE_CLIENT_EMAIL and FIREBASE_PRIVATE_KEY (service account of
// the Firebase project; literal "\n" in the key are turned into line breaks),
// optional FIREBASE_PROJECT_ID (default shoply-92f28). SUPABASE_URL,
// SUPABASE_ANON_KEY (caller check via auth.getUser) and
// SUPABASE_SERVICE_ROLE_KEY (lists, members, tokens, recipes, ratings, the
// rating marker) are injected by Supabase.
// Missing Firebase secrets show up as 500 on the first send, not at boot.
//
// Deploy (owner only; before stage 1 of the G8 migrations, see the spec
// docs/superpowers/specs/2026-12-13-server-rechte.md, decision 8):
//   supabase functions deploy send-push-notification --project-ref rtwzzerhgieyxsijemsd --no-verify-jwt
// --no-verify-jwt keeps the gateway setting production v24 runs with
// (verify_jwt = false). The function checks the caller itself (auth.getUser),
// so this avoids a surprise 401 for every push if the gateway's JWT check and
// the project's signing keys disagree.
// Local checks, from supabase/functions (the import map lives in send-push-notification/deno.json):
//   npx -y deno@2 check --config send-push-notification/deno.json send-push-notification/*.ts
//   npx -y deno@2 test --config send-push-notification/deno.json --allow-env send-push-notification

import { createClient, type SupabaseClient } from "@supabase/supabase-js";

import { createFcmClient, firebaseConfigFromEnv } from "./fcm.ts";
import { createHandler, type Db, type DbQuery, type DbResult } from "./handler.ts";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL") ?? "";
const CLIENT_OPTIONS = { auth: { persistSession: false, autoRefreshToken: false } };

/** Builds on first use, so a missing secret becomes a 500, not a crash at boot. */
function once<T>(make: () => T): () => T {
  let made: { value: T } | undefined;
  return () => (made ??= { value: make() }).value;
}

const anon = once((): SupabaseClient =>
  createClient(SUPABASE_URL, Deno.env.get("SUPABASE_ANON_KEY") ?? "", CLIENT_OPTIONS)
);
const admin = once((): SupabaseClient =>
  createClient(SUPABASE_URL, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "", CLIENT_OPTIONS)
);

/** An outage of the auth server says nothing about the token: 500, not 401. */
function isTransient(error: unknown): boolean {
  if (typeof error !== "object" || error === null) return false;
  const { name, status } = error as { name?: unknown; status?: unknown };
  return name === "AuthRetryableFetchError" || (typeof status === "number" && status >= 500);
}

/** The calls the handler makes on a supabase-js query builder. */
interface Builder extends PromiseLike<DbResult> {
  eq(column: string, value: string): Builder;
  in(column: string, values: readonly string[]): Builder;
}

function wrap(builder: Builder): DbQuery {
  return {
    eq: (column, value) => wrap(builder.eq(column, value)),
    in: (column, values) => wrap(builder.in(column, values)),
    then: (onFulfilled, onRejected) => builder.then(onFulfilled, onRejected),
  };
}

// supabase-js's builder types are too deep for TypeScript to compare with Db
// (TS2589), so the builders are narrowed to the calls the handler uses.
const db: Db = {
  from: (table) => {
    const query = admin().from(table);
    return {
      select: (columns, options) => wrap(query.select(columns, options) as unknown as Builder),
      update: (values) => wrap(query.update(values) as unknown as Builder),
      insert: (values) => wrap(query.insert(values) as unknown as Builder),
    };
  },
};

Deno.serve(createHandler({
  authenticate: async (jwt) => {
    const { data, error } = await anon().auth.getUser(jwt);
    if (error && isTransient(error)) throw new Error("auth unavailable");
    return error ? null : data.user?.id ?? null;
  },
  db,
  // One client per isolate keeps the Google access token cached between requests.
  fcm: createFcmClient(firebaseConfigFromEnv()),
}));
