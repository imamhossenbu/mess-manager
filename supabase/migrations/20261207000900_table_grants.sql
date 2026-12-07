-- =====================================================================
-- 0900 explicit table grants
--   New Supabase projects no longer grant SELECT/INSERT/UPDATE/DELETE on
--   new public tables to anon/authenticated/service_role automatically.
--   Grant them here, then re-apply the per-table restrictions from 0700
--   (those revokes were no-ops while nothing had been granted).
--   NOTE for future migrations: every new table needs its own GRANT.
-- =====================================================================

grant usage on schema public to authenticated, service_role;
grant select, insert, update, delete on all tables in schema public to authenticated, service_role;
grant usage, select on all sequences in schema public to authenticated, service_role;
grant execute on all functions in schema public to service_role;

-- re-apply restrictions for the app role (service_role keeps full access for the admin panel)
revoke insert, update, delete on public.profiles from authenticated;
revoke insert, update, delete on public.messes from authenticated;
revoke insert, update, delete on public.mess_members from authenticated;
revoke insert, delete on public.months from authenticated;
revoke insert, update, delete on public.shared_expense_shares from authenticated;
revoke insert, update, delete on public.duty_swaps from authenticated;
revoke update on public.poll_options from authenticated;
revoke update on public.poll_votes from authenticated;
revoke update, delete on public.chat_messages from authenticated;
revoke update, delete on public.chat_mentions from authenticated;
revoke insert, update, delete on public.chat_read_state from authenticated;
revoke insert, update on public.notifications from authenticated;
revoke insert, update, delete on public.activity_log from authenticated;
revoke insert, delete on public.support_tickets from authenticated;
revoke update, delete on public.ticket_messages from authenticated;
revoke insert, delete on public.admin_conversations from authenticated;
revoke update, delete on public.admin_messages from authenticated;
revoke insert, delete on public.reports from authenticated;
revoke insert, delete on public.app_config from authenticated;
revoke insert, delete on public.deletion_requests from authenticated;
revoke update, delete on public.admin_audit_log from authenticated;

-- column-level update rights (table-level revoke above removed them)
grant update (full_name, avatar_url, phone, locale, theme) on public.profiles to authenticated;
grant update (name, address, default_split, menu_enabled, menu_repeat_weekly) on public.messes to authenticated;
grant update (room) on public.mess_members to authenticated;
grant update (body, edited_at, deleted_at) on public.chat_messages to authenticated;
grant update (read_at) on public.notifications to authenticated;

-- anon: only app_config
revoke all on all tables in schema public from anon;
grant select on public.app_config to anon;

