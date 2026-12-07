-- =====================================================================
-- 0400 admin: roles & permissions, support tickets, manager<->admin chat,
--             reports, broadcasts, app config, account deletion, audit log
-- =====================================================================

-- permission keys (keep in sync with the Next.js admin panel)
--   view_data         দেখা: সব mess, user, হিসাব
--   tickets           support ticket-এর উত্তর
--   reports           report দেখা ও সমাধান
--   suspend           user / mess block
--   broadcast         সবাইকে notification
--   app_control       version, maintenance, feature flags
--   approve_deletion  account মোছার request অনুমোদন
--   audit_log         admin activity log
--   manage_admins     admin ও role সামলানো
--   manager_messages  manager-দের সরাসরি message
create or replace function public.admin_permission_keys()
returns text[] language sql immutable set search_path = '' as $$
  select array['view_data','tickets','reports','suspend','broadcast','app_control',
               'approve_deletion','audit_log','manage_admins','manager_messages']
$$;

create table public.admin_roles (
  id          uuid primary key default gen_random_uuid(),
  name        text not null unique check (length(trim(name)) between 1 and 40),
  description text,
  is_locked   boolean not null default false,       -- Super Admin: all permissions, cannot edit/delete
  permissions text[] not null default '{}'
              check (permissions <@ public.admin_permission_keys()),
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
create trigger admin_roles_updated_at before update on public.admin_roles
  for each row execute function public.set_updated_at();

create table public.admins (
  user_id     uuid primary key references public.profiles(id) on delete cascade,
  role_id     uuid not null references public.admin_roles(id) on delete restrict,
  invited_by  uuid references public.profiles(id) on delete set null,
  disabled_at timestamptz,
  created_at  timestamptz not null default now()
);

create table public.admin_invites (
  id          uuid primary key default gen_random_uuid(),
  email       text not null check (email = lower(email)),
  role_id     uuid not null references public.admin_roles(id) on delete cascade,
  invited_by  uuid references public.profiles(id) on delete set null,
  accepted_at timestamptz,
  expires_at  timestamptz not null default now() + interval '7 days',
  created_at  timestamptz not null default now()
);
create unique index admin_invites_pending on public.admin_invites(email) where accepted_at is null;

-- ---------- admin helpers ----------
create or replace function public.is_admin()
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.admins a
                 where a.user_id = (select auth.uid()) and a.disabled_at is null)
$$;

create or replace function public.has_permission(p_key text)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.admins a
    join public.admin_roles r on r.id = a.role_id
    where a.user_id = (select auth.uid()) and a.disabled_at is null
      and (r.is_locked or p_key = any (r.permissions))
  )
$$;

-- locked role cannot be edited/deleted; at least one active Super Admin must remain
create or replace function public.protect_admin_roles()
returns trigger language plpgsql set search_path = '' as $$
begin
  if old.is_locked then
    raise exception 'Super Admin role cannot be changed or deleted' using hint = 'ROLE_LOCKED';
  end if;
  return case when tg_op = 'DELETE' then old else new end;
end $$;
create trigger admin_roles_protect before update or delete on public.admin_roles
  for each row execute function public.protect_admin_roles();

create or replace function public.protect_last_super_admin()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if not exists (
    select 1 from public.admins a join public.admin_roles r on r.id = a.role_id
    where r.is_locked and a.disabled_at is null
  ) and exists (select 1 from public.admins) then
    raise exception 'at least one active Super Admin is required' using hint = 'LAST_SUPER_ADMIN';
  end if;
  return null;
end $$;
create constraint trigger admins_keep_super_admin
  after update or delete on public.admins
  deferrable initially deferred
  for each row execute function public.protect_last_super_admin();

-- ---------- support tickets ----------
create table public.support_tickets (
  id           uuid primary key default gen_random_uuid(),
  number       bigint generated always as identity (start with 1001) unique,  -- shown as #১০৪২
  user_id      uuid not null references public.profiles(id) on delete cascade,
  mess_id      uuid references public.messes(id) on delete set null,
  category     public.ticket_category not null,
  subject      text not null check (length(trim(subject)) between 1 and 120),
  status       public.ticket_status not null default 'open',
  assigned_to  uuid references public.profiles(id) on delete set null,
  app_version  text,
  device       text,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now(),
  closed_at    timestamptz
);
create index support_tickets_status_idx on public.support_tickets(status, updated_at desc);
create index support_tickets_user_idx on public.support_tickets(user_id, created_at desc);
create trigger support_tickets_updated_at before update on public.support_tickets
  for each row execute function public.set_updated_at();

create table public.ticket_messages (
  id          uuid primary key default gen_random_uuid(),
  ticket_id   uuid not null references public.support_tickets(id) on delete cascade,
  sender_id   uuid references public.profiles(id) on delete set null,
  is_admin    boolean not null default false,
  is_internal boolean not null default false check (not is_internal or is_admin),  -- admin-only notes
  body        text check (body is null or length(body) <= 4000),
  image_url   text,
  created_at  timestamptz not null default now(),
  check (body is not null or image_url is not null)
);
create index ticket_messages_ticket_idx on public.ticket_messages(ticket_id, created_at);

-- ---------- manager <-> admin direct messages ----------
create table public.admin_conversations (
  id                 uuid primary key default gen_random_uuid(),
  manager_id         uuid not null unique references public.profiles(id) on delete cascade,
  mess_id            uuid references public.messes(id) on delete set null,
  assigned_to        uuid references public.profiles(id) on delete set null,
  last_message_at    timestamptz,
  unread_for_admin   int not null default 0,
  unread_for_manager int not null default 0,
  created_at         timestamptz not null default now()
);
create index admin_conversations_recent_idx on public.admin_conversations(last_message_at desc nulls last);

create table public.admin_messages (
  id              uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references public.admin_conversations(id) on delete cascade,
  sender_id       uuid references public.profiles(id) on delete set null,
  is_admin        boolean not null default false,
  body            text check (body is null or length(body) <= 4000),
  image_url       text,
  seen_at         timestamptz,
  created_at      timestamptz not null default now(),
  check (body is not null or image_url is not null)
);
create index admin_messages_conv_idx on public.admin_messages(conversation_id, created_at);

-- ---------- reports from the app ----------
create table public.reports (
  id          uuid primary key default gen_random_uuid(),
  reporter_id uuid references public.profiles(id) on delete set null,
  mess_id     uuid references public.messes(id) on delete cascade,
  target_type text not null check (target_type in ('message', 'meal', 'bazar', 'deposit', 'shared_expense')),
  target_id   uuid not null,
  reason      text not null check (reason in ('abuse', 'wrong_entry', 'spam', 'other')),
  details     text check (details is null or length(details) <= 1000),
  snapshot    jsonb,                         -- copy of the reported content at report time
  status      public.report_status not null default 'open',
  admin_note  text,
  handled_by  uuid references public.profiles(id) on delete set null,
  handled_at  timestamptz,
  created_at  timestamptz not null default now(),
  unique (reporter_id, target_type, target_id)
);
create index reports_status_idx on public.reports(status, created_at desc);

-- ---------- broadcasts ----------
create table public.broadcasts (
  id           uuid primary key default gen_random_uuid(),
  title        text not null check (length(trim(title)) between 1 and 120),
  body         text not null check (length(body) <= 1000),
  target       text not null check (target in ('all', 'managers', 'messes')),
  mess_ids     uuid[] not null default '{}',
  scheduled_at timestamptz not null default now(),
  sent_at      timestamptz,
  sent_count   int not null default 0,
  created_by   uuid references public.profiles(id) on delete set null,
  created_at   timestamptz not null default now()
);

-- ---------- app config (single row, read by the app at launch) ----------
create table public.app_config (
  id                  smallint primary key default 1 check (id = 1),
  latest_version      text not null default '1.0.0',
  min_version         text not null default '1.0.0',   -- below this: force update screen
  soft_update         boolean not null default true,   -- banner for versions < latest
  maintenance         boolean not null default false,
  maintenance_message text,
  maintenance_until   timestamptz,
  feature_flags       jsonb not null default '{}',
  privacy_url         text,
  terms_url           text,
  support_email       text,
  updated_by          uuid references public.profiles(id) on delete set null,
  updated_at          timestamptz not null default now()
);
create trigger app_config_updated_at before update on public.app_config
  for each row execute function public.set_updated_at();

-- ---------- account deletion (30-day grace) ----------
create table public.deletion_requests (
  user_id      uuid primary key references public.profiles(id) on delete cascade,
  requested_at timestamptz not null default now(),
  purge_after  timestamptz not null default now() + interval '30 days',
  approved_by  uuid references public.profiles(id) on delete set null   -- admin may purge early
);

-- ---------- admin audit log (append-only) ----------
create table public.admin_audit_log (
  id          bigint generated always as identity primary key,
  admin_id    uuid references public.profiles(id) on delete set null,
  action      text not null,
  target_type text,
  target_id   text,
  detail      jsonb not null default '{}',
  created_at  timestamptz not null default now()
);
create index admin_audit_log_created_idx on public.admin_audit_log(created_at desc);

create or replace function public.forbid_change()
returns trigger language plpgsql set search_path = '' as $$
begin
  raise exception '% is append-only', tg_table_name;
end $$;
create trigger admin_audit_log_append_only before update or delete on public.admin_audit_log
  for each row execute function public.forbid_change();
