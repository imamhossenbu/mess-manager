-- Weekly menu edits go through RPCs (manager only).
--   week_start null  = the repeating menu
--   week_start = a Saturday = only that week; a day set for a week replaces the repeating day as a whole,
--   so the first edit of a day in a week copies that day's repeating menu across first.

create or replace function public._menu_week_check(p_week date)
returns void language plpgsql immutable set search_path = '' as $$
begin
  if p_week is not null and extract(isodow from p_week) <> 6 then
    raise exception 'week must start on Saturday' using hint = 'BAD_WEEK';
  end if;
end $$;
revoke execute on function public._menu_week_check(date) from public, anon, authenticated;

-- copy the repeating menu of one day into a week, unless that week already has the day
create or replace function public._menu_seed_day(p_mess uuid, p_week date, p_day smallint)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if p_week is null or exists (select 1 from public.weekly_menu
                               where mess_id = p_mess and week_start = p_week and day = p_day) then
    return;
  end if;
  insert into public.weekly_menu (mess_id, week_start, day, meal_time, items, updated_by)
  select p_mess, p_week, p_day, t, coalesce(
           (select items from public.weekly_menu
             where mess_id = p_mess and week_start is null and day = p_day and meal_time = t), '{}'), auth.uid()
    from unnest(enum_range(null::public.meal_time)) as t;
end $$;
revoke execute on function public._menu_seed_day(uuid, date, smallint) from public, anon, authenticated;

create or replace function public.set_menu_items(p_mess uuid, p_week date, p_day smallint,
  p_meal public.meal_time, p_items text[])
returns void language plpgsql security definer set search_path = '' as $$
declare v_items text[];
begin
  perform public._require_manager(p_mess);
  perform public._menu_week_check(p_week);
  if p_day not between 0 and 6 then
    raise exception 'bad day' using hint = 'BAD_WEEK';
  end if;
  select coalesce(array_agg(trim(i) order by ord), '{}') into v_items
    from unnest(p_items) with ordinality as x(i, ord)
   where length(trim(coalesce(i, ''))) between 1 and 60;
  if array_length(v_items, 1) > 12 then
    raise exception 'too many items' using hint = 'MENU_ITEMS';
  end if;
  perform public._menu_seed_day(p_mess, p_week, p_day);
  insert into public.weekly_menu (mess_id, week_start, day, meal_time, items, updated_by)
  values (p_mess, p_week, p_day, p_meal, v_items, auth.uid())
  on conflict (mess_id, week_start, day, meal_time)
  do update set items = excluded.items, updated_by = excluded.updated_by;
end $$;
revoke execute on function public.set_menu_items(uuid, date, smallint, public.meal_time, text[]) from public, anon;
grant execute on function public.set_menu_items(uuid, date, smallint, public.meal_time, text[]) to authenticated;

-- copy one day's whole menu (as shown for that week) onto other days of the same week
create or replace function public.copy_menu_day(p_mess uuid, p_week date, p_from smallint, p_to smallint[])
returns void language plpgsql security definer set search_path = '' as $$
declare d smallint; t public.meal_time; v_items text[];
begin
  perform public._require_manager(p_mess);
  perform public._menu_week_check(p_week);
  perform public._menu_seed_day(p_mess, p_week, p_from);
  foreach d in array p_to loop
    continue when d = p_from or d not between 0 and 6;
    foreach t in array enum_range(null::public.meal_time) loop
      select items into v_items from public.weekly_menu
       where mess_id = p_mess and week_start is not distinct from p_week and day = p_from and meal_time = t;
      insert into public.weekly_menu (mess_id, week_start, day, meal_time, items, updated_by)
      values (p_mess, p_week, d, t, coalesce(v_items, '{}'), auth.uid())
      on conflict (mess_id, week_start, day, meal_time)
      do update set items = excluded.items, updated_by = excluded.updated_by;
    end loop;
  end loop;
end $$;
revoke execute on function public.copy_menu_day(uuid, date, smallint, smallint[]) from public, anon;
grant execute on function public.copy_menu_day(uuid, date, smallint, smallint[]) to authenticated;
