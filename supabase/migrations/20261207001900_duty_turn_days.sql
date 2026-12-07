-- A turn can last several duty-days in a row (e.g. bazar: one person for a whole week).
--   turn_days = how many consecutive duty-days one person keeps it before the next takes over.
--   assign_duty_range() lets a manager hand a stretch of dates to one person.

alter table public.duty_types
  add column turn_days int not null default 1 check (turn_days between 1 and 31);

-- who is on duty for day d: count duty-days since start, group them into turns
create or replace function public._duty_slot(p_start date, p_step int, p_turn int, p_n int, p_d date)
returns int language sql immutable set search_path = '' as $$
  select (((p_d - p_start) / p_step) / greatest(p_turn, 1)) % p_n + 1
$$;
revoke execute on function public._duty_slot(date, int, int, int, date) from public, anon, authenticated;

create or replace function public.generate_duty_roster(p_type uuid, p_from date, p_to date)
returns int language plpgsql security definer set search_path = '' as $$
declare
  t public.duty_types%rowtype;
  step int;
  d date;
  n int;
  cnt int := 0;
begin
  select * into t from public.duty_types where id = p_type;
  perform public._require_manager(t.mess_id);
  n := coalesce(array_length(t.rotation, 1), 0);
  if n = 0 then
    raise exception 'rotation is empty' using hint = 'EMPTY_ROTATION';
  end if;
  step := case t.frequency when 'daily' then 1 when 'weekly' then 7 else t.interval_days end;
  delete from public.duty_roster
   where duty_type_id = p_type and date between p_from and p_to and done_at is null;
  d := t.start_date;
  if d < p_from then
    d := t.start_date + (((p_from - t.start_date) + step - 1) / step) * step;
  end if;
  while d <= p_to loop
    insert into public.duty_roster (mess_id, duty_type_id, date, user_id)
    values (t.mess_id, p_type, d, t.rotation[public._duty_slot(t.start_date, step, t.turn_days, n, d)])
    on conflict (duty_type_id, date) do nothing;
    cnt := cnt + 1;
    d := d + step;
  end loop;
  return cnt;
end $$;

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
  d := t.start_date + (((d - t.start_date) + step - 1) / step) * step;
  while d <= p_until loop
    insert into public.duty_roster (mess_id, duty_type_id, date, user_id)
    values (t.mess_id, p_type, d, rot[public._duty_slot(t.start_date, step, t.turn_days, n, d)])
    on conflict (duty_type_id, date) do nothing;
    cnt := cnt + 1;
    d := d + step;
  end loop;
  return cnt;
end $$;
revoke execute on function public._extend_duty_type(uuid, date) from public, anon, authenticated;

-- manager: every not-done turn of this type from p_from to p_to goes to p_user
create or replace function public.assign_duty_range(p_type uuid, p_from date, p_to date, p_user uuid)
returns int language plpgsql security definer set search_path = '' as $$
declare t public.duty_types%rowtype; cnt int;
begin
  select * into t from public.duty_types where id = p_type and is_active;
  if t.id is null then
    raise exception 'not found' using hint = 'NOT_FOUND';
  end if;
  perform public._require_manager(t.mess_id);
  if p_from < public.today_bd() then
    raise exception 'past dates' using hint = 'DUTY_PAST';
  end if;
  if p_to < p_from or p_to > p_from + 60 then
    raise exception 'bad range' using hint = 'BAD_RANGE';
  end if;
  if not exists (select 1 from public.mess_members
                 where mess_id = t.mess_id and user_id = p_user and left_at is null) then
    raise exception 'not a member' using hint = 'NOT_MEMBER';
  end if;
  perform public._extend_duty_type(p_type, p_to);  -- make sure the days exist
  update public.duty_roster set user_id = p_user
   where duty_type_id = p_type and date between p_from and p_to and done_at is null;
  get diagnostics cnt = row_count;
  return cnt;
end $$;
revoke execute on function public.assign_duty_range(uuid, date, date, uuid) from public, anon;
grant execute on function public.assign_duty_range(uuid, date, date, uuid) to authenticated;
