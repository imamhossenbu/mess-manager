-- =====================================================================
-- 0700 Row Level Security + grants
--   member  : read everything in their mess; chat, comment, poll, vote
--   manager : + add / edit / delete mess data
--   admin   : read per permission (writes from Next.js go through
--             service_role on the server, which bypasses RLS)
-- =====================================================================

-- ---------- baseline grants ----------
revoke all on all tables in schema public from anon;
revoke all on all functions in schema public from public, anon;
grant select on public.app_config to anon;                -- force update / maintenance before login

-- enable RLS everywhere
do $$
declare t text;
begin
  for t in select tablename from pg_tables where schemaname = 'public' loop
    execute format('alter table public.%I enable row level security', t);
  end loop;
end $$;

-- ---------- profiles ----------
create policy profiles_select on public.profiles for select to authenticated
  using (id = (select auth.uid()) or public.shares_mess_with(id) or public.has_permission('view_data'));
create policy profiles_update on public.profiles for update to authenticated
  using (id = (select auth.uid())) with check (id = (select auth.uid()));
revoke insert, update, delete on public.profiles from authenticated;
grant update (full_name, avatar_url, phone, locale, theme) on public.profiles to authenticated;

-- ---------- device tokens ----------
create policy device_tokens_own on public.device_tokens for all to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));

-- ---------- messes ----------
create policy messes_select on public.messes for select to authenticated
  using (public.is_mess_member(id) or public.has_permission('view_data'));
create policy messes_update on public.messes for update to authenticated
  using (public.is_mess_manager(id)) with check (public.is_mess_manager(id));
revoke insert, update, delete on public.messes from authenticated;
grant update (name, address, default_split, menu_enabled, menu_repeat_weekly) on public.messes to authenticated;

-- ---------- members (role changes only through RPC) ----------
create policy mess_members_select on public.mess_members for select to authenticated
  using (public.is_mess_member(mess_id) or public.has_permission('view_data'));
create policy mess_members_update on public.mess_members for update to authenticated
  using (user_id = (select auth.uid()) or public.is_mess_manager(mess_id))
  with check (user_id = (select auth.uid()) or public.is_mess_manager(mess_id));
revoke insert, update, delete on public.mess_members from authenticated;
grant update (room) on public.mess_members to authenticated;

-- ---------- mess data: members read, managers write ----------
do $$
declare t text;
begin
  foreach t in array array['months', 'meals', 'bazar_entries', 'deposits', 'shared_expenses',
                           'notices', 'weekly_menu', 'duty_types', 'duty_roster'] loop
    execute format('create policy %1$s_select on public.%1$s for select to authenticated
                    using (public.is_mess_member(mess_id) or public.has_permission(''view_data''))', t);
    execute format('create policy %1$s_insert on public.%1$s for insert to authenticated
                    with check (public.is_mess_manager(mess_id))', t);
    execute format('create policy %1$s_update on public.%1$s for update to authenticated
                    using (public.is_mess_manager(mess_id)) with check (public.is_mess_manager(mess_id))', t);
    execute format('create policy %1$s_delete on public.%1$s for delete to authenticated
                    using (public.is_mess_manager(mess_id))', t);
  end loop;
end $$;
-- months are created by ensure_month(); carry/close go through RPC
drop policy months_insert on public.months;
drop policy months_delete on public.months;
revoke insert, delete on public.months from authenticated;

-- shared expense shares: written by RPC only, readable by members
create policy shared_shares_select on public.shared_expense_shares for select to authenticated
  using (exists (select 1 from public.shared_expenses e where e.id = expense_id
                 and (public.is_mess_member(e.mess_id) or public.has_permission('view_data'))));
revoke insert, update, delete on public.shared_expense_shares from authenticated;

-- duty swaps: through RPC
create policy duty_swaps_select on public.duty_swaps for select to authenticated
  using (public.is_mess_member(mess_id) or public.has_permission('view_data'));
revoke insert, update, delete on public.duty_swaps from authenticated;

-- ---------- comments / objections ----------
create policy entry_comments_select on public.entry_comments for select to authenticated
  using (public.is_mess_member(mess_id) or public.has_permission('view_data'));
create policy entry_comments_insert on public.entry_comments for insert to authenticated
  with check (author_id = (select auth.uid()) and public.is_mess_member(mess_id));
create policy entry_comments_update on public.entry_comments for update to authenticated
  using (author_id = (select auth.uid()) or public.is_mess_manager(mess_id))
  with check (author_id = (select auth.uid()) or public.is_mess_manager(mess_id));
create policy entry_comments_delete on public.entry_comments for delete to authenticated
  using (author_id = (select auth.uid()) or public.is_mess_manager(mess_id));

-- ---------- polls ----------
create policy polls_select on public.polls for select to authenticated
  using (public.is_mess_member(mess_id) or public.has_permission('view_data'));
create policy polls_insert on public.polls for insert to authenticated
  with check (created_by = (select auth.uid()) and public.is_mess_member(mess_id));
create policy polls_update on public.polls for update to authenticated
  using (created_by = (select auth.uid()) or public.is_mess_manager(mess_id))
  with check (created_by = (select auth.uid()) or public.is_mess_manager(mess_id));
create policy polls_delete on public.polls for delete to authenticated
  using (created_by = (select auth.uid()) or public.is_mess_manager(mess_id));

-- any member may add options (if the poll allows); poll creator or manager may delete them
create policy poll_options_select on public.poll_options for select to authenticated
  using (exists (select 1 from public.polls p where p.id = poll_id
                 and (public.is_mess_member(p.mess_id) or public.has_permission('view_data'))));
create policy poll_options_insert on public.poll_options for insert to authenticated
  with check (created_by = (select auth.uid()) and exists (
    select 1 from public.polls p where p.id = poll_id and public.is_mess_member(p.mess_id)
      and (p.allow_member_options or p.created_by = (select auth.uid()) or public.is_mess_manager(p.mess_id))));
create policy poll_options_delete on public.poll_options for delete to authenticated
  using (exists (select 1 from public.polls p where p.id = poll_id
                 and (p.created_by = (select auth.uid()) or public.is_mess_manager(p.mess_id))));
revoke update on public.poll_options from authenticated;

create policy poll_votes_select on public.poll_votes for select to authenticated
  using (exists (select 1 from public.polls p where p.id = poll_id
                 and (public.is_mess_member(p.mess_id) or public.has_permission('view_data'))));
create policy poll_votes_insert on public.poll_votes for insert to authenticated
  with check (user_id = (select auth.uid()) and exists (
    select 1 from public.polls p where p.id = poll_id and public.is_mess_member(p.mess_id)));
create policy poll_votes_delete on public.poll_votes for delete to authenticated
  using (user_id = (select auth.uid()));
revoke update on public.poll_votes from authenticated;

-- ---------- chat ----------
create policy chat_messages_select on public.chat_messages for select to authenticated
  using (public.is_mess_member(mess_id) or public.has_permission('reports'));
create policy chat_messages_insert on public.chat_messages for insert to authenticated
  with check (sender_id = (select auth.uid()) and type <> 'system' and public.is_mess_member(mess_id));
create policy chat_messages_update on public.chat_messages for update to authenticated
  using (sender_id = (select auth.uid()) or public.is_mess_manager(mess_id))
  with check (sender_id = (select auth.uid()) or public.is_mess_manager(mess_id));
revoke update, delete on public.chat_messages from authenticated;
grant update (body, edited_at, deleted_at) on public.chat_messages to authenticated;

create policy chat_mentions_select on public.chat_mentions for select to authenticated
  using (exists (select 1 from public.chat_messages m where m.id = message_id and public.is_mess_member(m.mess_id)));
create policy chat_mentions_insert on public.chat_mentions for insert to authenticated
  with check (exists (select 1 from public.chat_messages m where m.id = message_id
                      and m.sender_id = (select auth.uid())
                      and exists (select 1 from public.mess_members mm
                                  where mm.mess_id = m.mess_id and mm.user_id = chat_mentions.user_id and mm.left_at is null)));
revoke update, delete on public.chat_mentions from authenticated;

create policy chat_reactions_select on public.chat_reactions for select to authenticated
  using (exists (select 1 from public.chat_messages m where m.id = message_id and public.is_mess_member(m.mess_id)));
create policy chat_reactions_write on public.chat_reactions for all to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()) and exists (
    select 1 from public.chat_messages m where m.id = message_id and public.is_mess_member(m.mess_id)));

create policy chat_read_state_select on public.chat_read_state for select to authenticated
  using (public.is_mess_member(mess_id));
revoke insert, update, delete on public.chat_read_state from authenticated;   -- mark_chat_read()

-- ---------- notifications ----------
create policy notifications_select on public.notifications for select to authenticated
  using (user_id = (select auth.uid()));
create policy notifications_update on public.notifications for update to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
create policy notifications_delete on public.notifications for delete to authenticated
  using (user_id = (select auth.uid()));
revoke insert, update on public.notifications from authenticated;
grant update (read_at) on public.notifications to authenticated;

-- ---------- activity log ----------
create policy activity_log_select on public.activity_log for select to authenticated
  using (public.is_mess_member(mess_id) or public.has_permission('view_data'));
revoke insert, update, delete on public.activity_log from authenticated;

-- =====================================================================
-- admin side
-- =====================================================================
create policy admin_roles_select on public.admin_roles for select to authenticated
  using (public.is_admin());
create policy admin_roles_write on public.admin_roles for all to authenticated
  using (public.has_permission('manage_admins')) with check (public.has_permission('manage_admins'));

create policy admins_select on public.admins for select to authenticated
  using (user_id = (select auth.uid()) or public.is_admin());
create policy admins_write on public.admins for all to authenticated
  using (public.has_permission('manage_admins')) with check (public.has_permission('manage_admins'));

create policy admin_invites_all on public.admin_invites for all to authenticated
  using (public.has_permission('manage_admins')) with check (public.has_permission('manage_admins'));

-- support tickets
create policy support_tickets_select on public.support_tickets for select to authenticated
  using (user_id = (select auth.uid()) or public.has_permission('tickets'));
create policy support_tickets_admin_update on public.support_tickets for update to authenticated
  using (public.has_permission('tickets')) with check (public.has_permission('tickets'));
revoke insert, delete on public.support_tickets from authenticated;           -- open_ticket()

create policy ticket_messages_select on public.ticket_messages for select to authenticated
  using (public.has_permission('tickets') or (not is_internal and exists (
    select 1 from public.support_tickets t where t.id = ticket_id and t.user_id = (select auth.uid()))));
create policy ticket_messages_insert on public.ticket_messages for insert to authenticated
  with check (sender_id = (select auth.uid()) and (
    (is_admin and public.has_permission('tickets'))
    or (not is_admin and not is_internal and exists (
      select 1 from public.support_tickets t where t.id = ticket_id and t.user_id = (select auth.uid())
        and t.status <> 'closed'))));
revoke update, delete on public.ticket_messages from authenticated;

-- manager <-> admin chat
create policy admin_conversations_select on public.admin_conversations for select to authenticated
  using (manager_id = (select auth.uid()) or public.has_permission('manager_messages'));
create policy admin_conversations_admin_update on public.admin_conversations for update to authenticated
  using (public.has_permission('manager_messages')) with check (public.has_permission('manager_messages'));
revoke insert, delete on public.admin_conversations from authenticated;       -- my_admin_conversation()

create policy admin_messages_select on public.admin_messages for select to authenticated
  using (public.has_permission('manager_messages') or exists (
    select 1 from public.admin_conversations c where c.id = conversation_id and c.manager_id = (select auth.uid())));
create policy admin_messages_insert on public.admin_messages for insert to authenticated
  with check (sender_id = (select auth.uid()) and (
    (is_admin and public.has_permission('manager_messages'))
    or (not is_admin and exists (
      select 1 from public.admin_conversations c where c.id = conversation_id
        and c.manager_id = (select auth.uid()) and public.is_mess_manager(c.mess_id)))));
revoke update, delete on public.admin_messages from authenticated;

-- reports (created via report_content())
create policy reports_select on public.reports for select to authenticated
  using (reporter_id = (select auth.uid()) or public.has_permission('reports'));
create policy reports_admin_update on public.reports for update to authenticated
  using (public.has_permission('reports')) with check (public.has_permission('reports'));
revoke insert, delete on public.reports from authenticated;

create policy broadcasts_all on public.broadcasts for all to authenticated
  using (public.has_permission('broadcast')) with check (public.has_permission('broadcast'));

create policy app_config_select on public.app_config for select to anon, authenticated using (true);
create policy app_config_update on public.app_config for update to authenticated
  using (public.has_permission('app_control')) with check (public.has_permission('app_control'));
revoke insert, delete on public.app_config from authenticated;

create policy deletion_requests_select on public.deletion_requests for select to authenticated
  using (user_id = (select auth.uid()) or public.has_permission('approve_deletion'));
create policy deletion_requests_approve on public.deletion_requests for update to authenticated
  using (public.has_permission('approve_deletion')) with check (public.has_permission('approve_deletion'));
revoke insert, delete on public.deletion_requests from authenticated;

create policy admin_audit_log_select on public.admin_audit_log for select to authenticated
  using (public.has_permission('audit_log'));
create policy admin_audit_log_insert on public.admin_audit_log for insert to authenticated
  with check (public.is_admin() and admin_id = (select auth.uid()));
revoke update, delete on public.admin_audit_log from authenticated;

-- =====================================================================
-- function grants: app can call RPCs + helpers; internal ones stay private
-- =====================================================================
grant execute on all functions in schema public to authenticated;
revoke execute on function public.purge_due_accounts() from authenticated;
revoke execute on function public.notify_mess(uuid, uuid, text, text, text, jsonb, boolean) from authenticated;
revoke execute on function public.ensure_month(uuid, date) from authenticated;
revoke execute on function public._write_shares(uuid, uuid, numeric, public.split_mode, jsonb) from authenticated;
revoke execute on function public.gen_invite_code() from authenticated;
-- functions created later default to no public execute
alter default privileges in schema public revoke execute on functions from public, anon;
