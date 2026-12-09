-- =====================================================================
-- 20261209000100 leftover stock + who paid for the bazar
--   * Money no longer carries to the next month: each month settles on
--     its own. Only leftover bazar goods carry, as a money value:
--       meal cost = stock in + bazar - stock out
--       meal rate = meal cost / total meals
--     stock_in comes from the previous month's stock_out unless the
--     manager typed it (stock_in_manual). stock_out is typed by hand.
--   * A bazar is paid by the mess fund (paid_by null) or by a member
--     (paid_by), whose meal deposit it then becomes. This replaces the
--     paid_by_self switch; older apps that still send paid_by_self keep
--     working through a compatibility trigger.
--   * month_totals keeps every old column (carry_in is now always 0 and
--     carry_out is the month's cash left) so older apps keep working.
-- =====================================================================

-- ---------- leftover stock on the month ----------
alter table public.months
  add column stock_in        numeric(12,2) not null default 0 check (stock_in >= 0),
  add column stock_in_manual boolean       not null default false,
  add column stock_out       numeric(12,2) not null default 0 check (stock_out >= 0);

-- ---------- who paid for a bazar ----------
alter table public.bazar_entries
  add column paid_by uuid references public.profiles(id);

-- existing self-paid bazar: the shopper paid (no activity-log noise for this backfill)
alter table public.bazar_entries disable trigger bazar_entries_activity;
update public.bazar_entries set paid_by = shopper_id where paid_by_self;
alter table public.bazar_entries enable trigger bazar_entries_activity;

-- paid_by is the truth; paid_by_self mirrors it for older apps.
-- An older app flips paid_by_self (and never sends paid_by): follow it.
create or replace function public.bazar_payer()
returns trigger language plpgsql set search_path = '' as $$
begin
  if tg_op = 'INSERT' then
    if new.paid_by is null and new.paid_by_self then
      new.paid_by := new.shopper_id;
    end if;
  elsif new.paid_by_self is distinct from old.paid_by_self then
    new.paid_by := case when new.paid_by_self then new.shopper_id end;
  end if;
  if new.paid_by is not null and not exists (
    select 1 from public.mess_members m where m.mess_id = new.mess_id and m.user_id = new.paid_by
  ) then
    raise exception 'payer is not a member' using hint = 'NOT_MEMBER';
  end if;
  new.paid_by_self := new.paid_by is not null;
  return new;
end $$;

create trigger bazar_payer
  before insert or update on public.bazar_entries
  for each row execute function public.bazar_payer();

-- the payer's meal deposit follows the bazar (runs as the caller: RLS still requires a manager)
create or replace function public.sync_bazar_deposit()
returns trigger language plpgsql set search_path = '' as $$
begin
  if new.paid_by is not null then
    insert into public.deposits (mess_id, user_id, ledger, amount, date, method, note, bazar_id)
    values (new.mess_id, new.paid_by, 'meal', new.amount, new.date, 'other', 'বাজারের টাকা', new.id)
    on conflict (bazar_id) do update
      set user_id = excluded.user_id,
          amount  = excluded.amount,
          date    = excluded.date
      where (public.deposits.user_id, public.deposits.amount, public.deposits.date)
            is distinct from (excluded.user_id, excluded.amount, excluded.date);
  elsif tg_op = 'UPDATE' and old.paid_by is not null then
    delete from public.deposits where bazar_id = new.id;
  end if;
  return null;
end $$;

drop trigger bazar_sync_deposit on public.bazar_entries;
create trigger bazar_sync_deposit
  after insert or update of paid_by, paid_by_self, shopper_id, amount, date on public.bazar_entries
  for each row execute function public.sync_bazar_deposit();

-- ---------- calculations ----------
-- one month on its own; only stock_in looks at the month before
drop function public.month_totals(uuid);
create function public.month_totals(p_month uuid)
returns table (
  month_id         uuid,
  period           date,
  total_meals      numeric,
  bazar_total      numeric,   -- all bazar
  meal_rate        numeric,   -- meal_cost / total_meals
  meal_carry_in    numeric,   -- always 0 (kept for older apps)
  meal_deposits    numeric,
  meal_carry_out   numeric,   -- meal cash left this month: deposits - bazar
  shared_carry_in  numeric,   -- always 0 (kept for older apps)
  shared_deposits  numeric,
  shared_total     numeric,
  shared_carry_out numeric,   -- shared cash left this month: deposits - costs
  stock_in         numeric,   -- leftover goods from the month before
  stock_in_manual  boolean,
  stock_out        numeric,   -- leftover goods passed to the next month
  meal_cost        numeric,   -- stock_in + bazar_total - stock_out
  bazar_fund       numeric,   -- bazar paid from the mess fund
  bazar_members    numeric    -- bazar paid by members (also their deposits)
)
language sql stable set search_path = '' as $$
  with mo as (
    select m.* from public.months m where m.id = p_month
  ),
  prev as (
    select p.stock_out from public.months p, mo
     where p.mess_id = mo.mess_id and p.period < mo.period
     order by p.period desc limit 1
  ),
  s as (
    select
      (select coalesce(sum(x.total), 0) from public.meals x where x.month_id = p_month) as meals,
      (select coalesce(sum(b.amount), 0) from public.bazar_entries b where b.month_id = p_month) as bazar,
      (select coalesce(sum(b.amount), 0) from public.bazar_entries b where b.month_id = p_month and b.paid_by is null) as bazar_fund,
      (select coalesce(sum(d.amount), 0) from public.deposits d where d.month_id = p_month and d.ledger = 'meal') as mdep,
      (select coalesce(sum(d.amount), 0) from public.deposits d where d.month_id = p_month and d.ledger = 'shared') as sdep,
      (select coalesce(sum(e.amount), 0) from public.shared_expenses e where e.month_id = p_month) as shared
  ),
  st as (
    select case when mo.stock_in_manual or not exists (select 1 from prev) then mo.stock_in
                else (select stock_out from prev) end as stock_in,
           mo.stock_out
    from mo
  )
  select mo.id,
         mo.period,
         s.meals,
         s.bazar,
         case when s.meals > 0 then round((st.stock_in + s.bazar - st.stock_out) / s.meals, 4) else 0 end,
         0::numeric,
         s.mdep,
         s.mdep - s.bazar,
         0::numeric,
         s.sdep,
         s.shared,
         s.sdep - s.shared,
         st.stock_in,
         mo.stock_in_manual,
         st.stock_out,
         st.stock_in + s.bazar - st.stock_out,
         s.bazar_fund,
         s.bazar - s.bazar_fund
  from mo, s, st
$$;

-- member meal cost now uses the month's meal cost (stock included), not the bazar alone
create or replace function public.member_balances(p_month uuid)
returns table (
  user_id        uuid,
  full_name      text,
  avatar_url     text,
  is_active      boolean,
  meals          numeric,
  meal_cost      numeric,
  meal_deposit   numeric,
  meal_balance   numeric,
  shared_cost    numeric,
  shared_deposit numeric,
  shared_balance numeric
)
language sql stable set search_path = '' as $$
  with mo as (
    select m.id, m.mess_id, m.period, (m.period + interval '1 month')::date as next_period
    from public.months m where m.id = p_month
  ),
  t as (
    select coalesce(sum(x.total), 0) as meals,
           coalesce((select mt.meal_cost from public.month_totals(p_month) mt), 0) as bazar
    from public.meals x where x.month_id = p_month
  ),
  people as (
    select mm.user_id from public.mess_members mm, mo
     where mm.mess_id = mo.mess_id
       and mm.joined_at < mo.next_period
       and (mm.left_at is null or mm.left_at >= mo.period)
    union select x.user_id from public.meals x where x.month_id = p_month
    union select x.user_id from public.deposits x where x.month_id = p_month
    union select s.user_id from public.shared_expense_shares s
            join public.shared_expenses e on e.id = s.expense_id where e.month_id = p_month
  ),
  agg as (
    select p.user_id,
      (select coalesce(sum(x.total), 0) from public.meals x where x.month_id = p_month and x.user_id = p.user_id) as meals,
      (select coalesce(sum(d.amount), 0) from public.deposits d where d.month_id = p_month and d.user_id = p.user_id and d.ledger = 'meal') as meal_dep,
      (select coalesce(sum(d.amount), 0) from public.deposits d where d.month_id = p_month and d.user_id = p.user_id and d.ledger = 'shared') as shared_dep,
      (select coalesce(sum(s.amount), 0) from public.shared_expense_shares s
         join public.shared_expenses e on e.id = s.expense_id
        where e.month_id = p_month and s.user_id = p.user_id) as shared_cost
    from people p
  )
  select a.user_id,
         pr.full_name,
         pr.avatar_url,
         exists (select 1 from public.mess_members mm, mo
                  where mm.mess_id = mo.mess_id and mm.user_id = a.user_id and mm.left_at is null),
         a.meals,
         round(case when t.meals > 0 then a.meals * t.bazar / t.meals else 0 end, 2),
         a.meal_dep,
         round(a.meal_dep - case when t.meals > 0 then a.meals * t.bazar / t.meals else 0 end, 2),
         a.shared_cost,
         a.shared_dep,
         a.shared_dep - a.shared_cost
  from agg a
  cross join t
  left join public.profiles pr on pr.id = a.user_id
  order by pr.full_name
$$;

-- ---------- manager sets the leftover stock ----------
-- p_stock_in null = take it from the previous month's stock_out again
create or replace function public.set_month_stock(p_month uuid, p_stock_in numeric, p_stock_out numeric)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v      public.months;
  v_next public.months;
  v_in   numeric;
  v_bazar numeric;
begin
  select * into v from public.months where id = p_month;
  if v.id is null then
    raise exception 'month not found' using hint = 'NOT_FOUND';
  end if;
  perform public._require_manager(v.mess_id);
  if v.closed_at is not null then
    raise exception 'month is closed' using hint = 'MONTH_CLOSED';
  end if;
  if coalesce(p_stock_in, 0) < 0 or coalesce(p_stock_out, 0) < 0 then
    raise exception 'stock cannot be negative' using hint = 'INVALID_AMOUNT';
  end if;
  -- a closed next month that takes its opening stock from this one is frozen too
  if coalesce(p_stock_out, 0) is distinct from v.stock_out then
    select * into v_next from public.months
     where mess_id = v.mess_id and period > v.period order by period limit 1;
    if v_next.id is not null and v_next.closed_at is not null and not v_next.stock_in_manual then
      raise exception 'next month is closed' using hint = 'NEXT_MONTH_CLOSED';
    end if;
  end if;

  update public.months
     set stock_in        = case when p_stock_in is null then stock_in else p_stock_in end,
         stock_in_manual = p_stock_in is not null,
         stock_out       = coalesce(p_stock_out, 0)
   where id = p_month;

  select t.stock_in, t.bazar_total into v_in, v_bazar from public.month_totals(p_month) t;
  if coalesce(p_stock_out, 0) > v_in + v_bazar then
    raise exception 'leftover stock is more than stock in + bazar' using hint = 'STOCK_TOO_HIGH';
  end if;
end $$;

revoke all on function public.bazar_payer() from public, anon, authenticated;
grant execute on function public.month_totals(uuid) to authenticated, service_role;
grant execute on function public.member_balances(uuid) to authenticated, service_role;
grant execute on function public.set_month_stock(uuid, numeric, numeric) to authenticated, service_role;
