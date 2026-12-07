-- =====================================================================
-- 2900 admin panel, part 7: admin team and roles
--   rules (so manage_admins cannot be used to climb higher):
--   * nobody changes their own admin row
--   * only a Super Admin grants the Super Admin role or touches a Super Admin
--   * a non-super admin can only grant / define permissions they hold themselves,
--     and cannot edit the role they are on
--   invites: an email with an account is added at once; otherwise the invite
--   waits until that email signs in to the panel (accept_admin_invite)
-- =====================================================================

-- direct writes would skip the rules and the audit log
drop policy if exists admin_roles_write on public.admin_roles;
drop policy if exists admins_write on public.admins;
drop policy if exists admin_invites_all on public.admin_invites;
revoke insert, update, delete on public.admin_roles, public.admins, public.admin_invites from authenticated;
create policy admin_invites_select on public.admin_invites for select to authenticated
  using (public.has_permission('manage_admins'));

create or replace function public._is_super()
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.admins a join public.admin_roles r on r.id = a.role_id
                  where a.user_id = auth.uid() and a.disabled_at is null and r.is_locked)
$$;
revoke execute on function public._is_super() from public, anon, authenticated;

create or replace function public._my_permissions()
returns text[] language sql stable security definer set search_path = '' as $$
  select case when r.is_locked then public.admin_permission_keys() else r.permissions end
  from public.admins a join public.admin_roles r on r.id = a.role_id
  where a.user_id = auth.uid() and a.disabled_at is null
$$;
revoke execute on function public._my_permissions() from public, anon, authenticated;

-- may the caller hand out this role?
create or replace function public._check_grant(p_role uuid)
returns void language plpgsql stable security definer set search_path = '' as $$
declare r public.admin_roles%rowtype;
begin
  select * into r from public.admin_roles where id = p_role;
  if r.id is null then
    raise exception 'role not found' using errcode = 'P0002';
  end if;
  if public._is_super() then
    return;
  end if;
  if r.is_locked then
    raise exception 'super admin only' using hint = 'SUPER_ONLY';
  end if;
  if not r.permissions <@ coalesce(public._my_permissions(), '{}') then
    raise exception 'cannot grant more than you have' using hint = 'ESCALATION';
  end if;
end $$;
revoke execute on function public._check_grant(uuid) from public, anon, authenticated;

-- may the caller change this admin?
create or replace function public._check_target(p_user uuid)
returns void language plpgsql stable security definer set search_path = '' as $$
begin
  if p_user = auth.uid() then
    raise exception 'not on yourself' using hint = 'SELF';
  end if;
  if not exists (select 1 from public.admins where user_id = p_user) then
    raise exception 'admin not found' using errcode = 'P0002';
  end if;
  if not public._is_super() and exists (
       select 1 from public.admins a join public.admin_roles r on r.id = a.role_id
        where a.user_id = p_user and r.is_locked) then
    raise exception 'super admin only' using hint = 'SUPER_ONLY';
  end if;
end $$;
revoke execute on function public._check_target(uuid) from public, anon, authenticated;

-- ---------- reading ----------
create or replace function public.admin_list_team()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform public._require_permission('manage_admins');
  return jsonb_build_object(
    'admins', coalesce((
      select jsonb_agg(jsonb_build_object(
               'user_id', a.user_id, 'name', p.full_name, 'email', u.email, 'role_id', a.role_id,
               'role_name', r.name, 'is_super', r.is_locked, 'disabled_at', a.disabled_at,
               'created_at', a.created_at, 'invited_by_name', ip.full_name,
               'last_sign_in_at', u.last_sign_in_at, 'is_me', a.user_id = auth.uid())
             order by a.disabled_at nulls first, r.is_locked desc, p.full_name)
        from public.admins a
        join public.admin_roles r on r.id = a.role_id
        join public.profiles p on p.id = a.user_id
        left join auth.users u on u.id = a.user_id
        left join public.profiles ip on ip.id = a.invited_by), '[]'::jsonb),
    'invites', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', i.id, 'email', i.email, 'role_name', r.name, 'invited_by_name', ip.full_name,
               'created_at', i.created_at, 'expires_at', i.expires_at,
               'has_account', exists (select 1 from auth.users u where lower(u.email) = i.email))
             order by i.created_at desc)
        from public.admin_invites i
        join public.admin_roles r on r.id = i.role_id
        left join public.profiles ip on ip.id = i.invited_by
       where i.accepted_at is null and i.expires_at > now()), '[]'::jsonb),
    'my_permissions', to_jsonb(coalesce(public._my_permissions(), '{}')),
    'is_super', public._is_super());
end $$;
revoke execute on function public.admin_list_team() from public, anon;
grant execute on function public.admin_list_team() to authenticated;

create or replace function public.admin_list_roles()
returns table (id uuid, name text, description text, is_locked boolean, permissions text[], admins bigint)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public._require_permission('manage_admins');
  return query
  select r.id, r.name, r.description, r.is_locked,
         case when r.is_locked then public.admin_permission_keys() else r.permissions end,
         (select count(*) from public.admins a where a.role_id = r.id)
  from public.admin_roles r
  order by r.is_locked desc, r.name;
end $$;
revoke execute on function public.admin_list_roles() from public, anon;
grant execute on function public.admin_list_roles() to authenticated;

-- ---------- roles ----------
create or replace function public.admin_save_role(p_id uuid, p_name text, p_description text, p_permissions text[])
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_id uuid; v_old text[];
begin
  perform public._require_permission('manage_admins');
  if nullif(trim(p_name), '') is null then
    raise exception 'name required' using hint = 'EMPTY';
  end if;
  if not coalesce(p_permissions, '{}') <@ public.admin_permission_keys() then
    raise exception 'unknown permission' using hint = 'BAD_FLAGS';
  end if;
  if not public._is_super() then
    if not coalesce(p_permissions, '{}') <@ coalesce(public._my_permissions(), '{}') then
      raise exception 'cannot grant more than you have' using hint = 'ESCALATION';
    end if;
    if p_id is not null and exists (select 1 from public.admins where user_id = auth.uid() and role_id = p_id) then
      raise exception 'not your own role' using hint = 'SELF';
    end if;
  end if;
  if exists (select 1 from public.admin_roles where lower(name) = lower(trim(p_name)) and id is distinct from p_id) then
    raise exception 'name taken' using hint = 'ROLE_NAME_TAKEN';
  end if;
  if p_id is null then
    insert into public.admin_roles (name, description, permissions)
    values (trim(p_name), nullif(trim(p_description), ''), coalesce(p_permissions, '{}'))
    returning id into v_id;
    perform public._audit('admin.role_create', 'role', v_id::text,
      jsonb_build_object('name', trim(p_name), 'permissions', to_jsonb(coalesce(p_permissions, '{}'))));
  else
    select permissions into v_old from public.admin_roles where id = p_id for update;
    if not found then
      raise exception 'role not found' using errcode = 'P0002';
    end if;
    -- protect_admin_roles() refuses the locked Super Admin role
    update public.admin_roles
       set name = trim(p_name), description = nullif(trim(p_description), ''), permissions = coalesce(p_permissions, '{}')
     where id = p_id
    returning id into v_id;
    perform public._audit('admin.role_update', 'role', v_id::text,
      jsonb_build_object('name', trim(p_name), 'from', to_jsonb(v_old), 'to', to_jsonb(coalesce(p_permissions, '{}'))));
  end if;
  return v_id;
end $$;
revoke execute on function public.admin_save_role(uuid, text, text, text[]) from public, anon;
grant execute on function public.admin_save_role(uuid, text, text, text[]) to authenticated;

create or replace function public.admin_delete_role(p_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare v_name text;
begin
  perform public._require_permission('manage_admins');
  if exists (select 1 from public.admins where role_id = p_id) then
    raise exception 'role in use' using hint = 'ROLE_IN_USE';
  end if;
  if not public._is_super() and exists (select 1 from public.admin_roles where id = p_id
       and not permissions <@ coalesce(public._my_permissions(), '{}')) then
    raise exception 'cannot touch a bigger role' using hint = 'ESCALATION';
  end if;
  delete from public.admin_roles where id = p_id returning name into v_name;
  if v_name is null then
    raise exception 'role not found' using errcode = 'P0002';
  end if;
  perform public._audit('admin.role_delete', 'role', p_id::text, jsonb_build_object('name', v_name));
end $$;
revoke execute on function public.admin_delete_role(uuid) from public, anon;
grant execute on function public.admin_delete_role(uuid) to authenticated;

-- ---------- people ----------
-- returns 'added' (account existed) or 'invited'
create or replace function public.admin_invite(p_email text, p_role uuid)
returns text language plpgsql security definer set search_path = '' as $$
declare v_email text := lower(trim(p_email)); v_user uuid; v_role text;
begin
  perform public._require_permission('manage_admins');
  if v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then
    raise exception 'bad email' using hint = 'BAD_EMAIL';
  end if;
  perform public._check_grant(p_role);
  select name into v_role from public.admin_roles where id = p_role;
  select id into v_user from auth.users where lower(email) = v_email;
  if v_user is not null then
    if exists (select 1 from public.admins where user_id = v_user) then
      raise exception 'already an admin' using hint = 'ALREADY_ADMIN';
    end if;
    insert into public.admins (user_id, role_id, invited_by) values (v_user, p_role, auth.uid());
    delete from public.admin_invites where email = v_email and accepted_at is null;
    perform public._audit('admin.add', 'admin', v_user::text, jsonb_build_object('email', v_email, 'role', v_role));
    return 'added';
  end if;
  delete from public.admin_invites where email = v_email and accepted_at is null;
  insert into public.admin_invites (email, role_id, invited_by) values (v_email, p_role, auth.uid());
  perform public._audit('admin.invite', 'invite', v_email, jsonb_build_object('email', v_email, 'role', v_role));
  return 'invited';
end $$;
revoke execute on function public.admin_invite(text, uuid) from public, anon;
grant execute on function public.admin_invite(text, uuid) to authenticated;

create or replace function public.admin_cancel_invite(p_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare v_email text;
begin
  perform public._require_permission('manage_admins');
  delete from public.admin_invites where id = p_id and accepted_at is null returning email into v_email;
  if v_email is null then
    raise exception 'invite not found' using errcode = 'P0002';
  end if;
  perform public._audit('admin.invite_cancel', 'invite', v_email, jsonb_build_object('email', v_email));
end $$;
revoke execute on function public.admin_cancel_invite(uuid) from public, anon;
grant execute on function public.admin_cancel_invite(uuid) to authenticated;

-- called by the panel at sign-in: turns a pending invite for my email into admin access
create or replace function public.accept_admin_invite()
returns boolean language plpgsql security definer set search_path = '' as $$
declare v_user uuid := auth.uid(); i public.admin_invites%rowtype;
begin
  if v_user is null or exists (select 1 from public.admins where user_id = v_user) then
    return false;
  end if;
  select * into i from public.admin_invites
   where email = (select lower(email) from auth.users where id = v_user)
     and accepted_at is null and expires_at > now()
   order by created_at desc limit 1
   for update;
  if i.id is null then
    return false;
  end if;
  insert into public.admins (user_id, role_id, invited_by) values (v_user, i.role_id, i.invited_by);
  update public.admin_invites set accepted_at = now() where id = i.id;
  perform public._audit('admin.invite_accept', 'admin', v_user::text, jsonb_build_object('email', i.email));
  return true;
end $$;
revoke execute on function public.accept_admin_invite() from public, anon;
grant execute on function public.accept_admin_invite() to authenticated;

create or replace function public.admin_set_admin_role(p_user uuid, p_role uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare v_from text; v_to text;
begin
  perform public._require_permission('manage_admins');
  perform public._check_target(p_user);
  perform public._check_grant(p_role);
  select r.name into v_from from public.admins a join public.admin_roles r on r.id = a.role_id where a.user_id = p_user;
  update public.admins set role_id = p_role where user_id = p_user;
  select name into v_to from public.admin_roles where id = p_role;
  perform public._audit('admin.role_change', 'admin', p_user::text, jsonb_build_object('from', v_from, 'to', v_to));
end $$;
revoke execute on function public.admin_set_admin_role(uuid, uuid) from public, anon;
grant execute on function public.admin_set_admin_role(uuid, uuid) to authenticated;

create or replace function public.admin_set_admin_disabled(p_user uuid, p_disabled boolean)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform public._require_permission('manage_admins');
  perform public._check_target(p_user);
  update public.admins set disabled_at = case when p_disabled then coalesce(disabled_at, now()) end where user_id = p_user;
  perform public._audit(case when p_disabled then 'admin.disable' else 'admin.enable' end, 'admin', p_user::text, '{}');
end $$;
revoke execute on function public.admin_set_admin_disabled(uuid, boolean) from public, anon;
grant execute on function public.admin_set_admin_disabled(uuid, boolean) to authenticated;

create or replace function public.admin_remove(p_user uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare v_role text;
begin
  perform public._require_permission('manage_admins');
  perform public._check_target(p_user);
  select r.name into v_role from public.admins a join public.admin_roles r on r.id = a.role_id where a.user_id = p_user;
  delete from public.admins where user_id = p_user;
  perform public._audit('admin.remove', 'admin', p_user::text, jsonb_build_object('role', v_role));
end $$;
revoke execute on function public.admin_remove(uuid) from public, anon;
grant execute on function public.admin_remove(uuid) to authenticated;
