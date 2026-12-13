// Tests for G8 (server rights for lists and profiles):
//   supabase/migrations/20261213000000_g8_server_rights.sql (stage 1),
//   supabase/migrations/20261213000100_g8_close_open_reads.sql (stage 2) and
//   supabase/rollback/20261213000100_g8_close_open_reads_down.sql (stage 2 undone).
//
// Runs the real migrations in PGlite (Postgres compiled to WASM, in memory) on
// top of a stand-in of the production tables and their RLS policies
// (fixtures/server_rights_schema.sql, read from production on 13.12.2026).
// Never talks to Supabase. Every test starts from a fresh database with the
// same seed; app requests are played as the role authenticated with the JWT
// subject set, like PostgREST does.
//
// From the repo root:
//   npx -y deno@2 test --config supabase/tests/deno.json --allow-read --allow-env supabase/tests/server_rights_test.ts

import { assert, assertEquals } from "@std/assert";
import { PGlite } from "@electric-sql/pglite";

const read = (path: string) => Deno.readTextFile(new URL(path, import.meta.url));

const fixtureSql = await read("./fixtures/server_rights_schema.sql");
const stage1Sql = await read("../migrations/20261213000000_g8_server_rights.sql");
const stage2Sql = await read("../migrations/20261213000100_g8_close_open_reads.sql");
const rollbackSql = await read("../rollback/20261213000100_g8_close_open_reads_down.sql");
const f9FixtureSql = await read("./fixtures/delete_account_schema.sql");
const f9MigrationSql = await read("../migrations/20261128000000_f9_delete_account.sql");

// People.
const O = "00000000-0000-4000-8000-0000000000a1"; // owner of the lists, e-mail address as name
const M = "00000000-0000-4000-8000-0000000000a2"; // member of O's shared list, normal name
const N = "00000000-0000-4000-8000-0000000000a3"; // member of O's shared list, e-mail address as name
const F = "00000000-0000-4000-8000-0000000000a4"; // stranger, e-mail address as name, owns one list
const G = "00000000-0000-4000-8000-0000000000a5"; // stranger, normal name
const H = "00000000-0000-4000-8000-0000000000a6"; // stranger without a name
const NOBODY = "00000000-0000-4000-8000-0000000000ff";

// Lists.
const L_SHARED = "10000000-0000-4000-8000-000000000001"; // O's, shared with code AB3X9K, M and N joined
const L_PRIVATE = "10000000-0000-4000-8000-000000000002"; // O's, never shared
const L_CODE_OFF = "10000000-0000-4000-8000-000000000003"; // O's, code ZZ9ZZ9 but is_shared = false
const L_FRITZ = "10000000-0000-4000-8000-000000000004"; // F's own

const CODE = "AB3X9K";
const CODE_OFF = "ZZ9ZZ9";

// Recipes (only for recipe_rating_pushes).
const R_O = "60000000-0000-4000-8000-0000000000a1"; // O's
const R_M = "60000000-0000-4000-8000-0000000000a2"; // M's

const seedSql = `
insert into auth.users (id, email) values
  ('${O}', 'olga@example.test'),
  ('${M}', 'mia@example.test'),
  ('${N}', 'nora@example.test'),
  ('${F}', 'fritz@example.test'),
  ('${G}', 'gil@example.test'),
  ('${H}', 'hana@example.test');

insert into public.users (id, email, display_name, avatar_url, fcm_token, allergies, age) values
  ('${O}', 'olga@example.test', 'olga@example.test', 'https://example.test/o.png', 'fcm-olga', '{peanuts}', 41),
  ('${M}', 'mia@example.test', 'Mia', 'https://example.test/m.png', 'fcm-mia', '{}', 30),
  ('${N}', 'nora@example.test', 'nora@example.test', null, 'fcm-nora', '{}', null),
  ('${F}', 'fritz@example.test', 'fritz@example.test', 'https://example.test/f.png', 'fcm-fritz', '{}', null),
  ('${G}', 'gil@example.test', 'Gil', null, null, '{}', null),
  ('${H}', 'hana@example.test', null, null, null, '{}', null);

insert into public.shopping_lists (id, name, owner_id, share_code, share_link, is_shared) values
  ('${L_SHARED}', 'Olga shared', '${O}', '${CODE}', 'https://example.test/join/${CODE}', true),
  ('${L_PRIVATE}', 'Olga private', '${O}', null, null, false),
  ('${L_CODE_OFF}', 'Olga code off', '${O}', '${CODE_OFF}', null, false),
  ('${L_FRITZ}', 'Fritz own', '${F}', null, null, false);

insert into public.list_members (list_id, user_id, role, joined_at) values
  ('${L_SHARED}', '${O}', 'owner', '2026-01-01'),
  ('${L_SHARED}', '${M}', 'member', '2026-02-01'),
  ('${L_SHARED}', '${N}', 'member', '2026-03-01'),
  ('${L_PRIVATE}', '${O}', 'owner', '2026-01-01'),
  ('${L_CODE_OFF}', '${O}', 'owner', '2026-01-01'),
  ('${L_FRITZ}', '${F}', 'owner', '2026-01-01');

insert into public.shopping_items (list_id, name, added_by) values
  ('${L_SHARED}', 'milk', '${O}'),
  ('${L_SHARED}', 'bread', '${M}'),
  ('${L_PRIVATE}', 'secret', '${O}');

insert into public.recipes (id, name, author_id, language) values
  ('${R_O}', 'Olga soup', '${O}', 'de'),
  ('${R_M}', 'Mia cake', '${M}', 'de');
`;

type Row = Record<string, unknown>;
type JoinResult = { list: Row; joined: boolean } | null;

/** Fixture and seed, then the given stages, the way production gets them. */
async function freshDb(stages: 0 | 1 | 2): Promise<PGlite> {
  const db = new PGlite();
  await db.exec(fixtureSql);
  await db.exec(seedSql);
  if (stages >= 1) await db.exec(stage1Sql);
  if (stages >= 2) await db.exec(stage2Sql);
  return db;
}

async function rows(db: PGlite, sql: string, params: unknown[] = []): Promise<Row[]> {
  return (await db.query<Row>(sql, params)).rows;
}

/** The first column of every row. */
async function column(db: PGlite, sql: string, params: unknown[] = []): Promise<unknown[]> {
  return (await rows(db, sql, params)).map((r) => Object.values(r)[0]);
}

async function one(db: PGlite, sql: string, params: unknown[] = []): Promise<unknown> {
  const [value] = await column(db, sql, params);
  return value;
}

/** Runs fn as a signed-in person (role authenticated, JWT subject = id), like PostgREST. */
async function asUser<T>(db: PGlite, id: string | null, fn: () => Promise<T>): Promise<T> {
  await db.exec(`select set_config('request.jwt.claim.sub', '${id ?? ""}', false)`);
  await db.exec("set role authenticated");
  try {
    return await fn();
  } finally {
    await db.exec("reset role");
    await db.exec("select set_config('request.jwt.claim.sub', '', false)");
  }
}

/** Runs fn as the role anon without a JWT subject (no one signed in). */
async function asAnon<T>(db: PGlite, fn: () => Promise<T>): Promise<T> {
  await db.exec("select set_config('request.jwt.claim.sub', '', false)");
  await db.exec("set role anon");
  try {
    return await fn();
  } finally {
    await db.exec("reset role");
  }
}

/** Runs fn as service_role (Edge Functions, server code). */
async function asServiceRole<T>(db: PGlite, fn: () => Promise<T>): Promise<T> {
  await db.exec("set role service_role");
  try {
    return await fn();
  } finally {
    await db.exec("reset role");
  }
}

async function join(db: PGlite, code: string | null): Promise<JoinResult> {
  return (await one(db, "select public.join_list_with_code($1) as result", [code])) as JoinResult;
}

async function profiles(db: PGlite, ids: string[] | null): Promise<Row[]> {
  const param = ids === null ? null : `{${ids.join(",")}}`;
  return await rows(db, "select * from public.get_public_profiles($1::uuid[]) order by id", [param]);
}

/** Expects fn to fail with this SQLSTATE (and message part); returns the error. */
async function assertPgError(fn: () => Promise<unknown>, code: string, includes?: string): Promise<void> {
  try {
    await fn();
  } catch (e) {
    const err = e as { code?: string; message?: string };
    assertEquals(err.code, code, `expected SQLSTATE ${code}, got ${err.code}: ${err.message}`);
    if (includes) {
      assert(err.message?.includes(includes), `expected "${includes}" in: ${err.message}`);
    }
    return;
  }
  throw new Error(`expected SQLSTATE ${code}, but the call succeeded`);
}

async function attempts(db: PGlite, userId: string): Promise<number> {
  return Number(await one(db, "select count(*)::int from public.list_join_attempts where user_id = $1", [userId]));
}

async function membersOf(db: PGlite, listId: string): Promise<Row[]> {
  return await rows(
    db,
    "select user_id, role from public.list_members where list_id = $1 order by joined_at, user_id",
    [listId],
  );
}

async function ownerOf(db: PGlite, listId: string): Promise<unknown> {
  return await one(db, "select owner_id from public.shopping_lists where id = $1", [listId]);
}

/** Seeds failed attempts directly (as the table owner), aged by the given interval. */
async function seedAttempts(db: PGlite, userId: string, count: number, age = "0 seconds"): Promise<void> {
  await db.query(
    "insert into public.list_join_attempts (user_id, attempted_at) select $1, now() - $2::interval from generate_series(1, $3)",
    [userId, age, count],
  );
}

// PGlite keeps WASM-side handles open between queries; resource hygiene is not
// what these tests check.
const sanitizers = { sanitizeOps: false, sanitizeResources: false };

// ---------------------------------------------------------------------------- before G8

Deno.test({
  name: "before G8 (stand-in only): the holes are real",
  ...sanitizers,
  async fn(t) {
    const db = await freshDb(0);
    try {
      await t.step("a stranger reads every shared list with its code", async () => {
        const found = await asUser(db, F, () =>
          rows(db, "select id, share_code from public.shopping_lists where share_code is not null order by id"));
        assertEquals(found, [{ id: L_SHARED, share_code: CODE }]);
      });

      await t.step("a stranger adds itself as owner with a made-up joined_at", async () => {
        await asUser(db, F, () =>
          db.query(
            "insert into public.list_members (list_id, user_id, role, joined_at) values ($1, $2, 'owner', '2000-01-01')",
            [L_SHARED, F],
          ));
        assertEquals(
          await rows(db, "select role, joined_at::text from public.list_members where list_id = $1 and user_id = $2", [
            L_SHARED,
            F,
          ]),
          [{ role: "owner", joined_at: "2000-01-01 00:00:00" }],
        );
      });

      await t.step("a stranger reads e-mail, allergies, age and push token of everyone", async () => {
        const found = await asUser(db, G, () =>
          rows(db, "select email, allergies, age, fcm_token from public.users where id = $1", [O]));
        assertEquals(found, [{ email: "olga@example.test", allergies: ["peanuts"], age: 41, fcm_token: "fcm-olga" }]);
      });

      await t.step("a member takes the list over", async () => {
        const changed = await asUser(db, M, () =>
          rows(db, "update public.shopping_lists set owner_id = $1 where id = $2 returning id", [M, L_SHARED]));
        assertEquals(changed.length, 1);
        assertEquals(await ownerOf(db, L_SHARED), M);
      });
    } finally {
      await db.close();
    }
  },
});

// ---------------------------------------------------------------------------- stage 1

Deno.test({
  name: "stage 1: what old app builds do still works",
  ...sanitizers,
  async fn(t) {
    const db = await freshDb(1);
    try {
      await t.step("joining the old way: find the list by code, insert a member row", async () => {
        await asUser(db, F, async () => {
          const [list] = await rows(db, "select * from public.shopping_lists where share_code = $1", [CODE]);
          assertEquals(list.id, L_SHARED);
          const existing = await rows(
            db,
            "select * from public.list_members where list_id = $1 and user_id = $2",
            [L_SHARED, F],
          );
          assertEquals(existing, []);
          await db.query("insert into public.list_members (list_id, user_id, role) values ($1, $2, 'member')", [
            L_SHARED,
            F,
          ]);
        });
        assertEquals(
          await rows(
            db,
            `select role, joined_at > localtimestamp - interval '1 minute' as recent
             from public.list_members where list_id = $1 and user_id = $2`,
            [L_SHARED, F],
          ),
          [{ role: "member", recent: true }],
        );
      });

      await t.step("createList: the new list and the owner's own row", async () => {
        await asUser(db, G, async () => {
          const [list] = await rows(
            db,
            "insert into public.shopping_lists (name, owner_id) values ('Gil new', $1) returning *",
            [G],
          );
          await db.query("insert into public.list_members (list_id, user_id, role) values ($1, $2, 'owner')", [
            list.id,
            G,
          ]);
          assertEquals(await membersOf(db, String(list.id)), [{ user_id: G, role: "owner" }]);
        });
      });

      await t.step("member names and push tokens of others are still readable (old builds need them)", async () => {
        const found = await asUser(db, M, () =>
          rows(db, "select id, display_name, fcm_token from public.users where id = any ($1::uuid[]) order by id", [
            `{${O},${N}}`,
          ]));
        assertEquals(found, [
          { id: O, display_name: "olga@example.test", fcm_token: "fcm-olga" },
          { id: N, display_name: "nora@example.test", fcm_token: "fcm-nora" },
        ]);
      });

      await t.step("members still read and write items", async () => {
        await asUser(db, M, async () => {
          assertEquals(
            await column(db, "select name from public.shopping_items where list_id = $1 order by name", [L_SHARED]),
            ["bread", "milk"],
          );
          await db.query("insert into public.shopping_items (list_id, name, added_by) values ($1, 'eggs', $2)", [
            L_SHARED,
            M,
          ]);
        });
      });
    } finally {
      await db.close();
    }
  },
});

Deno.test({
  name: "stage 1: the server sets role and joined_at of new member rows",
  ...sanitizers,
  async fn(t) {
    const db = await freshDb(1);
    try {
      const insertMember = (listId: string, userId: string, role: string | null, joinedAt: string | null = null) =>
        db.query("insert into public.list_members (list_id, user_id, role, joined_at) values ($1, $2, $3, $4)", [
          listId,
          userId,
          role,
          joinedAt,
        ]);

      await t.step("a stranger cannot add itself as owner of someone else's list", async () => {
        await asUser(db, F, () => assertPgError(() => insertMember(L_SHARED, F, "owner"), "42501", "role_not_allowed"));
        await asUser(db, F, () => assertPgError(() => insertMember(L_SHARED, F, "admin"), "42501", "role_not_allowed"));
        assertEquals((await membersOf(db, L_SHARED)).map((r) => r.user_id), [O, M, N]);
      });

      await t.step("a member cannot make itself owner either", async () => {
        await asUser(db, M, () => assertPgError(() => insertMember(L_SHARED, M, "owner"), "42501", "role_not_allowed"));
      });

      await t.step("the owner cannot add someone else as owner of their list", async () => {
        await asUser(db, O, () => assertPgError(() => insertMember(L_PRIVATE, G, "owner"), "42501", "role_not_allowed"));
      });

      await t.step("nobody adds other people, not even the owner into their own shared list", async () => {
        await asUser(db, O, () => assertPgError(() => insertMember(L_SHARED, G, "member"), "42501", "role_not_allowed"));
        await asUser(db, O, () => assertPgError(() => insertMember(L_SHARED, G, null), "42501", "role_not_allowed"));
        await asUser(db, M, () => assertPgError(() => insertMember(L_SHARED, G, "member"), "42501", "role_not_allowed"));
        await asUser(db, O, () =>
          assertPgError(
            () => db.query("insert into public.list_members (list_id, role) values ($1, 'member')", [L_SHARED]),
            "42501",
            "role_not_allowed",
          ));
        assertEquals((await membersOf(db, L_SHARED)).map((r) => r.user_id), [O, M, N]);
      });

      await t.step("one's own member row only in a shared list", async () => {
        // Not shared, no code; and with a code but is_shared = false.
        await asUser(db, F, () => assertPgError(() => insertMember(L_PRIVATE, F, "member"), "42501", "list_not_shared"));
        await asUser(db, F, () => assertPgError(() => insertMember(L_CODE_OFF, F, null), "42501", "list_not_shared"));
        // Also when the person sees the list: its owner, as 'member' in a list that is not shared.
        await asUser(db, O, async () => {
          const [list] = await rows(
            db,
            "insert into public.shopping_lists (name, owner_id) values ('Olga new', $1) returning id",
            [O],
          );
          await assertPgError(() => insertMember(String(list.id), O, "member"), "42501", "list_not_shared");
        });
        assertEquals(await membersOf(db, L_PRIVATE), [{ user_id: O, role: "owner" }]);
        assertEquals(await membersOf(db, L_CODE_OFF), [{ user_id: O, role: "owner" }]);
      });

      await t.step("a sent joined_at is replaced by now(); a missing role becomes member", async () => {
        await asUser(db, F, () => insertMember(L_SHARED, F, null, "2000-01-01"));
        assertEquals(
          await rows(
            db,
            `select role, joined_at > localtimestamp - interval '1 minute' as recent
             from public.list_members where list_id = $1 and user_id = $2`,
            [L_SHARED, F],
          ),
          [{ role: "member", recent: true }],
        );
        // Joined last, so F would not inherit the list (delete_account picks the earliest).
        assertEquals((await membersOf(db, L_SHARED)).map((r) => r.user_id), [O, M, N, F]);
      });

      await t.step("the owner's own row in a new list may be owner; its joined_at is now() too", async () => {
        await asUser(db, G, async () => {
          const [list] = await rows(
            db,
            "insert into public.shopping_lists (name, owner_id) values ('Gil new', $1) returning id",
            [G],
          );
          await insertMember(String(list.id), G, "owner", "2000-01-01");
          assertEquals(
            await rows(
              db,
              `select role, joined_at > localtimestamp - interval '1 minute' as recent
               from public.list_members where list_id = $1`,
              [list.id],
            ),
            [{ role: "owner", recent: true }],
          );
        });
      });

      await t.step("member rows cannot be changed afterwards (no update rule)", async () => {
        const changed = await asUser(db, M, () =>
          rows(
            db,
            "update public.list_members set role = 'owner', joined_at = '2000-01-01' where user_id = $1 returning id",
            [M],
          ));
        assertEquals(changed, []);
        assertEquals(
          await rows(db, "select role, joined_at::text from public.list_members where list_id = $1 and user_id = $2", [
            L_SHARED,
            M,
          ]),
          [{ role: "member", joined_at: "2026-02-01 00:00:00" }],
        );
      });

      await t.step("server code is not limited: service_role writes role and joined_at as given", async () => {
        await asServiceRole(db, () => insertMember(L_SHARED, G, "owner", "2001-01-01"));
        assertEquals(
          await rows(db, "select role, joined_at::text from public.list_members where list_id = $1 and user_id = $2", [
            L_SHARED,
            G,
          ]),
          [{ role: "owner", joined_at: "2001-01-01 00:00:00" }],
        );
      });
    } finally {
      await db.close();
    }
  },
});

Deno.test({
  name: "stage 1: only the owner hands a list over, and only to a member",
  ...sanitizers,
  async fn(t) {
    const db = await freshDb(1);
    try {
      const setOwner = (listId: string, ownerId: string | null) =>
        rows(db, "update public.shopping_lists set owner_id = $1 where id = $2 returning id", [ownerId, listId]);

      await t.step("a member cannot take the list over", async () => {
        await asUser(db, M, () => assertPgError(() => setOwner(L_SHARED, M), "42501", "only_owner_can_transfer"));
        await asUser(db, M, () =>
          assertPgError(
            () => db.query("update public.shopping_lists set owner_id = $1, name = 'Mine' where id = $2", [M, L_SHARED]),
            "42501",
          ));
        assertEquals(
          await rows(db, "select owner_id, name from public.shopping_lists where id = $1", [L_SHARED]),
          [{ owner_id: O, name: "Olga shared" }],
        );
      });

      await t.step("not through an upsert either (PostgREST's on conflict do update)", async () => {
        await asUser(db, M, () =>
          assertPgError(
            () =>
              db.query(
                `insert into public.shopping_lists (id, name, owner_id) values ($1, 'Mine', $2)
                 on conflict (id) do update set owner_id = excluded.owner_id, name = excluded.name`,
                [L_SHARED, M],
              ),
            "42501",
            "only_owner_can_transfer",
          ));
        assertEquals(await ownerOf(db, L_SHARED), O);
      });

      await t.step("a member still changes other columns", async () => {
        const changed = await asUser(db, M, () =>
          rows(db, "update public.shopping_lists set name = 'Weekend' where id = $1 returning name, owner_id", [
            L_SHARED,
          ]));
        assertEquals(changed, [{ name: "Weekend", owner_id: O }]);
      });

      await t.step("a stranger's update reaches no row", async () => {
        assertEquals(await asUser(db, F, () => setOwner(L_SHARED, F)), []);
        assertEquals(await ownerOf(db, L_SHARED), O);
      });

      await t.step("the owner cannot hand the list to a non-member or to nobody", async () => {
        await asUser(db, O, () => assertPgError(() => setOwner(L_SHARED, G), "42501", "only_owner_can_transfer"));
        await asUser(db, O, () => assertPgError(() => setOwner(L_SHARED, null), "42501", "only_owner_can_transfer"));
        assertEquals(await ownerOf(db, L_SHARED), O);
      });

      await t.step("setting the same owner again is no hand-over", async () => {
        assertEquals((await asUser(db, M, () => setOwner(L_SHARED, O))).length, 1);
      });

      await t.step("the owner hands the list to a member", async () => {
        assertEquals((await asUser(db, O, () => setOwner(L_SHARED, M))).length, 1);
        assertEquals(await ownerOf(db, L_SHARED), M);
      });

      await t.step("service_role may change owner_id freely", async () => {
        await asServiceRole(db, () => setOwner(L_SHARED, G));
        assertEquals(await ownerOf(db, L_SHARED), G);
        await asServiceRole(db, () => setOwner(L_SHARED, O));
        assertEquals(await ownerOf(db, L_SHARED), O);
      });

      await t.step("a security definer function may change owner_id when a non-owner calls it", async () => {
        await db.exec(`
          create function public.test_hand_over(p_list uuid, p_to uuid)
          returns void
          language sql
          security definer
          set search_path = ''
          as $$ update public.shopping_lists set owner_id = p_to where id = p_list $$;
          grant execute on function public.test_hand_over(uuid, uuid) to authenticated;
        `);
        await asUser(db, N, () => db.query("select public.test_hand_over($1, $2)", [L_SHARED, N]));
        assertEquals(await ownerOf(db, L_SHARED), N);
      });
    } finally {
      await db.close();
    }
  },
});

// ---------------------------------------------------------------------------- RPC rights

Deno.test({
  name: "rights: the RPCs are for signed-in people only, the attempts table for nobody",
  ...sanitizers,
  async fn(t) {
    const db = await freshDb(1);
    try {
      await t.step("EXECUTE: authenticated and service_role, not anon or PUBLIC", async () => {
        for (const fn of ["public.join_list_with_code(text)", "public.get_public_profiles(uuid[])"]) {
          assertEquals(
            await rows(
              db,
              `select has_function_privilege('anon', $1, 'EXECUTE') as anon,
                      has_function_privilege('authenticated', $1, 'EXECUTE') as authenticated,
                      has_function_privilege('service_role', $1, 'EXECUTE') as service_role`,
              [fn],
            ),
            [{ anon: false, authenticated: true, service_role: true }],
            fn,
          );
        }
        const grantees = await column(
          db,
          `select distinct grantee::text from information_schema.routine_privileges
           where routine_schema = 'public'
             and routine_name in ('join_list_with_code', 'get_public_profiles')
             and privilege_type = 'EXECUTE'
           order by 1`,
        );
        for (const role of ["PUBLIC", "anon"]) {
          assert(!grantees.includes(role), `${role} must not have EXECUTE, grantees: ${grantees.join(", ")}`);
        }
      });

      await t.step("RPCs are security definer with an empty search_path; the guards are not security definer", async () => {
        assertEquals(
          await rows(
            db,
            `select p.proname as name, p.prosecdef as security_definer,
                    'search_path=""' = any (p.proconfig) as empty_search_path
             from pg_catalog.pg_proc p
             where p.pronamespace = 'public'::regnamespace
               and p.proname in ('join_list_with_code', 'get_public_profiles', 'g8_guard_list_owner', 'g8_guard_member_insert')
             order by p.proname`,
          ),
          [
            { name: "g8_guard_list_owner", security_definer: false, empty_search_path: true },
            { name: "g8_guard_member_insert", security_definer: false, empty_search_path: true },
            { name: "get_public_profiles", security_definer: true, empty_search_path: true },
            { name: "join_list_with_code", security_definer: true, empty_search_path: true },
          ],
        );
      });

      await t.step("anon cannot call them", async () => {
        await asAnon(db, () => assertPgError(() => join(db, CODE), "42501", "permission denied"));
        await asAnon(db, () => assertPgError(() => profiles(db, [O]), "42501", "permission denied"));
      });

      await t.step("without a signed-in person they refuse", async () => {
        await asUser(db, null, () => assertPgError(() => join(db, CODE), "42501", "not_authenticated"));
        await asUser(db, null, () => assertPgError(() => profiles(db, [O]), "42501", "not_authenticated"));
        assertEquals((await membersOf(db, L_SHARED)).length, 3);
      });

      await t.step("list_join_attempts: no rights for app roles, RLS on", async () => {
        assertEquals(
          await rows(
            db,
            `select has_table_privilege('anon', 'public.list_join_attempts', 'SELECT, INSERT, UPDATE, DELETE') as anon,
                    has_table_privilege('authenticated', 'public.list_join_attempts', 'SELECT, INSERT, UPDATE, DELETE') as authenticated,
                    (select relrowsecurity from pg_catalog.pg_class where oid = 'public.list_join_attempts'::regclass) as rls`,
          ),
          [{ anon: false, authenticated: false, rls: true }],
        );
        await asUser(db, F, () =>
          assertPgError(() => db.query("select * from public.list_join_attempts"), "42501", "permission denied"));
        await asUser(db, F, () =>
          assertPgError(
            () => db.query("delete from public.list_join_attempts where user_id = $1", [F]),
            "42501",
            "permission denied",
          ));
      });
    } finally {
      await db.close();
    }
  },
});

// ---------------------------------------------------------------------------- join_list_with_code

Deno.test({
  name: "join_list_with_code: codes are read like the app reads them",
  ...sanitizers,
  async fn(t) {
    const db = await freshDb(1);
    try {
      await t.step("no code: null, nothing counted", async () => {
        const cp = String.fromCodePoint;
        const notCodes = [null, "", "AB3", "AB3X9", "AB3X9KK", cp(0xc4) + "B3X9K", "AB3_X9", "AB3.X9", "x".repeat(65)];
        for (const input of notCodes) {
          assertEquals(await asUser(db, F, () => join(db, input)), null, `input ${JSON.stringify(input)}`);
        }
        // 64 characters of separators around a code are still read.
        const padded = " ".repeat(29) + "AB3X9K" + " ".repeat(29);
        assertEquals(padded.length, 64);
        assertEquals((await asUser(db, F, () => join(db, padded)))?.list.id, L_SHARED);
        assertEquals(await attempts(db, F), 0);
      });

      await t.step("spaces, dashes and invisible characters of every kind are dropped, case is ignored", async () => {
        const cp = String.fromCodePoint;
        const inputs = [
          " ab3-x9k ",
          "ab3\tx9k\n",
          "AB3" + cp(0xa0) + "X9K", // no-break space
          "AB3" + cp(0x2009) + "X9K", // thin space
          "AB3" + cp(0x202f) + "X9K", // narrow no-break space
          "AB3" + cp(0x3000) + "X9K", // ideographic space
          "AB3" + cp(0x2011) + "X9K", // non-breaking hyphen
          "AB3" + cp(0x2013) + "X9K", // en dash
          "AB3" + cp(0x2015) + "X9K", // horizontal bar
          "AB3" + cp(0x2212) + "X9K", // minus sign
          cp(0x200b) + "AB3X9K" + cp(0x200d), // zero-width space, zero-width joiner
          cp(0xfeff) + "AB3" + cp(0x2060) + "X9K", // byte order mark, word joiner
        ];
        for (const input of inputs) {
          const result = await asUser(db, F, () => join(db, input));
          assertEquals(result?.list.id, L_SHARED, `input ${JSON.stringify(input)}`);
        }
        assertEquals(await attempts(db, F), 0);
      });

      await t.step("an unknown code is null and counts as a failed attempt", async () => {
        assertEquals(await asUser(db, G, () => join(db, "QQQ-QQQ")), null);
        assertEquals(await attempts(db, G), 1);
      });

      await t.step("a code of a list that is not shared is null and counts", async () => {
        assertEquals(await asUser(db, G, () => join(db, CODE_OFF)), null);
        assertEquals(await attempts(db, G), 2);
        assertEquals(await membersOf(db, L_CODE_OFF), [{ user_id: O, role: "owner" }]);
      });
    } finally {
      await db.close();
    }
  },
});

Deno.test({
  name: "join_list_with_code: joins as member, once",
  ...sanitizers,
  async fn(t) {
    const db = await freshDb(1);
    try {
      await t.step("first time: a member row with now() and joined true", async () => {
        const result = await asUser(db, F, () => join(db, " ab3-x9k "));
        assert(result);
        assertEquals(result.joined, true);
        assertEquals(result.list.id, L_SHARED);
        assertEquals(result.list.name, "Olga shared");
        assertEquals(result.list.owner_id, O);
        assertEquals(result.list.share_code, CODE);
        assertEquals(result.list.is_shared, true);
        assertEquals(
          await rows(
            db,
            `select role, joined_at > localtimestamp - interval '1 minute' as recent
             from public.list_members where list_id = $1 and user_id = $2`,
            [L_SHARED, F],
          ),
          [{ role: "member", recent: true }],
        );
      });

      await t.step("the new member now reads the list, its items and members", async () => {
        await asUser(db, F, async () => {
          assertEquals(await column(db, "select id from public.shopping_lists where id = $1", [L_SHARED]), [L_SHARED]);
          assertEquals(
            await column(db, "select name from public.shopping_items where list_id = $1 order by name", [L_SHARED]),
            ["bread", "milk"],
          );
          assertEquals(
            await column(db, "select user_id from public.list_members where list_id = $1 order by joined_at", [L_SHARED]),
            [O, M, N, F],
          );
        });
      });

      await t.step("second time: joined false, no second row", async () => {
        const result = await asUser(db, F, () => join(db, CODE));
        assertEquals(result?.joined, false);
        assertEquals(result?.list.id, L_SHARED);
        assertEquals(
          await one(db, "select count(*)::int from public.list_members where list_id = $1 and user_id = $2", [
            L_SHARED,
            F,
          ]),
          1,
        );
      });

      await t.step("an existing member: joined false, row unchanged", async () => {
        const result = await asUser(db, M, () => join(db, CODE));
        assertEquals(result?.joined, false);
        assertEquals(
          await rows(db, "select role, joined_at::text from public.list_members where list_id = $1 and user_id = $2", [
            L_SHARED,
            M,
          ]),
          [{ role: "member", joined_at: "2026-02-01 00:00:00" }],
        );
      });

      await t.step("the owner: joined false, no member row", async () => {
        const result = await asUser(db, O, () => join(db, CODE));
        assertEquals(result?.joined, false);
        assertEquals(result?.list.id, L_SHARED);
        assertEquals(
          await rows(db, "select role from public.list_members where list_id = $1 and user_id = $2", [L_SHARED, O]),
          [{ role: "owner" }],
        );
      });

      await t.step("none of this counted as a failed attempt", async () => {
        assertEquals(await one(db, "select count(*)::int from public.list_join_attempts"), 0);
      });
    } finally {
      await db.close();
    }
  },
});

Deno.test({
  name: "join_list_with_code: at most 20 failed codes per person and hour",
  ...sanitizers,
  async fn(t) {
    const db = await freshDb(1);
    try {
      await t.step("after 20 failures even the right code is refused", async () => {
        for (let i = 0; i < 20; i++) {
          assertEquals(await asUser(db, F, () => join(db, `QQQQ${String(i).padStart(2, "0")}`)), null);
        }
        assertEquals(await attempts(db, F), 20);
        await asUser(db, F, () => assertPgError(() => join(db, "QQQQ99"), "P0001", "too_many_attempts"));
        await asUser(db, F, () => assertPgError(() => join(db, CODE), "P0001", "too_many_attempts"));
        assertEquals(await attempts(db, F), 20);
        assertEquals((await membersOf(db, L_SHARED)).map((r) => r.user_id), [O, M, N]);
      });

      await t.step("text that is no code is still just null (not counted, not refused)", async () => {
        assertEquals(await asUser(db, F, () => join(db, "AB3")), null);
        assertEquals(await attempts(db, F), 20);
      });

      await t.step("19 failures leave room for the right code; other people's attempts do not count", async () => {
        await seedAttempts(db, M, 30);
        for (let i = 0; i < 19; i++) {
          assertEquals(await asUser(db, G, () => join(db, `QQQQ${String(i).padStart(2, "0")}`)), null);
        }
        const result = await asUser(db, G, () => join(db, CODE));
        assertEquals(result?.joined, true);
        assertEquals(await attempts(db, G), 19);
      });

      await t.step("attempts older than an hour do not count; older than a day are removed", async () => {
        await seedAttempts(db, H, 25, "2 hours");
        await seedAttempts(db, H, 5, "2 days");
        assertEquals(await asUser(db, H, () => join(db, "QQQQQQ")), null);
        assertEquals(
          await rows(
            db,
            `select count(*) filter (where attempted_at > now() - interval '1 hour')::int as last_hour,
                    count(*) filter (where attempted_at < now() - interval '1 day')::int as older_than_a_day,
                    count(*)::int as total
             from public.list_join_attempts where user_id = $1`,
            [H],
          ),
          [{ last_hour: 1, older_than_a_day: 0, total: 26 }],
        );
        assertEquals((await asUser(db, H, () => join(db, CODE)))?.joined, true);
      });

      await t.step("deleting the sign-in takes the person's attempts with it", async () => {
        await db.query("delete from auth.users where id = $1", [F]);
        assertEquals(await attempts(db, F), 0);
      });
    } finally {
      await db.close();
    }
  },
});

// ---------------------------------------------------------------------------- get_public_profiles

Deno.test({
  name: "get_public_profiles: names and pictures only; e-mail addresses only among list partners",
  ...sanitizers,
  async fn(t) {
    const db = await freshDb(1);
    try {
      const everyone = [O, M, N, F, G, H];

      await t.step("only id, display_name and avatar_url come back", async () => {
        const result = await asUser(db, G, () => profiles(db, [M]));
        assertEquals(result, [{ id: M, display_name: "Mia", avatar_url: "https://example.test/m.png" }]);
        assertEquals(
          await column(
            db,
            `select p.parameter_name from information_schema.parameters p
             join information_schema.routines r on r.specific_name = p.specific_name
             where r.routine_schema = 'public' and r.routine_name = 'get_public_profiles' and p.parameter_mode = 'OUT'
             order by p.ordinal_position`,
          ),
          ["id", "display_name", "avatar_url"],
        );
      });

      await t.step("the owner sees the e-mail names of the list's members and their own", async () => {
        assertEquals(await asUser(db, O, () => profiles(db, everyone)), [
          { id: O, display_name: "olga@example.test", avatar_url: "https://example.test/o.png" },
          { id: M, display_name: "Mia", avatar_url: "https://example.test/m.png" },
          { id: N, display_name: "nora@example.test", avatar_url: null },
          { id: F, display_name: null, avatar_url: "https://example.test/f.png" },
          { id: G, display_name: "Gil", avatar_url: null },
          { id: H, display_name: null, avatar_url: null },
        ]);
      });

      await t.step("a member sees the owner's and the other member's e-mail names", async () => {
        const result = await asUser(db, M, () => profiles(db, [O, N, F]));
        assertEquals(result.map((r) => r.display_name), ["olga@example.test", "nora@example.test", null]);
      });

      await t.step("a stranger sees normal names, its own e-mail name, and no one else's", async () => {
        assertEquals(await asUser(db, F, () => profiles(db, everyone)), [
          { id: O, display_name: null, avatar_url: "https://example.test/o.png" },
          { id: M, display_name: "Mia", avatar_url: "https://example.test/m.png" },
          { id: N, display_name: null, avatar_url: null },
          { id: F, display_name: "fritz@example.test", avatar_url: "https://example.test/f.png" },
          { id: G, display_name: "Gil", avatar_url: null },
          { id: H, display_name: null, avatar_url: null },
        ]);
      });

      await t.step("after joining the list the stranger is a partner and sees them", async () => {
        await asUser(db, F, () => join(db, CODE));
        const result = await asUser(db, F, () => profiles(db, [O, N]));
        assertEquals(result.map((r) => r.display_name), ["olga@example.test", "nora@example.test"]);
        // ...and the owner now sees F's.
        assertEquals((await asUser(db, O, () => profiles(db, [F])))[0].display_name, "fritz@example.test");
      });

      await t.step("unknown ids give no row, repeated ids one row", async () => {
        assertEquals(await asUser(db, G, () => profiles(db, [NOBODY])), []);
        assertEquals((await asUser(db, G, () => profiles(db, [M, M, NOBODY]))).map((r) => r.id), [M]);
      });

      await t.step("null or an empty list give nothing; no listing without ids", async () => {
        assertEquals(await asUser(db, G, () => profiles(db, null)), []);
        assertEquals(await asUser(db, G, () => profiles(db, [])), []);
      });

      await t.step("at most 200 ids per call", async () => {
        const ids = (n: number) =>
          Array.from({ length: n }, (_, i) => `20000000-0000-4000-8000-${String(i).padStart(12, "0")}`);
        assertEquals(await asUser(db, G, () => profiles(db, [...ids(199), M])), [
          { id: M, display_name: "Mia", avatar_url: "https://example.test/m.png" },
        ]);
        await asUser(db, G, () => assertPgError(() => profiles(db, [...ids(200), M]), "22023", "too_many_ids"));
      });
    } finally {
      await db.close();
    }
  },
});

// ---------------------------------------------------------------------------- stage 2

Deno.test({
  name: "stage 2: lists, member rows and profiles are closed to strangers",
  ...sanitizers,
  async fn(t) {
    const db = await freshDb(2);
    try {
      await t.step("a stranger no longer finds the shared list by its code or id", async () => {
        await asUser(db, F, async () => {
          assertEquals(await rows(db, "select id from public.shopping_lists where share_code = $1", [CODE]), []);
          assertEquals(await rows(db, "select id from public.shopping_lists where id = $1", [L_SHARED]), []);
          assertEquals(await column(db, "select id from public.shopping_lists"), [L_FRITZ]);
        });
      });

      const selfJoin = (listId: string, userId: string) =>
        db.query("insert into public.list_members (list_id, user_id, role) values ($1, $2, 'member')", [
          listId,
          userId,
        ]);

      await t.step("nobody adds itself to a list directly any more", async () => {
        // The guard stops it first (the stranger no longer sees the list) ...
        await asUser(db, F, () => assertPgError(() => selfJoin(L_SHARED, F), "42501"));
        // ... and the rules alone stop it too.
        await db.exec("alter table public.list_members disable trigger g8_guard_member_insert");
        try {
          await asUser(db, F, () => assertPgError(() => selfJoin(L_SHARED, F), "42501", "row-level security"));
        } finally {
          await db.exec("alter table public.list_members enable trigger g8_guard_member_insert");
        }
        assertEquals((await membersOf(db, L_SHARED)).map((r) => r.user_id), [O, M, N]);
      });

      await t.step("the owner cannot add other people directly", async () => {
        await asUser(db, O, () => assertPgError(() => selfJoin(L_PRIVATE, F), "42501"));
        await db.exec("alter table public.list_members disable trigger g8_guard_member_insert");
        try {
          await asUser(db, O, () => assertPgError(() => selfJoin(L_SHARED, F), "42501", "row-level security"));
        } finally {
          await db.exec("alter table public.list_members enable trigger g8_guard_member_insert");
        }
        assertEquals(await membersOf(db, L_PRIVATE), [{ user_id: O, role: "owner" }]);
        assertEquals((await membersOf(db, L_SHARED)).map((r) => r.user_id), [O, M, N]);
      });

      await t.step("createList still works: the new list and the owner's own row", async () => {
        await asUser(db, O, async () => {
          const [list] = await rows(
            db,
            "insert into public.shopping_lists (name, owner_id) values ('Olga new', $1) returning *",
            [O],
          );
          await db.query("insert into public.list_members (list_id, user_id, role) values ($1, $2, 'owner')", [
            list.id,
            O,
          ]);
          assertEquals(await membersOf(db, String(list.id)), [{ user_id: O, role: "owner" }]);
        });
      });

      await t.step("an owner row in someone else's list is refused", async () => {
        await asUser(db, M, () =>
          assertPgError(
            () =>
              db.query("insert into public.list_members (list_id, user_id, role) values ($1, $2, 'owner')", [
                L_FRITZ,
                M,
              ]),
            "42501",
          ));
      });

      await t.step("members keep reading their lists, items and member rows", async () => {
        await asUser(db, M, async () => {
          assertEquals(await column(db, "select id from public.shopping_lists order by id"), [L_SHARED]);
          assertEquals(
            await column(db, "select name from public.shopping_items where list_id = $1 order by name", [L_SHARED]),
            ["bread", "milk"],
          );
          assertEquals(
            await column(db, "select user_id from public.list_members where list_id = $1 order by joined_at", [L_SHARED]),
            [O, M, N],
          );
        });
      });

      await t.step("everybody reads only their own users row; names come from the RPC", async () => {
        assertEquals(await asUser(db, F, () => column(db, "select id from public.users")), [F]);
        assertEquals(await asUser(db, M, () => column(db, "select id from public.users")), [M]);
        assertEquals(await asUser(db, M, () => rows(db, "select fcm_token from public.users where id = $1", [O])), []);
        assertEquals(
          (await asUser(db, M, () => profiles(db, [O, N]))).map((r) => r.display_name),
          ["olga@example.test", "nora@example.test"],
        );
      });

      await t.step("joining with the code still works through the RPC", async () => {
        const result = await asUser(db, F, () => join(db, "ab3 x9k"));
        assertEquals(result?.joined, true);
        await asUser(db, F, async () => {
          assertEquals(await column(db, "select id from public.shopping_lists where id = $1", [L_SHARED]), [L_SHARED]);
          assertEquals(
            await column(db, "select user_id from public.list_members where list_id = $1 order by joined_at", [L_SHARED]),
            [O, M, N, F],
          );
        });
      });

      await t.step("members still cannot take the list over", async () => {
        await asUser(db, F, () =>
          assertPgError(
            () => db.query("update public.shopping_lists set owner_id = $1 where id = $2", [F, L_SHARED]),
            "42501",
            "only_owner_can_transfer",
          ));
      });

      await t.step("the owner removes a member, a member leaves", async () => {
        const removed = await asUser(db, O, () =>
          rows(db, "delete from public.list_members where list_id = $1 and user_id = $2 returning user_id", [
            L_SHARED,
            M,
          ]));
        assertEquals(removed, [{ user_id: M }]);
        const left = await asUser(db, N, () =>
          rows(db, "delete from public.list_members where list_id = $1 and user_id = $2 returning user_id", [
            L_SHARED,
            N,
          ]));
        assertEquals(left, [{ user_id: N }]);
        assertEquals((await membersOf(db, L_SHARED)).map((r) => r.user_id), [O, F]);
        // M is out: the list is gone for them.
        assertEquals(await asUser(db, M, () => column(db, "select id from public.shopping_lists")), []);
      });
    } finally {
      await db.close();
    }
  },
});

/** Every policy on the four tables as "table | name | command | roles". */
async function policies(db: PGlite): Promise<string[]> {
  return (await column(
    db,
    `select tablename || ' | ' || policyname || ' | ' || cmd || ' | ' || array_to_string(roles, ',')
     from pg_catalog.pg_policies
     where schemaname = 'public' and tablename in ('users', 'shopping_lists', 'list_members', 'shopping_items')
     order by tablename, policyname`,
  )).map(String);
}

/** The same with kind and both expressions as Postgres prints them, to compare wording. */
async function policiesInFull(db: PGlite): Promise<Row[]> {
  return await rows(
    db,
    `select tablename, policyname, permissive, cmd, roles::text, qual, with_check
     from pg_catalog.pg_policies
     where schemaname = 'public' and tablename in ('users', 'shopping_lists', 'list_members', 'shopping_items')
     order by tablename, policyname`,
  );
}

/** Runs a migration file that must fail; the open transaction is rolled back like the SQL editor does. */
async function assertMigrationFails(db: PGlite, sql: string, code: string, includes: string): Promise<void> {
  try {
    await assertPgError(() => db.exec(sql), code, includes);
  } finally {
    await db.exec("rollback");
  }
}

const POLICIES_AFTER_STAGE_2 = [
  "list_members | Owners add their own row | INSERT | authenticated",
  "list_members | Owners can remove members | DELETE | public",
  "list_members | Users can remove themselves | DELETE | public",
  "list_members | Users can view list memberships | SELECT | public",
  "shopping_items | Members can add items | INSERT | public",
  "shopping_items | Members can delete items | DELETE | public",
  "shopping_items | Members can update items | UPDATE | public",
  "shopping_items | Members can view items | SELECT | public",
  "shopping_lists | Owners can delete lists | DELETE | public",
  "shopping_lists | Users can create lists | INSERT | public",
  "shopping_lists | Users can update lists they are members of | UPDATE | public",
  "shopping_lists | Users can view lists they are members of | SELECT | public",
  "users | Users can insert own data | INSERT | public",
  "users | Users can update own data | UPDATE | public",
  "users | Users can view own data | SELECT | public",
];

Deno.test({
  name: "stage 2 refuses to run without stage 1 and changes nothing then",
  ...sanitizers,
  async fn() {
    const db = await freshDb(0);
    try {
      const before = await policiesInFull(db);
      assertEquals(before.length, 20);
      await assertMigrationFails(db, stage2Sql, "P0001", "apply 20261213000000_g8_server_rights.sql first");
      assertEquals(await policiesInFull(db), before);
    } finally {
      await db.close();
    }
  },
});

Deno.test({
  name: "both files can be applied more than once, in any repetition",
  ...sanitizers,
  async fn() {
    const db = await freshDb(0);
    try {
      await db.exec(stage1Sql);
      await db.exec(stage1Sql);
      await db.exec(stage2Sql);
      await db.exec(stage2Sql);
      await db.exec(stage1Sql);
      assertEquals(await policies(db), POLICIES_AFTER_STAGE_2);
      assertEquals(
        await column(
          db,
          `select tgname::text from pg_catalog.pg_trigger
           where not tgisinternal and tgname like 'g8_%' order by 1`,
        ),
        ["g8_guard_list_owner", "g8_guard_member_insert"],
      );
      // Still working after all that.
      assertEquals((await asUser(db, F, () => join(db, CODE)))?.joined, true);
      await asUser(db, M, () =>
        assertPgError(
          () => db.query("update public.shopping_lists set owner_id = $1 where id = $2", [M, L_SHARED]),
          "42501",
        ));
      assertEquals(
        (await asUser(db, F, () => profiles(db, [O]))).map((r) => r.display_name),
        ["olga@example.test"],
      );
    } finally {
      await db.close();
    }
  },
});

Deno.test({
  name: "stage 2 stops, and changes nothing, when another permissive rule would still open access",
  ...sanitizers,
  async fn(t) {
    const extraRules: [string, string, string][] = [
      [
        "users: everyone reads profiles",
        `create policy "Profiles for everyone" on public.users for select to authenticated using (true)`,
        `users "Profiles for everyone" (SELECT)`,
      ],
      [
        "users: an ALL rule that is not only the own row",
        `create policy "Manage profiles" on public.users for all to authenticated using (auth.uid() = id or display_name is not null)`,
        `users "Manage profiles" (ALL)`,
      ],
      [
        "list_members: join anything",
        `create policy "Join anything" on public.list_members for insert to authenticated with check (true)`,
        `list_members "Join anything" (INSERT)`,
      ],
      [
        "list_members: an ALL rule on one's own rows (would allow self-joins)",
        `create policy "Own rows" on public.list_members for all to authenticated using (user_id = auth.uid())`,
        `list_members "Own rows" (ALL)`,
      ],
      [
        "shopping_lists: shared lists readable",
        `create policy "Shared lists" on public.shopping_lists for select to authenticated using (is_shared)`,
        `shopping_lists "Shared lists" (SELECT)`,
      ],
    ];
    for (const [label, createSql, named] of extraRules) {
      await t.step(label, async () => {
        const db = await freshDb(1);
        try {
          await db.exec(createSql);
          const before = await policiesInFull(db);
          await assertMigrationFails(db, stage2Sql, "P0001", named);
          assertEquals(await policiesInFull(db), before);
          // The open read is still there: nothing of stage 2 went through.
          assertEquals(
            await asUser(db, F, () => column(db, "select id from public.shopping_lists where share_code = $1", [CODE])),
            [L_SHARED],
          );
        } finally {
          await db.close();
        }
      });
    }

    await t.step("restrictive rules and own-row rules do not stop it", async () => {
      const db = await freshDb(1);
      try {
        await db.exec(`
          create policy "Only signed in" on public.users as restrictive for select to authenticated using (auth.uid() is not null);
          create policy "Own profile again" on public.users for select to authenticated using ((select auth.uid()) = id);
          create policy "Own profile, other way round" on public.users for all to authenticated using (id = auth.uid());
        `);
        await db.exec(stage2Sql);
        assertEquals(await asUser(db, F, () => column(db, "select id from public.users")), [F]);
      } finally {
        await db.close();
      }
    });
  },
});

Deno.test({
  name: "rollback of stage 2: old builds work again, the stage 1 guards stay",
  ...sanitizers,
  async fn(t) {
    const original = await (async () => {
      const db = await freshDb(0);
      try {
        return await policiesInFull(db);
      } finally {
        await db.close();
      }
    })();

    const db = await freshDb(2);
    try {
      await db.exec(rollbackSql);
      await db.exec(rollbackSql);

      await t.step("the rules are exactly the production ones again", async () => {
        assertEquals(await policiesInFull(db), original);
      });

      await t.step("old builds: find a list by its code and join with a direct insert", async () => {
        await asUser(db, F, async () => {
          const [list] = await rows(db, "select * from public.shopping_lists where share_code = $1", [CODE]);
          assertEquals(list.id, L_SHARED);
          await db.query("insert into public.list_members (list_id, user_id, role) values ($1, $2, 'member')", [
            L_SHARED,
            F,
          ]);
        });
        assertEquals((await membersOf(db, L_SHARED)).map((r) => r.user_id), [O, M, N, F]);
      });

      await t.step("old builds: names and push tokens of others readable again", async () => {
        assertEquals(
          await asUser(db, M, () => rows(db, "select display_name, fcm_token from public.users where id = $1", [O])),
          [{ display_name: "olga@example.test", fcm_token: "fcm-olga" }],
        );
      });

      await t.step("the stage 1 guards still hold", async () => {
        await asUser(db, M, () =>
          assertPgError(
            () => db.query("update public.shopping_lists set owner_id = $1 where id = $2", [M, L_SHARED]),
            "42501",
            "only_owner_can_transfer",
          ));
        await asUser(db, G, () =>
          assertPgError(
            () =>
              db.query("insert into public.list_members (list_id, user_id, role) values ($1, $2, 'owner')", [
                L_SHARED,
                G,
              ]),
            "42501",
            "role_not_allowed",
          ));
        await asUser(db, O, () =>
          assertPgError(
            () =>
              db.query("insert into public.list_members (list_id, user_id, role) values ($1, $2, 'member')", [
                L_PRIVATE,
                G,
              ]),
            "42501",
            "role_not_allowed",
          ));
        await asUser(db, G, () =>
          assertPgError(
            () =>
              db.query("insert into public.list_members (list_id, user_id, role) values ($1, $2, 'member')", [
                L_CODE_OFF,
                G,
              ]),
            "42501",
            "list_not_shared",
          ));
        assertEquals((await asUser(db, G, () => join(db, CODE)))?.joined, true);
      });

      await t.step("stage 2 applies again on top and closes everything", async () => {
        await db.exec(stage2Sql);
        assertEquals(await policies(db), POLICIES_AFTER_STAGE_2);
        assertEquals(await asUser(db, H, () => column(db, "select id from public.shopping_lists")), []);
      });
    } finally {
      await db.close();
    }
  },
});

// ---------------------------------------------------------------------------- rating pushes

Deno.test({
  name: "recipe_rating_pushes: only service_role, one row per recipe and rater, gone with the person",
  ...sanitizers,
  async fn(t) {
    const db = await freshDb(1);
    try {
      const mark = (recipeId: string, raterId: string) =>
        db.query("insert into public.recipe_rating_pushes (recipe_id, rater_id) values ($1, $2)", [recipeId, raterId]);
      const marks = () =>
        rows(db, "select recipe_id, rater_id from public.recipe_rating_pushes order by recipe_id, rater_id");

      await t.step("app roles have no rights, RLS is on", async () => {
        assertEquals(
          await rows(
            db,
            `select has_table_privilege('anon', 'public.recipe_rating_pushes', 'SELECT, INSERT, UPDATE, DELETE') as anon,
                    has_table_privilege('authenticated', 'public.recipe_rating_pushes', 'SELECT, INSERT, UPDATE, DELETE') as authenticated,
                    has_table_privilege('service_role', 'public.recipe_rating_pushes', 'SELECT') as service_select,
                    has_table_privilege('service_role', 'public.recipe_rating_pushes', 'INSERT') as service_insert,
                    (select relrowsecurity from pg_catalog.pg_class where oid = 'public.recipe_rating_pushes'::regclass) as rls`,
          ),
          [{ anon: false, authenticated: false, service_select: true, service_insert: true, rls: true }],
        );
        await asUser(db, M, () =>
          assertPgError(() => db.query("select * from public.recipe_rating_pushes"), "42501", "permission denied"));
        await asUser(db, M, () => assertPgError(() => mark(R_O, M), "42501", "permission denied"));
        await asAnon(db, () => assertPgError(() => mark(R_O, M), "42501", "permission denied"));
      });

      await t.step("service_role marks a pair once; the second time is a unique violation", async () => {
        await asServiceRole(db, () => mark(R_O, M));
        await asServiceRole(db, () => assertPgError(() => mark(R_O, M), "23505"));
        await asServiceRole(db, () => mark(R_O, N));
        await asServiceRole(db, () => mark(R_M, O));
        assertEquals(await asServiceRole(db, marks), [
          { recipe_id: R_O, rater_id: M },
          { recipe_id: R_O, rater_id: N },
          { recipe_id: R_M, rater_id: O },
        ]);
        assertEquals(
          await one(
            db,
            "select bool_and(sent_at > now() - interval '1 minute') from public.recipe_rating_pushes",
          ),
          true,
        );
      });

      await t.step("deleting the rater or the recipe removes the marks", async () => {
        await db.query("delete from public.users where id = $1", [N]);
        await db.query("delete from public.recipes where id = $1", [R_M]);
        assertEquals(await marks(), [{ recipe_id: R_O, rater_id: M }]);
      });
    } finally {
      await db.close();
    }
  },
});

// ---------------------------------------------------------------------------- with F9

// As in production (see fixtures/server_rights_schema.sql); the F9 stand-in has no copy.
const isListMemberSql = `
create function public.is_list_member(list_uuid uuid, user_uuid uuid)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
begin
  RETURN EXISTS (SELECT 1 FROM list_members WHERE list_id = list_uuid AND user_id = user_uuid);
end;
$$;
`;

Deno.test({
  name: "with F9: delete_account still hands a shared list to the member who joined first and clears push marks",
  ...sanitizers,
  async fn() {
    const db = new PGlite();
    try {
      await db.exec(f9FixtureSql);
      await db.exec(isListMemberSql);
      await db.exec(f9MigrationSql);
      await db.exec(stage1Sql);
      await db.exec(stage2Sql);
      await db.exec(`
        insert into auth.users (id, email) values ('${O}', 'o@example.test'), ('${M}', 'm@example.test'), ('${N}', 'n@example.test');
        insert into public.users (id, email, display_name) values
          ('${O}', 'o@example.test', 'Olga'), ('${M}', 'm@example.test', 'Mia'), ('${N}', 'n@example.test', 'Nora');
        insert into public.shopping_lists (id, name, owner_id, share_code, is_shared) values
          ('${L_SHARED}', 'Olga shared', '${O}', '${CODE}', true);
        insert into public.list_members (list_id, user_id, role, joined_at) values
          ('${L_SHARED}', '${O}', 'owner', '2026-01-01'),
          ('${L_SHARED}', '${N}', 'member', '2026-03-01'),
          ('${L_SHARED}', '${M}', 'member', '2026-02-01');
        insert into public.recipes (id, name, author_id, author_name) values
          ('${R_O}', 'Olga soup', '${O}', 'Olga'),
          ('${R_M}', 'Mia cake', '${M}', 'Mia');
        -- Sent rating pushes: M and N rated O's recipe, O and N rated M's.
        insert into public.recipe_rating_pushes (recipe_id, rater_id) values
          ('${R_O}', '${M}'), ('${R_O}', '${N}'), ('${R_M}', '${O}'), ('${R_M}', '${N}');
      `);
      // O also tried a few codes: the attempts go with the account.
      await seedAttempts(db, O, 3);

      const result = await asServiceRole(db, () =>
        one(db, "select public.delete_account($1) as result", [O])) as Record<string, unknown>;

      assertEquals(result.lists_handed_over, 1);
      assertEquals(result.lists_deleted, 0);
      assertEquals(await ownerOf(db, L_SHARED), M);
      assertEquals(await membersOf(db, L_SHARED), [{ user_id: M, role: "owner" }, { user_id: N, role: "member" }]);
      assertEquals(await attempts(db, O), 0);
      // O's recipe and O as a rater are gone, with their push marks.
      assertEquals(result.recipes_deleted, 1);
      assertEquals(
        await rows(db, "select recipe_id, rater_id from public.recipe_rating_pushes order by recipe_id, rater_id"),
        [{ recipe_id: R_M, rater_id: N }],
      );
    } finally {
      await db.close();
    }
  },
});
