// Tests for public.delete_account (migration 20261128000000_f9_delete_account.sql).
//
// Runs the real migration in PGlite (Postgres compiled to WASM, in memory) on
// top of a stand-in of the production schema (fixtures/delete_account_schema.sql,
// built from the read-only schema notes of 28.11.2026). Never talks to Supabase.
// Every test starts from a fresh database with the same seed.
//
// From the repo root:
//   npx -y deno@2 test --config supabase/tests/deno.json --allow-read --allow-env supabase/tests/delete_account_test.ts

import { assert, assertEquals } from "@std/assert";
import { PGlite } from "@electric-sql/pglite";

const fixtureSql = await Deno.readTextFile(new URL("./fixtures/delete_account_schema.sql", import.meta.url));
const migrationSql = await Deno.readTextFile(
  new URL("../migrations/20261128000000_f9_delete_account.sql", import.meta.url),
);

// People. A deletes the account; B, C and D stay.
const A = "00000000-0000-4000-8000-00000000000a";
const B = "00000000-0000-4000-8000-00000000000b";
const C = "00000000-0000-4000-8000-00000000000c";
const D = "00000000-0000-4000-8000-00000000000d";
const NOBODY = "00000000-0000-4000-8000-0000000000ff";

// Lists.
const L_OWN = "10000000-0000-4000-8000-000000000001"; // A's, no one else: deleted
const L_SHARED = "10000000-0000-4000-8000-000000000002"; // A's, B joined first (D without date): to B
const L_TIE = "10000000-0000-4000-8000-000000000003"; // A's, B and C joined at once: to C (smaller row id)
const L_C = "10000000-0000-4000-8000-000000000004"; // C's, A is a member: A leaves
const L_D = "10000000-0000-4000-8000-000000000005"; // D's alone: untouched

// L_TIE member rows: C's row has the smaller id but is inserted after B's.
const M_TIE_C = "20000000-0000-4000-8000-0000000000e1";
const M_TIE_B = "20000000-0000-4000-8000-0000000000e2";

// Items.
const I_OWN = "30000000-0000-4000-8000-000000000001";
const I_SHARED = "30000000-0000-4000-8000-000000000002";
const I_C_BY_A = "30000000-0000-4000-8000-000000000003";
const I_C_BY_B = "30000000-0000-4000-8000-000000000004";
const I_D = "30000000-0000-4000-8000-000000000005";

// Trips.
const H_A_OWN = "40000000-0000-4000-8000-0000000000a1";
const H_A_C = "40000000-0000-4000-8000-0000000000a2";
const H_A_NONE = "40000000-0000-4000-8000-0000000000a3";
const H_B_SHARED = "40000000-0000-4000-8000-0000000000b1";
const H_C_OWN = "40000000-0000-4000-8000-0000000000c1";
const H_C_C = "40000000-0000-4000-8000-0000000000c2";
const H_D = "40000000-0000-4000-8000-0000000000d1";
// Only in the payer test: recorded by A, paid by C.
const H_A_PAID_BY_C = "40000000-0000-4000-8000-0000000000a4";
const H_A_OWN_PAID_BY_C = "40000000-0000-4000-8000-0000000000a5";

// Splits.
const S_ON_A_TRIP = "50000000-0000-4000-8000-000000000001";
const S_A_OPEN = "50000000-0000-4000-8000-000000000002";
const S_A_PAID = "50000000-0000-4000-8000-000000000003";
const S_B_OPEN = "50000000-0000-4000-8000-000000000004";
// Only in the payer test.
const S_B_OWES_C = "50000000-0000-4000-8000-000000000005";
const S_A_OWES_C = "50000000-0000-4000-8000-000000000006";

// Recipes and variations.
const R_A1 = "60000000-0000-4000-8000-0000000000a1";
const R_A2 = "60000000-0000-4000-8000-0000000000a2";
const R_B = "60000000-0000-4000-8000-0000000000b1";
const V_OF_A_BY_B = "61000000-0000-4000-8000-0000000000b1";
const V_BY_A = "61000000-0000-4000-8000-0000000000a1";
const V_BY_C = "61000000-0000-4000-8000-0000000000c1";

// Collections.
const COL_SYSTEM = "70000000-0000-4000-8000-000000000001";
const COL_FEATURED = "70000000-0000-4000-8000-000000000002";
const COL_A = "70000000-0000-4000-8000-000000000003";
const COL_A_NULL_FLAGS = "70000000-0000-4000-8000-000000000004";
const COL_B = "70000000-0000-4000-8000-000000000005";

// Community.
const P_A = "80000000-0000-4000-8000-0000000000a1";
const P_B = "80000000-0000-4000-8000-0000000000b1";
const PC_A = "81000000-0000-4000-8000-0000000000a1";
const PC_B = "81000000-0000-4000-8000-0000000000b1";
const PC_REPLY_C = "81000000-0000-4000-8000-0000000000c1";

const seedSql = `
insert into auth.users (id, email) values
  ('${A}', 'anna@example.test'),
  ('${B}', 'ben@example.test'),
  ('${C}', 'cem@example.test'),
  ('${D}', 'dora@example.test');
insert into auth.identities (user_id, provider, provider_id) values
  ('${A}', 'apple', 'apple-sub-anna'),
  ('${A}', 'email', '${A}'),
  ('${B}', 'google', 'google-sub-ben');
insert into auth.sessions (user_id) values ('${A}'), ('${B}');

insert into public.users (id, email, display_name) values
  ('${A}', 'anna@example.test', 'Anna'),
  ('${B}', 'ben@example.test', 'Ben'),
  ('${C}', 'cem@example.test', 'Cem'),
  ('${D}', 'dora@example.test', 'Dora');

insert into public.shopping_lists (id, name, owner_id, is_shared) values
  ('${L_OWN}', 'Anna alone', '${A}', false),
  ('${L_SHARED}', 'Anna shared', '${A}', true),
  ('${L_TIE}', 'Anna tie', '${A}', true),
  ('${L_C}', 'Cem shared', '${C}', true),
  ('${L_D}', 'Dora alone', '${D}', false);

insert into public.list_members (id, list_id, user_id, role, joined_at) values
  ('20000000-0000-4000-8000-000000000001', '${L_OWN}', '${A}', 'owner', '2026-01-01'),
  ('20000000-0000-4000-8000-000000000002', '${L_SHARED}', '${A}', 'owner', '2026-01-01'),
  ('20000000-0000-4000-8000-000000000003', '${L_SHARED}', '${C}', 'member', '2026-03-01'),
  ('20000000-0000-4000-8000-000000000004', '${L_SHARED}', '${B}', 'member', '2026-02-01'),
  ('20000000-0000-4000-8000-000000000005', '${L_SHARED}', '${D}', 'member', null),
  ('20000000-0000-4000-8000-000000000006', '${L_TIE}', '${A}', 'owner', '2026-01-01'),
  ('${M_TIE_B}', '${L_TIE}', '${B}', 'member', '2026-04-01'),
  ('${M_TIE_C}', '${L_TIE}', '${C}', 'member', '2026-04-01'),
  ('20000000-0000-4000-8000-000000000007', '${L_C}', '${C}', 'owner', '2026-01-01'),
  ('20000000-0000-4000-8000-000000000008', '${L_C}', '${A}', 'member', '2026-02-01'),
  ('20000000-0000-4000-8000-000000000009', '${L_C}', '${B}', 'member', '2026-03-01'),
  ('20000000-0000-4000-8000-00000000000a', '${L_D}', '${D}', 'owner', '2026-01-01');

insert into public.shopping_items (id, list_id, name, added_by) values
  ('${I_OWN}', '${L_OWN}', 'milk', '${A}'),
  ('${I_SHARED}', '${L_SHARED}', 'bread', '${A}'),
  ('${I_C_BY_A}', '${L_C}', 'eggs', '${A}'),
  ('${I_C_BY_B}', '${L_C}', 'cheese', '${B}'),
  ('${I_D}', '${L_D}', 'apples', '${D}');

-- The stamp trigger writes auth.uid(): pick the markets as A, like the app.
select set_config('request.jwt.claim.sub', '${A}', false);
insert into public.list_store_assignments_b (list_id, chain_id, source) values
  ('${L_OWN}', 'lidl', 'user'),
  ('${L_SHARED}', 'rewe', 'user');
select set_config('request.jwt.claim.sub', '', false);

insert into public.notifications (user_id, title, type, related_list_id, related_user_id) values
  ('${B}', 'Anna added eggs', 'item_added', '${L_C}', '${A}'),
  ('${B}', 'Cem added cheese', 'item_added', '${L_C}', '${C}'),
  ('${B}', 'Anna alone changed', 'list_updated', '${L_OWN}', null),
  ('${A}', 'Hello Anna', 'info', null, null);
insert into public.meal_plans (user_id, target_list_id) values
  ('${B}', '${L_OWN}'),
  ('${D}', '${L_D}');

insert into public.shopping_history
  (id, user_id, list_name, total_items, list_id, total_cost, paid_by_user_id, paid_by_name, completed_by_name) values
  ('${H_A_OWN}', '${A}', 'Anna alone', 1, '${L_OWN}', null, null, null, 'Anna'),
  ('${H_A_C}', '${A}', 'Cem shared', 2, '${L_C}', 10, '${A}', 'Anna', 'Anna'),
  ('${H_A_NONE}', '${A}', 'no list', 1, null, null, null, null, 'Anna'),
  ('${H_B_SHARED}', '${B}', 'Anna shared', 1, '${L_SHARED}', null, null, null, 'Ben'),
  ('${H_C_OWN}', '${C}', 'Anna alone', 1, '${L_OWN}', null, null, null, 'Cem'),
  ('${H_C_C}', '${C}', 'Cem shared', 3, '${L_C}', 30, '${A}', 'Anna', 'Cem'),
  ('${H_D}', '${D}', 'Dora alone', 1, '${L_D}', null, null, null, 'Dora');
insert into public.shopping_history_items (history_id, name) values
  ('${H_A_OWN}', 'milk'),
  ('${H_C_OWN}', 'milk'),
  ('${H_C_C}', 'eggs');
insert into public.expense_splits (id, history_id, user_id, participant_name, amount, is_paid, paid_at) values
  ('${S_ON_A_TRIP}', '${H_A_C}', '${B}', 'Ben', 5, false, null),
  ('${S_A_OPEN}', '${H_C_C}', '${A}', 'Anna', 10, false, null),
  ('${S_A_PAID}', '${H_C_C}', '${A}', 'Anna', 10, true, '2026-05-01T10:00:00Z'),
  ('${S_B_OPEN}', '${H_C_C}', '${B}', 'Ben', 10, false, null);

insert into public.recipes (id, name, author_id, author_name) values
  ('${R_A1}', 'Anna soup', '${A}', 'Anna'),
  ('${R_A2}', 'Anna cake', '${A}', 'Anna'),
  ('${R_B}', 'Ben salad', '${B}', 'Ben');
insert into public.saved_recipes (user_id, recipe_id) values
  ('${B}', '${R_A1}'),
  ('${C}', upper('${R_A2}')),
  ('${B}', '${R_B}'),
  ('${B}', 'mealdb-52772'),
  ('${A}', '${R_B}');
insert into public.favorite_recipes (user_id, recipe_id) values
  ('${C}', '${R_A1}'),
  ('${C}', '${R_B}'),
  ('${A}', '${R_B}');
insert into public.recipe_ratings (recipe_id, user_id, rating) values
  ('${R_A1}', '${B}', 5),
  ('${R_B}', '${A}', 4),
  ('${R_B}', '${C}', 3);
insert into public.recipe_comments (recipe_id, user_id, body) values
  ('${R_A2}', '${C}', 'tasty'),
  ('${R_B}', '${A}', 'good'),
  ('${R_B}', '${B}', 'thanks');
insert into public.recipe_of_the_day (recipe_id, day) values
  ('${R_A1}', '2026-11-01'),
  ('${R_B}', '2026-11-02');
insert into public.recipe_variations (id, original_recipe_id, user_id) values
  ('${V_OF_A_BY_B}', '${R_A1}', '${B}'),
  ('${V_BY_A}', '${R_B}', '${A}'),
  ('${V_BY_C}', '${R_B}', '${C}');
insert into public.recipe_variation_votes (variation_id, user_id) values
  ('${V_OF_A_BY_B}', '${C}'),
  ('${V_BY_C}', '${B}');
insert into public.food_log_entries (user_id, source_recipe_id, name) values
  ('${B}', '${R_A1}', 'soup'),
  ('${A}', '${R_B}', 'salad');
insert into public.recipe_collections (id, name, is_system, is_featured, created_by) values
  ('${COL_SYSTEM}', 'Classics', true, false, '${A}'),
  ('${COL_FEATURED}', 'Picks', false, true, '${A}'),
  ('${COL_A}', 'Anna favourites', false, false, '${A}'),
  ('${COL_A_NULL_FLAGS}', 'Anna old', null, null, '${A}'),
  ('${COL_B}', 'Ben favourites', false, false, '${B}');
insert into public.recipe_collection_items (collection_id, recipe_id) values
  ('${COL_SYSTEM}', '${R_B}'),
  ('${COL_SYSTEM}', '${R_A1}'),
  ('${COL_A}', '${R_B}'),
  ('${COL_B}', '${R_A1}'),
  ('${COL_B}', '${R_B}');

insert into public.community_posts (id, author_id, body) values
  ('${P_A}', '${A}', 'Anna post'),
  ('${P_B}', '${B}', 'Ben post');
insert into public.post_comments (id, post_id, user_id, parent_id, body) values
  ('${PC_A}', '${P_B}', '${A}', null, 'Anna comment'),
  ('${PC_REPLY_C}', '${P_B}', '${C}', '${PC_A}', 'Cem reply to Anna'),
  ('${PC_B}', '${P_B}', '${B}', null, 'Ben comment');
insert into public.user_notifications (user_id, type, from_user_id, from_user_name, message, post_id, comment_id) values
  ('${B}', 'comment', '${A}', 'Anna', 'Anna commented', '${P_B}', '${PC_A}'),
  ('${B}', 'follow', '${A}', 'Anna', 'Anna follows you', null, null),
  ('${A}', 'like', '${B}', 'Ben', 'Ben liked', '${P_A}', null),
  ('${B}', 'like', '${C}', 'Cem', 'Cem liked', '${P_B}', null);

insert into public.user_preferences (user_id, theme_mode) values ('${A}', 'dark'), ('${B}', 'light');
insert into public.water_log (user_id, ml) values ('${A}', 250), ('${B}', 500);

insert into storage.buckets (id, name, public) values
  ('profile-pictures', 'profile-pictures', true),
  ('meal-photos', 'meal-photos', false),
  ('recipe-images', 'recipe-images', true),
  ('list-backgrounds', 'list-backgrounds', true);
insert into storage.objects (bucket_id, name, owner, owner_id) values
  ('profile-pictures', '${A}/avatar_1.jpg', '${A}', '${A}'),
  ('profile-pictures', '${A}/avatar_2.jpg', null, null),
  ('profile-pictures', 'shared/z.jpg', null, '${A}'),
  ('profile-pictures', '${B}/avatar_1.jpg', '${B}', '${B}'),
  ('meal-photos', '${A}/meal_1.jpg', '${A}', '${A}'),
  ('meal-photos', '${B}/meal_1.jpg', '${B}', '${B}'),
  ('recipe-images', 'recipes/${A}/soup.jpg', '${A}', '${A}'),
  ('recipe-images', 'recipes/${B}/salad.jpg', '${B}', '${B}'),
  ('recipe-images', 'wikibooks/0f3a.jpg', null, null),
  ('recipe-images', 'legacy/x.jpg', '${A}', null),
  ('recipe-images', 'legacy/y.jpg', null, '${A}'),
  ('list-backgrounds', '${A}/bg.jpg', '${A}', '${A}');
`;

/** A's files, in the function's order (bucket, then name, byte order). list-backgrounds never appears. */
const A_FILES = [
  { bucket: "meal-photos", name: `${A}/meal_1.jpg` },
  { bucket: "profile-pictures", name: `${A}/avatar_1.jpg` },
  { bucket: "profile-pictures", name: `${A}/avatar_2.jpg` },
  { bucket: "profile-pictures", name: "shared/z.jpg" },
  { bucket: "recipe-images", name: "legacy/x.jpg" },
  { bucket: "recipe-images", name: "legacy/y.jpg" },
  { bucket: "recipe-images", name: `recipes/${A}/soup.jpg` },
];

const ZERO_COUNTS = {
  lists_deleted: 0,
  lists_handed_over: 0,
  lists_left: 0,
  recipes_deleted: 0,
  trips_deleted: 0,
};

interface DeleteResult {
  storage: { bucket: string; name: string }[];
  lists_deleted: number;
  lists_handed_over: number;
  lists_left: number;
  recipes_deleted: number;
  trips_deleted: number;
}

type Row = Record<string, unknown>;

async function freshDb(): Promise<PGlite> {
  const db = new PGlite();
  await db.exec(fixtureSql);
  await db.exec(migrationSql);
  await db.exec(seedSql);
  return db;
}

/** Calls the function as the given role; the Edge Function calls it as service_role. */
async function deleteAccount(db: PGlite, userId: string | null, role = "service_role"): Promise<DeleteResult> {
  await db.exec(`set role ${role}`);
  try {
    const res = await db.query<{ result: DeleteResult }>("select public.delete_account($1) as result", [userId]);
    return res.rows[0].result;
  } finally {
    await db.exec("reset role");
  }
}

async function rows(db: PGlite, sql: string, params: unknown[] = []): Promise<Row[]> {
  return (await db.query<Row>(sql, params)).rows;
}

/** The first column of every row. */
async function column(db: PGlite, sql: string, params: unknown[] = []): Promise<unknown[]> {
  return (await rows(db, sql, params)).map((r) => Object.values(r)[0]);
}

/** Every table in public, auth and storage as one hash each, so any insert, update or delete shows. */
async function fingerprint(db: PGlite): Promise<Record<string, string>> {
  const tables = await column(
    db,
    `select format('%I.%I', table_schema, table_name)
     from information_schema.tables
     where table_schema in ('public', 'auth', 'storage') and table_type = 'BASE TABLE'
     order by 1`,
  );
  const out: Record<string, string> = {};
  for (const table of tables) {
    const [hash] = await column(
      db,
      `select coalesce(md5(string_agg(t::text, '|' order by t::text)), 'empty') from ${table} t`,
    );
    out[String(table)] = String(hash);
  }
  return out;
}

/** The rows that belong to one person, as text, to show they did not change. */
async function rowsOf(db: PGlite, userId: string): Promise<unknown[][]> {
  const queries = [
    "select x::text from public.users x where x.id = $1",
    "select x::text from auth.users x where x.id = $1",
    "select x::text from public.shopping_lists x where x.owner_id = $1 order by x.id",
    "select x::text from public.list_members x where x.user_id = $1 order by x.id",
    "select x::text from public.shopping_items x where x.added_by = $1 order by x.id",
    "select x::text from public.shopping_history x where x.user_id = $1 order by x.id",
    "select x::text from public.meal_plans x where x.user_id = $1 order by x.id",
  ];
  const out: unknown[][] = [];
  for (const sql of queries) out.push(await column(db, sql, [userId]));
  return out;
}

async function assertFails(fn: () => Promise<unknown>, includes: string): Promise<void> {
  try {
    await fn();
  } catch (e) {
    const message = e instanceof Error ? e.message : String(e);
    assert(message.includes(includes), `expected an error containing "${includes}", got: ${message}`);
    return;
  }
  throw new Error(`expected an error containing "${includes}", but the call succeeded`);
}

// PGlite keeps WASM-side handles open between queries; resource hygiene is not
// what these tests check.
const sanitizers = { sanitizeOps: false, sanitizeResources: false };

Deno.test({
  name: "delete_account removes the person, hands over shared lists and keeps other people's data",
  ...sanitizers,
  async fn(t) {
    const db = await freshDb();
    try {
      const dBefore = await rowsOf(db, D);
      const [objectsBefore] = await column(db, "select count(*)::int from storage.objects");

      const result = await deleteAccount(db, A);

      await t.step("returns the files to remove and the counts", () => {
        assertEquals(result, {
          storage: A_FILES,
          lists_deleted: 1,
          lists_handed_over: 2,
          lists_left: 1,
          recipes_deleted: 2,
          trips_deleted: 3,
        });
      });

      await t.step("own list is deleted; shared lists go to the first member who joined", async () => {
        assertEquals(await rows(db, "select id, owner_id from public.shopping_lists order by id"), [
          { id: L_SHARED, owner_id: B },
          { id: L_TIE, owner_id: C },
          { id: L_C, owner_id: C },
          { id: L_D, owner_id: D },
        ]);
        assertEquals(await rows(db, "select list_id, user_id, role from public.list_members order by list_id, user_id"), [
          { list_id: L_SHARED, user_id: B, role: "owner" },
          { list_id: L_SHARED, user_id: C, role: "member" },
          { list_id: L_SHARED, user_id: D, role: "member" },
          { list_id: L_TIE, user_id: B, role: "member" },
          { list_id: L_TIE, user_id: C, role: "owner" },
          { list_id: L_C, user_id: B, role: "member" },
          { list_id: L_C, user_id: C, role: "owner" },
          { list_id: L_D, user_id: D, role: "owner" },
        ]);
      });

      await t.step("items stay in other people's lists, without the person's name", async () => {
        assertEquals(await rows(db, "select id, list_id, added_by from public.shopping_items order by id"), [
          { id: I_SHARED, list_id: L_SHARED, added_by: null },
          { id: I_C_BY_A, list_id: L_C, added_by: null },
          { id: I_C_BY_B, list_id: L_C, added_by: B },
          { id: I_D, list_id: L_D, added_by: D },
        ]);
      });

      await t.step("the deleted list takes its market, notifications and plan link with it", async () => {
        assertEquals(await rows(db, "select list_id, chain_id, updated_by from public.list_store_assignments_b"), [
          { list_id: L_SHARED, chain_id: "rewe", updated_by: null },
        ]);
        // "Anna added eggs" names the person: deleted, not just unlinked.
        assertEquals(
          await rows(db, "select user_id, title, related_list_id, related_user_id from public.notifications"),
          [{ user_id: B, title: "Cem added cheese", related_list_id: L_C, related_user_id: C }],
        );
        assertEquals(await rows(db, "select user_id, target_list_id from public.meal_plans order by user_id"), [
          { user_id: B, target_list_id: null },
          { user_id: D, target_list_id: L_D },
        ]);
      });

      await t.step("own trips go; other people's trips stay, unlinked from the deleted list", async () => {
        assertEquals(
          await rows(
            db,
            "select id, user_id, list_id, paid_by_user_id, paid_by_name from public.shopping_history order by id",
          ),
          [
            { id: H_B_SHARED, user_id: B, list_id: L_SHARED, paid_by_user_id: null, paid_by_name: null },
            { id: H_C_OWN, user_id: C, list_id: null, paid_by_user_id: null, paid_by_name: null },
            { id: H_C_C, user_id: C, list_id: L_C, paid_by_user_id: null, paid_by_name: "Anna" },
            { id: H_D, user_id: D, list_id: L_D, paid_by_user_id: null, paid_by_name: null },
          ],
        );
        assertEquals(
          await rows(db, "select history_id, name from public.shopping_history_items order by history_id"),
          [{ history_id: H_C_OWN, name: "milk" }, { history_id: H_C_C, name: "eggs" }],
        );
      });

      await t.step("open shares on a trip the person paid are settled both ways; paid ones keep their date", async () => {
        assertEquals(
          await rows(
            db,
            `select id, user_id, is_paid, paid_at is not null as has_paid_at,
                    paid_at = '2026-05-01T10:00:00Z'::timestamptz as kept_paid_at
             from public.expense_splits order by id`,
          ),
          [
            { id: S_A_OPEN, user_id: null, is_paid: true, has_paid_at: true, kept_paid_at: false },
            { id: S_A_PAID, user_id: null, is_paid: true, has_paid_at: true, kept_paid_at: true },
            // B owed A (who paid H_C_C): nobody can collect it any more.
            { id: S_B_OPEN, user_id: B, is_paid: true, has_paid_at: true, kept_paid_at: false },
          ],
        );
      });

      await t.step("the person's recipes go with other people's saves, favorites, ratings and comments", async () => {
        assertEquals(await column(db, "select id from public.recipes"), [R_B]);
        assertEquals(
          await rows(db, `select user_id, recipe_id from public.saved_recipes order by recipe_id collate "C"`),
          [{ user_id: B, recipe_id: R_B }, { user_id: B, recipe_id: "mealdb-52772" }],
        );
        assertEquals(await rows(db, "select user_id, recipe_id from public.favorite_recipes"), [
          { user_id: C, recipe_id: R_B },
        ]);
        assertEquals(await rows(db, "select recipe_id, user_id from public.recipe_ratings"), [
          { recipe_id: R_B, user_id: C },
        ]);
        assertEquals(await rows(db, "select recipe_id, user_id from public.recipe_comments"), [
          { recipe_id: R_B, user_id: B },
        ]);
        assertEquals(await column(db, "select recipe_id from public.recipe_of_the_day"), [R_B]);
        assertEquals(await column(db, "select id from public.recipe_variations"), [V_BY_C]);
        assertEquals(await rows(db, "select variation_id, user_id from public.recipe_variation_votes"), [
          { variation_id: V_BY_C, user_id: B },
        ]);
        assertEquals(await rows(db, "select user_id, source_recipe_id, name from public.food_log_entries"), [
          { user_id: B, source_recipe_id: null, name: "soup" },
        ]);
      });

      await t.step("system and featured collections stay without creator, own ones go", async () => {
        assertEquals(await rows(db, "select id, name, created_by from public.recipe_collections order by id"), [
          { id: COL_SYSTEM, name: "Classics", created_by: null },
          { id: COL_FEATURED, name: "Picks", created_by: null },
          { id: COL_B, name: "Ben favourites", created_by: B },
        ]);
        assertEquals(
          await rows(db, "select collection_id, recipe_id from public.recipe_collection_items order by collection_id"),
          [{ collection_id: COL_SYSTEM, recipe_id: R_B }, { collection_id: COL_B, recipe_id: R_B }],
        );
      });

      await t.step("notifications from the person and their posts and comments are gone", async () => {
        assertEquals(await rows(db, "select user_id, from_user_id, message from public.user_notifications"), [
          { user_id: B, from_user_id: C, message: "Cem liked" },
        ]);
        assertEquals(await column(db, "select id from public.community_posts"), [P_B]);
        assertEquals(await column(db, "select id from public.post_comments"), [PC_B]);
      });

      await t.step("profile, sign-in and everything keyed on them are gone", async () => {
        assertEquals(await column(db, "select id from public.users order by id"), [B, C, D]);
        assertEquals(await column(db, "select id from auth.users order by id"), [B, C, D]);
        assertEquals(await rows(db, "select user_id, provider from auth.identities"), [
          { user_id: B, provider: "google" },
        ]);
        assertEquals(await column(db, "select user_id from auth.sessions"), [B]);
        assertEquals(await column(db, "select user_id from public.user_preferences"), [B]);
        assertEquals(await column(db, "select user_id from public.water_log"), [B]);
      });

      await t.step("someone who only shares a list with the person is untouched", async () => {
        assertEquals(await rowsOf(db, D), dBefore);
      });

      await t.step("storage.objects is only read, never deleted from", async () => {
        assertEquals(await column(db, "select count(*)::int from storage.objects"), [objectsBefore]);
        await assertFails(() => db.exec("delete from storage.objects where false"), "Storage API");
      });
    } finally {
      await db.close();
    }
  },
});

Deno.test({
  name: "delete_account hands a trip the person recorded but someone else paid to the payer",
  ...sanitizers,
  async fn() {
    const db = await freshDb();
    try {
      // A finished both trips, C paid them, B owes C. The second is on A's own
      // list, which gets deleted.
      await db.exec(`
        insert into public.shopping_history
          (id, user_id, list_name, total_items, list_id, total_cost, paid_by_user_id, paid_by_name, completed_by_name) values
          ('${H_A_PAID_BY_C}', '${A}', 'Cem shared', 2, '${L_C}', 20, '${C}', 'Cem', 'Anna'),
          ('${H_A_OWN_PAID_BY_C}', '${A}', 'Anna alone', 1, '${L_OWN}', 8, '${C}', 'Cem', 'Anna');
        insert into public.shopping_history_items (history_id, name) values
          ('${H_A_PAID_BY_C}', 'butter'),
          ('${H_A_OWN_PAID_BY_C}', 'flour');
        insert into public.expense_splits (id, history_id, user_id, participant_name, amount, is_paid, paid_at) values
          ('${S_B_OWES_C}', '${H_A_PAID_BY_C}', '${B}', 'Ben', 10, false, null),
          ('${S_A_OWES_C}', '${H_A_PAID_BY_C}', '${A}', 'Anna', 10, false, null);
      `);

      const result = await deleteAccount(db, A);
      assertEquals(result.trips_deleted, 3, "handed-over trips do not count as deleted");

      assertEquals(
        await rows(
          db,
          `select id, user_id, list_id, paid_by_user_id from public.shopping_history
           where id in ($1, $2) order by id`,
          [H_A_PAID_BY_C, H_A_OWN_PAID_BY_C],
        ),
        [
          { id: H_A_PAID_BY_C, user_id: C, list_id: L_C, paid_by_user_id: C },
          { id: H_A_OWN_PAID_BY_C, user_id: C, list_id: null, paid_by_user_id: C },
        ],
      );
      assertEquals(
        await rows(
          db,
          "select history_id, name from public.shopping_history_items where history_id in ($1, $2) order by history_id",
          [H_A_PAID_BY_C, H_A_OWN_PAID_BY_C],
        ),
        [{ history_id: H_A_PAID_BY_C, name: "butter" }, { history_id: H_A_OWN_PAID_BY_C, name: "flour" }],
      );
      assertEquals(
        await rows(
          db,
          `select id, user_id, is_paid, paid_at is not null as has_paid_at
           from public.expense_splits where history_id = $1 order by id`,
          [H_A_PAID_BY_C],
        ),
        [
          // B still owes C.
          { id: S_B_OWES_C, user_id: B, is_paid: false, has_paid_at: false },
          // A's own share counts as settled, like on any trip that stays.
          { id: S_A_OWES_C, user_id: null, is_paid: true, has_paid_at: true },
        ],
      );
    } finally {
      await db.close();
    }
  },
});

Deno.test({
  name: "delete_account called again deletes nothing and lists only files still in storage",
  ...sanitizers,
  async fn() {
    const db = await freshDb();
    try {
      const first = await deleteAccount(db, A);
      assertEquals(first.storage, A_FILES);
      const afterFirst = await fingerprint(db);

      // The Storage API has not removed anything yet: a retry lists the same files.
      assertEquals(await deleteAccount(db, A), { storage: A_FILES, ...ZERO_COUNTS });
      assertEquals(await fingerprint(db), afterFirst);

      // What the Edge Function does through the Storage API.
      await db.exec("select set_config('storage.allow_delete_query', 'true', false)");
      for (const file of first.storage) {
        await db.query("delete from storage.objects where bucket_id = $1 and name = $2", [file.bucket, file.name]);
      }
      await db.exec("select set_config('storage.allow_delete_query', 'false', false)");

      assertEquals(await deleteAccount(db, A), { storage: [], ...ZERO_COUNTS });
      assertEquals(
        await column(
          db,
          `select bucket_id || '/' || name from storage.objects
           order by bucket_id collate "C", name collate "C"`,
        ),
        [
          `list-backgrounds/${A}/bg.jpg`,
          `meal-photos/${B}/meal_1.jpg`,
          `profile-pictures/${B}/avatar_1.jpg`,
          `recipe-images/recipes/${B}/salad.jpg`,
          "recipe-images/wikibooks/0f3a.jpg",
        ],
      );
    } finally {
      await db.close();
    }
  },
});

Deno.test({
  name: "delete_account rolls back every step when a later one fails",
  ...sanitizers,
  async fn() {
    const db = await freshDb();
    try {
      await db.exec(`
        create function public.test_block_auth_delete() returns trigger language plpgsql as $$
        begin
          raise exception 'auth delete blocked by test';
        end;
        $$;
        create trigger test_block_auth_delete before delete on auth.users
          for each row execute function public.test_block_auth_delete();
      `);
      const before = await fingerprint(db);

      await assertFails(() => deleteAccount(db, A), "auth delete blocked by test");
      assertEquals(await fingerprint(db), before);

      await db.exec("drop trigger test_block_auth_delete on auth.users");
      const result = await deleteAccount(db, A);
      assertEquals(result.lists_deleted, 1);
      assertEquals(await column(db, "select id from auth.users order by id"), [B, C, D]);
    } finally {
      await db.close();
    }
  },
});

Deno.test({
  name: "delete_account rejects a missing user id",
  ...sanitizers,
  async fn() {
    const db = await freshDb();
    try {
      const before = await fingerprint(db);
      await assertFails(() => deleteAccount(db, null), "p_user_id must not be null");
      assertEquals(await fingerprint(db), before);
    } finally {
      await db.close();
    }
  },
});

Deno.test({
  name: "delete_account can only be executed by service_role",
  ...sanitizers,
  async fn() {
    const db = await freshDb();
    try {
      assertEquals(
        await rows(
          db,
          `select has_function_privilege('anon', 'public.delete_account(uuid)', 'EXECUTE') as anon,
                  has_function_privilege('authenticated', 'public.delete_account(uuid)', 'EXECUTE') as authenticated,
                  has_function_privilege('service_role', 'public.delete_account(uuid)', 'EXECUTE') as service_role`,
        ),
        [{ anon: false, authenticated: false, service_role: true }],
      );

      const grantees = await column(
        db,
        `select grantee::text from information_schema.routine_privileges
         where routine_schema = 'public' and routine_name = 'delete_account' and privilege_type = 'EXECUTE'
         order by 1`,
      );
      for (const role of ["PUBLIC", "anon", "authenticated"]) {
        assert(!grantees.includes(role), `${role} must not have EXECUTE, grantees: ${grantees.join(", ")}`);
      }
      assert(grantees.includes("service_role"), `service_role needs EXECUTE, grantees: ${grantees.join(", ")}`);

      assertEquals(
        await rows(
          db,
          `select p.prosecdef as security_definer, 'search_path=""' = any (p.proconfig) as empty_search_path
           from pg_catalog.pg_proc p where p.oid = 'public.delete_account(uuid)'::regprocedure`,
        ),
        [{ security_definer: true, empty_search_path: true }],
      );

      for (const role of ["anon", "authenticated"]) {
        await assertFails(() => deleteAccount(db, A, role), "permission denied");
      }
      assertEquals(await column(db, "select id from auth.users where id = $1", [A]), [A]);

      assertEquals(await deleteAccount(db, NOBODY), { storage: [], ...ZERO_COUNTS });
    } finally {
      await db.close();
    }
  },
});
