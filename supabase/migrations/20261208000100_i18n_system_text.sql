-- English copies of system text, for people who use the app in English.
--   notifications.title_en / body_en and chat_messages.body_en (system lines) are written next to
--   the Bangla title / body, which stay exactly as before (older app versions read them).
--   Fixed words are English; whatever a person typed (notice title, chat text, comment, ticket
--   subject, swap message, names) is copied as it is. Amounts use Latin digits (_en_num).
--   Old rows are not backfilled. Admin broadcasts get no English copy (admin text as written).
--   Every function below is copied from its latest definition; only the English parts are new.

-- ---------- columns (table-level select grants to authenticated cover them) ----------
alter table public.notifications add column title_en text, add column body_en text;
alter table public.chat_messages add column body_en text;

-- ---------- helpers ----------
-- same format as _bn_num, Latin digits
create or replace function public._en_num(p numeric)
returns text language sql immutable set search_path = '' as $$
  select trim(to_char(p, 'FM999,999,990.##'))
$$;
grant execute on function public._en_num(numeric) to authenticated, service_role;

-- like _name, English fallback
create or replace function public._name_en(p_user uuid)
returns text language sql stable security definer set search_path = '' as $$
  select coalesce((select full_name from public.profiles where id = p_user), 'Someone')
$$;
revoke execute on function public._name_en(uuid) from public, anon, authenticated;
grant execute on function public._name_en(uuid) to service_role;

-- ---------- notify_mess: two new params at the end (base: 20261207000600_triggers.sql) ----------
drop function public.notify_mess(uuid, uuid, text, text, text, jsonb, boolean);
create function public.notify_mess(p_mess uuid, p_except uuid, p_type text,
  p_title text, p_body text, p_data jsonb default '{}', p_managers_only boolean default false,
  p_title_en text default null, p_body_en text default null)
returns void language sql security definer set search_path = '' as $$
  insert into public.notifications (user_id, mess_id, type, title, body, data, title_en, body_en)
  select m.user_id, p_mess, p_type, p_title, p_body, p_data, p_title_en, p_body_en
  from public.mess_members m
  where m.mess_id = p_mess and m.left_at is null
    and (p_except is null or m.user_id <> p_except)
    and (not p_managers_only or m.role = 'manager')
$$;
revoke execute on function public.notify_mess(uuid, uuid, text, text, text, jsonb, boolean, text, text) from public, anon, authenticated;
grant execute on function public.notify_mess(uuid, uuid, text, text, text, jsonb, boolean, text, text) to service_role;

-- ---------- triggers (base: 20261207000600_triggers.sql) ----------
create or replace function public.on_notice_insert()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.push then
    perform public.notify_mess(new.mess_id, new.author_id, 'notice',
      case when new.category = 'urgent' then 'জরুরি notice: ' else 'নতুন notice: ' end || new.title,
      left(new.body, 140), jsonb_build_object('notice_id', new.id), false,
      case when new.category = 'urgent' then 'Urgent notice: ' else 'New notice: ' end || new.title,
      left(new.body, 140));
  end if;
  return null;
end $$;

create or replace function public.on_bazar_insert()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_rate numeric;
begin
  select meal_rate into v_rate from public.month_totals(new.month_id);
  perform public.notify_mess(new.mess_id, auth.uid(), 'bazar',
    public._name(new.shopper_id) || ' বাজার করেছে ৳' || public._bn_num(new.amount),
    'Meal rate এখন ৳' || public._bn_num(round(coalesce(v_rate, 0), 2)),
    jsonb_build_object('bazar_id', new.id, 'month_id', new.month_id), false,
    public._name_en(new.shopper_id) || ' shopped for ৳' || public._en_num(new.amount),
    'Meal rate is now ৳' || public._en_num(round(coalesce(v_rate, 0), 2)));
  return null;
end $$;

create or replace function public.on_deposit_insert()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.user_id is distinct from auth.uid() then
    insert into public.notifications (user_id, mess_id, type, title, body, data, title_en, body_en)
    values (new.user_id, new.mess_id, 'deposit',
      case new.ledger when 'meal' then 'Meal-এর খাতায়' else 'Shared খাতায়' end || ' ৳' || public._bn_num(new.amount) || ' জমা হয়েছে',
      null, jsonb_build_object('deposit_id', new.id, 'ledger', new.ledger),
      '৳' || public._en_num(new.amount) || case new.ledger when 'meal' then ' added to Meal ledger' else ' added to Shared ledger' end,
      null);
  end if;
  return null;
end $$;

create or replace function public.on_mention_insert()
returns trigger language plpgsql security definer set search_path = '' as $$
declare m public.chat_messages%rowtype;
begin
  select * into m from public.chat_messages where id = new.message_id;
  if new.user_id is distinct from m.sender_id then
    insert into public.notifications (user_id, mess_id, type, title, body, data, title_en, body_en)
    values (new.user_id, m.mess_id, 'mention', public._name(m.sender_id) || ' আপনাকে mention করেছে',
            left(m.body, 140), jsonb_build_object('message_id', m.id),
            public._name_en(m.sender_id) || ' mentioned you', left(m.body, 140));
  end if;
  return null;
end $$;

create or replace function public.on_chat_insert()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.mention_all then
    perform public.notify_mess(new.mess_id, new.sender_id, 'mention',
      public._name(new.sender_id) || ' সবাইকে mention করেছে', left(new.body, 140),
      jsonb_build_object('message_id', new.id), false,
      public._name_en(new.sender_id) || ' mentioned everyone', left(new.body, 140));
  end if;
  return null;
end $$;

create or replace function public.on_swap_change()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'INSERT' then
    insert into public.notifications (user_id, mess_id, type, title, body, data, title_en, body_en)
    values (new.requested_to, new.mess_id, 'duty_swap', public._name(new.requested_by) || ' duty বদলাতে চায়',
            new.message, jsonb_build_object('swap_id', new.id),
            public._name_en(new.requested_by) || ' wants to swap duty', new.message);
  elsif new.status <> old.status and new.status in ('accepted', 'rejected') then
    insert into public.notifications (user_id, mess_id, type, title, body, data, title_en, body_en)
    values (new.requested_by, new.mess_id, 'duty_swap',
            public._name(new.requested_to) || case when new.status = 'accepted' then ' duty বদলাতে রাজি হয়েছে' else ' duty বদলাতে রাজি হয়নি' end,
            null, jsonb_build_object('swap_id', new.id),
            public._name_en(new.requested_to) || case when new.status = 'accepted' then ' agreed to swap duty' else ' declined to swap duty' end,
            null);
  end if;
  return null;
end $$;

create or replace function public.on_ticket_message()
returns trigger language plpgsql security definer set search_path = '' as $$
declare t public.support_tickets%rowtype;
begin
  select * into t from public.support_tickets where id = new.ticket_id;
  if new.is_internal then
    return null;
  end if;
  if new.is_admin then
    update public.support_tickets set status = 'answered' where id = t.id;
    insert into public.notifications (user_id, type, title, body, data, title_en, body_en)
    values (t.user_id, 'ticket_reply', 'Support টিম উত্তর দিয়েছে: ' || t.subject, left(new.body, 140),
            jsonb_build_object('ticket_id', t.id),
            'Support team replied: ' || t.subject, left(new.body, 140));
  else
    update public.support_tickets set status = 'open', closed_at = null where id = t.id;
  end if;
  return null;
end $$;

create or replace function public.on_admin_message()
returns trigger language plpgsql security definer set search_path = '' as $$
declare c public.admin_conversations%rowtype;
begin
  select * into c from public.admin_conversations where id = new.conversation_id;
  if new.is_admin then
    update public.admin_conversations
       set last_message_at = new.created_at, unread_for_manager = unread_for_manager + 1
     where id = c.id;
    insert into public.notifications (user_id, mess_id, type, title, body, data, title_en, body_en)
    values (c.manager_id, c.mess_id, 'admin_message', 'Admin টিম: নতুন message', left(new.body, 140),
            jsonb_build_object('conversation_id', c.id),
            'Admin team: new message', left(new.body, 140));
  else
    update public.admin_conversations
       set last_message_at = new.created_at, unread_for_admin = unread_for_admin + 1
     where id = c.id;
  end if;
  return null;
end $$;

-- ---------- comments (base: 20261207003000_entry_comments.sql) ----------
create or replace function public.on_comment_insert()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  v_data jsonb := jsonb_build_object('entry_type', new.entry_type, 'entry_id', new.entry_id, 'comment_id', new.id);
begin
  if new.entry_type = 'notice' then
    return null;
  end if;
  if new.is_objection then
    perform public.notify_mess(new.mess_id, new.author_id, 'objection',
      public._name(new.author_id) || ' আপত্তি জানিয়েছে', left(new.body, 140), v_data, true,
      public._name_en(new.author_id) || ' raised an objection', left(new.body, 140));
    return null;
  end if;
  -- plain comment: the entry's person and everyone who commented before (active members only)
  insert into public.notifications (user_id, mess_id, type, title, body, data, title_en, body_en)
  select distinct u.id, new.mess_id, 'comment', public._name(new.author_id) || ' comment করেছে', left(new.body, 140), v_data,
         public._name_en(new.author_id) || ' commented', left(new.body, 140)
  from (
    select public._entry_person(new.entry_type, new.entry_id) as id
    union
    select c.author_id from public.entry_comments c
    where c.entry_type = new.entry_type and c.entry_id = new.entry_id and c.id <> new.id
  ) u
  join public.mess_members m on m.mess_id = new.mess_id and m.user_id = u.id and m.left_at is null
  where u.id is distinct from new.author_id;
  return null;
end $$;

create or replace function public.on_comment_resolved()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.is_objection and old.resolved_at is null and new.resolved_at is not null
     and new.author_id is not null and new.author_id is distinct from new.resolved_by
     and exists (select 1 from public.mess_members m
                 where m.mess_id = new.mess_id and m.user_id = new.author_id and m.left_at is null) then
    insert into public.notifications (user_id, mess_id, type, title, body, data, title_en, body_en)
    values (new.author_id, new.mess_id, 'objection_resolved',
      'আপনার আপত্তির সমাধান হয়েছে', public._name(new.resolved_by) || ' সমাধান হয়েছে বলে চিহ্ন দিয়েছে',
      jsonb_build_object('entry_type', new.entry_type, 'entry_id', new.entry_id, 'comment_id', new.id),
      'Your objection was resolved', public._name_en(new.resolved_by) || ' marked it resolved');
  end if;
  return null;
end $$;

-- ---------- polls (base: 20261207002000_polls.sql) ----------
create or replace function public.create_poll(p_mess uuid, p_question text, p_options text[],
  p_multiple boolean default false, p_member_options boolean default true, p_closes_at timestamptz default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_me uuid := public._require_auth();
  v_id uuid;
  v_opts text[];
begin
  if not public.is_mess_member(p_mess) then
    raise exception 'not a member' using hint = 'NOT_MEMBER';
  end if;
  select array_agg(l order by ord) into v_opts from (
    select distinct on (lower(trim(o))) trim(o) as l, ord
      from unnest(p_options) with ordinality as x(o, ord)
     where length(trim(coalesce(o, ''))) > 0
     order by lower(trim(o)), ord
  ) s;
  if coalesce(array_length(v_opts, 1), 0) < 2 then
    raise exception 'need two options' using hint = 'POLL_OPTIONS';
  end if;
  if array_length(v_opts, 1) > 10 then
    raise exception 'too many options' using hint = 'POLL_OPTIONS';
  end if;
  if p_closes_at is not null and (p_closes_at <= now() or p_closes_at > now() + interval '31 days') then
    raise exception 'bad closing time' using hint = 'POLL_CLOSES';
  end if;
  insert into public.polls (mess_id, created_by, question, allow_multiple, allow_member_options, closes_at)
  values (p_mess, v_me, trim(p_question), p_multiple, p_member_options, p_closes_at)
  returning id into v_id;
  insert into public.poll_options (poll_id, label, created_by)
  select v_id, l, v_me from unnest(v_opts) as l;
  perform public.notify_mess(p_mess, v_me, 'poll', 'নতুন poll: ' || trim(p_question),
    public._name(v_me) || ' ভোট চাইছে', jsonb_build_object('poll_id', v_id), false,
    'New poll: ' || trim(p_question), public._name_en(v_me) || ' wants your vote');
  return v_id;
end $$;

-- ---------- daily duty reminder (base: 20261207002200_push.sql) ----------
create or replace function public.send_duty_reminders()
returns void language sql security definer set search_path = '' as $$
  insert into public.notifications (user_id, mess_id, type, title, body, data, title_en, body_en)
  select r.user_id, r.mess_id, 'duty',
         'আজ আপনার পালা: ' || string_agg(t.name, ', ' order by t.name),
         'কাজ শেষ হলে Duty Roster-এ "হয়ে গেছে" দিন',
         jsonb_build_object('date', public.today_bd()),
         'Your turn today: ' || string_agg(t.name, ', ' order by t.name),
         'When it is done, mark it "Done" in Duty Roster'
  from public.duty_roster r
  join public.duty_types t on t.id = r.duty_type_id and t.is_active
  join public.mess_members m on m.mess_id = r.mess_id and m.user_id = r.user_id and m.left_at is null
  where r.date = public.today_bd() and r.done_at is null
  group by r.user_id, r.mess_id
$$;

-- ---------- system chat lines: join / leave (base: 20261207000500_rpc.sql) ----------
create or replace function public.join_mess(p_code text, p_room text default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_user uuid := public._require_auth();
  v_mess public.messes%rowtype;
begin
  if exists (select 1 from public.mess_members where user_id = v_user and left_at is null) then
    raise exception 'already in a mess' using hint = 'ALREADY_IN_MESS';
  end if;
  select * into v_mess from public.messes where invite_code = upper(trim(p_code));
  if v_mess.id is null then
    raise exception 'invalid invite code' using hint = 'INVALID_CODE';
  end if;
  if v_mess.status <> 'active' then
    raise exception 'mess is not active' using hint = 'MESS_INACTIVE';
  end if;
  insert into public.mess_members (mess_id, user_id, role, room)
  values (v_mess.id, v_user, 'member', nullif(trim(p_room), ''))
  on conflict (mess_id, user_id) do update
    set left_at = null, role = 'member', joined_at = now(), room = excluded.room;
  insert into public.chat_messages (mess_id, type, body, body_en)
  values (v_mess.id, 'system', (select full_name from public.profiles where id = v_user) || ' mess-এ যোগ দিয়েছে',
          (select full_name from public.profiles where id = v_user) || ' joined the mess');
  return v_mess.id;
end $$;

create or replace function public.leave_mess()
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_user uuid := public._require_auth();
  v_mess uuid := public.my_mess_id();
begin
  if v_mess is null then
    return;
  end if;
  if public._is_sole_manager(v_user, v_mess) then
    raise exception 'make someone else manager first' using hint = 'SOLE_MANAGER';
  end if;
  update public.mess_members set left_at = now() where mess_id = v_mess and user_id = v_user;
  insert into public.chat_messages (mess_id, type, body, body_en)
  values (v_mess, 'system', (select full_name from public.profiles where id = v_user) || ' mess ছেড়ে গেছে',
          (select full_name from public.profiles where id = v_user) || ' left the mess');
end $$;

-- ---------- system chat lines: role change / removal (base: 20261207001500_member_changes_announced.sql) ----------
create or replace function public.set_member_role(p_mess uuid, p_user uuid, p_role public.mess_role)
returns void language plpgsql security definer set search_path = '' as $$
declare v_old public.mess_role;
begin
  perform public._require_manager(p_mess);
  select role into v_old from public.mess_members
   where mess_id = p_mess and user_id = p_user and left_at is null;
  if v_old is null then
    raise exception 'member not found' using hint = 'NOT_FOUND';
  end if;
  if v_old = p_role then
    return;
  end if;
  if p_role = 'member' and not exists (
    select 1 from public.mess_members
    where mess_id = p_mess and user_id <> p_user and role = 'manager' and left_at is null
  ) then
    raise exception 'a mess needs at least one manager' using hint = 'LAST_MANAGER';
  end if;
  update public.mess_members set role = p_role
   where mess_id = p_mess and user_id = p_user and left_at is null;
  insert into public.chat_messages (mess_id, type, body, body_en)
  values (p_mess, 'system', public._name(p_user) ||
          case when p_role = 'manager' then ' এখন manager' else ' এখন আর manager নয়' end,
          public._name_en(p_user) ||
          case when p_role = 'manager' then ' is now a manager' else ' is no longer a manager' end);
end $$;

create or replace function public.remove_member(p_mess uuid, p_user uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform public._require_manager(p_mess);
  if p_user = auth.uid() then
    raise exception 'use leave_mess to leave' using hint = 'USE_LEAVE';
  end if;
  update public.mess_members set left_at = now()
   where mess_id = p_mess and user_id = p_user and left_at is null;
  if not found then
    raise exception 'member not found' using hint = 'NOT_FOUND';
  end if;
  insert into public.chat_messages (mess_id, type, body, body_en)
  values (p_mess, 'system', public._name(p_user) || '-কে mess থেকে সরানো হয়েছে',
          public._name_en(p_user) || ' was removed from the mess');
end $$;
