-- =====================================================================
-- 0500 RPC functions called from the Flutter app
--   All are security definer with explicit permission checks.
--   Errors carry a HINT code the app can translate (e.g. NOT_MANAGER).
-- =====================================================================

create or replace function public._require_auth()
returns uuid language plpgsql stable security definer set search_path = '' as $$
declare v uuid := auth.uid();
begin
  if v is null then
    raise exception 'not signed in' using hint = 'NOT_AUTHENTICATED';
  end if;
  return v;
end $$;

create or replace function public._require_manager(p_mess uuid)
returns uuid language plpgsql stable security definer set search_path = '' as $$
declare v uuid := public._require_auth();
begin
  if not public.is_mess_manager(p_mess) then
    raise exception 'only a manager can do this' using hint = 'NOT_MANAGER';
  end if;
  return v;
end $$;

-- ---------------------------------------------------------------------
-- mess lifecycle
-- ---------------------------------------------------------------------
create or replace function public.create_mess(p_name text, p_address text default null, p_room text default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_user uuid := public._require_auth();
  v_mess uuid;
begin
  if exists (select 1 from public.mess_members where user_id = v_user and left_at is null) then
    raise exception 'already in a mess' using hint = 'ALREADY_IN_MESS';
  end if;
  insert into public.messes (name, address, invite_code, created_by)
  values (trim(p_name), nullif(trim(p_address), ''), public.gen_invite_code(), v_user)
  returning id into v_mess;
  insert into public.mess_members (mess_id, user_id, role, room)
  values (v_mess, v_user, 'manager', nullif(trim(p_room), ''));
  perform public.ensure_month(v_mess, public.today_bd());
  -- first month: carry is entered by the manager
  update public.months set carry_is_manual = true where mess_id = v_mess;
  return v_mess;
end $$;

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
  insert into public.chat_messages (mess_id, type, body)
  values (v_mess.id, 'system', (select full_name from public.profiles where id = v_user) || ' mess-এ যোগ দিয়েছে');
  return v_mess.id;
end $$;

-- returns true if the caller is the only active manager while others remain
create or replace function public._is_sole_manager(p_user uuid, p_mess uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.mess_members
                 where mess_id = p_mess and user_id = p_user and role = 'manager' and left_at is null)
     and not exists (select 1 from public.mess_members
                     where mess_id = p_mess and user_id <> p_user and role = 'manager' and left_at is null)
     and exists (select 1 from public.mess_members
                 where mess_id = p_mess and user_id <> p_user and left_at is null)
$$;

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
  insert into public.chat_messages (mess_id, type, body)
  values (v_mess, 'system', (select full_name from public.profiles where id = v_user) || ' mess ছেড়ে গেছে');
end $$;

create or replace function public.set_member_role(p_mess uuid, p_user uuid, p_role public.mess_role)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform public._require_manager(p_mess);
  if p_role = 'member' and not exists (
    select 1 from public.mess_members
    where mess_id = p_mess and user_id <> p_user and role = 'manager' and left_at is null
  ) then
    raise exception 'a mess needs at least one manager' using hint = 'LAST_MANAGER';
  end if;
  update public.mess_members set role = p_role
  where mess_id = p_mess and user_id = p_user and left_at is null;
  if not found then
    raise exception 'member not found' using hint = 'NOT_FOUND';
  end if;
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
end $$;

create or replace function public.regenerate_invite_code(p_mess uuid)
returns text language plpgsql security definer set search_path = '' as $$
declare v_code text := public.gen_invite_code();
begin
  perform public._require_manager(p_mess);
  update public.messes set invite_code = v_code where id = p_mess;
  return v_code;
end $$;

-- ---------------------------------------------------------------------
-- months & carry
-- ---------------------------------------------------------------------
create or replace function public.get_or_create_month(p_mess uuid, p_date date default null)
returns uuid language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_mess_member(p_mess) then
    raise exception 'not a member' using hint = 'NOT_MEMBER';
  end if;
  return public.ensure_month(p_mess, coalesce(p_date, public.today_bd()));
end $$;

-- manager edits a month's carry-in (normally only the first month). p_manual=false returns to auto.
create or replace function public.set_month_carry(p_month uuid, p_meal numeric, p_shared numeric, p_manual boolean default true)
returns void language plpgsql security definer set search_path = '' as $$
declare v_mess uuid;
begin
  select mess_id into v_mess from public.months where id = p_month;
  perform public._require_manager(v_mess);
  update public.months
     set meal_carry_in = coalesce(p_meal, 0), shared_carry_in = coalesce(p_shared, 0), carry_is_manual = p_manual
   where id = p_month;
end $$;

create or replace function public.close_month(p_month uuid, p_close boolean default true)
returns void language plpgsql security definer set search_path = '' as $$
declare v_mess uuid;
begin
  select mess_id into v_mess from public.months where id = p_month;
  perform public._require_manager(v_mess);
  update public.months
     set closed_at = case when p_close then now() end,
         closed_by = case when p_close then auth.uid() end
   where id = p_month;
end $$;

-- ---------------------------------------------------------------------
-- shared expenses (equal or custom split)
--   p_shares (custom): [{"user_id": "...", "amount": 1200}, ...]
-- ---------------------------------------------------------------------
create or replace function public._write_shares(p_expense uuid, p_mess uuid, p_amount numeric,
                                                p_split public.split_mode, p_shares jsonb)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_users uuid[];
  v_n int;
  v_each numeric;
  v_rest numeric;
begin
  delete from public.shared_expense_shares where expense_id = p_expense;
  if p_split = 'equal' then
    select array_agg(user_id order by joined_at) into v_users
    from public.mess_members where mess_id = p_mess and left_at is null;
    v_n := coalesce(array_length(v_users, 1), 0);
    if v_n = 0 then
      raise exception 'no members' using hint = 'NO_MEMBERS';
    end if;
    v_each := floor(p_amount * 100 / v_n) / 100;          -- paisa precision
    v_rest := p_amount - v_each * v_n;                     -- leftover paisa go to the first member
    insert into public.shared_expense_shares (expense_id, user_id, amount)
    select p_expense, u, v_each + case when ord = 1 then v_rest else 0 end
    from unnest(v_users) with ordinality as t(u, ord);
  else
    if p_shares is null or jsonb_array_length(p_shares) = 0 then
      raise exception 'custom split needs shares' using hint = 'SHARES_REQUIRED';
    end if;
    insert into public.shared_expense_shares (expense_id, user_id, amount)
    select p_expense, (s ->> 'user_id')::uuid, (s ->> 'amount')::numeric
    from jsonb_array_elements(p_shares) s
    where (s ->> 'amount')::numeric > 0;
    if exists (
      select 1 from public.shared_expense_shares s
      where s.expense_id = p_expense
        and not exists (select 1 from public.mess_members m where m.mess_id = p_mess and m.user_id = s.user_id)
    ) then
      raise exception 'share for a non-member' using hint = 'NOT_MEMBER';
    end if;
    if (select sum(amount) from public.shared_expense_shares where expense_id = p_expense) <> p_amount then
      raise exception 'shares must add up to the total' using hint = 'SHARES_MISMATCH';
    end if;
  end if;
end $$;

create or replace function public.add_shared_expense(
  p_mess uuid, p_date date, p_title text, p_amount numeric,
  p_split public.split_mode default null, p_category text default null,
  p_shares jsonb default null, p_note text default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_id uuid;
  v_split public.split_mode;
begin
  perform public._require_manager(p_mess);
  v_split := coalesce(p_split, (select default_split from public.messes where id = p_mess));
  insert into public.shared_expenses (mess_id, date, title, category, amount, split, note)
  values (p_mess, p_date, trim(p_title), p_category, p_amount, v_split, p_note)
  returning id into v_id;
  perform public._write_shares(v_id, p_mess, p_amount, v_split, p_shares);
  return v_id;
end $$;

create or replace function public.update_shared_expense(
  p_id uuid, p_date date, p_title text, p_amount numeric, p_split public.split_mode,
  p_category text default null, p_shares jsonb default null, p_note text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare v_mess uuid;
begin
  select mess_id into v_mess from public.shared_expenses where id = p_id;
  perform public._require_manager(v_mess);
  update public.shared_expenses
     set date = p_date, title = trim(p_title), amount = p_amount, split = p_split,
         category = p_category, note = p_note
   where id = p_id;
  perform public._write_shares(p_id, v_mess, p_amount, p_split, p_shares);
end $$;

-- ---------------------------------------------------------------------
-- meals: upsert one member-day (manager)
-- ---------------------------------------------------------------------
create or replace function public.upsert_meal(p_mess uuid, p_user uuid, p_date date,
  p_breakfast numeric, p_lunch numeric, p_dinner numeric, p_guest numeric default 0, p_note text default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_id uuid;
begin
  perform public._require_manager(p_mess);
  insert into public.meals (mess_id, user_id, date, breakfast, lunch, dinner, guest, note)
  values (p_mess, p_user, p_date, p_breakfast, p_lunch, p_dinner, coalesce(p_guest, 0), p_note)
  on conflict (mess_id, user_id, date) do update
    set breakfast = excluded.breakfast, lunch = excluded.lunch, dinner = excluded.dinner,
        guest = excluded.guest, note = excluded.note
  returning id into v_id;
  return v_id;
end $$;

-- ---------------------------------------------------------------------
-- duty roster
-- ---------------------------------------------------------------------
create or replace function public.generate_duty_roster(p_type uuid, p_from date, p_to date)
returns int language plpgsql security definer set search_path = '' as $$
declare
  t public.duty_types%rowtype;
  step int;
  d date;
  idx int;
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
  -- delete future, not-done slots in range and rebuild
  delete from public.duty_roster
   where duty_type_id = p_type and date between p_from and p_to and done_at is null;
  d := t.start_date;
  if d < p_from then
    d := t.start_date + (((p_from - t.start_date) + step - 1) / step) * step;
  end if;
  while d <= p_to loop
    idx := ((d - t.start_date) / step) % n + 1;
    insert into public.duty_roster (mess_id, duty_type_id, date, user_id)
    values (t.mess_id, p_type, d, t.rotation[idx])
    on conflict (duty_type_id, date) do nothing;
    cnt := cnt + 1;
    d := d + step;
  end loop;
  return cnt;
end $$;

create or replace function public.mark_duty_done(p_roster uuid, p_done boolean default true)
returns void language plpgsql security definer set search_path = '' as $$
declare r public.duty_roster%rowtype;
begin
  select * into r from public.duty_roster where id = p_roster;
  if r.id is null or not public.is_mess_member(r.mess_id) then
    raise exception 'not found' using hint = 'NOT_FOUND';
  end if;
  if r.user_id <> auth.uid() and not public.is_mess_manager(r.mess_id) then
    raise exception 'not your duty' using hint = 'NOT_ALLOWED';
  end if;
  update public.duty_roster
     set done_at = case when p_done then now() end,
         done_by = case when p_done then auth.uid() end
   where id = p_roster;
end $$;

create or replace function public.request_duty_swap(p_roster uuid, p_to uuid,
  p_target_roster uuid default null, p_message text default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare r public.duty_roster%rowtype; v_id uuid;
begin
  select * into r from public.duty_roster where id = p_roster;
  if r.id is null or r.user_id <> auth.uid() then
    raise exception 'you can only swap your own duty' using hint = 'NOT_ALLOWED';
  end if;
  if not exists (select 1 from public.mess_members where mess_id = r.mess_id and user_id = p_to and left_at is null) then
    raise exception 'not a member' using hint = 'NOT_MEMBER';
  end if;
  insert into public.duty_swaps (mess_id, roster_id, requested_by, requested_to, target_roster_id, message)
  values (r.mess_id, p_roster, auth.uid(), p_to, p_target_roster, p_message)
  returning id into v_id;
  return v_id;
end $$;

create or replace function public.respond_duty_swap(p_swap uuid, p_accept boolean)
returns void language plpgsql security definer set search_path = '' as $$
declare s public.duty_swaps%rowtype;
begin
  select * into s from public.duty_swaps where id = p_swap for update;
  if s.id is null or s.status <> 'pending' then
    raise exception 'request not pending' using hint = 'NOT_PENDING';
  end if;
  if s.requested_to <> auth.uid() and not (s.requested_by = auth.uid() and not p_accept) then
    raise exception 'not allowed' using hint = 'NOT_ALLOWED';
  end if;
  if p_accept then
    update public.duty_roster set user_id = s.requested_to where id = s.roster_id;
    if s.target_roster_id is not null then
      update public.duty_roster set user_id = s.requested_by where id = s.target_roster_id;
    end if;
  end if;
  update public.duty_swaps
     set status = case when p_accept then 'accepted'::public.swap_status
                       when s.requested_by = auth.uid() then 'cancelled'::public.swap_status
                       else 'rejected'::public.swap_status end,
         responded_at = now()
   where id = p_swap;
end $$;

-- ---------------------------------------------------------------------
-- chat
-- ---------------------------------------------------------------------
create or replace function public.mark_chat_read(p_mess uuid, p_seen boolean default true)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_mess_member(p_mess) then
    raise exception 'not a member' using hint = 'NOT_MEMBER';
  end if;
  insert into public.chat_read_state (mess_id, user_id, last_delivered_at, last_seen_at)
  values (p_mess, auth.uid(), now(), case when p_seen then now() end)
  on conflict (mess_id, user_id) do update
    set last_delivered_at = now(),
        last_seen_at = case when p_seen then now() else public.chat_read_state.last_seen_at end;
end $$;

-- ---------------------------------------------------------------------
-- reports
-- ---------------------------------------------------------------------
create or replace function public.report_content(p_target_type text, p_target_id uuid,
  p_reason text, p_details text default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_user uuid := public._require_auth();
  v_mess uuid;
  v_snap jsonb;
  v_id uuid;
begin
  case p_target_type
    when 'message'        then select mess_id, to_jsonb(x) into v_mess, v_snap from public.chat_messages x where id = p_target_id;
    when 'meal'           then select mess_id, to_jsonb(x) into v_mess, v_snap from public.meals x where id = p_target_id;
    when 'bazar'          then select mess_id, to_jsonb(x) into v_mess, v_snap from public.bazar_entries x where id = p_target_id;
    when 'deposit'        then select mess_id, to_jsonb(x) into v_mess, v_snap from public.deposits x where id = p_target_id;
    when 'shared_expense' then select mess_id, to_jsonb(x) into v_mess, v_snap from public.shared_expenses x where id = p_target_id;
    else raise exception 'bad target' using hint = 'BAD_TARGET';
  end case;
  if v_mess is null or not public.is_mess_member(v_mess) then
    raise exception 'not found' using hint = 'NOT_FOUND';
  end if;
  insert into public.reports (reporter_id, mess_id, target_type, target_id, reason, details, snapshot)
  values (v_user, v_mess, p_target_type, p_target_id, p_reason, p_details, v_snap)
  on conflict (reporter_id, target_type, target_id) do update
    set reason = excluded.reason, details = excluded.details, status = 'open'
  returning id into v_id;
  return v_id;
end $$;

-- ---------------------------------------------------------------------
-- support tickets & manager<->admin chat (user side)
-- ---------------------------------------------------------------------
create or replace function public.open_ticket(p_category public.ticket_category, p_subject text,
  p_body text, p_image_url text default null, p_app_version text default null, p_device text default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_id uuid; v_user uuid := public._require_auth();
begin
  insert into public.support_tickets (user_id, mess_id, category, subject, app_version, device)
  values (v_user, public.my_mess_id(), p_category, trim(p_subject), p_app_version, p_device)
  returning id into v_id;
  insert into public.ticket_messages (ticket_id, sender_id, body, image_url)
  values (v_id, v_user, p_body, p_image_url);
  return v_id;
end $$;

create or replace function public.close_ticket(p_ticket uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  update public.support_tickets set status = 'closed', closed_at = now()
  where id = p_ticket and (user_id = auth.uid() or public.has_permission('tickets'));
  if not found then
    raise exception 'not found' using hint = 'NOT_FOUND';
  end if;
end $$;

-- manager gets (or starts) their single conversation with the admin team
create or replace function public.my_admin_conversation()
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_user uuid := public._require_auth(); v_mess uuid := public.my_mess_id(); v_id uuid;
begin
  if v_mess is null or not public.is_mess_manager(v_mess) then
    raise exception 'only managers can message the admin team' using hint = 'NOT_MANAGER';
  end if;
  insert into public.admin_conversations (manager_id, mess_id) values (v_user, v_mess)
  on conflict (manager_id) do update set mess_id = excluded.mess_id
  returning id into v_id;
  return v_id;
end $$;

create or replace function public.mark_admin_conversation_read(p_conversation uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare c public.admin_conversations%rowtype;
begin
  select * into c from public.admin_conversations where id = p_conversation;
  if c.manager_id = auth.uid() then
    update public.admin_conversations set unread_for_manager = 0 where id = c.id;
    update public.admin_messages set seen_at = now() where conversation_id = c.id and is_admin and seen_at is null;
  elsif public.has_permission('manager_messages') then
    update public.admin_conversations set unread_for_admin = 0 where id = c.id;
    update public.admin_messages set seen_at = now() where conversation_id = c.id and not is_admin and seen_at is null;
  else
    raise exception 'not allowed' using hint = 'NOT_ALLOWED';
  end if;
end $$;

-- ---------------------------------------------------------------------
-- account deletion (30-day grace)
-- ---------------------------------------------------------------------
create or replace function public.request_account_deletion()
returns timestamptz language plpgsql security definer set search_path = '' as $$
declare v_user uuid := public._require_auth(); v_mess uuid := public.my_mess_id(); v_when timestamptz;
begin
  if v_mess is not null and public._is_sole_manager(v_user, v_mess) then
    raise exception 'make someone else manager first' using hint = 'SOLE_MANAGER';
  end if;
  insert into public.deletion_requests (user_id) values (v_user)
  on conflict (user_id) do update set requested_at = now(), purge_after = now() + interval '30 days'
  returning purge_after into v_when;
  return v_when;
end $$;

-- called by the app after a successful login while a request is pending
create or replace function public.cancel_account_deletion()
returns void language plpgsql security definer set search_path = '' as $$
begin
  delete from public.deletion_requests where user_id = auth.uid();
end $$;

-- run by cron / service role only: anonymise and delete accounts past their grace period
create or replace function public.purge_due_accounts()
returns int language plpgsql security definer set search_path = '' as $$
declare r record; n int := 0;
begin
  for r in
    select user_id from public.deletion_requests
    where purge_after <= now() or approved_by is not null
  loop
    update public.mess_members set left_at = coalesce(left_at, now()), room = null where user_id = r.user_id;
    update public.chat_messages set body = null, media_url = null, deleted_at = coalesce(deleted_at, now())
     where sender_id = r.user_id;
    delete from public.device_tokens where user_id = r.user_id;
    delete from public.notifications where user_id = r.user_id;
    delete from public.admins where user_id = r.user_id;
    update public.profiles
       set full_name = 'সাবেক সদস্য', avatar_url = null, phone = null, deleted_at = now()
     where id = r.user_id;
    delete from public.deletion_requests where user_id = r.user_id;
    delete from auth.users where id = r.user_id;
    n := n + 1;
  end loop;
  return n;
end $$;
