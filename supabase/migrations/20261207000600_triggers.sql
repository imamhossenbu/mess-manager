-- =====================================================================
-- 0600 triggers: activity log, notifications, ticket/chat bookkeeping
--   Push: a Database Webhook on INSERT into public.notifications calls
--   the `send-push` Edge Function (FCM). Configured outside SQL.
-- =====================================================================

-- ---------- activity log ----------
create or replace function public.log_activity()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  v_new jsonb := case when tg_op <> 'DELETE' then to_jsonb(new) end;
  v_old jsonb := case when tg_op <> 'INSERT' then to_jsonb(old) end;
  v_row jsonb := coalesce(v_new, v_old);
begin
  if tg_op = 'UPDATE' and (v_new - 'updated_at' - 'updated_by') = (v_old - 'updated_at' - 'updated_by') then
    return null;    -- nothing meaningful changed
  end if;
  insert into public.activity_log (mess_id, actor_id, table_name, row_id, action, old_data, new_data)
  values ((v_row ->> 'mess_id')::uuid, auth.uid(), tg_table_name,
          (v_row ->> 'id')::uuid, lower(tg_op), v_old, v_new);
  return null;
end $$;

do $$
declare t text;
begin
  foreach t in array array['meals', 'bazar_entries', 'deposits', 'shared_expenses', 'months',
                           'notices', 'mess_members', 'duty_types', 'messes'] loop
    execute format('create trigger %1$s_activity after insert or update or delete on public.%1$s
                    for each row execute function public.log_activity()', t);
  end loop;
end $$;

-- messes has no mess_id column: log its own id as mess_id
create or replace function public.log_activity_messes_fix()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.table_name = 'messes' and new.mess_id is null then
    new.mess_id := new.row_id;
  end if;
  return new;
end $$;
create trigger activity_log_messes_fix before insert on public.activity_log
  for each row execute function public.log_activity_messes_fix();

-- ---------- notification helpers ----------
-- notify every active member of a mess (optionally except one user)
create or replace function public.notify_mess(p_mess uuid, p_except uuid, p_type text,
  p_title text, p_body text, p_data jsonb default '{}', p_managers_only boolean default false)
returns void language sql security definer set search_path = '' as $$
  insert into public.notifications (user_id, mess_id, type, title, body, data)
  select m.user_id, p_mess, p_type, p_title, p_body, p_data
  from public.mess_members m
  where m.mess_id = p_mess and m.left_at is null
    and (p_except is null or m.user_id <> p_except)
    and (not p_managers_only or m.role = 'manager')
$$;

create or replace function public._name(p_user uuid)
returns text language sql stable security definer set search_path = '' as $$
  select coalesce((select full_name from public.profiles where id = p_user), 'কেউ')
$$;

create or replace function public._bn_num(p numeric)
returns text language sql immutable set search_path = '' as $$
  select translate(trim(to_char(p, 'FM999,999,990.##')), '0123456789', '০১২৩৪৫৬৭৮৯')
$$;

-- new notice -> everyone (if push requested)
create or replace function public.on_notice_insert()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.push then
    perform public.notify_mess(new.mess_id, new.author_id, 'notice',
      case when new.category = 'urgent' then 'জরুরি notice: ' else 'নতুন notice: ' end || new.title,
      left(new.body, 140), jsonb_build_object('notice_id', new.id));
  end if;
  return null;
end $$;
create trigger notices_notify after insert on public.notices
  for each row execute function public.on_notice_insert();

-- new bazar -> everyone (meal rate changed)
create or replace function public.on_bazar_insert()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_rate numeric;
begin
  select meal_rate into v_rate from public.month_totals(new.month_id);
  perform public.notify_mess(new.mess_id, auth.uid(), 'bazar',
    public._name(new.shopper_id) || ' বাজার করেছে ৳' || public._bn_num(new.amount),
    'Meal rate এখন ৳' || public._bn_num(round(coalesce(v_rate, 0), 2)),
    jsonb_build_object('bazar_id', new.id, 'month_id', new.month_id));
  return null;
end $$;
create trigger bazar_notify after insert on public.bazar_entries
  for each row execute function public.on_bazar_insert();

-- deposit -> the depositor
create or replace function public.on_deposit_insert()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.user_id is distinct from auth.uid() then
    insert into public.notifications (user_id, mess_id, type, title, body, data)
    values (new.user_id, new.mess_id, 'deposit',
      case new.ledger when 'meal' then 'Meal-এর খাতায়' else 'Shared খাতায়' end || ' ৳' || public._bn_num(new.amount) || ' জমা হয়েছে',
      null, jsonb_build_object('deposit_id', new.id, 'ledger', new.ledger));
  end if;
  return null;
end $$;
create trigger deposits_notify after insert on public.deposits
  for each row execute function public.on_deposit_insert();

-- objection -> managers
create or replace function public.on_comment_insert()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.is_objection then
    perform public.notify_mess(new.mess_id, new.author_id, 'objection',
      public._name(new.author_id) || ' আপত্তি জানিয়েছে', left(new.body, 140),
      jsonb_build_object('entry_type', new.entry_type, 'entry_id', new.entry_id, 'comment_id', new.id), true);
  end if;
  return null;
end $$;
create trigger entry_comments_notify after insert on public.entry_comments
  for each row execute function public.on_comment_insert();

-- chat mention -> mentioned user ; @সবাই -> everyone
create or replace function public.on_mention_insert()
returns trigger language plpgsql security definer set search_path = '' as $$
declare m public.chat_messages%rowtype;
begin
  select * into m from public.chat_messages where id = new.message_id;
  if new.user_id is distinct from m.sender_id then
    insert into public.notifications (user_id, mess_id, type, title, body, data)
    values (new.user_id, m.mess_id, 'mention', public._name(m.sender_id) || ' আপনাকে mention করেছে',
            left(m.body, 140), jsonb_build_object('message_id', m.id));
  end if;
  return null;
end $$;
create trigger chat_mentions_notify after insert on public.chat_mentions
  for each row execute function public.on_mention_insert();

create or replace function public.on_chat_insert()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.mention_all then
    perform public.notify_mess(new.mess_id, new.sender_id, 'mention',
      public._name(new.sender_id) || ' সবাইকে mention করেছে', left(new.body, 140),
      jsonb_build_object('message_id', new.id));
  end if;
  return null;
end $$;
create trigger chat_messages_notify after insert on public.chat_messages
  for each row execute function public.on_chat_insert();

-- duty swap request / answer
create or replace function public.on_swap_change()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'INSERT' then
    insert into public.notifications (user_id, mess_id, type, title, body, data)
    values (new.requested_to, new.mess_id, 'duty_swap', public._name(new.requested_by) || ' duty বদলাতে চায়',
            new.message, jsonb_build_object('swap_id', new.id));
  elsif new.status <> old.status and new.status in ('accepted', 'rejected') then
    insert into public.notifications (user_id, mess_id, type, title, body, data)
    values (new.requested_by, new.mess_id, 'duty_swap',
            public._name(new.requested_to) || case when new.status = 'accepted' then ' duty বদলাতে রাজি হয়েছে' else ' duty বদলাতে রাজি হয়নি' end,
            null, jsonb_build_object('swap_id', new.id));
  end if;
  return null;
end $$;
create trigger duty_swaps_notify after insert or update on public.duty_swaps
  for each row execute function public.on_swap_change();

-- ---------- support ticket bookkeeping ----------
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
    insert into public.notifications (user_id, type, title, body, data)
    values (t.user_id, 'ticket_reply', 'Support টিম উত্তর দিয়েছে: ' || t.subject, left(new.body, 140),
            jsonb_build_object('ticket_id', t.id));
  else
    update public.support_tickets set status = 'open', closed_at = null where id = t.id;
  end if;
  return null;
end $$;
create trigger ticket_messages_after after insert on public.ticket_messages
  for each row execute function public.on_ticket_message();

-- ---------- manager<->admin chat bookkeeping ----------
create or replace function public.on_admin_message()
returns trigger language plpgsql security definer set search_path = '' as $$
declare c public.admin_conversations%rowtype;
begin
  select * into c from public.admin_conversations where id = new.conversation_id;
  if new.is_admin then
    update public.admin_conversations
       set last_message_at = new.created_at, unread_for_manager = unread_for_manager + 1
     where id = c.id;
    insert into public.notifications (user_id, mess_id, type, title, body, data)
    values (c.manager_id, c.mess_id, 'admin_message', 'Admin টিম: নতুন message', left(new.body, 140),
            jsonb_build_object('conversation_id', c.id));
  else
    update public.admin_conversations
       set last_message_at = new.created_at, unread_for_admin = unread_for_admin + 1
     where id = c.id;
  end if;
  return null;
end $$;
create trigger admin_messages_after after insert on public.admin_messages
  for each row execute function public.on_admin_message();
