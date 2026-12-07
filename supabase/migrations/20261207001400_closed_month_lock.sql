-- A closed month is final: its meals, bazar, deposits and shared costs can no longer be
-- added, changed or deleted until a manager reopens it (close_month(id, false)).

create or replace function public._month_is_closed(p_mess uuid, p_date date)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.months m
     where m.mess_id = p_mess
       and m.period = date_trunc('month', p_date)::date
       and m.closed_at is not null
  )
$$;

create or replace function public.forbid_closed_month()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if tg_op in ('UPDATE', 'DELETE') then
    -- a whole mess being deleted cascades through here: let it go
    if not exists (select 1 from public.messes where id = old.mess_id) then
      return old;
    end if;
    if public._month_is_closed(old.mess_id, old.date) then
      raise exception 'month is closed' using hint = 'MONTH_CLOSED';
    end if;
  end if;
  if tg_op in ('INSERT', 'UPDATE') then
    if public._month_is_closed(new.mess_id, new.date) then
      raise exception 'month is closed' using hint = 'MONTH_CLOSED';
    end if;
    return new;
  end if;
  return old;
end $$;

do $$
declare t text;
begin
  foreach t in array array['meals', 'bazar_entries', 'deposits', 'shared_expenses'] loop
    execute format('drop trigger if exists %1$s_closed_month on public.%1$s', t);
    execute format('create trigger %1$s_closed_month before insert or update or delete on public.%1$s
                    for each row execute function public.forbid_closed_month()', t);
  end loop;
end $$;

-- carry of a closed month is frozen too
create or replace function public.set_month_carry(p_month uuid, p_meal numeric, p_shared numeric, p_manual boolean default true)
returns void language plpgsql security definer set search_path = '' as $$
declare v_mess uuid; v_closed timestamptz;
begin
  select mess_id, closed_at into v_mess, v_closed from public.months where id = p_month;
  perform public._require_manager(v_mess);
  if v_closed is not null then
    raise exception 'month is closed' using hint = 'MONTH_CLOSED';
  end if;
  update public.months
     set meal_carry_in = coalesce(p_meal, 0), shared_carry_in = coalesce(p_shared, 0), carry_is_manual = p_manual
   where id = p_month;
end $$;

-- closing a month also opens the next one, so its carry-in is ready
create or replace function public.close_month(p_month uuid, p_close boolean default true)
returns void language plpgsql security definer set search_path = '' as $$
declare v_mess uuid; v_period date;
begin
  select mess_id, period into v_mess, v_period from public.months where id = p_month;
  perform public._require_manager(v_mess);
  update public.months
     set closed_at = case when p_close then now() end,
         closed_by = case when p_close then auth.uid() end
   where id = p_month;
  if p_close then
    perform public.ensure_month(v_mess, (v_period + interval '1 month')::date);
  end if;
end $$;

revoke all on function public._month_is_closed(uuid, date) from public, anon, authenticated;
revoke all on function public.forbid_closed_month() from public, anon, authenticated;
