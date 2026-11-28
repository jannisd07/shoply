# RLS-Regeln in Produktion (Stand 28.11.2026)

Ausgelesen am 28.11.2026 aus dem Supabase-Projekt `rtwzzerhgieyxsijemsd` (nur lesend, `pg_policies`, keine
Nutzerdaten), Abfrage aus `OWNER.md` §1. Grundlage für Paket F10.

| Tabelle | Regel | Befehl | Rollen | Bedingung (`qual` / `with_check`) |
|---|---|---|---|---|
| `list_members` | Owners can remove members | DELETE | public | `user_id = auth.uid()` oder Liste gehört `auth.uid()` |
| `list_members` | Users can remove themselves | DELETE | public | `user_id = auth.uid()` |
| `list_members` | Anyone can join shared lists | INSERT | authenticated | check: `user_id = auth.uid()` (keine Prüfung von Code oder `is_shared`) |
| `list_members` | Owners can add members | INSERT | public | check: Liste gehört `auth.uid()` oder `user_id = auth.uid()` |
| `list_members` | Users can join lists | INSERT | public | check: `user_id = auth.uid()` |
| `list_members` | Users can view list memberships | SELECT | public | `user_id = auth.uid()` oder `is_list_member(list_id, auth.uid())` |
| `shopping_items` | Members can delete items / Users can delete items of lists they are members of | DELETE | public | Besitzer oder Mitglied der Liste |
| `shopping_items` | Members can add items / Users can insert items to lists they are members of | INSERT | public | check: Besitzer oder Mitglied |
| `shopping_items` | Members can view items / Users can view items of lists they are members of | SELECT | public | Besitzer oder Mitglied |
| `shopping_items` | Members can update items / Users can update items of lists they are members of | UPDATE | public | Besitzer oder Mitglied (kein `with_check`) |
| `shopping_lists` | Owners can delete lists | DELETE | public | `owner_id = auth.uid()` |
| `shopping_lists` | Users can create lists | INSERT | public | check: `auth.uid() = owner_id` |
| `shopping_lists` | Anyone can find shared lists by share code | SELECT | authenticated | `is_shared = true and share_code is not null` (alle geteilten Listen samt Code lesbar) |
| `shopping_lists` | Users can view lists they are members of | SELECT | public | Besitzer oder Mitglied |
| `shopping_lists` | Users can update lists they are members of | UPDATE | public | Besitzer oder Mitglied (kein `with_check`: Mitglied kann `owner_id` ändern) |
| `users` | Users can insert own data | INSERT | public | check: `auth.uid() = id` |
| `users` | Allow authenticated users to read fcm_tokens | SELECT | authenticated | `true` (alle Spalten aller Profile lesbar) |
| `users` | Allow reading fcm_tokens for notifications | SELECT | authenticated | `true` (doppelt) |
| `users` | Users can view own data | SELECT | public | `auth.uid() = id` |
| `users` | Users can update own data | UPDATE | public | `auth.uid() = id` |

Folgerungen (für F10): Beitreten per Code funktioniert heute nur, weil jede angemeldete Person alle geteilten Listen
lesen und sich selbst in jede Liste eintragen kann; F10 muss dafür eine RPC `join_list_by_code(code)` (security
definer) bauen, bevor es die beiden offenen Regeln schließt. Die Besitzerin darf Mitglieder entfernen (F2-Frage aus
OWNER.md §1: ja). `users` ist für alle Angemeldeten vollständig lesbar (beide `true`-Regeln).
