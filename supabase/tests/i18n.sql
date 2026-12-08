-- English copies of system text: notifications.title_en / body_en and system chat lines' body_en.
-- Runs inside one transaction and rolls back. Nothing is kept. Checks only its own rows.
--   scripts/db-test.sh
\set ON_ERROR_STOP 1
begin;

-- helpers (same as smoke.sql) -------------------------------------------
create function pg_temp.as_user(p uuid) returns void language plpgsql as $$
begin
  execute 'reset role';
  perform set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
end $$;
create function pg_temp.as_admin_db() returns void language plpgsql as $$
begin execute 'reset role'; perform set_config('request.jwt.claims', '', true); end $$;
create function pg_temp.ok(cond boolean, label text) returns void language plpgsql as $$
begin
  if cond is distinct from true then raise exception 'FAIL: %', label; end if;
  raise notice 'ok  %', label;
end $$;
-- a notification with exactly this Bangla title/body and this English title/body
create function pg_temp.has_n(p_user uuid, p_type text, p_title text, p_body text, p_title_en text, p_body_en text)
returns boolean language sql as $$
  select exists (select 1 from public.notifications
                 where user_id = p_user and type = p_type
                   and title = p_title and body is not distinct from p_body
                   and title_en = p_title_en and body_en is not distinct from p_body_en)
$$;
-- a system chat line with exactly this Bangla and English text
create function pg_temp.has_line(p_mess uuid, p_body text, p_body_en text)
returns boolean language sql as $$
  select exists (select 1 from public.chat_messages
                 where mess_id = p_mess and type = 'system' and body = p_body and body_en = p_body_en)
$$;
grant execute on all functions in schema pg_temp to authenticated;

-- users: English names, so nothing Bangla may appear in English text; one Bangla name for chat lines
insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, created_at, updated_at) values
  ('00000000-0000-0000-0000-0000000001a1', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'i18n-a@test.local', '{"full_name":"Rakib"}',  now(), now()),
  ('00000000-0000-0000-0000-0000000001a2', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'i18n-b@test.local', '{"full_name":"Sakib"}',  now(), now()),
  ('00000000-0000-0000-0000-0000000001a3', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'i18n-c@test.local', '{"full_name":"তানভীর"}', now(), now()),
  ('00000000-0000-0000-0000-0000000001a4', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'i18n-d@test.local', '{"full_name":"Support"}', now(), now());

-- mess: A creates, B and C join ---------------------------------------------
select pg_temp.as_user('00000000-0000-0000-0000-0000000001a1');
create temp table ctx as select public.create_mess('i18n mess') as mess;
grant select on ctx to authenticated;
select pg_temp.as_admin_db();
create temp table code as select invite_code from public.messes where id = (select mess from ctx);
grant select on code to authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000001a2');
select public.join_mess((select invite_code from code));
select pg_temp.as_user('00000000-0000-0000-0000-0000000001a3');
select public.join_mess((select invite_code from code));

select pg_temp.as_admin_db();
select pg_temp.ok(pg_temp.has_line((select mess from ctx), 'Sakib mess-এ যোগ দিয়েছে', 'Sakib joined the mess'), 'join line in both languages');
select pg_temp.ok(pg_temp.has_line((select mess from ctx), 'তানভীর mess-এ যোগ দিয়েছে', 'তানভীর joined the mess'), 'join line keeps the stored name');

-- bazar, deposit -------------------------------------------------------------
select pg_temp.as_user('00000000-0000-0000-0000-0000000001a1');
insert into public.bazar_entries (mess_id, date, shopper_id, amount, items)
values ((select mess from ctx), public.today_bd(), '00000000-0000-0000-0000-0000000001a2', 500, 'rice');
create temp table bz as select id from public.bazar_entries where mess_id = (select mess from ctx);
grant select on bz to authenticated;
insert into public.deposits (mess_id, user_id, ledger, amount, date) values
  ((select mess from ctx), '00000000-0000-0000-0000-0000000001a2', 'meal', 500, public.today_bd()),
  ((select mess from ctx), '00000000-0000-0000-0000-0000000001a2', 'shared', 1250, public.today_bd());

select pg_temp.as_admin_db();
select pg_temp.ok(exists (select 1 from public.notifications
                          where user_id = '00000000-0000-0000-0000-0000000001a2' and type = 'bazar'
                            and title = 'Sakib বাজার করেছে ৳৫০০' and title_en = 'Sakib shopped for ৳500'
                            and body like 'Meal rate এখন ৳%'
                            and body_en = translate(replace(body, 'এখন', 'is now'), '০১২৩৪৫৬৭৮৯', '0123456789')),
                  'bazar: Bangla as before, English with Latin digits');
select pg_temp.ok(pg_temp.has_n('00000000-0000-0000-0000-0000000001a2', 'deposit', 'Meal-এর খাতায় ৳৫০০ জমা হয়েছে', null, '৳500 added to Meal ledger', null),
                  'deposit to meal ledger');
select pg_temp.ok(pg_temp.has_n('00000000-0000-0000-0000-0000000001a2', 'deposit', 'Shared খাতায় ৳১,২৫০ জমা হয়েছে', null, '৳1,250 added to Shared ledger', null),
                  'deposit to shared ledger, grouped like _bn_num');
select pg_temp.ok(public._en_num(1234567.5) = translate(public._bn_num(1234567.5), '০১২৩৪৫৬৭৮৯', '0123456789'), '_en_num = _bn_num with Latin digits');

-- notices --------------------------------------------------------------------
select pg_temp.as_user('00000000-0000-0000-0000-0000000001a1');
insert into public.notices (mess_id, author_id, category, title, body, push) values
  ((select mess from ctx), '00000000-0000-0000-0000-0000000001a1', 'urgent', 'Rent', 'Pay by the 10th', true),
  ((select mess from ctx), '00000000-0000-0000-0000-0000000001a1', 'general', 'Water', null, true),
  ((select mess from ctx), '00000000-0000-0000-0000-0000000001a1', 'general', 'Quiet', 'no push', false);
select pg_temp.as_admin_db();
select pg_temp.ok(pg_temp.has_n('00000000-0000-0000-0000-0000000001a2', 'notice', 'জরুরি notice: Rent', 'Pay by the 10th', 'Urgent notice: Rent', 'Pay by the 10th'), 'urgent notice');
select pg_temp.ok(pg_temp.has_n('00000000-0000-0000-0000-0000000001a2', 'notice', 'নতুন notice: Water', null, 'New notice: Water', null), 'plain notice');
select pg_temp.ok(not exists (select 1 from public.notifications where mess_id = (select mess from ctx) and title like '%Quiet'), 'notice without push sends nothing');

-- poll -------------------------------------------------------------------------
select pg_temp.as_user('00000000-0000-0000-0000-0000000001a1');
select public.create_poll((select mess from ctx), ' Friday menu? ', array['Biryani', 'Khichuri']);
select pg_temp.as_admin_db();
select pg_temp.ok(pg_temp.has_n('00000000-0000-0000-0000-0000000001a2', 'poll', 'নতুন poll: Friday menu?', 'Rakib ভোট চাইছে', 'New poll: Friday menu?', 'Rakib wants your vote'), 'new poll');

-- mentions -----------------------------------------------------------------------
select pg_temp.as_user('00000000-0000-0000-0000-0000000001a2');
insert into public.chat_messages (mess_id, sender_id, body) values ((select mess from ctx), '00000000-0000-0000-0000-0000000001a2', '@Rakib guests tonight');
insert into public.chat_mentions (message_id, user_id) select id, '00000000-0000-0000-0000-0000000001a1' from public.chat_messages where body = '@Rakib guests tonight';
insert into public.chat_messages (mess_id, sender_id, body, mention_all) values ((select mess from ctx), '00000000-0000-0000-0000-0000000001a2', '@all water is off', true);
select pg_temp.as_admin_db();
select pg_temp.ok(pg_temp.has_n('00000000-0000-0000-0000-0000000001a1', 'mention', 'Sakib আপনাকে mention করেছে', '@Rakib guests tonight', 'Sakib mentioned you', '@Rakib guests tonight'), 'mention');
select pg_temp.ok(pg_temp.has_n('00000000-0000-0000-0000-0000000001a1', 'mention', 'Sakib সবাইকে mention করেছে', '@all water is off', 'Sakib mentioned everyone', '@all water is off'), 'mention all');

-- duty: swap request / accept / reject, daily reminder ---------------------------------
select pg_temp.as_user('00000000-0000-0000-0000-0000000001a1');
insert into public.duty_types (mess_id, name, rotation, start_date)
values ((select mess from ctx), 'Cooking', array['00000000-0000-0000-0000-0000000001a1', '00000000-0000-0000-0000-0000000001a2']::uuid[], public.today_bd());
select public.extend_duty_rosters((select mess from ctx));
create temp table dr as select id, date from public.duty_roster where mess_id = (select mess from ctx);
grant select on dr to authenticated;
select public.request_duty_swap((select id from dr where date = public.today_bd() + 2), '00000000-0000-0000-0000-0000000001a2', null, 'exam that day');
select public.request_duty_swap((select id from dr where date = public.today_bd() + 4), '00000000-0000-0000-0000-0000000001a2', null, 'trip');
select pg_temp.as_user('00000000-0000-0000-0000-0000000001a2');
select public.respond_duty_swap((select id from public.duty_swaps where message = 'exam that day'), true);
select public.respond_duty_swap((select id from public.duty_swaps where message = 'trip'), false);
select pg_temp.as_admin_db();
select pg_temp.ok(pg_temp.has_n('00000000-0000-0000-0000-0000000001a2', 'duty_swap', 'Rakib duty বদলাতে চায়', 'exam that day', 'Rakib wants to swap duty', 'exam that day'), 'swap request');
select pg_temp.ok(pg_temp.has_n('00000000-0000-0000-0000-0000000001a1', 'duty_swap', 'Sakib duty বদলাতে রাজি হয়েছে', null, 'Sakib agreed to swap duty', null), 'swap accepted');
select pg_temp.ok(pg_temp.has_n('00000000-0000-0000-0000-0000000001a1', 'duty_swap', 'Sakib duty বদলাতে রাজি হয়নি', null, 'Sakib declined to swap duty', null), 'swap declined');
select public.send_duty_reminders();
select pg_temp.ok(pg_temp.has_n('00000000-0000-0000-0000-0000000001a1', 'duty', 'আজ আপনার পালা: Cooking', 'কাজ শেষ হলে Duty Roster-এ "হয়ে গেছে" দিন',
                                'Your turn today: Cooking', 'When it is done, mark it "Done" in Duty Roster'), 'daily duty reminder');

-- comments, objection, resolved -----------------------------------------------------
select pg_temp.as_user('00000000-0000-0000-0000-0000000001a1');
insert into public.entry_comments (mess_id, entry_type, entry_id, author_id, body)
values ((select mess from ctx), 'bazar', (select id from bz), '00000000-0000-0000-0000-0000000001a1', 'how many kg?');
select pg_temp.as_user('00000000-0000-0000-0000-0000000001a2');
insert into public.entry_comments (mess_id, entry_type, entry_id, author_id, body, is_objection)
values ((select mess from ctx), 'bazar', (select id from bz), '00000000-0000-0000-0000-0000000001a2', 'price is wrong', true);
select pg_temp.as_user('00000000-0000-0000-0000-0000000001a1');
update public.entry_comments set resolved_at = now() where body = 'price is wrong';
select pg_temp.as_admin_db();
select pg_temp.ok(pg_temp.has_n('00000000-0000-0000-0000-0000000001a2', 'comment', 'Rakib comment করেছে', 'how many kg?', 'Rakib commented', 'how many kg?'), 'comment');
select pg_temp.ok(pg_temp.has_n('00000000-0000-0000-0000-0000000001a1', 'objection', 'Sakib আপত্তি জানিয়েছে', 'price is wrong', 'Sakib raised an objection', 'price is wrong'), 'objection');
select pg_temp.ok(pg_temp.has_n('00000000-0000-0000-0000-0000000001a2', 'objection_resolved', 'আপনার আপত্তির সমাধান হয়েছে', 'Rakib সমাধান হয়েছে বলে চিহ্ন দিয়েছে',
                                'Your objection was resolved', 'Rakib marked it resolved'), 'objection resolved');

-- support ticket reply, admin message ------------------------------------------------
select pg_temp.as_user('00000000-0000-0000-0000-0000000001a2');
select public.open_ticket('app', 'Login issue', 'cannot sign in', null, '1.0.0', 'Android 14');
select pg_temp.as_user('00000000-0000-0000-0000-0000000001a1');
create temp table conv as select public.my_admin_conversation() as id;
select pg_temp.as_admin_db();
insert into public.ticket_messages (ticket_id, sender_id, is_admin, body)
select id, '00000000-0000-0000-0000-0000000001a4', true, 'fixed now' from public.support_tickets where user_id = '00000000-0000-0000-0000-0000000001a2';
insert into public.admin_messages (conversation_id, sender_id, is_admin, body)
values ((select id from conv), '00000000-0000-0000-0000-0000000001a4', true, 'please check');
select pg_temp.ok(pg_temp.has_n('00000000-0000-0000-0000-0000000001a2', 'ticket_reply', 'Support টিম উত্তর দিয়েছে: Login issue', 'fixed now', 'Support team replied: Login issue', 'fixed now'), 'ticket reply');
select pg_temp.ok(pg_temp.has_n('00000000-0000-0000-0000-0000000001a1', 'admin_message', 'Admin টিম: নতুন message', 'please check', 'Admin team: new message', 'please check'), 'admin message');

-- every system notification of these users has English, without Bangla digits or letters (৳ is allowed)
select pg_temp.ok((select count(*) from public.notifications
                   where user_id::text like '00000000-0000-0000-0000-0000000001a_') >= 17, 'all cases produced notifications');
select pg_temp.ok(not exists (select 1 from public.notifications
                              where user_id::text like '00000000-0000-0000-0000-0000000001a_'
                                and (title_en is null or replace(title_en, '৳', '') ~ '[ঀ-৿]' or replace(coalesce(body_en, ''), '৳', '') ~ '[ঀ-৿]'
                                     or (body is null) <> (body_en is null))),
                  'no notification without English, none with Bangla in English');

-- broadcast: admin text as written, no English copy -------------------------------------
insert into public.broadcasts (title, body, target, mess_ids) values ('ঈদ মোবারক', 'ছুটি', 'messes', array[(select mess from ctx)]);
select public._deliver_broadcast((select id from public.broadcasts where title = 'ঈদ মোবারক' and mess_ids = array[(select mess from ctx)]));
select pg_temp.ok((select count(*) from public.notifications where type = 'broadcast' and mess_id = (select mess from ctx)) = 3
                  and not exists (select 1 from public.notifications where type = 'broadcast' and mess_id = (select mess from ctx)
                                  and (title_en is not null or body_en is not null)), 'broadcast has no English copy');

-- the app can read the new columns ------------------------------------------------------
select pg_temp.as_user('00000000-0000-0000-0000-0000000001a2');
select pg_temp.ok((select count(*) from (select title_en, body_en from public.notifications) n) > 0, 'member reads title_en, body_en of own notifications');
select pg_temp.ok((select count(*) from (select body_en from public.chat_messages where type = 'system' and body_en is not null) c) > 0, 'member reads body_en of system chat lines');

-- role change, removal, leaving -----------------------------------------------------------
select pg_temp.as_user('00000000-0000-0000-0000-0000000001a1');
select public.set_member_role((select mess from ctx), '00000000-0000-0000-0000-0000000001a3', 'manager');
select public.set_member_role((select mess from ctx), '00000000-0000-0000-0000-0000000001a3', 'member');
select public.remove_member((select mess from ctx), '00000000-0000-0000-0000-0000000001a3');
select pg_temp.as_user('00000000-0000-0000-0000-0000000001a2');
select public.leave_mess();
select pg_temp.as_admin_db();
select pg_temp.ok(pg_temp.has_line((select mess from ctx), 'তানভীর এখন manager', 'তানভীর is now a manager'), 'made manager');
select pg_temp.ok(pg_temp.has_line((select mess from ctx), 'তানভীর এখন আর manager নয়', 'তানভীর is no longer a manager'), 'no longer manager');
select pg_temp.ok(pg_temp.has_line((select mess from ctx), 'তানভীর-কে mess থেকে সরানো হয়েছে', 'তানভীর was removed from the mess'), 'removed');
select pg_temp.ok(pg_temp.has_line((select mess from ctx), 'Sakib mess ছেড়ে গেছে', 'Sakib left the mess'), 'left');
select pg_temp.ok(not exists (select 1 from public.chat_messages where mess_id = (select mess from ctx) and type = 'system'
                              and (body_en is null or replace(body_en, 'তানভীর', '') ~ '[ঀ-৿]')),
                  'every system line has English; only the name may be Bangla');
select pg_temp.ok(not exists (select 1 from public.chat_messages where mess_id = (select mess from ctx) and type <> 'system' and body_en is not null),
                  'typed chat messages get no English copy');

\echo ALL I18N TESTS PASSED
rollback;
