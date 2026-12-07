-- =====================================================================
-- 0100 core: enums, profiles, messes, members, months, helper functions
-- =====================================================================

-- ---------- enums ----------
create type public.mess_role        as enum ('manager', 'member');
create type public.mess_status      as enum ('active', 'blocked', 'closed');
create type public.ledger_type      as enum ('meal', 'shared');
create type public.split_mode       as enum ('equal', 'custom');
create type public.meal_time        as enum ('breakfast', 'lunch', 'dinner');
create type public.notice_category  as enum ('general', 'urgent', 'money', 'food');
create type public.swap_status      as enum ('pending', 'accepted', 'rejected', 'cancelled');
create type public.chat_message_type as enum ('text', 'image', 'voice', 'system');
create type public.ticket_status    as enum ('open', 'answered', 'closed');
create type public.ticket_category  as enum ('accounts', 'app', 'account', 'suggestion');
create type public.report_status    as enum ('open', 'resolved', 'dismissed');

-- ---------- generic trigger: updated_at ----------
create or replace function public.set_updated_at()
returns trigger language plpgsql set search_path = '' as $$
begin
  new.updated_at := now();
  return new;
end $$;

-- Bangladesh "today" (all dates in the app are Asia/Dhaka)
create or replace function public.today_bd()
returns date language sql stable set search_path = '' as $$
  select (now() at time zone 'Asia/Dhaka')::date
$$;

-- ---------- profiles ----------
-- id = auth.users.id. Deliberately NO foreign key to auth.users:
-- when an account is purged the auth user is deleted but this row stays,
-- anonymised as "সাবেক সদস্য", so the mess's past accounts stay intact.
create table public.profiles (
  id          uuid primary key,
  full_name   text not null default '' check (length(full_name) <= 80),
  avatar_url  text,
  phone       text check (phone is null or length(phone) <= 20),
  locale      text not null default 'bn' check (locale in ('bn', 'en')),
  theme       text not null default 'system' check (theme in ('system', 'light', 'dark')),
  blocked_at  timestamptz,
  deleted_at  timestamptz,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
create trigger profiles_updated_at before update on public.profiles
  for each row execute function public.set_updated_at();

-- create a profile row for every new auth user
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  insert into public.profiles (id, full_name)
  values (new.id, coalesce(nullif(trim(new.raw_user_meta_data ->> 'full_name'), ''), split_part(new.email, '@', 1)))
  on conflict (id) do nothing;
  return new;
end $$;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

-- ---------- push device tokens ----------
create table public.device_tokens (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null references public.profiles(id) on delete cascade,
  token       text not null unique,
  platform    text not null check (platform in ('android', 'ios', 'web')),
  app_version text,
  updated_at  timestamptz not null default now()
);
create index device_tokens_user_idx on public.device_tokens(user_id);
create trigger device_tokens_updated_at before update on public.device_tokens
  for each row execute function public.set_updated_at();

-- ---------- messes ----------
create table public.messes (
  id                 uuid primary key default gen_random_uuid(),
  name               text not null check (length(trim(name)) between 1 and 80),
  address            text check (address is null or length(address) <= 200),
  invite_code        text not null unique,
  default_split      public.split_mode not null default 'equal',
  menu_enabled       boolean not null default false,
  menu_repeat_weekly boolean not null default true,
  status             public.mess_status not null default 'active',
  created_by         uuid references public.profiles(id) on delete set null,
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now()
);
create trigger messes_updated_at before update on public.messes
  for each row execute function public.set_updated_at();

-- ---------- members ----------
create table public.mess_members (
  id         uuid primary key default gen_random_uuid(),
  mess_id    uuid not null references public.messes(id) on delete cascade,
  user_id    uuid not null references public.profiles(id) on delete cascade,
  role       public.mess_role not null default 'member',
  room       text check (room is null or length(room) <= 30),
  joined_at  timestamptz not null default now(),
  left_at    timestamptz,
  unique (mess_id, user_id)
);
-- one active mess per user
create unique index mess_members_one_active on public.mess_members(user_id) where left_at is null;
create index mess_members_mess_active on public.mess_members(mess_id) where left_at is null;

-- ---------- months ----------
-- carry_in is used as stored when it is the mess's first month or carry_is_manual = true;
-- otherwise it is computed from the previous month's carry_out (see month_totals()).
create table public.months (
  id               uuid primary key default gen_random_uuid(),
  mess_id          uuid not null references public.messes(id) on delete cascade,
  period           date not null check (extract(day from period) = 1),
  meal_carry_in    numeric(12,2) not null default 0,
  shared_carry_in  numeric(12,2) not null default 0,
  carry_is_manual  boolean not null default false,
  closed_at        timestamptz,
  closed_by        uuid references public.profiles(id) on delete set null,
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now(),
  unique (mess_id, period)
);
create trigger months_updated_at before update on public.months
  for each row execute function public.set_updated_at();

-- ---------- helper functions used by RLS ----------
create or replace function public.is_mess_member(p_mess uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.mess_members m
    where m.mess_id = p_mess and m.user_id = (select auth.uid()) and m.left_at is null
  )
$$;

create or replace function public.is_mess_manager(p_mess uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.mess_members m
    where m.mess_id = p_mess and m.user_id = (select auth.uid())
      and m.left_at is null and m.role = 'manager'
  )
$$;

-- the caller's current mess (null if none)
create or replace function public.my_mess_id()
returns uuid language sql stable security definer set search_path = '' as $$
  select m.mess_id from public.mess_members m
  where m.user_id = (select auth.uid()) and m.left_at is null
  limit 1
$$;

-- true if the caller and p_user are/were in the same mess (caller must be active)
create or replace function public.shares_mess_with(p_user uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1
    from public.mess_members me
    join public.mess_members other on other.mess_id = me.mess_id
    where me.user_id = (select auth.uid()) and me.left_at is null
      and other.user_id = p_user
  )
$$;

-- get-or-create the month row for a date
create or replace function public.ensure_month(p_mess uuid, p_date date)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_period date := date_trunc('month', p_date)::date;
  v_id uuid;
begin
  select id into v_id from public.months where mess_id = p_mess and period = v_period;
  if v_id is null then
    insert into public.months (mess_id, period) values (p_mess, v_period)
    on conflict (mess_id, period) do nothing
    returning id into v_id;
    if v_id is null then
      select id into v_id from public.months where mess_id = p_mess and period = v_period;
    end if;
  end if;
  return v_id;
end $$;

-- random 6-char invite code without look-alike characters
create or replace function public.gen_invite_code()
returns text language plpgsql volatile set search_path = '' as $$
declare
  chars constant text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  code text;
begin
  loop
    code := '';
    for i in 1..6 loop
      code := code || substr(chars, 1 + floor(random() * length(chars))::int, 1);
    end loop;
    exit when not exists (select 1 from public.messes where invite_code = code);
  end loop;
  return code;
end $$;
