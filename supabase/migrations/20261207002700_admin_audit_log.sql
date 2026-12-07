-- =====================================================================
-- 2700 admin panel, part 5: activity log (admin audit trail)
--   * filter by admin, kind of action, date range, target text
--   * each row carries a readable label for what was touched
-- =====================================================================

create or replace function public.admin_list_audit(p_admin uuid default null, p_kind text default null,
  p_from date default null, p_to date default null, p_q text default null,
  p_limit int default 50, p_offset int default 0)
returns table (id bigint, created_at timestamptz, admin_id uuid, admin_name text, action text,
               target_type text, target_id text, target_label text, detail jsonb, total bigint)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public._require_permission('audit_log');
  return query
  with rows as (
    select l.*, p.full_name as admin_name,
           case l.target_type
             when 'mess' then (select s.name from public.messes s where s.id::text = l.target_id)
             when 'user' then (select coalesce(nullif(u.full_name, ''), au.email::text) from public.profiles u
                                left join auth.users au on au.id = u.id where u.id::text = l.target_id)
             when 'ticket' then (select '#' || t.number || ' ' || t.subject from public.support_tickets t
                                  where t.id::text = l.target_id)
             when 'report' then (select r.target_type || ' · ' || coalesce(s.name, '') from public.reports r
                                  left join public.messes s on s.id = r.mess_id where r.id::text = l.target_id)
             when 'conversation' then (select mp.full_name from public.admin_conversations c
                                        join public.profiles mp on mp.id = c.manager_id where c.id::text = l.target_id)
             when 'broadcast' then coalesce(l.detail->>'title',
                                    (select b.title from public.broadcasts b where b.id::text = l.target_id))
             when 'admin' then (select u.full_name from public.profiles u where u.id::text = l.target_id)
             else null
           end as target_label
    from public.admin_audit_log l
    left join public.profiles p on p.id = l.admin_id
    where (p_admin is null or l.admin_id = p_admin)
      and (p_kind is null or p_kind = '' or l.action like p_kind || '.%')
      and (p_from is null or l.created_at >= (p_from::timestamp at time zone 'Asia/Dhaka'))
      and (p_to is null or l.created_at < ((p_to + 1)::timestamp at time zone 'Asia/Dhaka'))
  )
  select r.id, r.created_at, r.admin_id, r.admin_name, r.action, r.target_type, r.target_id, r.target_label,
         r.detail, count(*) over ()
  from rows r
  where p_q is null or p_q = '' or r.target_label ilike '%' || p_q || '%' or r.target_id = p_q
     or r.detail::text ilike '%' || p_q || '%'
  order by r.id desc
  limit least(greatest(p_limit, 1), 1000) offset greatest(p_offset, 0);
end $$;
revoke execute on function public.admin_list_audit(uuid, text, date, date, text, int, int) from public, anon;
grant execute on function public.admin_list_audit(uuid, text, date, date, text, int, int) to authenticated;

-- admins who appear in the log (for the filter), including ones since removed
create or replace function public.admin_audit_admins()
returns table (user_id uuid, name text)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public._require_permission('audit_log');
  return query
  select distinct l.admin_id, p.full_name
  from public.admin_audit_log l join public.profiles p on p.id = l.admin_id
  order by p.full_name;
end $$;
revoke execute on function public.admin_audit_admins() from public, anon;
grant execute on function public.admin_audit_admins() to authenticated;
