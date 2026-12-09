# Supabase (database)

Region ap-south-1 (Mumbai) · Postgres 17. Project ref and keys: `/.env` (see `/.env.example`).
Credentials live in `/.env` (git-ignored).

## Commands
```bash
scripts/db-migrate.sh            # apply pending migrations (each file = one transaction)
scripts/db-migrate.sh --status   # applied / pending
scripts/db-test.sh               # smoke test: fake users, real flows, RLS; always rolls back
```
Applied versions are recorded in `supabase_migrations.schema_migrations`, the same table the Supabase CLI uses, so the CLI can take over later.

## Migrations
| file | what |
|---|---|
| 0100_core | enums, profiles (auto-created on signup), messes, members, months, RLS helpers |
| 0200_ledger | meals, bazar, deposits, shared expenses + shares, `month_totals()`, `member_balances()` |
| 0300_community | notices, comments/objections, polls, weekly menu, duty roster, chat, notifications, activity log |
| 0400_admin | admin roles/permissions, admins, tickets, manager↔admin chat, reports, broadcasts, app_config, deletion requests, audit log |
| 0500_rpc | functions the app calls (below) |
| 0600_triggers | activity log, notification rows, ticket/chat bookkeeping |
| 0700_rls | row level security for every table |
| 0800_storage_realtime_seed | buckets + policies, realtime publication, default admin roles, app_config row |
| 0900_table_grants | explicit grants (new projects don't grant table access by default) |
| 1000_cron | nightly account purge + notification cleanup |

**Rule for new migrations:** every new table needs `enable row level security`, policies, and an explicit
`grant select, insert, update, delete on public.<table> to authenticated, service_role;`.

## How the app talks to the DB
- Reads: plain `select` through supabase-flutter; RLS limits rows to the user's mess.
- Manager writes on meals/bazar/deposits/notices/menu/duty types: plain insert/update/delete (RLS checks manager).
  `month_id`, `created_by`, `updated_by` are filled by triggers: send `mess_id` + `date` only.
  A bazar's `paid_by` is the member who paid (their meal deposit is kept in step by a trigger); null = the mess fund.
- Everything with rules goes through RPC (`supabase.rpc(...)`):

| RPC | who |
|---|---|
| `create_mess(name, address, room)` / `join_mess(code, room)` / `leave_mess()` | anyone |
| `set_member_role`, `remove_member`, `regenerate_invite_code` | manager |
| `get_or_create_month(mess, date)`, `month_totals(month)`, `member_balances(month)` | member |
| `set_month_stock(month, stock_in, stock_out)` (leftover bazar goods; `stock_in` null = from last month), `close_month(month, close)` | manager |
| `upsert_meal(...)`, `add_shared_expense(...)`, `update_shared_expense(...)` | manager |
| `generate_duty_roster(type, from, to)` | manager |
| `set_duty_day(type, date, user)` | manager; one day of a duty (user null clears it). A duty with frequency `manual` is never auto-filled: its days are set only this way |
| `mark_duty_done`, `request_duty_swap`, `respond_duty_swap` | member |
| `mark_chat_read(mess, seen)` | member |
| `report_content(target_type, target_id, reason, details)` | member |
| `open_ticket(...)`, `close_ticket(id)` | anyone |
| `my_admin_conversation()`, `mark_admin_conversation_read(id)` | manager / admin |
| `request_account_deletion()`, `cancel_account_deletion()` | anyone |

Errors carry a `hint` code for the app to translate: `NOT_MANAGER`, `ALREADY_IN_MESS`, `INVALID_CODE`,
`SOLE_MANAGER`, `LAST_MANAGER`, `SHARES_MISMATCH`, `NOT_MEMBER`, `POLL_CLOSED`, `MONTH_CLOSED`,
`NEXT_MONTH_CLOSED`, `STOCK_TOO_HIGH`, `INVALID_AMOUNT`, ...

- Admin panel (Next.js): server-side with `SUPABASE_SECRET_KEY` (bypasses RLS), check
  `has_permission('<key>')` for the signed-in admin before each action, and write to `admin_audit_log`.

## Still to set up in the dashboard
1. **Auth → Email Templates:** paste `supabase/templates/*.html` into *Confirm signup*, *Reset password*,
   *Change email address* and *Reauthentication*; subjects are in `supabase/templates/SUBJECTS.md`.
   Keep "Confirm email" on. **Auth → URL Configuration → Site URL** is used by the "App-এ কোড বসিয়ে দিন" button
   (`{{ .SiteURL }}/otp?type=..&code=..&email=..`): point it at a domain with Android App Links / iOS Universal Links for the app.
2. **Auth → SMTP:** add your own SMTP (e.g. Resend, Brevo). The built-in sender allows only a few emails per hour.
3. **First Super Admin:** after you sign up once, run in SQL editor:
   `insert into public.admins (user_id, role_id) select id, (select id from public.admin_roles where name='Super Admin') from auth.users where email = 'YOUR_EMAIL';`
4. **Push (later):** Edge Function `send-push` (FCM) + Database Webhook on insert into `public.notifications`.
