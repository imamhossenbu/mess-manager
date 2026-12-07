-- Role changes and removals are announced in the mess chat, like leaving already is,
-- so nobody is moved around silently.

create or replace function public.set_member_role(p_mess uuid, p_user uuid, p_role public.mess_role)
returns void language plpgsql security definer set search_path = '' as $$
declare v_old public.mess_role;
begin
  perform public._require_manager(p_mess);
  select role into v_old from public.mess_members
   where mess_id = p_mess and user_id = p_user and left_at is null;
  if v_old is null then
    raise exception 'member not found' using hint = 'NOT_FOUND';
  end if;
  if v_old = p_role then
    return;
  end if;
  if p_role = 'member' and not exists (
    select 1 from public.mess_members
    where mess_id = p_mess and user_id <> p_user and role = 'manager' and left_at is null
  ) then
    raise exception 'a mess needs at least one manager' using hint = 'LAST_MANAGER';
  end if;
  update public.mess_members set role = p_role
   where mess_id = p_mess and user_id = p_user and left_at is null;
  insert into public.chat_messages (mess_id, type, body)
  values (p_mess, 'system', public._name(p_user) ||
          case when p_role = 'manager' then ' এখন manager' else ' এখন আর manager নয়' end);
end $$;

create or replace function public.remove_member(p_mess uuid, p_user uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform public._require_manager(p_mess);
  if p_user = auth.uid() then
    raise exception 'use leave_mess to leave' using hint = 'USE_LEAVE';
  end if;
  update public.mess_members set left_at = now()
   where mess_id = p_mess and user_id = p_user and left_at is null;
  if not found then
    raise exception 'member not found' using hint = 'NOT_FOUND';
  end if;
  insert into public.chat_messages (mess_id, type, body)
  values (p_mess, 'system', public._name(p_user) || '-কে mess থেকে সরানো হয়েছে');
end $$;
