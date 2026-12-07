-- =====================================================================
-- 2600 admin panel, part 4: broadcast notifications
--   * send now or schedule; audience = everyone / all managers / chosen messes
--   * a cron job delivers scheduled broadcasts every 5 minutes
--   * the push trigger now sends ids in chunks of 500 (send-push's limit)
-- =====================================================================

create or replace function public.on_notifications_push()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_ids uuid[]; i int := 1;
begin
  select array_agg(id) into v_ids from new_rows;
  while v_ids is not null and i <= cardinality(v_ids) loop
    perform public._push(jsonb_build_object('kind', 'notifications', 'ids', to_jsonb(v_ids[i:i + 499])));
    i := i + 500;
  end loop;
  return null;
end $$;

-- who a broadcast reaches: people who can use the app right now
create or replace function public._broadcast_audience(p_target text, p_mess_ids uuid[])
returns table (user_id uuid, mess_id uuid)
language sql stable security definer set search_path = '' as $$
  select p.id, (select m.mess_id from public.mess_members m where m.user_id = p.id and m.left_at is null limit 1)
  from public.profiles p
  where p_target = 'all' and p.blocked_at is null and p.deleted_at is null
  union all
  select m.user_id, m.mess_id
  from public.mess_members m
  join public.messes s on s.id = m.mess_id and s.status = 'active'
  join public.profiles p on p.id = m.user_id and p.blocked_at is null and p.deleted_at is null
  where m.left_at is null
    and ((p_target = 'managers' and m.role = 'manager')
      or (p_target = 'messes' and m.mess_id = any(p_mess_ids)))
$$;
revoke execute on function public._broadcast_audience(text, uuid[]) from public, anon, authenticated;

create or replace function public.admin_broadcast_audience(p_target text, p_mess_ids uuid[] default '{}')
returns int language plpgsql stable security definer set search_path = '' as $$
begin
  perform public._require_permission('broadcast');
  return (select count(distinct user_id) from public._broadcast_audience(p_target, coalesce(p_mess_ids, '{}')));
end $$;
revoke execute on function public.admin_broadcast_audience(text, uuid[]) from public, anon;
grant execute on function public.admin_broadcast_audience(text, uuid[]) to authenticated;

create or replace function public._deliver_broadcast(p_id uuid)
returns int language plpgsql security definer set search_path = '' as $$
declare b public.broadcasts%rowtype; v_count int;
begin
  select * into b from public.broadcasts where id = p_id and sent_at is null for update skip locked;
  if b.id is null then
    return 0;
  end if;
  insert into public.notifications (user_id, mess_id, type, title, body, data)
  select distinct on (a.user_id) a.user_id, a.mess_id, 'broadcast', b.title, b.body,
         jsonb_build_object('broadcast_id', b.id)
  from public._broadcast_audience(b.target, b.mess_ids) a;
  get diagnostics v_count = row_count;
  update public.broadcasts set sent_at = now(), sent_count = v_count where id = b.id;
  return v_count;
end $$;
revoke execute on function public._deliver_broadcast(uuid) from public, anon, authenticated;

create or replace function public.deliver_due_broadcasts()
returns void language plpgsql security definer set search_path = '' as $$
declare r record;
begin
  for r in select id from public.broadcasts where sent_at is null and scheduled_at <= now() order by scheduled_at loop
    perform public._deliver_broadcast(r.id);
  end loop;
end $$;
revoke execute on function public.deliver_due_broadcasts() from public, anon, authenticated;
select cron.schedule('deliver-broadcasts', '*/5 * * * *', $$select public.deliver_due_broadcasts()$$);

-- p_scheduled_at null or in the past = send now; returns the broadcast id
create or replace function public.admin_send_broadcast(p_title text, p_body text, p_target text,
  p_mess_ids uuid[] default '{}', p_scheduled_at timestamptz default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_id uuid; v_now boolean := p_scheduled_at is null or p_scheduled_at <= now() + interval '1 minute';
begin
  perform public._require_permission('broadcast');
  if nullif(trim(p_title), '') is null or nullif(trim(p_body), '') is null then
    raise exception 'empty broadcast' using hint = 'EMPTY';
  end if;
  if p_target = 'messes' and coalesce(cardinality(p_mess_ids), 0) = 0 then
    raise exception 'no messes chosen' using hint = 'NO_MESSES';
  end if;
  if p_scheduled_at > now() + interval '30 days' then
    raise exception 'too far ahead' using hint = 'TOO_FAR';
  end if;
  insert into public.broadcasts (title, body, target, mess_ids, scheduled_at, created_by)
  values (trim(p_title), trim(p_body), p_target,
          case when p_target = 'messes' then p_mess_ids else '{}' end,
          case when v_now then now() else p_scheduled_at end, auth.uid())
  returning id into v_id;
  if v_now then
    perform public._deliver_broadcast(v_id);
  end if;
  perform public._audit(case when v_now then 'broadcast.send' else 'broadcast.schedule' end, 'broadcast', v_id::text,
    jsonb_build_object('title', trim(p_title), 'target', p_target, 'messes', coalesce(cardinality(p_mess_ids), 0),
                       'scheduled_at', case when v_now then null else p_scheduled_at end));
  return v_id;
end $$;
revoke execute on function public.admin_send_broadcast(text, text, text, uuid[], timestamptz) from public, anon;
grant execute on function public.admin_send_broadcast(text, text, text, uuid[], timestamptz) to authenticated;

create or replace function public.admin_cancel_broadcast(p_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare v_title text;
begin
  perform public._require_permission('broadcast');
  delete from public.broadcasts where id = p_id and sent_at is null returning title into v_title;
  if v_title is null then
    raise exception 'already sent or gone' using hint = 'ALREADY_SENT';
  end if;
  perform public._audit('broadcast.cancel', 'broadcast', p_id::text, jsonb_build_object('title', v_title));
end $$;
revoke execute on function public.admin_cancel_broadcast(uuid) from public, anon;
grant execute on function public.admin_cancel_broadcast(uuid) to authenticated;

create or replace function public.admin_list_broadcasts(p_limit int default 20, p_offset int default 0)
returns table (id uuid, title text, body text, target text, mess_names text, scheduled_at timestamptz,
               sent_at timestamptz, sent_count int, read_count bigint, created_by_name text, total bigint)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public._require_permission('broadcast');
  return query
  select b.id, b.title, b.body, b.target,
         (select string_agg(s.name, ', ' order by s.name) from public.messes s where s.id = any(b.mess_ids)),
         b.scheduled_at, b.sent_at, b.sent_count,
         case when b.sent_at is null then 0 else
           (select count(*) from public.notifications n
             where n.type = 'broadcast' and n.data->>'broadcast_id' = b.id::text and n.read_at is not null) end,
         p.full_name,
         count(*) over ()
  from public.broadcasts b
  left join public.profiles p on p.id = b.created_by
  order by (b.sent_at is null) desc, coalesce(b.sent_at, b.scheduled_at) desc
  limit least(greatest(p_limit, 1), 100) offset greatest(p_offset, 0);
end $$;
revoke execute on function public.admin_list_broadcasts(int, int) from public, anon;
grant execute on function public.admin_list_broadcasts(int, int) to authenticated;

-- mess picker for "chosen messes"
create or replace function public.admin_pick_messes(p_q text default null)
returns table (id uuid, name text, members bigint)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public._require_permission('broadcast');
  return query
  select s.id, s.name, (select count(*) from public.mess_members m where m.mess_id = s.id and m.left_at is null)
  from public.messes s
  where s.status = 'active' and (p_q is null or p_q = '' or s.name ilike '%' || p_q || '%' or s.invite_code ilike p_q)
  order by s.name
  limit 50;
end $$;
revoke execute on function public.admin_pick_messes(text) from public, anon;
grant execute on function public.admin_pick_messes(text) to authenticated;
