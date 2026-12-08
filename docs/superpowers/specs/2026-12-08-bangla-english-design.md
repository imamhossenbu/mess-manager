# Bangla / English — design

Date: 2026-12-08. Status: draft for approval.

## Why

SPEC (`docs/SPEC.md`, "বাড়তি") lists "Bangla / English দুই ভাষা". Today the mobile app is
Bangla only: ~1,400 Bangla string literals are hard-coded across ~22k lines of Dart, numbers
are always shown in Bangla digits, and system notifications are written in Bangla by the
database. A member who picks English should see the whole app in English, including the
notifications and push messages the system sends them.

## Goals

- Each person picks a language on their own phone (Settings, next to the Dark mode choice):
  বাংলা or English. New installs start in Bangla.
- Every piece of text the app itself owns is available in both languages: screens, buttons,
  hints, empty states, snackbars, dialogs, error messages (`core/errors.dart`), activity log
  lines (built client-side in `features/activity/activity_data.dart`), the month summary PDF
  and share text (`features/summary/summary_export.dart`), relative days, month names.
- In English, numbers use Latin digits (`৳120`, `1,25,000`, `December 2026`); in Bangla they
  stay as today (`৳১২০`).
- System notifications (written by database triggers/RPCs) are shown in the app, and sent as
  push, in the language the recipient picked.
- Switching language takes effect immediately, without restarting the app or losing the open
  screen (same expectation as the dark mode switch).

## Non-goals

- Text written by admins in the admin panel (broadcasts, maintenance message, update banner,
  admin replies in support/manager chat) is shown exactly as the admin wrote it. No
  translation, no second-language field in the admin panel.
- Text people type (notices, chat, comments, item names, duty types, poll questions) is never
  translated.
- Notifications and system chat lines that already exist in the database stay Bangla (no
  backfill: the live DB has real messes).
- The admin panel (`apps/admin`) stays Bangla, including the `'ছবি'` preview fallback in the
  manager-message list (`20261207002500_admin_manager_messages.sql`). No admin feature switch
  for language.
- Supabase Auth OTP emails stay as the single Bangla set in `supabase/templates/`.

## Anti-goals

- A half-translated English screen. Any app-owned string left in Bangla in English mode is a
  bug, not a follow-up.
- Two copies of the same notification wording maintained in two languages of code (Dart and
  TypeScript) — this is why approach ক was picked below.
- Breaking older installed app versions: they keep reading `title`/`body` and must keep
  getting Bangla there.

## Constraints

- Follow the SPEC's package choice: `easy_localization`.
- `profiles.locale` already exists (`text not null default 'bn' check (locale in ('bn','en'))`,
  migration `20261207000100_core.sql`). Use it; do not add another column.
- Supabase project: new columns/tables need explicit grants (see project notes); migrations
  are applied with `scripts/db-migrate.sh`, smoke tests in `scripts/db-test.sh` must count only
  their own rows (the live DB has real messes).
- The `send-push` edge function is deployed by the user manually; after changing it, tell them.
- Trigger functions have been redefined in later migrations (`create or replace`). A new
  migration must start from the **latest** definition of each function, not the first one.
- Theme work established the pattern: the choice is a `ValueNotifier`, persisted in
  `shared_preferences`, and `rebuildAllWidgets()` repaints without losing state
  (`lib/core/theme_mode.dart`).

## Approaches considered

App strings:
- **easy_localization with `assets/translations/bn.json` and `en.json` (chosen).** Already the
  SPEC's choice; keys in code (`'deposit.added'.tr()`), named args for values.
- Flutter `gen_l10n` (ARB files, generated typed getters). Compile-time checks on keys, but
  needs a codegen step and contradicts the SPEC; no reason found to reopen it.
- A home-made map + `tr()` on a `ValueNotifier`. No dependency, but re-implements plurals,
  args and fallback that the package already gives.

System notifications (user chose option 2: notifications follow the reader's language; then
chose **ক** for how):
- **ক) Database writes both languages (chosen).** `notifications` gets `title_en` and
  `body_en` (nullable). Every trigger/RPC that creates a notification fills both the Bangla
  `title`/`body` (unchanged, for old app versions and as fallback) and the English pair. The
  app shows `title_en`/`body_en` when the reader is in English and they are not null,
  otherwise `title`/`body`. `send-push` reads each recipient's `profiles.locale` and picks the
  pair the same way. Wording lives in one place (SQL).
- খ) Store only type + parameters, render text in the app (Dart) and in `send-push`
  (TypeScript). Rejected: the same wording kept twice in two languages of code.

## Design

### Mobile app

1. Add `easy_localization`; wrap the app in `EasyLocalization` (supported `bn`, `en`, fallback
   `bn`, start locale `bn`). `MaterialApp.router` takes `locale`, `supportedLocales`,
   `localizationsDelegates` from `context` (replaces the hard-coded `Locale('bn')` in
   `main.dart`).
2. A `languageChoice` notifier alongside `themeChoice` (new file `lib/core/language.dart`),
   persisted locally, with the same rebuild behaviour. When the person is signed in, the choice
   is also written to `profiles.locale` (so push knows it); on sign-in, if the phone has no
   saved choice yet, take it from `profiles.locale`. If the phone has a choice, the phone wins
   and is pushed to the profile.
3. Settings: a "ভাষা / Language" segmented choice (বাংলা | English) in the same card as the
   look choice. The two option labels are always shown in their own language.
4. Strings: move every app-owned string to the JSON files, grouped by feature
   (`auth.*`, `bazar.*`, `chat.*`, …, plus `common.*` for shared words). Values inside
   sentences use named args (`{name}`, `{amount}`), never string concatenation, because word
   order differs between the languages. Bangla JSON values are the current literals, verbatim.
5. Formatting: `core/bn.dart` becomes locale-aware (rename to `core/fmt.dart`, keeping the
   function behaviour): `number`, `money`, `monthYear`, `dayMonth`, `relativeDay` use Bangla
   digits/months in `bn` and Latin digits/English months in `en`. Bangla-only grammar helpers
   (`bnPossessiveName`) get an English counterpart (`Rahim's`) or the sentence is rewritten as
   a key with an arg so each language handles it.
6. `core/errors.dart`: every message becomes a key.
7. Activity log lines, PDF and share text: built from keys like everything else. The PDF keeps
   a font that can render both scripts.
8. Auto note on self-paid bazar deposits: `sync_bazar_deposit()` stores the note
   `'নিজের টাকায় বাজার'`. No DB change: wherever a deposit's note is shown, if the deposit has
   a `bazar_id`, the app shows a translated key ("Bazar paid by self") instead of the stored
   note. This also covers old rows. (Designer's call.)
9. Notifications screen (`features/notifications`): pick `title_en`/`body_en` vs
   `title`/`body` as described above. In-app realtime banners/snackbars for new notifications
   do the same.

### Database (one new migration)

1. `alter table public.notifications add column title_en text, add column body_en text;`
   (grants follow the existing table grants; confirm `select` for `authenticated`).
2. `notify_mess(...)` gains `p_title_en text default null, p_body_en text default null` and
   writes them. Every caller passes English.
3. Every direct `insert into public.notifications` site passes English too. Current sites
   (re-check for later redefinitions before editing):
   - `20261207000600_triggers.sql`: notice, bazar, deposit, objection, mention (×2), duty_swap
     (request, accepted/rejected), ticket_reply, admin_message
   - `20261207002000_polls.sql`: new poll
   - `20261207002200_push.sql`: daily duty reminder
   - `20261207003000_entry_comments.sql`: comment, objection, objection_resolved
   - `20261207002600_admin_broadcast.sql`: broadcast — **no English**; admin text as written.
4. English amounts use a Latin-digit helper next to `public._bn_num` (e.g. `public._en_num`),
   same grouping.
5. System chat lines: `alter table public.chat_messages add column body_en text;`. Every
   place that inserts a `type = 'system'` chat message also writes the English line: join and
   leave (`20261207000500_rpc.sql`), role change and removal
   (`20261207001500_member_changes_announced.sql`) — again from the latest definitions. The
   chat screen shows `body_en` for system lines when the reader is in English and it is not
   null, otherwise `body`. The name inside the line is the stored name, not translated.
6. For `ticket_reply` and `admin_message`, the fixed prefix is translated ("Support team
   replied: {subject}", "Admin team: new message"); the subject/body (typed by people) is not.

### send-push edge function

- When building a push from a `notifications` row, also select `title_en`, `body_en`, and the
  recipient's `profiles.locale`; use the English pair when locale is `en` and the pair is not
  null.
- Chat pushes built in the function itself: the only fixed text is the preview label for
  voice/image (`🎤 Voice message` / `📷 ছবি`) and the `Chat` fallback title; choose by
  recipient locale. Message text is never translated.
- Remind the user to deploy after the change.

## Left to the builder

- Font: the number font covers only Bangla digits and ৳; Latin digits fall back to Hind
  Siliguri. Builder decides whether that looks right or a Latin digit font is added.
- Exact key names and JSON grouping.
- English wording of every string (natural, short, matching the app's plain tone).
- Order of converting screens; whether to split the string move into several commits by
  feature (recommended: yes, one feature per commit, analyzer clean after each).
- A check that no Bangla literal remains in `lib/` outside the translation files and the
  language picker label (e.g. a test or script grepping for Bengali Unicode `[ঀ-৿]`).
