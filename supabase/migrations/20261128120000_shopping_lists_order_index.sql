-- F2 (docs/finish/PLAN.md): own order of the lists. DRAFT for the owner,
-- optional and not needed for TestFlight.
--
-- ListsNotifier.reorderLists writes shopping_lists.order_index, but the
-- column does not exist, so every reorder fails. No screen offers
-- reordering today (checked 28.11.2026); ListRepository.getLists already
-- sorts by order_index (nulls last, then created_at) once the column exists.
-- Only after this file is applied may a session show reordering again.
--
-- The order is per list row, so all members of a shared list see the
-- owner's order; a per-person order needs a column on list_members later.
--
-- Idempotent: safe to run more than once.

alter table public.shopping_lists
  add column if not exists order_index integer;

comment on column public.shopping_lists.order_index is
  'Position in the list overview (0 = first); null = never reordered, sorted after the ordered lists by created_at.';

-- The overview loads the lists of one owner and sorts them by this column.
create index if not exists shopping_lists_owner_order_idx
  on public.shopping_lists (owner_id, order_index);
