-- =====================================================================
-- 0300 community: notices, comments/objections, polls, weekly menu,
--                 duty roster, chat, notifications, activity log
-- =====================================================================

-- ---------- notices ----------
create table public.notices (
  id         uuid primary key default gen_random_uuid(),
  mess_id    uuid not null references public.messes(id) on delete cascade,
  author_id  uuid references public.profiles(id) on delete set null,
  category   public.notice_category not null default 'general',
  title      text not null check (length(trim(title)) between 1 and 120),
  body       text check (body is null or length(body) <= 4000),
  image_url  text,
  pinned     boolean not null default false,
  push       boolean not null default true,
  expires_at timestamptz,                  -- null = always visible
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index notices_mess_idx on public.notices(mess_id, pinned desc, created_at desc);
create trigger notices_updated_at before update on public.notices
  for each row execute function public.set_updated_at();

-- ---------- comments / objections on any entry ----------
create table public.entry_comments (
  id           uuid primary key default gen_random_uuid(),
  mess_id      uuid not null references public.messes(id) on delete cascade,
  entry_type   text not null check (entry_type in ('meal', 'bazar', 'deposit', 'shared_expense')),
  entry_id     uuid not null,
  author_id    uuid references public.profiles(id) on delete set null,
  body         text not null check (length(trim(body)) between 1 and 2000),
  is_objection boolean not null default false,
  resolved_at  timestamptz,
  resolved_by  uuid references public.profiles(id) on delete set null,
  created_at   timestamptz not null default now()
);
create index entry_comments_entry_idx on public.entry_comments(entry_type, entry_id, created_at);

-- ---------- polls ----------
create table public.polls (
  id                   uuid primary key default gen_random_uuid(),
  mess_id              uuid not null references public.messes(id) on delete cascade,
  created_by           uuid references public.profiles(id) on delete set null,
  question             text not null check (length(trim(question)) between 1 and 200),
  allow_multiple       boolean not null default false,
  allow_member_options boolean not null default true,
  closes_at            timestamptz,
  created_at           timestamptz not null default now()
);
create index polls_mess_idx on public.polls(mess_id, created_at desc);

create table public.poll_options (
  id         uuid primary key default gen_random_uuid(),
  poll_id    uuid not null references public.polls(id) on delete cascade,
  label      text not null check (length(trim(label)) between 1 and 100),
  created_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now()
);
create unique index poll_options_unique_label on public.poll_options(poll_id, lower(trim(label)));

create table public.poll_votes (
  poll_id    uuid not null references public.polls(id) on delete cascade,
  option_id  uuid not null references public.poll_options(id) on delete cascade,
  user_id    uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (option_id, user_id)
);
create index poll_votes_poll_idx on public.poll_votes(poll_id);

-- single-choice polls: a new vote replaces the old one; closed polls reject votes
create or replace function public.poll_vote_rules()
returns trigger language plpgsql security definer set search_path = '' as $$
declare p record;
begin
  select * into p from public.polls where id = new.poll_id;
  if not exists (select 1 from public.poll_options o where o.id = new.option_id and o.poll_id = new.poll_id) then
    raise exception 'option does not belong to this poll';
  end if;
  if p.closes_at is not null and p.closes_at < now() then
    raise exception 'poll is closed' using hint = 'POLL_CLOSED';
  end if;
  if not p.allow_multiple then
    delete from public.poll_votes where poll_id = new.poll_id and user_id = new.user_id;
  end if;
  return new;
end $$;
create trigger poll_votes_rules before insert on public.poll_votes
  for each row execute function public.poll_vote_rules();

-- ---------- weekly menu (optional, messes.menu_enabled) ----------
-- day: 0 = শনিবার ... 6 = শুক্রবার. week_start null = repeats every week.
create table public.weekly_menu (
  id         uuid primary key default gen_random_uuid(),
  mess_id    uuid not null references public.messes(id) on delete cascade,
  week_start date,
  day        smallint not null check (day between 0 and 6),
  meal_time  public.meal_time not null,
  items      text[] not null default '{}',
  updated_by uuid references public.profiles(id) on delete set null,
  updated_at timestamptz not null default now(),
  unique nulls not distinct (mess_id, week_start, day, meal_time)
);
create trigger weekly_menu_updated_at before update on public.weekly_menu
  for each row execute function public.set_updated_at();

-- ---------- duty roster ----------
create table public.duty_types (
  id            uuid primary key default gen_random_uuid(),
  mess_id       uuid not null references public.messes(id) on delete cascade,
  name          text not null check (length(trim(name)) between 1 and 40),
  icon          text,
  frequency     text not null default 'daily' check (frequency in ('daily', 'weekly', 'every_n_days')),
  interval_days int not null default 1 check (interval_days between 1 and 60),
  rotation      uuid[] not null default '{}',   -- ordered member ids
  start_date    date not null default public.today_bd(),
  is_active     boolean not null default true,
  created_by    uuid references public.profiles(id) on delete set null,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);
create trigger duty_types_updated_at before update on public.duty_types
  for each row execute function public.set_updated_at();

create table public.duty_roster (
  id           uuid primary key default gen_random_uuid(),
  mess_id      uuid not null references public.messes(id) on delete cascade,
  duty_type_id uuid not null references public.duty_types(id) on delete cascade,
  date         date not null,
  user_id      uuid not null references public.profiles(id),
  done_at      timestamptz,
  done_by      uuid references public.profiles(id) on delete set null,
  created_at   timestamptz not null default now(),
  unique (duty_type_id, date)
);
create index duty_roster_mess_date_idx on public.duty_roster(mess_id, date);
create index duty_roster_user_idx on public.duty_roster(user_id, date);

create table public.duty_swaps (
  id               uuid primary key default gen_random_uuid(),
  mess_id          uuid not null references public.messes(id) on delete cascade,
  roster_id        uuid not null references public.duty_roster(id) on delete cascade,
  requested_by     uuid not null references public.profiles(id),
  requested_to     uuid not null references public.profiles(id),
  target_roster_id uuid references public.duty_roster(id) on delete set null, -- their duty I take in return (optional)
  message          text,
  status           public.swap_status not null default 'pending',
  created_at       timestamptz not null default now(),
  responded_at     timestamptz
);
create index duty_swaps_to_idx on public.duty_swaps(requested_to, status);

-- ---------- chat ----------
create table public.chat_messages (
  id             uuid primary key default gen_random_uuid(),
  mess_id        uuid not null references public.messes(id) on delete cascade,
  sender_id      uuid references public.profiles(id) on delete set null, -- null = system message
  type           public.chat_message_type not null default 'text',
  body           text check (body is null or length(body) <= 4000),
  media_url      text,
  media_duration int,                         -- voice, seconds
  reply_to       uuid references public.chat_messages(id) on delete set null,
  mention_all    boolean not null default false,
  edited_at      timestamptz,
  deleted_at     timestamptz,
  created_at     timestamptz not null default now()
);
create index chat_messages_mess_idx on public.chat_messages(mess_id, created_at desc);

create table public.chat_mentions (
  message_id uuid not null references public.chat_messages(id) on delete cascade,
  user_id    uuid not null references public.profiles(id) on delete cascade,
  primary key (message_id, user_id)
);

create table public.chat_reactions (
  message_id uuid not null references public.chat_messages(id) on delete cascade,
  user_id    uuid not null references public.profiles(id) on delete cascade,
  emoji      text not null check (length(emoji) <= 16),
  created_at timestamptz not null default now(),
  primary key (message_id, user_id)
);

-- delivered/seen ticks: one row per member, not per message
create table public.chat_read_state (
  mess_id           uuid not null references public.messes(id) on delete cascade,
  user_id           uuid not null references public.profiles(id) on delete cascade,
  last_delivered_at timestamptz,
  last_seen_at      timestamptz,
  primary key (mess_id, user_id)
);

-- ---------- in-app notifications (push is sent from these rows) ----------
create table public.notifications (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid not null references public.profiles(id) on delete cascade,
  mess_id    uuid references public.messes(id) on delete cascade,
  type       text not null,     -- notice, bazar, deposit, objection, mention, duty_swap, ticket_reply, admin_message, broadcast ...
  title      text not null,
  body       text,
  data       jsonb not null default '{}',
  read_at    timestamptz,
  pushed_at  timestamptz,
  created_at timestamptz not null default now()
);
create index notifications_user_idx on public.notifications(user_id, created_at desc);
create index notifications_unread_idx on public.notifications(user_id) where read_at is null;

-- ---------- activity log (written by triggers only) ----------
create table public.activity_log (
  id         bigint generated always as identity primary key,
  mess_id    uuid references public.messes(id) on delete cascade,
  actor_id   uuid references public.profiles(id) on delete set null,
  table_name text not null,
  row_id     uuid,
  action     text not null check (action in ('insert', 'update', 'delete')),
  old_data   jsonb,
  new_data   jsonb,
  created_at timestamptz not null default now()
);
create index activity_log_mess_idx on public.activity_log(mess_id, created_at desc);
