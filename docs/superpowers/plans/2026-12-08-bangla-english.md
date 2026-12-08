# Bangla / English Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Each person picks বাংলা or English on their phone; every app-owned string, number,
system notification, push and system chat line follows that choice.

**Architecture:** `easy_localization` with `bn.json`/`en.json`; a small `core/language.dart`
owns the choice (local + `profiles.locale`); `core/fmt.dart` (was `bn.dart`) formats numbers
and dates per language. The database writes an English copy next to every system text
(`notifications.title_en/body_en`, `chat_messages.body_en`); the app and `send-push` pick by
language and fall back to the Bangla column.

**Tech Stack:** Flutter (Dart), easy_localization, shared_preferences, Supabase Postgres 17
(plpgsql), Deno edge function `send-push`.

**Spec:** `docs/superpowers/specs/2026-12-08-bangla-english-design.md` — read it first.

## Global Constraints

- Package: `easy_localization`. Translation files: `apps/mobile/assets/translations/bn.json`, `en.json`.
- Languages: `bn` (default for new installs, also fallback) and `en`. No others.
- `profiles.locale` already exists (`check (locale in ('bn','en'))`). Do not add another column.
- Bangla JSON values are today's literals, verbatim. Existing Bangla test expectations must keep passing unchanged.
- Values inside sentences are named args (`{name}`, `{amount}`), never concatenation. Numbers passed as args are already formatted by `fmt.dart`.
- English mode: Latin digits everywhere the app formats a number (`৳120`, `1,25,000`).
- Never translated: admin-written text (broadcast, maintenance, banner, admin replies), anything a person typed. Admin panel (`apps/admin`) unchanged.
- Old rows (notifications, system chat lines) are not backfilled.
- Bangla `title`/`body` columns keep being written exactly as today (older app versions read them).
- New migration starts from the **latest** `create or replace` of each function it redefines (grep all of `supabase/migrations/` for the function name, take the newest file).
- New columns inherit table grants; verify `authenticated` can select them.
- After editing `supabase/functions/send-push`, tell the user to deploy it (no supabase CLI here).
- Run from `apps/mobile`: `flutter analyze` must report "No issues found!" and `flutter test` must pass after every task.
- Commit messages end with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.

## Review Focus

1. **Switching language with a screen open.** Top-level `const` label lists (`activityFilters`, `mealTimes`, `menuDayShort`, `bnWeekShort`, `bnWeekFull`, `_labels`, `pushCategories`, `sharedCategories` labels…) would keep the old language. Expected: they become getters/functions, and the open screen repaints in the new language. Test added in Task 1 (`labels follow a language switch`) and per feature task.
2. **Bangla digits leaking into English sentences** through args formatted with old helpers or SQL `_bn_num`. Expected: no `[০-৯]` in any English output. Tests in Task 2 (fmt) and Task 3 (SQL English text contains no Bangla digits).
3. **English plurals.** "1 meals", "2 member". Expected: counts use `plural()` with `one`/`other` in `en.json`. Test in Task 2 (`'common.meals'.plural(1)` → `1 meal`).
4. **Words people type that the app parses:** `@সবাই` mention-all (`chat_data.dart` `mentionAllWord`) and the delete-account confirm word (`account_screens.dart` `deleteConfirmWord`). Expected: `@সবাই` and `@all` both work in both languages (other members may use the other language); the confirm word is shown and accepted in the current language. Tests in Task 9 and Task 10.
5. **Language saved to profile fails** (offline, signed out). Expected: the switch still happens locally, no error shown; next sign-in pushes the phone's choice. Test in Task 1.

---

### Task 1: Language foundation, Settings picker, guard tests

**Files:**
- Modify: `apps/mobile/pubspec.yaml` (add `easy_localization`, asset dir `assets/translations/`)
- Create: `apps/mobile/assets/translations/bn.json`, `en.json` (start with `settings.language.*` keys)
- Create: `apps/mobile/lib/core/language.dart`
- Modify: `apps/mobile/lib/main.dart` (wrap in `EasyLocalization`; `MaterialApp.router` uses `context.locale`, `context.supportedLocales`, `context.localizationDelegates` + `GlobalMaterialLocalizations.delegates`)
- Modify: `apps/mobile/lib/features/settings/settings_screen.dart` (picker next to the look picker, ~line 244)
- Modify: session sign-in path (`lib/features/session/session_controller.dart`) to call `syncLanguageOnSignIn`
- Create: `apps/mobile/test/support/lang.dart`, `apps/mobile/test/i18n_test.dart`

**Interfaces:**
- Produces:
  - `enum AppLanguage { bn, en }` with `Locale get locale` and `String get nativeLabel` (`'বাংলা'`, `'English'` — always in their own language)
  - `final ValueNotifier<AppLanguage> appLanguage` — current language, read without context by `fmt.dart` and data files
  - `Future<void> setLanguage(BuildContext context, AppLanguage lang, {Future<void> Function(String locale)? saveToProfile})` — sets easy_localization locale, updates `appLanguage`, calls `rebuildAllWidgets()`, then best-effort `saveToProfile` (errors swallowed). Default `saveToProfile` updates `profiles.locale` for the signed-in user.
  - `Future<void> syncLanguageOnSignIn({required String profileLocale, required bool phoneHasChoice, required Future<void> Function(String) saveToProfile})` — phone choice wins and is saved; otherwise adopt `profileLocale`.
  - Test helper `Future<void> useLanguage(AppLanguage lang)` in `test/support/lang.dart`: loads the JSON from disk into easy_localization's `Localization.load(...)` and sets `appLanguage`, so `.tr()` works in pure-function tests. Default for existing tests: `bn` (call in `setUpAll` of `widget_test.dart`).

- [ ] **Step 1: Write failing tests in `test/i18n_test.dart`**
  - `bn.json and en.json have the same keys and no empty values` (flattened key sets equal; every value non-empty).
  - `no Bangla literals outside translations`: scan `lib/**/*.dart` for `[ঀ-৿]`; allowed: the files/folders in a `pending` list (initially every folder under `lib/` with Bangla today), plus `lib/core/language.dart`. Each later task removes its folders from `pending`; the final task empties it.
  - `setLanguage switches tr() and appLanguage`: after `useLanguage(AppLanguage.en)`, `'settings.language.title'.tr()` == `'Language'`; after `bn` == `'ভাষা'`.
  - `profile save failure does not undo the switch`: `saveToProfile` throws → `appLanguage.value == AppLanguage.en`, no exception.
  - `phone choice wins on sign-in` / `profile locale adopted when phone has none` (check which locale `saveToProfile` got / `appLanguage` value).
  - `labels follow a language switch`: a getter defined in `language.dart` for the picker labels returns English/Bangla hints after each switch.
- [ ] **Step 2:** Run `flutter test test/i18n_test.dart` — expect FAIL (missing files).
- [ ] **Step 3:** Implement the interfaces above; add the picker (segmented, same widget as the theme picker; label key `settings.language.title` = `ভাষা` / `Language`). Persist locally with easy_localization's `saveLocale: true`; `phoneHasChoice` = a saved locale exists.
- [ ] **Step 4:** Run `flutter analyze && flutter test` — expect all pass (87 existing + new).
- [ ] **Step 5:** Commit `Language: easy_localization setup, picker in Settings, profile sync`.

### Task 2: `fmt.dart` — locale-aware numbers and dates

**Files:**
- Rename: `apps/mobile/lib/core/bn.dart` → `apps/mobile/lib/core/fmt.dart`; update the ~40 importers and `test/widget_test.dart` import.
- Test: `apps/mobile/test/fmt_test.dart`

**Interfaces:**
- Consumes: `appLanguage` (Task 1).
- Produces (names kept so call sites only change imports): `bnDigits`, `bnNumber`, `bnMoney`, `bnMonthYear`, `bnDayMonth`, `bnRelativeDay` now follow `appLanguage`; `bnPossessiveName(name)` returns `"$name's"` in English. `compareVersions` unchanged. Add `String weekdayShort(int index)` / `String weekdayFull(int index)` (index 0 = Saturday, matching today's lists) to replace `bnWeekShort`, `bnWeekFull`, `menuDayShort`, `menuDayFull`. Add `common.*` plural keys `meals`, `members`, `days`.

- [ ] **Step 1: Failing tests** (each run once in `bn`, once in `en`):
  - `bnNumber(125000)` → `১,২৫,০০০` / `1,25,000`
  - `bnMoney(-850)` → `−৳৮৫০` / `−৳850`; `bnMoney(120, withPlus: true)` → `+৳১২০` / `+৳120`
  - `bnMonthYear(DateTime(2026, 12))` → `ডিসেম্বর ২০২৬` / `December 2026`
  - `bnDayMonth(DateTime(2026, 12, 7))` → `৭ ডিসেম্বর` / `7 December`
  - `bnRelativeDay(today)` → `আজ` / `Today`; `+1 day` → `কাল` / `Tomorrow`
  - `bnPossessiveName('Rahim')` in `en` → `Rahim's`
  - `weekdayShort(0)` → `শনি` / `Sat`
  - `'common.meals'.plural(1)` → `1 meal`, `.plural(2)` → `2 meals` in `en` (args formatted Latin)
  - `no Bangla digits in English`: every formatter above in `en` output matches no `[০-৯]`
- [ ] **Step 2:** Run `flutter test test/fmt_test.dart` — expect FAIL.
- [ ] **Step 3:** Implement; month/weekday names come from translation keys (`common.month.1`…, `common.weekday.short.0`…), digits via `appLanguage`.
- [ ] **Step 4:** `flutter analyze && flutter test` — all pass.
- [ ] **Step 5:** Commit `Formatting follows the chosen language (fmt.dart)`.

### Task 3: Database — English copies of system text

**Files:**
- Create: `supabase/migrations/20261208000100_i18n_system_text.sql`
- Create: `supabase/tests/i18n.sql` (same helpers/style as `smoke.sql`; one transaction, rolled back; counts only its own rows)

**Interfaces:**
- Produces:
  - `notifications.title_en text`, `notifications.body_en text` (nullable)
  - `chat_messages.body_en text` (nullable)
  - `public._en_num(p numeric) returns text` — same format as `_bn_num`, Latin digits
  - `public.notify_mess(p_mess, p_except, p_type, p_title, p_body, p_data default '{}', p_managers_only default false, p_title_en text default null, p_body_en text default null)` (new params last, so existing positional calls stay valid)
- English wording rule: person-typed parts (notice title, chat text, comment body, ticket subject, swap message) are copied as-is into `*_en`; only fixed words are English. Broadcast insert in `20261207002600_admin_broadcast.sql` is **not** touched.

- [ ] **Step 1: Failing test `supabase/tests/i18n.sql`** — create a test mess with two members, then assert for each case that the new row has the Bangla `title` exactly as before **and** a non-null English `title_en` with no `[০-৯]` and no Bangla letters except inside person-typed parts:
  - bazar insert (title has amount: `৳500` in English for 500)
  - deposit insert (`title_en` like `৳500 added to Meal ledger` — exact wording is the builder's, the test checks `৳500` and absence of Bangla)
  - notice with push, poll create, mention, duty swap request + accept, comment, objection, objection resolved, ticket reply, admin message, daily duty reminder
  - system chat lines: join, leave, role change, removal → `chat_messages.body_en` not null, contains the member's name
  - broadcast → `title_en is null`
  - `authenticated` can `select title_en, body_en from notifications` and `body_en from chat_messages` for own rows
- [ ] **Step 2:** Run `scripts/db-test.sh` — expect `i18n.sql` FAIL (column does not exist).
- [ ] **Step 3:** Write the migration: columns, `_en_num`, `notify_mess` (drop old signature first if `create or replace` cannot change it), then every function listed in the spec's "Database" section, each copied from its latest definition with the English text added. Apply with `scripts/db-migrate.sh`.
- [ ] **Step 4:** Run `scripts/db-test.sh` — `smoke.sql` and `i18n.sql` both pass.
- [ ] **Step 5:** Commit `DB: English copy of notifications and system chat lines`.

### Task 4: send-push picks the recipient's language

**Files:**
- Modify: `supabase/functions/send-push/index.ts` (~lines 91–145)

**Interfaces:**
- Consumes: `notifications.title_en/body_en` (Task 3), `profiles.locale`.
- Produces: `function pickText(row: {title: string; body: string | null; title_en: string | null; body_en: string | null}, locale: string): {title: string; body: string}` — English pair only when `locale === 'en'` and `title_en` is not null; `body` falls back to `body_en ?? body` in English.

- [ ] **Step 1:** Add `pickText`; select `title_en, body_en` and fetch `profiles(id, locale)` for the recipients in one query.
- [ ] **Step 2:** Chat pushes: preview labels by recipient locale — `🎤 Voice message` (both), `📷 ছবি` / `📷 Photo`; title fallback `Chat` (both). Message text untouched.
- [ ] **Step 3:** Verify: no Deno here, so check by reading — `grep -n "pickText" supabase/functions/send-push/index.ts` shows it used for every notification push; type-check mentally against the select list.
- [ ] **Step 4:** Commit `send-push: notification and chat push in the recipient's language`; tell the user to deploy `send-push`.

### Task 5: App shows the English copies

**Files:**
- Modify: `apps/mobile/lib/features/notifications/notifications_data.dart` (select + model), `notifications_screen.dart`
- Modify: `apps/mobile/lib/features/chat/chat_data.dart` (select `body_en`; `ChatMessage.displayBody`), chat bubble for system lines
- Modify: `apps/mobile/lib/features/deposit/deposit_screen.dart` (`depositMeta`, ~line 29) and any other place a deposit note is shown (grep `note` in deposit/balance/summary)
- Test: add to `apps/mobile/test/widget_test.dart`

**Interfaces:**
- Produces: `AppNotification.titleEn`, `.bodyEn`, getters `displayTitle`, `displayBody` (by `appLanguage`, fallback to Bangla); `ChatMessage.bodyEn`, `displayBody`; `String depositNoteText(Deposit d)` → translated `deposit.selfPaidNote` when `d.bazarId != null`, else the stored note.

- [ ] **Step 1: Failing tests:** notification with `title_en` shows English in `en`, Bangla in `bn`; notification without `title_en` (broadcast/old) shows Bangla in `en`; system chat line same two cases; `depositNoteText` for a bazar-linked deposit → `Bazar paid by self` in `en`, `নিজের টাকায় বাজার` in `bn`; manual note returned untouched in both.
- [ ] **Step 2:** Run — FAIL.
- [ ] **Step 3:** Implement; screens use the `display*` getters.
- [ ] **Step 4:** `flutter analyze && flutter test` — pass.
- [ ] **Step 5:** Commit `App shows system text in the chosen language`.

### Tasks 6–13: Move strings, feature by feature

Every one of these tasks has the same shape. For the listed folders:

- [ ] **Step 1:** Remove the folders from `pending` in `test/i18n_test.dart`; add the feature's English assertions to `test/widget_test.dart` for the functions already tested there (listed per task) — run once in `en`, Bangla expectations stay as they are.
- [ ] **Step 2:** Run `flutter test` — FAIL (Bangla literals found; English assertions fail).
- [ ] **Step 3:** Move every literal to keys under the feature's prefix; write English values; turn `const` label lists into getters; numbers via `fmt.dart`; counts via `plural`.
- [ ] **Step 4:** `flutter analyze && flutter test` — pass. Open the app in English (`flutter run`) and look at each screen of the feature once for overflow (English is usually longer).
- [ ] **Step 5:** Commit `Strings: <features> in Bangla and English`.

| Task | Folders (Bangla literals today) | Key prefixes | English assertions to add |
|---|---|---|---|
| 6 | `lib/core` (`errors.dart`, `theme_mode.dart` labels, `fmt.dart` leftovers), `lib/widgets`, `lib/main.dart` (app title stays `মেস ম্যানেজার` in `bn`, `Mess Manager` in `en`) | `common`, `errors`, `widgets` | `friendlyError` for a `SocketException` and `invalid_credentials`; `ThemeChoice.label` |
| 7 | `lib/features/auth`, `gate`, `session` | `auth`, `gate` | gate/force-update texts via any exported helper |
| 8 | `lib/features/mess` (home, setup), `balance` | `home`, `setup`, `balance` | `balanceTone`, `shareBasis`, home `_tone` word (`will get` / `owes`) |
| 9 | `lib/features/chat`, `support`, `entry` | `chat`, `support`, `entry` | `chatListItems` day labels; mention-all: `@সবাই` and `@all` both detected in both languages (Review Focus 4) |
| 10 | `lib/features/settings`, `notifications`, `members` | `settings`, `notifications`, `members` | `deleteConfirmWord` is the current language's word and only that is accepted (Review Focus 4); `pushCategories` titles; `memberSub` |
| 11 | `lib/features/bazar`, `deposit`, `shared`, `meals`, `menu` | `bazar`, `deposit`, `shared`, `meals`, `menu` | `depositMeta`, `bnFullDate`, `splitMenuItems` labels, meal time labels |
| 12 | `lib/features/duty`, `polls`, `notices`, `activity` | `duty`, `polls`, `notices`, `activity` | `stepLabel`, `turnLabel`, `dutyDayLabel`, `pollEndChoices`, `showUntil`, activity line for a meal edit (before → after) |
| 13 | `lib/features/summary` (screen, PDF, share text) | `summary` | share text in `en` contains no Bangla; PDF builds in `en` without throwing (existing export test, run in `en`) |

Task 13 also: `pending` is now empty — the guard test covers all of `lib/`. Update `docs/SPEC.md` "বাড়তি" line to mark Bangla/English done, and run the full check one last time:

- [ ] `flutter analyze` → `No issues found!`; `flutter test` → `All tests passed!`; `scripts/db-test.sh` → both files ok.
