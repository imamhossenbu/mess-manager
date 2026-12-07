-- =====================================================================
-- 2400 admin panel, part 2: reports and support tickets
--   * list/handle reports (resolve, dismiss, remove the reported message)
--   * list tickets, read a thread, reply / internal note, assign, close
--   every change is written to admin_audit_log
-- =====================================================================

-- ---------- reports ----------
create or replace function public.admin_list_reports(p_status text default 'open',
  p_limit int default 20, p_offset int default 0)
returns table (id uuid, target_type text, target_id uuid, reason text, details text, snapshot jsonb,
               status public.report_status, admin_note text, created_at timestamptz, handled_at timestamptz,
               reporter_id uuid, reporter_name text, mess_id uuid, mess_name text,
               author_id uuid, author_name text, handled_by_name text,
               target_gone boolean, same_target bigint, total bigint)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public._require_permission('reports');
  return query
  select r.id, r.target_type, r.target_id, r.reason, r.details, r.snapshot,
         r.status, r.admin_note, r.created_at, r.handled_at,
         r.reporter_id, rp.full_name, r.mess_id, s.name,
         a.id, a.full_name, h.full_name,
         case r.target_type
           when 'message' then not exists (select 1 from public.chat_messages c
                                            where c.id = r.target_id and c.deleted_at is null)
           when 'meal' then not exists (select 1 from public.meals x where x.id = r.target_id)
           when 'bazar' then not exists (select 1 from public.bazar_entries x where x.id = r.target_id)
           when 'deposit' then not exists (select 1 from public.deposits x where x.id = r.target_id)
           else not exists (select 1 from public.shared_expenses x where x.id = r.target_id)
         end,
         (select count(*) from public.reports o where o.target_type = r.target_type and o.target_id = r.target_id),
         count(*) over ()
  from public.reports r
  left join public.profiles rp on rp.id = r.reporter_id
  left join public.messes s on s.id = r.mess_id
  left join public.profiles a on a.id = coalesce(
    (r.snapshot->>'sender_id')::uuid, (r.snapshot->>'created_by')::uuid, (r.snapshot->>'user_id')::uuid)
  left join public.profiles h on h.id = r.handled_by
  where p_status is null or p_status = '' or r.status::text = p_status
  order by r.created_at desc
  limit least(greatest(p_limit, 1), 100) offset greatest(p_offset, 0);
end $$;
revoke execute on function public.admin_list_reports(text, int, int) from public, anon;
grant execute on function public.admin_list_reports(text, int, int) to authenticated;

-- resolve or dismiss; optionally remove the reported chat message at the same time
create or replace function public.admin_handle_report(p_report uuid, p_status public.report_status,
  p_note text default null, p_remove_message boolean default false)
returns void language plpgsql security definer set search_path = '' as $$
declare r public.reports%rowtype;
begin
  perform public._require_permission('reports');
  select * into r from public.reports where id = p_report for update;
  if r.id is null then
    raise exception 'report not found' using errcode = 'P0002';
  end if;
  if p_remove_message then
    if r.target_type <> 'message' then
      raise exception 'only chat messages can be removed' using hint = 'BAD_TARGET';
    end if;
    update public.chat_messages set deleted_at = coalesce(deleted_at, now()), body = null, media_url = null
     where id = r.target_id;
    -- other reports on the same message are settled too
    update public.reports set status = 'resolved', handled_by = auth.uid(), handled_at = now(),
           admin_note = coalesce(admin_note, nullif(trim(p_note), ''))
     where target_type = 'message' and target_id = r.target_id and status = 'open' and id <> r.id;
  end if;
  update public.reports
     set status = p_status, admin_note = nullif(trim(p_note), ''),
         handled_by = case when p_status = 'open' then null else auth.uid() end,
         handled_at = case when p_status = 'open' then null else now() end
   where id = r.id;
  perform public._audit('report.' || p_status::text, 'report', r.id::text,
    jsonb_build_object('target_type', r.target_type, 'target_id', r.target_id, 'mess_id', r.mess_id,
                       'note', nullif(trim(p_note), ''), 'removed_message', p_remove_message));
end $$;
revoke execute on function public.admin_handle_report(uuid, public.report_status, text, boolean) from public, anon;
grant execute on function public.admin_handle_report(uuid, public.report_status, text, boolean) to authenticated;

-- ---------- tickets ----------
create or replace function public.admin_list_tickets(p_status text default null, p_q text default null,
  p_mine boolean default false, p_limit int default 20, p_offset int default 0)
returns table (id uuid, number bigint, subject text, category public.ticket_category, status public.ticket_status,
               user_id uuid, user_name text, user_email text, mess_id uuid, mess_name text,
               assigned_to uuid, assigned_name text, last_body text, last_is_admin boolean, messages bigint,
               created_at timestamptz, updated_at timestamptz, total bigint)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public._require_permission('tickets');
  return query
  select t.id, t.number, t.subject, t.category, t.status,
         t.user_id, p.full_name, u.email::text, t.mess_id, s.name,
         t.assigned_to, ap.full_name, lm.body, lm.is_admin,
         (select count(*) from public.ticket_messages m where m.ticket_id = t.id and not m.is_internal),
         t.created_at, t.updated_at,
         count(*) over ()
  from public.support_tickets t
  join public.profiles p on p.id = t.user_id
  left join auth.users u on u.id = t.user_id
  left join public.messes s on s.id = t.mess_id
  left join public.profiles ap on ap.id = t.assigned_to
  left join lateral (select m.body, m.is_admin from public.ticket_messages m
                      where m.ticket_id = t.id and not m.is_internal
                      order by m.created_at desc limit 1) lm on true
  where (p_status is null or p_status = '' or t.status::text = p_status)
    and (not coalesce(p_mine, false) or t.assigned_to = auth.uid())
    and (p_q is null or p_q = '' or t.subject ilike '%' || p_q || '%' or p.full_name ilike '%' || p_q || '%'
         or u.email ilike '%' || p_q || '%' or t.number::text = ltrim(p_q, '#'))
  order by (t.status = 'open') desc, t.updated_at desc
  limit least(greatest(p_limit, 1), 100) offset greatest(p_offset, 0);
end $$;
revoke execute on function public.admin_list_tickets(text, text, boolean, int, int) from public, anon;
grant execute on function public.admin_list_tickets(text, text, boolean, int, int) to authenticated;

create or replace function public.admin_ticket(p_ticket uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v jsonb;
begin
  perform public._require_permission('tickets');
  select jsonb_build_object(
    'id', t.id, 'number', t.number, 'subject', t.subject, 'category', t.category, 'status', t.status,
    'app_version', t.app_version, 'device', t.device,
    'created_at', t.created_at, 'updated_at', t.updated_at, 'closed_at', t.closed_at,
    'user_id', t.user_id, 'user_name', p.full_name, 'user_email', u.email, 'user_phone', p.phone,
    'mess_id', t.mess_id, 'mess_name', s.name,
    'assigned_to', t.assigned_to, 'assigned_name', ap.full_name,
    'messages', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', m.id, 'body', m.body, 'image_url', m.image_url, 'is_admin', m.is_admin,
               'is_internal', m.is_internal, 'created_at', m.created_at,
               'sender_name', sp.full_name) order by m.created_at)
        from public.ticket_messages m left join public.profiles sp on sp.id = m.sender_id
       where m.ticket_id = t.id), '[]'::jsonb),
    'other_tickets', coalesce((
      select jsonb_agg(jsonb_build_object('id', o.id, 'number', o.number, 'subject', o.subject,
                                          'status', o.status, 'created_at', o.created_at) order by o.created_at desc)
        from public.support_tickets o where o.user_id = t.user_id and o.id <> t.id), '[]'::jsonb))
  into v
  from public.support_tickets t
  join public.profiles p on p.id = t.user_id
  left join auth.users u on u.id = t.user_id
  left join public.messes s on s.id = t.mess_id
  left join public.profiles ap on ap.id = t.assigned_to
  where t.id = p_ticket;
  return v;
end $$;
revoke execute on function public.admin_ticket(uuid) from public, anon;
grant execute on function public.admin_ticket(uuid) to authenticated;

-- a public reply notifies the user (on_ticket_message); an internal note stays with the team
create or replace function public.admin_reply_ticket(p_ticket uuid, p_body text, p_internal boolean default false,
  p_close boolean default false)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_id uuid; v_status public.ticket_status;
begin
  perform public._require_permission('tickets');
  if nullif(trim(p_body), '') is null then
    raise exception 'empty reply' using hint = 'EMPTY';
  end if;
  select status into v_status from public.support_tickets where id = p_ticket for update;
  if v_status is null then
    raise exception 'ticket not found' using errcode = 'P0002';
  end if;
  insert into public.ticket_messages (ticket_id, sender_id, is_admin, is_internal, body)
  values (p_ticket, auth.uid(), true, coalesce(p_internal, false), trim(p_body))
  returning id into v_id;
  -- whoever answers first takes the ticket
  update public.support_tickets set assigned_to = coalesce(assigned_to, auth.uid()) where id = p_ticket;
  if p_close then
    update public.support_tickets set status = 'closed', closed_at = now() where id = p_ticket;
  end if;
  perform public._audit(case when p_internal then 'ticket.note' else 'ticket.reply' end, 'ticket', p_ticket::text,
    jsonb_build_object('closed', p_close));
  return v_id;
end $$;
revoke execute on function public.admin_reply_ticket(uuid, text, boolean, boolean) from public, anon;
grant execute on function public.admin_reply_ticket(uuid, text, boolean, boolean) to authenticated;

create or replace function public.admin_set_ticket_status(p_ticket uuid, p_status public.ticket_status)
returns void language plpgsql security definer set search_path = '' as $$
declare v_old public.ticket_status;
begin
  perform public._require_permission('tickets');
  select status into v_old from public.support_tickets where id = p_ticket for update;
  if v_old is null then
    raise exception 'ticket not found' using errcode = 'P0002';
  end if;
  update public.support_tickets
     set status = p_status, closed_at = case when p_status = 'closed' then now() end
   where id = p_ticket;
  perform public._audit('ticket.status', 'ticket', p_ticket::text, jsonb_build_object('from', v_old, 'to', p_status));
end $$;
revoke execute on function public.admin_set_ticket_status(uuid, public.ticket_status) from public, anon;
grant execute on function public.admin_set_ticket_status(uuid, public.ticket_status) to authenticated;

-- p_admin null = unassign; only active admins who can handle tickets
create or replace function public.admin_assign_ticket(p_ticket uuid, p_admin uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform public._require_permission('tickets');
  if p_admin is not null and not exists (
       select 1 from public.admins a join public.admin_roles r on r.id = a.role_id
        where a.user_id = p_admin and a.disabled_at is null and (r.is_locked or 'tickets' = any(r.permissions))) then
    raise exception 'not a ticket admin' using hint = 'NOT_TICKET_ADMIN';
  end if;
  update public.support_tickets set assigned_to = p_admin where id = p_ticket;
  if not found then
    raise exception 'ticket not found' using errcode = 'P0002';
  end if;
  perform public._audit('ticket.assign', 'ticket', p_ticket::text, jsonb_build_object('to', p_admin));
end $$;
revoke execute on function public.admin_assign_ticket(uuid, uuid) from public, anon;
grant execute on function public.admin_assign_ticket(uuid, uuid) to authenticated;

create or replace function public.admin_ticket_admins()
returns table (user_id uuid, name text)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public._require_permission('tickets');
  return query
  select a.user_id, p.full_name
  from public.admins a
  join public.admin_roles r on r.id = a.role_id
  join public.profiles p on p.id = a.user_id
  where a.disabled_at is null and (r.is_locked or 'tickets' = any(r.permissions))
  order by p.full_name;
end $$;
revoke execute on function public.admin_ticket_admins() from public, anon;
grant execute on function public.admin_ticket_admins() to authenticated;
