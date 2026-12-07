-- =====================================================================
-- 2300 admin panel, part 1: blocks that bite, dashboard, mess & user admin
--   * a blocked user or a blocked mess loses access to mess data;
--     members still see their own membership row and the mess's name/status,
--     so the app can show a "blocked" screen
--   * admin RPCs, all security definer, permission-checked and audited
-- =====================================================================

-- ---------- access helpers now honour blocks ----------
create or replace function public.is_mess_member(p_mess uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.mess_members m
    join public.messes s on s.id = m.mess_id and s.status <> 'blocked'
    join public.profiles p on p.id = m.user_id and p.blocked_at is null
    where m.mess_id = p_mess and m.user_id = (select auth.uid()) and m.left_at is null
  )
$$;

create or replace function public.is_mess_manager(p_mess uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.mess_members m
    join public.messes s on s.id = m.mess_id and s.status = 'active'
    join public.profiles p on p.id = m.user_id and p.blocked_at is null
    where m.mess_id = p_mess and m.user_id = (select auth.uid()) and m.left_at is null and m.role = 'manager'
  )
$$;

-- own membership and own mess stay visible, so the app can explain a block
drop policy mess_members_select on public.mess_members;
create policy mess_members_select on public.mess_members for select to authenticated
  using (user_id = (select auth.uid()) or public.is_mess_member(mess_id) or public.has_permission('view_data'));

drop policy messes_select on public.messes;
create policy messes_select on public.messes for select to authenticated
  using (public.is_mess_member(id) or public.has_permission('view_data')
         or exists (select 1 from public.mess_members m
                    where m.mess_id = messes.id and m.user_id = (select auth.uid()) and m.left_at is null));

-- ---------- audit ----------
create or replace function public._audit(p_action text, p_target_type text, p_target_id text, p_detail jsonb default '{}')
returns void language sql security definer set search_path = '' as $$
  insert into public.admin_audit_log (admin_id, action, target_type, target_id, detail)
  values (auth.uid(), p_action, p_target_type, p_target_id, coalesce(p_detail, '{}'))
$$;
revoke execute on function public._audit(text, text, text, jsonb) from public, anon, authenticated;

create or replace function public._require_permission(p_key text)
returns void language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.has_permission(p_key) then
    raise exception 'permission % required', p_key using errcode = '42501', hint = 'NO_PERMISSION';
  end if;
end $$;
revoke execute on function public._require_permission(text) from public, anon, authenticated;

-- who am I in the admin panel (null when not an active admin)
create or replace function public.admin_me()
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'user_id', a.user_id,
    'name', p.full_name,
    'email', u.email,
    'role', r.name,
    'is_super', r.is_locked,
    'permissions', case when r.is_locked then to_jsonb(public.admin_permission_keys()) else to_jsonb(r.permissions) end)
  from public.admins a
  join public.admin_roles r on r.id = a.role_id
  join public.profiles p on p.id = a.user_id
  join auth.users u on u.id = a.user_id
  where a.user_id = auth.uid() and a.disabled_at is null
$$;
revoke execute on function public.admin_me() from public, anon;
grant execute on function public.admin_me() to authenticated;

-- ---------- dashboard ----------
create or replace function public.admin_dashboard()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_today timestamptz := (public.today_bd()::timestamp at time zone 'Asia/Dhaka');
begin
  perform public._require_permission('view_data');
  return jsonb_build_object(
    'messes', (select count(*) from public.messes),
    'messes_active', (select count(*) from public.messes where status = 'active'),
    'messes_blocked', (select count(*) from public.messes where status = 'blocked'),
    'users', (select count(*) from public.profiles where deleted_at is null),
    'users_new_7d', (select count(*) from public.profiles where created_at > now() - interval '7 days'),
    'active_today', (select count(distinct user_id) from auth.sessions
                     where coalesce(refreshed_at, updated_at, created_at) >= v_today),
    'open_reports', (select count(*) from public.reports where status = 'open'),
    'open_tickets', (select count(*) from public.support_tickets where status <> 'closed'),
    'new_messes_by_month', (
      select coalesce(jsonb_agg(jsonb_build_object('month', to_char(m, 'YYYY-MM'), 'count', c) order by m), '[]')
      from (
        select gs as m, (select count(*) from public.messes s
                         where s.created_at >= gs and s.created_at < gs + interval '1 month') as c
        from generate_series(date_trunc('month', now()) - interval '5 months', date_trunc('month', now()), interval '1 month') gs
      ) x),
    'recent_messes', (
      select coalesce(jsonb_agg(r order by r.created_at desc), '[]') from (
        select s.id, s.name, s.status, s.created_at,
               (select count(*) from public.mess_members m where m.mess_id = s.id and m.left_at is null) as members
        from public.messes s order by s.created_at desc limit 6) r)
  );
end $$;
revoke execute on function public.admin_dashboard() from public, anon;
grant execute on function public.admin_dashboard() to authenticated;

-- ---------- messes ----------
create or replace function public.admin_list_messes(p_q text default null, p_status text default null,
  p_limit int default 20, p_offset int default 0)
returns table (id uuid, name text, address text, status public.mess_status, invite_code text,
               members bigint, manager_names text, created_at timestamptz, total bigint)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public._require_permission('view_data');
  return query
  select s.id, s.name, s.address, s.status, s.invite_code,
         (select count(*) from public.mess_members m where m.mess_id = s.id and m.left_at is null),
         (select string_agg(p.full_name, ', ' order by p.full_name) from public.mess_members m
            join public.profiles p on p.id = m.user_id
           where m.mess_id = s.id and m.left_at is null and m.role = 'manager'),
         s.created_at,
         count(*) over ()
  from public.messes s
  where (p_status is null or p_status = '' or s.status::text = p_status)
    and (p_q is null or p_q = '' or s.name ilike '%' || p_q || '%' or s.invite_code ilike p_q
         or s.address ilike '%' || p_q || '%')
  order by s.created_at desc
  limit least(greatest(p_limit, 1), 100) offset greatest(p_offset, 0);
end $$;
revoke execute on function public.admin_list_messes(text, text, int, int) from public, anon;
grant execute on function public.admin_list_messes(text, text, int, int) to authenticated;

create or replace function public.admin_set_mess_status(p_mess uuid, p_status public.mess_status, p_reason text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare v_old public.mess_status;
begin
  perform public._require_permission('suspend');
  select status into v_old from public.messes where id = p_mess for update;
  if v_old is null then
    raise exception 'mess not found' using errcode = 'P0002';
  end if;
  update public.messes set status = p_status where id = p_mess;
  perform public._audit('mess.status', 'mess', p_mess::text,
    jsonb_build_object('from', v_old, 'to', p_status, 'reason', nullif(trim(p_reason), '')));
end $$;
revoke execute on function public.admin_set_mess_status(uuid, public.mess_status, text) from public, anon;
grant execute on function public.admin_set_mess_status(uuid, public.mess_status, text) to authenticated;

create or replace function public.admin_reset_invite_code(p_mess uuid)
returns text language plpgsql security definer set search_path = '' as $$
declare v_code text;
begin
  perform public._require_permission('suspend');
  v_code := public.gen_invite_code();
  update public.messes set invite_code = v_code where id = p_mess;
  if not found then
    raise exception 'mess not found' using errcode = 'P0002';
  end if;
  perform public._audit('mess.invite_reset', 'mess', p_mess::text, '{}');
  return v_code;
end $$;
revoke execute on function public.admin_reset_invite_code(uuid) from public, anon;
grant execute on function public.admin_reset_invite_code(uuid) to authenticated;

create or replace function public.admin_set_member_role(p_mess uuid, p_user uuid, p_role public.mess_role)
returns void language plpgsql security definer set search_path = '' as $$
declare v_old public.mess_role;
begin
  perform public._require_permission('suspend');
  select role into v_old from public.mess_members
   where mess_id = p_mess and user_id = p_user and left_at is null for update;
  if v_old is null then
    raise exception 'not a member' using errcode = 'P0002';
  end if;
  if v_old = 'manager' and p_role <> 'manager' and (
     select count(*) from public.mess_members
      where mess_id = p_mess and left_at is null and role = 'manager') <= 1 then
    raise exception 'a mess needs at least one manager' using hint = 'LAST_MANAGER';
  end if;
  update public.mess_members set role = p_role where mess_id = p_mess and user_id = p_user and left_at is null;
  perform public._audit('mess.member_role', 'mess', p_mess::text,
    jsonb_build_object('user_id', p_user, 'from', v_old, 'to', p_role));
end $$;
revoke execute on function public.admin_set_member_role(uuid, uuid, public.mess_role) from public, anon;
grant execute on function public.admin_set_member_role(uuid, uuid, public.mess_role) to authenticated;

-- members of one mess, with email (admin view)
create or replace function public.admin_mess_members(p_mess uuid)
returns table (user_id uuid, name text, email text, phone text, role public.mess_role, room text,
               joined_at timestamptz, left_at timestamptz, blocked_at timestamptz)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public._require_permission('view_data');
  return query
  select m.user_id, p.full_name, u.email::text, p.phone, m.role, m.room, m.joined_at, m.left_at, p.blocked_at
  from public.mess_members m
  join public.profiles p on p.id = m.user_id
  left join auth.users u on u.id = m.user_id
  where m.mess_id = p_mess
  order by m.left_at nulls first, m.role desc, p.full_name;
end $$;
revoke execute on function public.admin_mess_members(uuid) from public, anon;
grant execute on function public.admin_mess_members(uuid) to authenticated;

-- ---------- users ----------
create or replace function public.admin_list_users(p_q text default null, p_filter text default null,
  p_limit int default 25, p_offset int default 0)
returns table (id uuid, name text, email text, phone text, created_at timestamptz, last_sign_in_at timestamptz,
               blocked_at timestamptz, deleted_at timestamptz, mess_id uuid, mess_name text,
               mess_role public.mess_role, admin_role text, total bigint)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public._require_permission('view_data');
  return query
  select p.id, p.full_name, u.email::text, p.phone, p.created_at, u.last_sign_in_at,
         p.blocked_at, p.deleted_at, s.id, s.name, m.role, r.name,
         count(*) over ()
  from public.profiles p
  left join auth.users u on u.id = p.id
  left join public.mess_members m on m.user_id = p.id and m.left_at is null
  left join public.messes s on s.id = m.mess_id
  left join public.admins a on a.user_id = p.id and a.disabled_at is null
  left join public.admin_roles r on r.id = a.role_id
  where (p_q is null or p_q = '' or p.full_name ilike '%' || p_q || '%' or u.email ilike '%' || p_q || '%'
         or p.phone ilike '%' || p_q || '%')
    and case coalesce(p_filter, '')
          when 'blocked' then p.blocked_at is not null
          when 'deleting' then p.deleted_at is not null
          when 'admins' then a.user_id is not null
          when 'no_mess' then m.user_id is null
          else true end
  order by p.created_at desc
  limit least(greatest(p_limit, 1), 100) offset greatest(p_offset, 0);
end $$;
revoke execute on function public.admin_list_users(text, text, int, int) from public, anon;
grant execute on function public.admin_list_users(text, text, int, int) to authenticated;

-- signs a user out of every device (refresh tokens die; access tokens expire within the hour)
create or replace function public.admin_logout_everywhere(p_user uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform public._require_permission('suspend');
  delete from auth.sessions where user_id = p_user;
  delete from public.device_tokens where user_id = p_user;
  perform public._audit('user.logout_all', 'user', p_user::text, '{}');
end $$;
revoke execute on function public.admin_logout_everywhere(uuid) from public, anon;
grant execute on function public.admin_logout_everywhere(uuid) to authenticated;

create or replace function public.admin_set_user_blocked(p_user uuid, p_blocked boolean, p_reason text default null)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform public._require_permission('suspend');
  if p_user = auth.uid() then
    raise exception 'you cannot block yourself' using hint = 'SELF_BLOCK';
  end if;
  if p_blocked and exists (select 1 from public.admins a join public.admin_roles r on r.id = a.role_id
                           where a.user_id = p_user and r.is_locked and a.disabled_at is null) then
    raise exception 'a Super Admin cannot be blocked' using hint = 'BLOCK_SUPER_ADMIN';
  end if;
  update public.profiles set blocked_at = case when p_blocked then now() end where id = p_user;
  if not found then
    raise exception 'user not found' using errcode = 'P0002';
  end if;
  update auth.users set banned_until = case when p_blocked then 'infinity'::timestamptz end where id = p_user;
  if p_blocked then
    delete from auth.sessions where user_id = p_user;
    delete from public.device_tokens where user_id = p_user;
  end if;
  perform public._audit(case when p_blocked then 'user.block' else 'user.unblock' end, 'user', p_user::text,
    jsonb_build_object('reason', nullif(trim(p_reason), '')));
end $$;
revoke execute on function public.admin_set_user_blocked(uuid, boolean, text) from public, anon;
grant execute on function public.admin_set_user_blocked(uuid, boolean, text) to authenticated;

-- admin-panel actions that happen outside the database (e.g. password reset email)
create or replace function public.admin_note_action(p_action text, p_target_type text, p_target_id text,
  p_detail jsonb default '{}')
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_admin() then
    raise exception 'admins only' using errcode = '42501', hint = 'NO_PERMISSION';
  end if;
  if p_action !~ '^[a-z_]+\.[a-z_]+$' then
    raise exception 'bad action name' using errcode = '22023';
  end if;
  perform public._audit(p_action, p_target_type, p_target_id, p_detail);
end $$;
revoke execute on function public.admin_note_action(text, text, text, jsonb) from public, anon;
grant execute on function public.admin_note_action(text, text, text, jsonb) to authenticated;
