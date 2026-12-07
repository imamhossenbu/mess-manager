-- Duty roster keeps rolling forward.
--   generate_duty_roster() rebuilds a range (used when a manager sets up or changes a rotation);
--   extend_duty_rosters() only appends the missing future days, so swaps and hand edits stay.
--   Members who have left are skipped when new days are filled in.
--   Any member may call it (the app does on opening the roster); a nightly job does it for all messes.

create or replace function public._extend_duty_type(p_type uuid, p_until date)
returns int language plpgsql security definer set search_path = '' as $$
declare
  t public.duty_types%rowtype;
  rot uuid[];
  step int;
  d date;
  n int;
  cnt int := 0;
  v_last date;
begin
  select * into t from public.duty_types where id = p_type and is_active;
  if t.id is null then
    return 0;
  end if;
  select array_agg(u order by ord) into rot
    from unnest(t.rotation) with ordinality as x(u, ord)
   where exists (select 1 from public.mess_members m
                 where m.mess_id = t.mess_id and m.user_id = x.u and m.left_at is null);
  n := coalesce(array_length(rot, 1), 0);
  if n = 0 then
    return 0;
  end if;
  step := case t.frequency when 'daily' then 1 when 'weekly' then 7 else t.interval_days end;
  select max(date) into v_last from public.duty_roster where duty_type_id = p_type;
  d := greatest(coalesce(v_last + 1, t.start_date), t.start_date, public.today_bd());
  -- move onto the type's own rhythm (start_date + k*step)
  d := t.start_date + (((d - t.start_date) + step - 1) / step) * step;
  while d <= p_until loop
    insert into public.duty_roster (mess_id, duty_type_id, date, user_id)
    values (t.mess_id, p_type, d, rot[((d - t.start_date) / step) % n + 1])
    on conflict (duty_type_id, date) do nothing;
    cnt := cnt + 1;
    d := d + step;
  end loop;
  return cnt;
end $$;
revoke execute on function public._extend_duty_type(uuid, date) from public, anon, authenticated;

create or replace function public.extend_duty_rosters(p_mess uuid, p_days int default 30)
returns int language plpgsql security definer set search_path = '' as $$
declare r record; cnt int := 0;
begin
  if not public.is_mess_member(p_mess) then
    raise exception 'not a member' using hint = 'NOT_MEMBER';
  end if;
  for r in select id from public.duty_types where mess_id = p_mess and is_active loop
    cnt := cnt + public._extend_duty_type(r.id, public.today_bd() + least(greatest(p_days, 1), 60));
  end loop;
  return cnt;
end $$;
revoke execute on function public.extend_duty_rosters(uuid, int) from public, anon;
grant execute on function public.extend_duty_rosters(uuid, int) to authenticated;

create or replace function public.extend_all_duty_rosters()
returns int language plpgsql security definer set search_path = '' as $$
declare r record; cnt int := 0;
begin
  for r in select t.id from public.duty_types t join public.messes m on m.id = t.mess_id
           where t.is_active loop
    cnt := cnt + public._extend_duty_type(r.id, public.today_bd() + 30);
  end loop;
  return cnt;
end $$;
revoke execute on function public.extend_all_duty_rosters() from public, anon, authenticated;

-- every night 00:30 Bangladesh time
select cron.schedule('extend-duty-rosters', '30 18 * * *', $$select public.extend_all_duty_rosters()$$);

-- a duty can only be ticked off on or before its day
create or replace function public.mark_duty_done(p_roster uuid, p_done boolean default true)
returns void language plpgsql security definer set search_path = '' as $$
declare r public.duty_roster%rowtype;
begin
  select * into r from public.duty_roster where id = p_roster;
  if r.id is null or not public.is_mess_member(r.mess_id) then
    raise exception 'not found' using hint = 'NOT_FOUND';
  end if;
  if r.user_id <> auth.uid() and not public.is_mess_manager(r.mess_id) then
    raise exception 'not your duty' using hint = 'NOT_ALLOWED';
  end if;
  if p_done and r.date > public.today_bd() then
    raise exception 'duty is in the future' using hint = 'DUTY_FUTURE';
  end if;
  update public.duty_roster
     set done_at = case when p_done then now() end,
         done_by = case when p_done then auth.uid() end
   where id = p_roster;
end $$;

-- swaps: only for duties that are still ahead and not done, one open request per duty
create or replace function public.request_duty_swap(p_roster uuid, p_to uuid,
  p_target_roster uuid default null, p_message text default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare r public.duty_roster%rowtype; v_id uuid;
begin
  select * into r from public.duty_roster where id = p_roster;
  if r.id is null or r.user_id <> auth.uid() then
    raise exception 'you can only swap your own duty' using hint = 'NOT_ALLOWED';
  end if;
  if r.done_at is not null or r.date < public.today_bd() then
    raise exception 'duty already past' using hint = 'DUTY_PAST';
  end if;
  if p_to = auth.uid() then
    raise exception 'cannot swap with yourself' using hint = 'NOT_ALLOWED';
  end if;
  if not exists (select 1 from public.mess_members where mess_id = r.mess_id and user_id = p_to and left_at is null) then
    raise exception 'not a member' using hint = 'NOT_MEMBER';
  end if;
  if p_target_roster is not null and not exists (
    select 1 from public.duty_roster where id = p_target_roster and user_id = p_to and mess_id = r.mess_id
  ) then
    raise exception 'that duty is not theirs' using hint = 'NOT_ALLOWED';
  end if;
  if exists (select 1 from public.duty_swaps where roster_id = p_roster and status = 'pending') then
    raise exception 'already requested' using hint = 'SWAP_PENDING';
  end if;
  insert into public.duty_swaps (mess_id, roster_id, requested_by, requested_to, target_roster_id, message)
  values (r.mess_id, p_roster, auth.uid(), p_to, p_target_roster, nullif(trim(p_message), ''))
  returning id into v_id;
  return v_id;
end $$;

-- accepting checks the duty still belongs to the requester (it may have been reassigned meanwhile)
create or replace function public.respond_duty_swap(p_swap uuid, p_accept boolean)
returns void language plpgsql security definer set search_path = '' as $$
declare s public.duty_swaps%rowtype;
begin
  select * into s from public.duty_swaps where id = p_swap for update;
  if s.id is null or s.status <> 'pending' then
    raise exception 'request not pending' using hint = 'NOT_PENDING';
  end if;
  if s.requested_to <> auth.uid() and not (s.requested_by = auth.uid() and not p_accept) then
    raise exception 'not allowed' using hint = 'NOT_ALLOWED';
  end if;
  if p_accept then
    if not exists (select 1 from public.duty_roster where id = s.roster_id and user_id = s.requested_by and done_at is null) then
      raise exception 'duty changed' using hint = 'SWAP_STALE';
    end if;
    update public.duty_roster set user_id = s.requested_to where id = s.roster_id;
    if s.target_roster_id is not null then
      update public.duty_roster set user_id = s.requested_by where id = s.target_roster_id and user_id = s.requested_to;
    end if;
  end if;
  update public.duty_swaps
     set status = case when p_accept then 'accepted'::public.swap_status
                       when s.requested_by = auth.uid() then 'cancelled'::public.swap_status
                       else 'rejected'::public.swap_status end,
         responded_at = now()
   where id = p_swap;
end $$;
