-- =====================================================================
-- 20261209000200 duty days picked on a calendar
--   A duty type can now be 'manual': the manager picks each day and who
--   does it, and nothing is generated or extended for it.
--   set_duty_day() sets (or clears) one day's person.
-- =====================================================================

alter table public.duty_types drop constraint duty_types_frequency_check;
alter table public.duty_types add constraint duty_types_frequency_check
  check (frequency in ('daily', 'weekly', 'every_n_days', 'manual'));

-- same as 20261207001900, plus: a manual duty is never generated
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
  if t.frequency = 'manual' then
    return 0;
  end if;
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

-- same as 20261207001900, plus: a manual duty is never extended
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
  if t.id is null or t.frequency = 'manual' then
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

-- manager: who does this duty on one day (p_user null = nobody)
create or replace function public.set_duty_day(p_type uuid, p_date date, p_user uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare t public.duty_types%rowtype;
begin
  select * into t from public.duty_types where id = p_type and is_active;
  if t.id is null then
    raise exception 'not found' using hint = 'NOT_FOUND';
  end if;
  perform public._require_manager(t.mess_id);
  if p_date < public.today_bd() then
    raise exception 'past dates' using hint = 'DUTY_PAST';
  end if;
  if p_date > public.today_bd() + 120 then
    raise exception 'too far ahead' using hint = 'BAD_RANGE';
  end if;
  if exists (select 1 from public.duty_roster
             where duty_type_id = p_type and date = p_date and done_at is not null) then
    raise exception 'already done' using hint = 'NOT_ALLOWED';
  end if;
  if p_user is null then
    delete from public.duty_roster where duty_type_id = p_type and date = p_date;
    return;
  end if;
  if not exists (select 1 from public.mess_members
                 where mess_id = t.mess_id and user_id = p_user and left_at is null) then
    raise exception 'not a member' using hint = 'NOT_MEMBER';
  end if;
  insert into public.duty_roster (mess_id, duty_type_id, date, user_id)
  values (t.mess_id, p_type, p_date, p_user)
  on conflict (duty_type_id, date) do update set user_id = excluded.user_id;
end $$;
revoke execute on function public.set_duty_day(uuid, date, uuid) from public, anon;
grant execute on function public.set_duty_day(uuid, date, uuid) to authenticated, service_role;
