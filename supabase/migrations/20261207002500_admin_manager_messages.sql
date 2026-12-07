-- =====================================================================
-- 2500 admin panel, part 3: manager <-> admin messages (admin side)
--   * inbox of conversations, one per manager
--   * read a thread, reply, start a conversation with any active manager
-- =====================================================================

create or replace function public.admin_list_conversations(p_q text default null, p_filter text default null,
  p_limit int default 30, p_offset int default 0)
returns table (id uuid, manager_id uuid, manager_name text, manager_email text, mess_id uuid, mess_name text,
               still_manager boolean, assigned_name text, last_message_at timestamptz, last_body text,
               last_is_admin boolean, unread_for_admin int, unread_for_manager int, total bigint)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public._require_permission('manager_messages');
  return query
  select c.id, c.manager_id, p.full_name, u.email::text, c.mess_id, s.name,
         exists (select 1 from public.mess_members m where m.mess_id = c.mess_id and m.user_id = c.manager_id
                  and m.left_at is null and m.role = 'manager'),
         ap.full_name, c.last_message_at, lm.body, lm.is_admin,
         c.unread_for_admin, c.unread_for_manager,
         count(*) over ()
  from public.admin_conversations c
  join public.profiles p on p.id = c.manager_id
  left join auth.users u on u.id = c.manager_id
  left join public.messes s on s.id = c.mess_id
  left join public.profiles ap on ap.id = c.assigned_to
  left join lateral (select coalesce(m.body, 'ছবি') as body, m.is_admin from public.admin_messages m
                      where m.conversation_id = c.id order by m.created_at desc limit 1) lm on true
  where (p_filter is null or p_filter = ''
         or (p_filter = 'unread' and c.unread_for_admin > 0)
         or (p_filter = 'mine' and c.assigned_to = auth.uid()))
    and (p_q is null or p_q = '' or p.full_name ilike '%' || p_q || '%' or u.email ilike '%' || p_q || '%'
         or s.name ilike '%' || p_q || '%')
  order by c.last_message_at desc nulls last, c.created_at desc
  limit least(greatest(p_limit, 1), 100) offset greatest(p_offset, 0);
end $$;
revoke execute on function public.admin_list_conversations(text, text, int, int) from public, anon;
grant execute on function public.admin_list_conversations(text, text, int, int) to authenticated;

-- the latest 300 messages, oldest first
create or replace function public.admin_conversation(p_conversation uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v jsonb;
begin
  perform public._require_permission('manager_messages');
  select jsonb_build_object(
    'id', c.id, 'manager_id', c.manager_id, 'manager_name', p.full_name, 'manager_email', u.email,
    'manager_phone', p.phone, 'mess_id', c.mess_id, 'mess_name', s.name, 'mess_status', s.status,
    'members', (select count(*) from public.mess_members m where m.mess_id = c.mess_id and m.left_at is null),
    'still_manager', exists (select 1 from public.mess_members m where m.mess_id = c.mess_id
                              and m.user_id = c.manager_id and m.left_at is null and m.role = 'manager'),
    'assigned_name', ap.full_name, 'created_at', c.created_at,
    'messages', coalesce((
      select jsonb_agg(x order by t.created_at, t.id) from (
        select m.created_at, m.id, jsonb_build_object('id', m.id, 'body', m.body, 'image_url', m.image_url, 'is_admin', m.is_admin,
                                  'seen_at', m.seen_at, 'created_at', m.created_at, 'sender_name', sp.full_name) x
          from public.admin_messages m left join public.profiles sp on sp.id = m.sender_id
         where m.conversation_id = c.id
         order by m.created_at desc limit 300) t), '[]'::jsonb))
  into v
  from public.admin_conversations c
  join public.profiles p on p.id = c.manager_id
  left join auth.users u on u.id = c.manager_id
  left join public.messes s on s.id = c.mess_id
  left join public.profiles ap on ap.id = c.assigned_to
  where c.id = p_conversation;
  return v;
end $$;
revoke execute on function public.admin_conversation(uuid) from public, anon;
grant execute on function public.admin_conversation(uuid) to authenticated;

-- the manager gets a notification + push (on_admin_message)
create or replace function public.admin_send_manager_message(p_conversation uuid, p_body text)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_id uuid;
begin
  perform public._require_permission('manager_messages');
  if nullif(trim(p_body), '') is null then
    raise exception 'empty message' using hint = 'EMPTY';
  end if;
  perform 1 from public.admin_conversations where id = p_conversation for update;
  if not found then
    raise exception 'conversation not found' using errcode = 'P0002';
  end if;
  insert into public.admin_messages (conversation_id, sender_id, is_admin, body)
  values (p_conversation, auth.uid(), true, trim(p_body))
  returning id into v_id;
  -- replying means the admin has read what came before
  update public.admin_conversations
     set unread_for_admin = 0, assigned_to = coalesce(assigned_to, auth.uid())
   where id = p_conversation;
  update public.admin_messages set seen_at = now()
   where conversation_id = p_conversation and not is_admin and seen_at is null;
  perform public._audit('manager_message.send', 'conversation', p_conversation::text, '{}');
  return v_id;
end $$;
revoke execute on function public.admin_send_manager_message(uuid, text) from public, anon;
grant execute on function public.admin_send_manager_message(uuid, text) to authenticated;

-- open (or reuse) the conversation with an active manager
create or replace function public.admin_start_conversation(p_manager uuid)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_mess uuid; v_id uuid;
begin
  perform public._require_permission('manager_messages');
  select m.mess_id into v_mess from public.mess_members m
   where m.user_id = p_manager and m.left_at is null and m.role = 'manager'
   limit 1;
  if v_mess is null then
    raise exception 'not a manager' using hint = 'NOT_MANAGER';
  end if;
  insert into public.admin_conversations (manager_id, mess_id, assigned_to) values (p_manager, v_mess, auth.uid())
  on conflict (manager_id) do update set mess_id = excluded.mess_id
  returning id into v_id;
  return v_id;
end $$;
revoke execute on function public.admin_start_conversation(uuid) from public, anon;
grant execute on function public.admin_start_conversation(uuid) to authenticated;

create or replace function public.admin_find_managers(p_q text default null)
returns table (user_id uuid, name text, email text, mess_id uuid, mess_name text, conversation_id uuid)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public._require_permission('manager_messages');
  return query
  select p.id, p.full_name, u.email::text, s.id, s.name, c.id
  from public.mess_members m
  join public.profiles p on p.id = m.user_id
  join public.messes s on s.id = m.mess_id
  left join auth.users u on u.id = m.user_id
  left join public.admin_conversations c on c.manager_id = m.user_id
  where m.left_at is null and m.role = 'manager'
    and (p_q is null or p_q = '' or p.full_name ilike '%' || p_q || '%' or u.email ilike '%' || p_q || '%'
         or s.name ilike '%' || p_q || '%')
  order by s.name, p.full_name
  limit 20;
end $$;
revoke execute on function public.admin_find_managers(text) from public, anon;
grant execute on function public.admin_find_managers(text) to authenticated;
