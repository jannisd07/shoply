// Supabase Edge Function `delete-account` (package F9, Apple guideline
// 5.1.1(v)): deletes the caller's account after a fresh sign-in. Contract and
// order of checks: handler.ts. Session sign-in time: session.ts. Apple pieces:
// apple.ts. The deletion itself is the RPC `public.delete_account` (one
// transaction: lists handed over or deleted, recipes, trips, public.users and
// auth.users). The function answers 200 right after it, then revokes the
// Apple token and removes the person's storage objects in the background
// (EdgeRuntime.waitUntil), each call with a 10 s timeout.
//
// Apply migration 20261128000000_f9_delete_account.sql first: without the RPC
// every request ends in 500 delete_failed and nothing is deleted.
//
// Secrets: SUPABASE_URL, SUPABASE_ANON_KEY and SUPABASE_SERVICE_ROLE_KEY are
// injected by Supabase (the service role is used only for the user lookup, the
// RPC and storage). Optional, all three or none, for the Apple token revoke:
// APPLE_TEAM_ID, APPLE_KEY_ID, APPLE_PRIVATE_KEY (.p8, PKCS#8 PEM). Optional
// APPLE_BUNDLE_ID (default com.dominik.shoply). They are read once per
// isolate, so deploy again after setting them.
//
// Deploy (owner only, after an explicit yes):
//   supabase functions deploy delete-account --project-ref rtwzzerhgieyxsijemsd
// Local checks, from supabase/functions (the import map lives in delete-account/deno.json):
//   npx -y deno@2 check --config delete-account/deno.json delete-account/*.ts
//   npx -y deno@2 test --config delete-account/deno.json --allow-env --allow-net=none delete-account

import { createClient, type SupabaseClient } from "@supabase/supabase-js";

import { getUserId } from "../_shared/auth.ts";
import {
  appleBundleId,
  appleConfigFromEnv,
  exchangeAppleCode,
  revokeAppleToken,
  verifyAppleIdentityToken,
} from "./apple.ts";
import { createHandler } from "./handler.ts";
import { authenticateSession } from "./session.ts";

/** Builds on first use, so a missing secret becomes a delete_failed, not a crash at boot. */
function once<T>(make: () => T): () => T {
  let made: { value: T } | undefined;
  return () => (made ??= { value: make() }).value;
}

const admin = once((): SupabaseClient =>
  createClient(Deno.env.get("SUPABASE_URL") ?? "", Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "", {
    auth: { persistSession: false, autoRefreshToken: false },
  })
);

const appleConfig = appleConfigFromEnv();
const appleAudience = appleBundleId();

interface EdgeRuntimeGlobal {
  waitUntil?: (task: Promise<unknown>) => void;
}

/** Keeps the isolate alive for the clean-up on Supabase; elsewhere the promise just runs. */
function background(task: Promise<void>): void {
  const guarded = task.catch(() => console.log("[delete-account] cleanup=failed"));
  const runtime = (globalThis as unknown as { EdgeRuntime?: EdgeRuntimeGlobal }).EdgeRuntime;
  if (runtime?.waitUntil) {
    runtime.waitUntil(guarded);
  } else {
    // Outside Supabase (local serve): the promise still runs, the isolate may just not wait for it.
    console.log("[delete-account] cleanup=no_wait_until");
  }
}

Deno.serve(createHandler({
  authenticate: (req) => authenticateSession(req, (r) => getUserId(r)),
  getAuthUser: async (userId) => {
    const { data, error } = await admin().auth.admin.getUserById(userId);
    if (error) {
      if (error.status === 404) return null;
      throw new Error("user lookup failed");
    }
    return data.user ?? null;
  },
  verifyAppleIdentityToken: (token, now) => verifyAppleIdentityToken(token, { audience: appleAudience, now }),
  appleTokens: appleConfig
    ? {
      exchangeCode: (code) => exchangeAppleCode(code, appleConfig),
      revokeToken: (token, hint) => revokeAppleToken(token, hint, appleConfig),
    }
    : null,
  rpc: (fn, args) => admin().rpc(fn, args),
  removeStorage: async (bucket, paths) => {
    const { error } = await admin().storage.from(bucket).remove(paths);
    if (error) throw new Error("storage remove failed");
  },
  background,
}));
