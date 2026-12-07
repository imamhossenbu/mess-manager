-- =====================================================================
-- 0200 ledger: meals, bazar, deposits, shared expenses + calculations
--   Meal ledger:   meal_rate = bazar total / total meals
--                  member meal cost = member meals * meal_rate
--   Shared ledger: member cost = sum of their shares
--   Carry (mess level, per ledger): carry_out = carry_in + deposits - cost
-- =====================================================================

-- ---------- meals (one row per member per day) ----------
create table public.meals (
  id         uuid primary key default gen_random_uuid(),
  mess_id    uuid not null references public.messes(id) on delete cascade,
  month_id   uuid not null references public.months(id) on delete cascade,
  user_id    uuid not null references public.profiles(id),
  date       date not null,
  breakfast  numeric(4,1) not null default 0 check (breakfast >= 0),
  lunch      numeric(4,1) not null default 0 check (lunch >= 0),
  dinner     numeric(4,1) not null default 0 check (dinner >= 0),
  guest      numeric(4,1) not null default 0 check (guest >= 0),
  total      numeric(5,1) generated always as (breakfast + lunch + dinner + guest) stored,
  note       text,
  created_by uuid references public.profiles(id) on delete set null,
  updated_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (mess_id, user_id, date)
);
create index meals_month_idx on public.meals(month_id);

-- ---------- bazar ----------
create table public.bazar_entries (
  id          uuid primary key default gen_random_uuid(),
  mess_id     uuid not null references public.messes(id) on delete cascade,
  month_id    uuid not null references public.months(id) on delete cascade,
  date        date not null,
  shopper_id  uuid not null references public.profiles(id),
  amount      numeric(12,2) not null check (amount > 0),
  items       text check (items is null or length(items) <= 1000),
  note        text,
  receipt_url text,                       -- optional
  created_by  uuid references public.profiles(id) on delete set null,
  updated_by  uuid references public.profiles(id) on delete set null,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
create index bazar_month_idx on public.bazar_entries(month_id);

-- ---------- deposits (separate per ledger) ----------
create table public.deposits (
  id         uuid primary key default gen_random_uuid(),
  mess_id    uuid not null references public.messes(id) on delete cascade,
  month_id   uuid not null references public.months(id) on delete cascade,
  user_id    uuid not null references public.profiles(id),
  ledger     public.ledger_type not null,
  amount     numeric(12,2) not null check (amount > 0),
  date       date not null,
  method     text check (method is null or method in ('cash', 'bkash', 'nagad', 'bank', 'other')),
  note       text,
  created_by uuid references public.profiles(id) on delete set null,
  updated_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index deposits_month_idx on public.deposits(month_id, ledger);

-- ---------- shared expenses + per-member shares ----------
create table public.shared_expenses (
  id         uuid primary key default gen_random_uuid(),
  mess_id    uuid not null references public.messes(id) on delete cascade,
  month_id   uuid not null references public.months(id) on delete cascade,
  date       date not null,
  title      text not null check (length(trim(title)) between 1 and 80),
  category   text,                         -- ভাড়া, বুয়া, বিদ্যুৎ, গ্যাস, ইন্টারনেট ...
  amount     numeric(12,2) not null check (amount > 0),
  split      public.split_mode not null,
  note       text,
  created_by uuid references public.profiles(id) on delete set null,
  updated_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index shared_expenses_month_idx on public.shared_expenses(month_id);

create table public.shared_expense_shares (
  expense_id uuid not null references public.shared_expenses(id) on delete cascade,
  user_id    uuid not null references public.profiles(id),
  amount     numeric(12,2) not null check (amount >= 0),
  primary key (expense_id, user_id)
);
create index shared_shares_user_idx on public.shared_expense_shares(user_id);

-- shares must add up to the expense amount (checked at commit)
create or replace function public.check_expense_shares()
returns trigger language plpgsql set search_path = '' as $$
declare
  v_id uuid;
  v_amount numeric;
  v_sum numeric;
begin
  if tg_table_name = 'shared_expenses' then
    v_id := new.id;                               -- insert / update of amount only
  elsif tg_op = 'DELETE' then
    v_id := old.expense_id;
  else
    v_id := new.expense_id;
  end if;
  select amount into v_amount from public.shared_expenses where id = v_id;
  if v_amount is null then
    return null;                                 -- expense deleted
  end if;
  select coalesce(sum(amount), 0) into v_sum from public.shared_expense_shares where expense_id = v_id;
  if v_sum <> v_amount then
    raise exception 'shares (%) must add up to the expense amount (%)', v_sum, v_amount
      using errcode = 'check_violation', hint = 'SHARES_MISMATCH';
  end if;
  return null;
end $$;

create constraint trigger shared_shares_sum
  after insert or update or delete on public.shared_expense_shares
  deferrable initially deferred
  for each row execute function public.check_expense_shares();
create constraint trigger shared_expense_sum
  after insert or update of amount on public.shared_expenses
  deferrable initially deferred
  for each row execute function public.check_expense_shares();

-- ---------- month_id is always derived from date ----------
create or replace function public.set_month_id()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  new.month_id := public.ensure_month(new.mess_id, new.date);
  if tg_op = 'INSERT' then
    new.created_by := coalesce(new.created_by, auth.uid());
  end if;
  new.updated_by := auth.uid();
  return new;
end $$;

do $$
declare t text;
begin
  foreach t in array array['meals', 'bazar_entries', 'deposits', 'shared_expenses'] loop
    execute format('create trigger %1$s_month before insert or update of date, mess_id on public.%1$s
                    for each row execute function public.set_month_id()', t);
    execute format('create trigger %1$s_updated_at before update on public.%1$s
                    for each row execute function public.set_updated_at()', t);
  end loop;
end $$;

-- =====================================================================
-- calculations (security invoker: RLS decides what the caller can see)
-- =====================================================================

-- totals for one month, walking from the mess's first month so carry is always correct
create or replace function public.month_totals(p_month uuid)
returns table (
  month_id         uuid,
  period           date,
  total_meals      numeric,
  bazar_total      numeric,
  meal_rate        numeric,
  meal_carry_in    numeric,
  meal_deposits    numeric,
  meal_carry_out   numeric,
  shared_carry_in  numeric,
  shared_deposits  numeric,
  shared_total     numeric,
  shared_carry_out numeric
)
language plpgsql stable set search_path = '' as $$
declare
  v_mess   uuid;
  v_period date;
  r        record;
  first    boolean := true;
  m_in numeric := 0; s_in numeric := 0;
  v_meals numeric; v_bazar numeric; v_mdep numeric; v_sdep numeric; v_shared numeric;
begin
  select m.mess_id, m.period into v_mess, v_period from public.months m where m.id = p_month;
  if v_mess is null then
    return;
  end if;

  for r in
    select m.* from public.months m
    where m.mess_id = v_mess and m.period <= v_period
    order by m.period
  loop
    if first or r.carry_is_manual then
      m_in := r.meal_carry_in;
      s_in := r.shared_carry_in;
    end if;

    select coalesce(sum(x.total), 0) into v_meals from public.meals x where x.month_id = r.id;
    select coalesce(sum(x.amount), 0) into v_bazar from public.bazar_entries x where x.month_id = r.id;
    select coalesce(sum(x.amount) filter (where x.ledger = 'meal'), 0),
           coalesce(sum(x.amount) filter (where x.ledger = 'shared'), 0)
      into v_mdep, v_sdep
      from public.deposits x where x.month_id = r.id;
    select coalesce(sum(x.amount), 0) into v_shared from public.shared_expenses x where x.month_id = r.id;

    if r.id = p_month then
      month_id         := r.id;
      period           := r.period;
      total_meals      := v_meals;
      bazar_total      := v_bazar;
      meal_rate        := case when v_meals > 0 then round(v_bazar / v_meals, 4) else 0 end;
      meal_carry_in    := m_in;
      meal_deposits    := v_mdep;
      meal_carry_out   := m_in + v_mdep - v_bazar;
      shared_carry_in  := s_in;
      shared_deposits  := v_sdep;
      shared_total     := v_shared;
      shared_carry_out := s_in + v_sdep - v_shared;
      return next;
      return;
    end if;

    m_in  := m_in + v_mdep - v_bazar;
    s_in  := s_in + v_sdep - v_shared;
    first := false;
  end loop;
end $$;

-- per-member balance for one month (current-month view: deposit - cost)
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
           (select coalesce(sum(b.amount), 0) from public.bazar_entries b where b.month_id = p_month) as bazar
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
