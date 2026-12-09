-- Smoke test: runs inside one transaction and rolls back. Nothing is kept.
--   scripts/db-test.sh
\set ON_ERROR_STOP 1
begin;

-- helpers --------------------------------------------------------------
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
-- expect an error whose hint or message matches
create function pg_temp.fails(sql text, expect text, label text) returns void language plpgsql as $$
declare h text; m text;
begin
  begin
    execute sql;
  exception when others then
    get stacked diagnostics h = pg_exception_hint, m = message_text;
    if coalesce(h, '') ilike '%' || expect || '%' or m ilike '%' || expect || '%' then
      raise notice 'ok  % (blocked: %)', label, coalesce(nullif(h, ''), m);
      return;
    end if;
    raise exception 'FAIL: % - wrong error: % / %', label, h, m;
  end;
  raise exception 'FAIL: % - expected an error', label;
end $$;
grant execute on all functions in schema pg_temp to authenticated;

-- users -----------------------------------------------------------------
insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, created_at, updated_at) values
  ('00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'rakib@test.local',  '{"full_name":"রাকিব"}',  now(), now()),
  ('00000000-0000-0000-0000-00000000000b', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'sakib@test.local',  '{"full_name":"সাকিব"}',  now(), now()),
  ('00000000-0000-0000-0000-00000000000c', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'tanvir@test.local', '{"full_name":"তানভীর"}', now(), now()),
  ('00000000-0000-0000-0000-00000000000d', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'outsider@test.local', '{"full_name":"বাইরের"}', now(), now());

select pg_temp.ok((select count(*) from public.profiles where id::text like '00000000-0000-0000-0000-00000000000_') = 4, 'profiles auto-created');

-- mess: A creates, B & C join --------------------------------------------
select pg_temp.as_user('00000000-0000-0000-0000-00000000000a');
create temp table ctx as select public.create_mess('বন্ধু মেস', 'মিরপুর', '১') as mess;
grant select on ctx to authenticated;
select pg_temp.ok(public.is_mess_manager((select mess from ctx)), 'creator is manager');

select pg_temp.as_admin_db();
create temp table code as select invite_code from public.messes where id = (select mess from ctx);
grant select on code to authenticated;

select pg_temp.as_user('00000000-0000-0000-0000-00000000000b');
select public.join_mess((select invite_code from code), '২');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000c');
select public.join_mess(lower((select invite_code from code)));
select pg_temp.fails($$select public.create_mess('আরেকটা')$$, 'ALREADY_IN_MESS', 'one mess per user');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
select pg_temp.fails($$select public.join_mess('XXXXXX')$$, 'INVALID_CODE', 'bad invite code');

-- member cannot write ledger ---------------------------------------------
select pg_temp.as_user('00000000-0000-0000-0000-00000000000b');
select pg_temp.fails(format($$insert into public.bazar_entries (mess_id, date, shopper_id, amount) values (%L, '2026-12-05', %L, 500)$$,
  (select mess from ctx), '00000000-0000-0000-0000-00000000000b'), 'row-level security', 'member cannot add bazar');
select pg_temp.fails(format($$select public.upsert_meal(%L, %L, '2026-12-05', 1, 1, 1)$$,
  (select mess from ctx), '00000000-0000-0000-0000-00000000000b'), 'NOT_MANAGER', 'member cannot add meals');
select pg_temp.ok((select count(*) from public.profiles) = 3, 'member sees only mess-mates');

-- manager writes ---------------------------------------------------------
select pg_temp.as_user('00000000-0000-0000-0000-00000000000a');
insert into public.bazar_entries (mess_id, date, shopper_id, amount, items)
values ((select mess from ctx), '2026-12-02', '00000000-0000-0000-0000-00000000000b', 900, 'চাল, ডাল'),
       ((select mess from ctx), '2026-12-03', '00000000-0000-0000-0000-00000000000c', 300, 'মাছ');
select public.upsert_meal((select mess from ctx), '00000000-0000-0000-0000-00000000000a', '2026-12-02', 1, 1, 1);
select public.upsert_meal((select mess from ctx), '00000000-0000-0000-0000-00000000000b', '2026-12-02', 1, 1, 1, 1);
select public.upsert_meal((select mess from ctx), '00000000-0000-0000-0000-00000000000c', '2026-12-02', 0, 1, 1);
select public.upsert_meal((select mess from ctx), '00000000-0000-0000-0000-00000000000c', '2026-12-02', 0, 1, 0); -- edit: C now 1 meal → total 3+4+1 = 8, rate 1200/8 = 150
insert into public.deposits (mess_id, user_id, ledger, amount, date) values
  ((select mess from ctx), '00000000-0000-0000-0000-00000000000a', 'meal', 500, '2026-12-01'),
  ((select mess from ctx), '00000000-0000-0000-0000-00000000000b', 'meal', 400, '2026-12-01'),
  ((select mess from ctx), '00000000-0000-0000-0000-00000000000a', 'shared', 1000, '2026-12-01');

-- shared: equal split (1000/3) and custom
select public.add_shared_expense((select mess from ctx), '2026-12-01', 'বিদ্যুৎ', 1000, 'equal', 'বিদ্যুৎ');
select public.add_shared_expense((select mess from ctx), '2026-12-01', 'ভাড়া', 6000, 'custom', 'ভাড়া',
  '[{"user_id":"00000000-0000-0000-0000-00000000000a","amount":3000},{"user_id":"00000000-0000-0000-0000-00000000000b","amount":2000},{"user_id":"00000000-0000-0000-0000-00000000000c","amount":1000}]');
select pg_temp.fails(format($$select public.add_shared_expense(%L, '2026-12-01', 'ভুল', 500, 'custom', null, '[{"user_id":"00000000-0000-0000-0000-00000000000a","amount":100}]')$$,
  (select mess from ctx)), 'SHARES_MISMATCH', 'custom split must add up');
set constraints all immediate;  -- run deferred share checks now
set constraints all deferred;

select pg_temp.ok((select array_agg(s.amount order by s.amount desc) from public.shared_expense_shares s
                   join public.shared_expenses e on e.id = s.expense_id where e.title = 'বিদ্যুৎ') = array[333.34, 333.33, 333.33]::numeric[],
                  'equal split 1000/3 = 333.34 + 333.33 + 333.33');
select public.add_shared_expense((select mess from ctx), '2026-12-01', 'পানি', 100.01, 'equal', 'পানি',
  '[{"user_id":"00000000-0000-0000-0000-00000000000b"},{"user_id":"00000000-0000-0000-0000-00000000000c"}]');
select pg_temp.ok((select array_agg(s.amount order by s.user_id) from public.shared_expense_shares s
                   join public.shared_expenses e on e.id = s.expense_id where e.title = 'পানি') = array[50.01, 50.00]::numeric[],
                  'equal split among chosen members only');
delete from public.shared_expenses where title = 'পানি';

-- calculations -----------------------------------------------------------
create temp table m1 as select public.get_or_create_month((select mess from ctx), '2026-12-15') as id;
grant select on m1 to authenticated;
select public.set_month_stock((select id from m1), 200, 200);

select * from public.month_totals((select id from m1));
select pg_temp.ok((select total_meals = 8 and bazar_total = 1200 and stock_in = 200 and stock_in_manual and stock_out = 200
                          and meal_cost = 1200 and meal_rate = 150
                          and meal_carry_in = 0 and meal_carry_out = 900 - 1200
                          and shared_carry_in = 0 and shared_carry_out = 1000 - 7000
                   from public.month_totals((select id from m1))), 'month totals: stock in/out, cash left, no money carry');

select full_name, meals, meal_cost, meal_deposit, meal_balance, shared_cost, shared_deposit, shared_balance
from public.member_balances((select id from m1));
select pg_temp.ok((select meal_balance = 500 - 450 and shared_balance = 1000 - 3333.34
                   from public.member_balances((select id from m1)) where full_name = 'রাকিব'), 'রাকিব balance');
select pg_temp.ok((select sum(meal_cost) = 1200 from public.member_balances((select id from m1))), 'meal costs add up to the meal cost');

-- leftover stock moves the meal rate
select public.set_month_stock((select id from m1), 200, 0);
select pg_temp.ok((select meal_cost = 1400 and meal_rate = 175 from public.month_totals((select id from m1))), 'stock in 200 + bazar 1200 - stock out 0 = 1400, rate 175');
select pg_temp.ok((select sum(meal_cost) = 1400 from public.member_balances((select id from m1))), 'member costs follow the stock');
select pg_temp.fails($$select public.set_month_stock((select id from m1), 0, 5000)$$, 'STOCK_TOO_HIGH', 'stock out cannot exceed stock in + bazar');
select pg_temp.fails($$select public.set_month_stock((select id from m1), -1, 0)$$, 'INVALID_AMOUNT', 'stock cannot be negative');
select public.set_month_stock((select id from m1), 200, 300);

-- next month: only the leftover stock carries, never money
insert into public.bazar_entries (mess_id, date, shopper_id, amount) values ((select mess from ctx), '2027-01-03', '00000000-0000-0000-0000-00000000000a', 100);
create temp table m2 as select public.get_or_create_month((select mess from ctx), '2027-01-03') as id;
grant select on m2 to authenticated;
select pg_temp.ok((select stock_in = 300 and not stock_in_manual and meal_carry_in = 0 and shared_carry_in = 0
                   from public.month_totals((select id from m2))), 'January stock_in = December stock_out; no money carry');
select public.set_month_stock((select id from m1), 200, 250);
select pg_temp.ok((select stock_in = 250 from public.month_totals((select id from m2))), 'editing December stock out changes January');
select public.set_month_stock((select id from m2), 50, 0);
select pg_temp.ok((select stock_in = 50 and stock_in_manual from public.month_totals((select id from m2))), 'January stock in typed by hand');
select public.set_month_stock((select id from m2), null, 0);
select pg_temp.ok((select stock_in = 250 and not stock_in_manual from public.month_totals((select id from m2))), 'back to the automatic stock in');

-- who paid: a member's payment becomes their meal deposit, the mess fund's does not
insert into public.bazar_entries (mess_id, date, shopper_id, amount, items, paid_by)
values ((select mess from ctx), '2027-01-05', '00000000-0000-0000-0000-00000000000c', 250, 'সদস্যের টাকায়', '00000000-0000-0000-0000-00000000000b');
select pg_temp.ok((select count(*) = 1 and sum(d.amount) = 250 from public.deposits d join public.bazar_entries b on b.id = d.bazar_id
                   where b.items = 'সদস্যের টাকায়' and d.user_id = '00000000-0000-0000-0000-00000000000b' and d.ledger = 'meal'),
                  'payer (not the shopper) gets the meal deposit');
select pg_temp.ok((select paid_by_self from public.bazar_entries where items = 'সদস্যের টাকায়'), 'paid_by_self mirrors paid_by for older apps');
select pg_temp.ok((select bazar_total = 350 and bazar_fund = 100 and bazar_members = 250 and meal_deposits = 250 and meal_carry_out = -100
                   from public.month_totals((select id from m2))), 'mess cash drops only for mess-fund bazar');
update public.bazar_entries set amount = 300 where items = 'সদস্যের টাকায়';
select pg_temp.ok((select d.amount = 300 from public.deposits d join public.bazar_entries b on b.id = d.bazar_id where b.items = 'সদস্যের টাকায়'),
                  'editing the bazar updates its deposit');
update public.bazar_entries set paid_by = '00000000-0000-0000-0000-00000000000c' where items = 'সদস্যের টাকায়';
select pg_temp.ok((select d.user_id = '00000000-0000-0000-0000-00000000000c' from public.deposits d join public.bazar_entries b on b.id = d.bazar_id
                   where b.items = 'সদস্যের টাকায়'), 'changing the payer moves the deposit');
update public.bazar_entries set paid_by = null where items = 'সদস্যের টাকায়';
select pg_temp.ok(not exists (select 1 from public.deposits d join public.bazar_entries b on b.id = d.bazar_id where b.items = 'সদস্যের টাকায়'),
                  'mess fund again: deposit removed');
select pg_temp.ok((select not paid_by_self from public.bazar_entries where items = 'সদস্যের টাকায়'), 'paid_by_self follows back');
select pg_temp.fails($$update public.bazar_entries set paid_by = '00000000-0000-0000-0000-00000000000d' where items = 'সদস্যের টাকায়'$$,
                     'NOT_MEMBER', 'payer must be a member');

-- an older app still sends paid_by_self
update public.bazar_entries set paid_by_self = true where items = 'সদস্যের টাকায়';
select pg_temp.ok((select b.paid_by = b.shopper_id and d.user_id = b.shopper_id from public.bazar_entries b join public.deposits d on d.bazar_id = b.id
                   where b.items = 'সদস্যের টাকায়'), 'old app: self-paid means the shopper paid');
update public.bazar_entries set paid_by_self = false where items = 'সদস্যের টাকায়';
select pg_temp.ok((select paid_by is null from public.bazar_entries where items = 'সদস্যের টাকায়')
                  and not exists (select 1 from public.deposits where bazar_id is not null), 'old app: unmarking clears the payer');
insert into public.bazar_entries (mess_id, date, shopper_id, amount, items, paid_by_self)
values ((select mess from ctx), '2027-01-06', '00000000-0000-0000-0000-00000000000c', 80, 'পুরনো app', true);
select pg_temp.ok((select paid_by = shopper_id from public.bazar_entries where items = 'পুরনো app'), 'old app insert with paid_by_self');
update public.bazar_entries set paid_by_self = true where items = 'সদস্যের টাকায়';
delete from public.bazar_entries where items in ('সদস্যের টাকায়', 'পুরনো app');
select pg_temp.ok(not exists (select 1 from public.deposits where bazar_id is not null), 'deleting the bazar removes the deposit');

-- members & roles ----------------------------------------------------------
select pg_temp.fails($$select public.leave_mess()$$, 'SOLE_MANAGER', 'sole manager cannot leave');
select pg_temp.fails($$select public.request_account_deletion()$$, 'SOLE_MANAGER', 'sole manager cannot delete account');
select pg_temp.fails(format($$select public.set_member_role(%L, %L, 'member')$$, (select mess from ctx), '00000000-0000-0000-0000-00000000000a'), 'LAST_MANAGER', 'cannot demote last manager');
select public.set_member_role((select mess from ctx), '00000000-0000-0000-0000-00000000000b', 'manager');
select pg_temp.ok(exists (select 1 from public.chat_messages where type = 'system' and body like '% এখন manager'), 'role change announced in chat');
select public.set_member_role((select mess from ctx), '00000000-0000-0000-0000-00000000000b', 'manager');
select pg_temp.ok((select count(*) = 1 from public.chat_messages where type = 'system' and body like '% এখন manager'), 'same role again is a no-op');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000b');
select pg_temp.ok(public.is_mess_manager((select mess from ctx)), 'promoted member is manager');
select pg_temp.fails(format($$update public.mess_members set role = 'manager' where mess_id = %L$$, (select mess from ctx)), 'permission denied', 'role column not directly writable');

-- outsider sees nothing --------------------------------------------------
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
select pg_temp.ok((select count(*) from public.messes) = 0 and (select count(*) from public.bazar_entries) = 0
                  and (select count(*) from public.chat_messages) = 0, 'outsider sees no mess data');
select pg_temp.ok((select count(*) from public.month_totals((select id from m1))) = 0, 'outsider gets no totals');

-- chat, polls, notifications -------------------------------------------------
select pg_temp.as_user('00000000-0000-0000-0000-00000000000c');
insert into public.chat_messages (mess_id, sender_id, body) values ((select mess from ctx), '00000000-0000-0000-0000-00000000000c', '@রাকিব ভাই গেস্ট আসবে');
insert into public.chat_mentions (message_id, user_id) select id, '00000000-0000-0000-0000-00000000000a' from public.chat_messages where body like '@রাকিব%';
select pg_temp.fails(format($$insert into public.chat_messages (mess_id, sender_id, type, body) values (%L, %L, 'system', 'fake')$$,
  (select mess from ctx), '00000000-0000-0000-0000-00000000000c'), 'row-level security', 'members cannot post system messages');
select pg_temp.fails(format($$insert into public.polls (mess_id, created_by, question) values (%L, %L, 'x')$$, (select mess from ctx), '00000000-0000-0000-0000-00000000000c'),
  'permission denied', 'polls are made through create_poll');
select pg_temp.fails(format($$select public.create_poll(%L, 'x', array['এক', ' এক '])$$, (select mess from ctx)), 'POLL_OPTIONS', 'poll needs two different options');
select pg_temp.fails(format($$select public.create_poll(%L, 'x', array['এক', 'দুই'], false, true, now() - interval '1 hour')$$, (select mess from ctx)), 'POLL_CLOSES', 'poll cannot close in the past');
select public.create_poll((select mess from ctx), ' শুক্রবার কী রান্না? ', array['বিরিয়ানি', '', 'তেহারি']);
select pg_temp.ok((select count(*) from public.poll_options) = 2 and (select question from public.polls) = 'শুক্রবার কী রান্না?', 'poll made with its options');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000b');
insert into public.poll_options (poll_id, label, created_by) select id, 'খিচুড়ি', '00000000-0000-0000-0000-00000000000b' from public.polls;
insert into public.poll_votes (poll_id, option_id, user_id) select poll_id, id, '00000000-0000-0000-0000-00000000000b' from public.poll_options where label = 'বিরিয়ানি';
insert into public.poll_votes (poll_id, option_id, user_id) select poll_id, id, '00000000-0000-0000-0000-00000000000b' from public.poll_options where label = 'খিচুড়ি';
select pg_temp.ok((select count(*) from public.poll_votes where user_id = '00000000-0000-0000-0000-00000000000b') = 1, 'single-choice poll keeps one vote');
select pg_temp.ok((select count(*) from public.notifications where type = 'poll' and data->>'poll_id' = (select id::text from public.polls)) = 1, 'new poll notified to the others');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
select pg_temp.fails(format($$select public.close_poll(%L)$$, (select id from public.polls)), 'NOT_FOUND', 'outsider cannot close a poll');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000b');
select public.close_poll((select id from public.polls));
select pg_temp.ok((select closes_at <= now() from public.polls), 'manager closes the poll');
select pg_temp.fails($$insert into public.poll_votes (poll_id, option_id, user_id) select poll_id, id, '00000000-0000-0000-0000-00000000000b' from public.poll_options where label = 'তেহারি'$$, 'POLL_CLOSED', 'closed poll takes no votes');
select pg_temp.fails($$delete from public.poll_votes where user_id = '00000000-0000-0000-0000-00000000000b'$$, 'POLL_CLOSED', 'closed poll keeps its votes');
select pg_temp.fails($$insert into public.poll_options (poll_id, label, created_by) select id, 'পোলাও', '00000000-0000-0000-0000-00000000000b' from public.polls$$, 'POLL_CLOSED', 'closed poll takes no options');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000c');
create temp table pl as select id from public.polls;
delete from public.polls where id = (select id from pl);
select pg_temp.ok(not exists (select 1 from public.poll_votes where poll_id = (select id from pl)), 'creator deletes a closed poll with its votes');

select pg_temp.as_user('00000000-0000-0000-0000-00000000000a');
select pg_temp.ok((select count(*) from public.notifications where type = 'mention') = 1, 'mention notification');
select pg_temp.ok((select count(*) from public.notifications where type = 'bazar') = 0, 'own bazar: no self notification');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000c');
select pg_temp.ok((select count(*) from public.notifications where type = 'bazar') = 5, 'members notified about bazar');
select type, title, body from public.notifications order by created_at limit 3;

-- report, ticket, admin chat ----------------------------------------------
select public.report_content('message', (select id from public.chat_messages where body like '@রাকিব%'), 'abuse');
select public.open_ticket('app', 'PDF সমস্যা', 'লেখা ভেঙে যাচ্ছে', null, '1.0.0', 'Android 14');
select pg_temp.fails($$select public.my_admin_conversation()$$, 'NOT_MANAGER', 'members cannot message admin');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000a');
create temp table conv as select public.my_admin_conversation() as id;  -- app: call the RPC first, then insert
insert into public.admin_messages (conversation_id, sender_id, body) values ((select id from conv), '00000000-0000-0000-0000-00000000000a', 'একটা প্রশ্ন ছিল');
select pg_temp.ok((select unread_for_admin = 1 from public.admin_conversations), 'admin conversation unread count');
select pg_temp.ok((select count(*) from public.reports) = 0, 'other users cannot see a report');

-- admin permissions --------------------------------------------------------
select pg_temp.as_admin_db();
insert into public.admins (user_id, role_id) select '00000000-0000-0000-0000-00000000000d', id from public.admin_roles where name = 'Support';
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
select pg_temp.ok(exists (select 1 from public.messes where id = (select mess from ctx)), 'support admin can view messes');
create temp table tk as select id from public.support_tickets where user_id::text like '00000000-0000-0000-0000-00000000000_';
select pg_temp.ok((select count(*) from tk) = 1 and (select count(*) from public.reports where mess_id = (select mess from ctx)) = 1, 'support admin sees tickets + reports');
insert into public.ticket_messages (ticket_id, sender_id, is_admin, body) select id, '00000000-0000-0000-0000-00000000000d', true, 'ঠিক করা হয়েছে' from tk;
select pg_temp.ok((select status = 'answered' from public.support_tickets where id = (select id from tk)), 'admin reply marks ticket answered');
select pg_temp.fails($$update public.app_config set maintenance = true$$, 'permission denied', 'support cannot change app config');
select pg_temp.ok((select maintenance = false from public.app_config), 'app config unchanged');
select pg_temp.fails($$update public.admin_roles set permissions = '{}' where name = 'Support'$$, 'permission denied', 'support cannot edit roles');

select pg_temp.as_admin_db();
select pg_temp.fails($$update public.admin_roles set name = 'X' where is_locked$$, 'ROLE_LOCKED', 'Super Admin role is locked');

-- anon ----------------------------------------------------------------------
set local role anon;
select pg_temp.ok((select count(*) from public.app_config) = 1, 'anon can read app_config');
reset role;

-- closing a month locks it ----------------------------------------------------
select pg_temp.as_user('00000000-0000-0000-0000-00000000000c');
select pg_temp.fails($$select public.close_month((select id from m1))$$, 'NOT_MANAGER', 'member cannot close a month');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000a');
select public.close_month((select id from m1));
select pg_temp.ok((select closed_at is not null from public.months where id = (select id from m1)), 'December closed');
select pg_temp.ok(exists (select 1 from public.months where mess_id = (select mess from ctx) and period = '2027-01-01'), 'next month exists after closing');
select pg_temp.fails($$select public.upsert_meal((select mess from ctx), '00000000-0000-0000-0000-00000000000b', '2026-12-20', 1, 1, 1)$$, 'MONTH_CLOSED', 'no meals in a closed month');
select pg_temp.fails($$update public.bazar_entries set amount = 1 where items = 'চাল, ডাল'$$, 'MONTH_CLOSED', 'no bazar edits in a closed month');
select pg_temp.fails($$delete from public.deposits where date < '2027-01-01'$$, 'MONTH_CLOSED', 'no deposit deletes in a closed month');
select pg_temp.fails($$update public.bazar_entries set date = '2026-12-31' where date = '2027-01-03'$$, 'MONTH_CLOSED', 'cannot move an entry into a closed month');
select pg_temp.fails($$select public.set_month_stock((select id from m1), 200, 250)$$, 'MONTH_CLOSED', 'stock of a closed month is frozen');
insert into public.bazar_entries (mess_id, date, shopper_id, amount) values ((select mess from ctx), '2027-01-04', '00000000-0000-0000-0000-00000000000a', 50);
select pg_temp.ok(true, 'open month still takes entries');
select public.close_month((select id from m1), false);
select public.close_month((select id from m2));
select pg_temp.fails($$select public.set_month_stock((select id from m1), 200, 10)$$, 'NEXT_MONTH_CLOSED', 'stock out frozen while next month is closed');
select public.set_month_stock((select id from m1), 100, 250);
select pg_temp.ok((select stock_in = 100 from public.months where id = (select id from m1)), 'stock in alone can still change');
select public.close_month((select id from m2), false);
select public.upsert_meal((select mess from ctx), '00000000-0000-0000-0000-00000000000b', '2026-12-20', 1, 1, 1);
select pg_temp.ok(true, 'reopened month takes entries again');
select public.close_month((select id from m1));  -- stays closed: the mess delete below must still cascade
select pg_temp.as_admin_db();

-- notice board ----------------------------------------------------------------
select pg_temp.as_user('00000000-0000-0000-0000-00000000000c');
select pg_temp.fails(format($$insert into public.notices (mess_id, title) values (%L, 'fake')$$, (select mess from ctx)),
  'row-level security', 'member cannot post a notice');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000a');
insert into public.notices (mess_id, author_id, category, title, body, pinned)
values ((select mess from ctx), '00000000-0000-0000-0000-00000000000c', 'urgent', 'ভাড়া ১০ তারিখের মধ্যে', 'সবাই deposit দিও', true);
create temp table nt as select id from public.notices where title = 'ভাড়া ১০ তারিখের মধ্যে';
select pg_temp.ok((select author_id = '00000000-0000-0000-0000-00000000000a' from public.notices where id = (select id from nt)), 'notice author is the poster, not forged');
select pg_temp.ok(exists (select 1 from public.notice_reads where notice_id = (select id from nt) and user_id = '00000000-0000-0000-0000-00000000000a'), 'author has seen their own notice');
update public.notices set title = 'ভাড়া ৯ তারিখের মধ্যে', author_id = '00000000-0000-0000-0000-00000000000b' where id = (select id from nt);
select pg_temp.ok((select author_id = '00000000-0000-0000-0000-00000000000a' from public.notices where id = (select id from nt)), 'editing keeps the author');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000c');
select pg_temp.ok((select count(*) from public.notifications where type = 'notice' and title like 'জরুরি notice:%') = 1, 'urgent notice notified');
select public.mark_notice_seen((select id from nt));
select public.mark_notice_seen((select id from nt));
select pg_temp.fails($$insert into public.notice_reads (notice_id, user_id) select id, '00000000-0000-0000-0000-00000000000b' from nt$$,
  'permission denied', 'reads only through mark_notice_seen');
insert into public.entry_comments (mess_id, entry_type, entry_id, author_id, body)
values ((select mess from ctx), 'notice', (select id from nt), '00000000-0000-0000-0000-00000000000c', 'ঠিক আছে ভাই');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000a');
select public.mark_notice_seen((select id from nt));
select pg_temp.ok((select count(*) from public.notice_reads where notice_id = (select id from nt)) = 2, 'seen counted once per member (author counted on posting)');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
select pg_temp.fails(format($$select public.mark_notice_seen(%L)$$, (select id from nt)), 'NOT_FOUND', 'outsider cannot mark seen');
select pg_temp.ok((select count(*) from public.notice_reads where notice_id = (select id from nt)) = 2, 'support admin (view_data, not a member) can view reads');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000a');
delete from public.notices where id = (select id from nt);
select pg_temp.ok((select count(*) from public.entry_comments where entry_type = 'notice') = 0, 'notice comments removed with the notice');
select pg_temp.as_admin_db();

-- comments & objections on entries ------------------------------------------
-- A, B managers; C member; D outsider. The bazar is B's.
select pg_temp.as_user('00000000-0000-0000-0000-00000000000a');
insert into public.bazar_entries (mess_id, date, shopper_id, amount, items)
values ((select mess from ctx), '2027-01-04', '00000000-0000-0000-0000-00000000000b', 450, 'comment test');
create temp table bz as select id from public.bazar_entries where items = 'comment test';
grant select on bz to authenticated;
select pg_temp.as_admin_db();
delete from public.notifications where mess_id = (select mess from ctx);

select pg_temp.as_user('00000000-0000-0000-0000-00000000000c');
select pg_temp.fails(format($$insert into public.entry_comments (mess_id, entry_type, entry_id, author_id, body) values (%L, 'bazar', gen_random_uuid(), %L, 'x')$$,
  (select mess from ctx), '00000000-0000-0000-0000-00000000000c'), 'NOT_FOUND', 'comment needs a real entry of the mess');
insert into public.entry_comments (mess_id, entry_type, entry_id, author_id, body)
values ((select mess from ctx), 'bazar', (select id from bz), '00000000-0000-0000-0000-00000000000c', 'মাছ কত কেজি?');
insert into public.entry_comments (mess_id, entry_type, entry_id, author_id, body, is_objection, resolved_at)
values ((select mess from ctx), 'bazar', (select id from bz), '00000000-0000-0000-0000-00000000000c', 'দাম বেশি লেখা হয়েছে', true, now());
create temp table obj as select id from public.entry_comments where body = 'দাম বেশি লেখা হয়েছে';
grant select on obj to authenticated;
select pg_temp.ok((select resolved_at is null from public.entry_comments where id = (select id from obj)), 'a new objection starts unsolved');
select pg_temp.fails(format($$update public.entry_comments set resolved_at = now() where id = %L$$, (select id from obj)),
  'FORBIDDEN', 'member cannot settle their own objection');
update public.entry_comments set body = 'দাম অনেক বেশি', entry_id = gen_random_uuid() where id = (select id from obj);
select pg_temp.ok((select body = 'দাম অনেক বেশি' and entry_id = (select id from bz) from public.entry_comments where id = (select id from obj)),
  'author can edit the text but not move the comment');

select pg_temp.as_admin_db();
select pg_temp.ok((select count(*) from public.notifications where type = 'comment' and mess_id = (select mess from ctx)) = 1
                  and exists (select 1 from public.notifications where type = 'comment' and user_id = '00000000-0000-0000-0000-00000000000b'),
                  'plain comment notifies only the bazar''s shopper');
select pg_temp.ok((select array_agg(user_id order by user_id) from public.notifications where type = 'objection' and mess_id = (select mess from ctx))
                  = array['00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-00000000000b']::uuid[],
                  'objection notifies the managers');

select pg_temp.as_user('00000000-0000-0000-0000-00000000000a');
select pg_temp.fails(format($$update public.entry_comments set body = 'বদলে দিলাম' where id = %L$$, (select id from obj)),
  'FORBIDDEN', 'manager cannot rewrite someone''s comment');
update public.entry_comments set resolved_at = '2000-01-01' where id = (select id from obj);
select pg_temp.ok((select resolved_at > now() - interval '1 minute' and resolved_by = '00000000-0000-0000-0000-00000000000a'
                   from public.entry_comments where id = (select id from obj)), 'manager settles it, stamped with time and name');
insert into public.entry_comments (mess_id, entry_type, entry_id, author_id, body)
values ((select mess from ctx), 'bazar', (select id from bz), '00000000-0000-0000-0000-00000000000a', 'রশিদ দেখে ঠিক করেছি');
select pg_temp.as_admin_db();
select pg_temp.ok(exists (select 1 from public.notifications where type = 'objection_resolved' and user_id = '00000000-0000-0000-0000-00000000000c'),
  'objector told it was settled');
select pg_temp.ok((select count(*) from public.notifications where type = 'comment' and title like 'রাকিব%'
                   and user_id in ('00000000-0000-0000-0000-00000000000b', '00000000-0000-0000-0000-00000000000c')) = 2,
                  'reply notifies the shopper and the earlier commenter, once each');

select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
select pg_temp.fails(format($$insert into public.entry_comments (mess_id, entry_type, entry_id, author_id, body) values (%L, 'bazar', %L, %L, 'x')$$,
  (select mess from ctx), (select id from bz), '00000000-0000-0000-0000-00000000000d'), 'row-level security', 'outsider cannot comment');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000a');
delete from public.bazar_entries where id = (select id from bz);
select pg_temp.ok(not exists (select 1 from public.entry_comments where entry_id = (select id from bz)), 'comments go with their entry');
select pg_temp.as_admin_db();

-- weekly menu -----------------------------------------------------------------
select pg_temp.as_user('00000000-0000-0000-0000-00000000000c');
select pg_temp.fails(format($$select public.set_menu_items(%L, null, 0::smallint, 'lunch', array['ডাল'])$$, (select mess from ctx)), 'NOT_MANAGER', 'member cannot edit the menu');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000a');
create temp table wk0 as select public.today_bd() - ((extract(isodow from public.today_bd())::int + 1) % 7) as w;
select public.set_menu_items((select mess from ctx), null, 0::smallint, 'lunch', array[' মুরগি ', '', 'ডাল']);
select public.set_menu_items((select mess from ctx), null, 0::smallint, 'dinner', array['মাছ']);
select pg_temp.ok((select items = array['মুরগি', 'ডাল'] from public.weekly_menu where mess_id = (select mess from ctx) and week_start is null and day = 0 and meal_time = 'lunch'), 'repeating menu saved, blanks dropped');
select public.set_menu_items((select mess from ctx), null, 0::smallint, 'lunch', array['খিচুড়ি']);
select pg_temp.ok((select count(*) = 1 from public.weekly_menu where mess_id = (select mess from ctx) and week_start is null and day = 0 and meal_time = 'lunch'), 'saving again replaces the items');
select public.set_menu_items((select mess from ctx), (select w from wk0), 0::smallint, 'lunch', array['বিরিয়ানি']);
select pg_temp.ok((select items = array['মাছ'] from public.weekly_menu where mess_id = (select mess from ctx) and week_start = (select w from wk0) and day = 0 and meal_time = 'dinner'), 'first edit of a day in a week copies the rest of that day');
select pg_temp.fails(format($$select public.set_menu_items(%L, %L, 0::smallint, 'lunch', array['x'])$$, (select mess from ctx), (select w + 1 from wk0)), 'BAD_WEEK', 'week has to start on Saturday');
select public.copy_menu_day((select mess from ctx), null, 0::smallint, array[1, 2]::smallint[]);
select pg_temp.ok((select count(*) = 6 from public.weekly_menu where mess_id = (select mess from ctx) and week_start is null and day in (1, 2))
  and (select items = array['খিচুড়ি'] from public.weekly_menu where mess_id = (select mess from ctx) and week_start is null and day = 2 and meal_time = 'lunch'), 'day copied to other days');
select pg_temp.as_admin_db();

-- duty roster -----------------------------------------------------------------
select pg_temp.as_user('00000000-0000-0000-0000-00000000000c');
select pg_temp.fails(format($$insert into public.duty_types (mess_id, name) values (%L, 'x')$$, (select mess from ctx)),
  'row-level security', 'member cannot add a duty type');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000a');
insert into public.duty_types (mess_id, name, rotation, start_date)
values ((select mess from ctx), 'রান্না', array['00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-00000000000b', '00000000-0000-0000-0000-00000000000c']::uuid[], public.today_bd());
create temp table dt as select id from public.duty_types where name = 'রান্না';
select pg_temp.as_user('00000000-0000-0000-0000-00000000000c');
select pg_temp.ok(public.extend_duty_rosters((select mess from ctx)) = 31, 'any member extends the roster 30 days ahead');
select pg_temp.ok(public.extend_duty_rosters((select mess from ctx)) = 0, 'extending again adds nothing');
select pg_temp.ok((select user_id = '00000000-0000-0000-0000-00000000000a' from public.duty_roster where duty_type_id = (select id from dt) and date = public.today_bd())
  and (select user_id = '00000000-0000-0000-0000-00000000000c' from public.duty_roster where duty_type_id = (select id from dt) and date = public.today_bd() + 2), 'rotation order kept');
select pg_temp.fails(format($$select public.mark_duty_done(%L)$$, (select id from public.duty_roster where duty_type_id = (select id from dt) and date = public.today_bd())),
  'NOT_ALLOWED', 'member cannot tick someone else''s duty');
select pg_temp.fails(format($$select public.mark_duty_done(%L)$$, (select id from public.duty_roster where duty_type_id = (select id from dt) and date = public.today_bd() + 2)),
  'DUTY_FUTURE', 'future duty cannot be ticked');
create temp table mine as select id from public.duty_roster where duty_type_id = (select id from dt) and date = public.today_bd() + 2;
select public.request_duty_swap((select id from mine), '00000000-0000-0000-0000-00000000000b', null, 'পরীক্ষা আছে');
select pg_temp.fails(format($$select public.request_duty_swap(%L, %L)$$, (select id from mine), '00000000-0000-0000-0000-00000000000b'), 'SWAP_PENDING', 'one open swap per duty');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000b');
select pg_temp.ok((select count(*) from public.notifications where type = 'duty_swap') = 1, 'swap request notified');
select public.respond_duty_swap((select id from public.duty_swaps where roster_id = (select id from mine)), true);
select pg_temp.ok((select user_id = '00000000-0000-0000-0000-00000000000b' from public.duty_roster where id = (select id from mine)), 'accepted swap moves the duty');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000a');
select public.mark_duty_done((select id from public.duty_roster where duty_type_id = (select id from dt) and date = public.today_bd()));
select pg_temp.ok((select done_by = '00000000-0000-0000-0000-00000000000a' from public.duty_roster where duty_type_id = (select id from dt) and date = public.today_bd()), 'own duty ticked');
select public.generate_duty_roster((select id from dt), public.today_bd(), public.today_bd() + 30);
select pg_temp.ok((select done_at is not null from public.duty_roster where duty_type_id = (select id from dt) and date = public.today_bd()), 'rebuilding keeps done duties');
-- one person keeps a turn for several days in a row
insert into public.duty_types (mess_id, name, rotation, start_date, turn_days)
values ((select mess from ctx), 'বাজার সপ্তাহ', array['00000000-0000-0000-0000-00000000000b', '00000000-0000-0000-0000-00000000000c']::uuid[], public.today_bd(), 7);
create temp table wk as select id from public.duty_types where name = 'বাজার সপ্তাহ';
select public.generate_duty_roster((select id from wk), public.today_bd(), public.today_bd() + 20);
select pg_temp.ok((select count(*) = 7 and bool_and(user_id = '00000000-0000-0000-0000-00000000000b') from public.duty_roster where duty_type_id = (select id from wk) and date < public.today_bd() + 7)
  and (select count(*) = 7 and bool_and(user_id = '00000000-0000-0000-0000-00000000000c') from public.duty_roster where duty_type_id = (select id from wk) and date between public.today_bd() + 7 and public.today_bd() + 13)
  and (select user_id = '00000000-0000-0000-0000-00000000000b' from public.duty_roster where duty_type_id = (select id from wk) and date = public.today_bd() + 14), 'week-long turns rotate');
select pg_temp.ok(public.assign_duty_range((select id from wk), public.today_bd() + 3, public.today_bd() + 40, '00000000-0000-0000-0000-00000000000a') = 38, 'manager hands a date range to one person');
select pg_temp.ok((select bool_and(user_id = '00000000-0000-0000-0000-00000000000a') from public.duty_roster where duty_type_id = (select id from wk) and date between public.today_bd() + 3 and public.today_bd() + 40)
  and (select user_id = '00000000-0000-0000-0000-00000000000b' from public.duty_roster where duty_type_id = (select id from wk) and date = public.today_bd() + 2), 'range assigned, days before untouched');
select pg_temp.fails(format($$select public.assign_duty_range(%L, public.today_bd() - 1, public.today_bd(), %L)$$, (select id from wk), '00000000-0000-0000-0000-00000000000a'), 'DUTY_PAST', 'range cannot start in the past');
select pg_temp.fails(format($$select public.assign_duty_range(%L, public.today_bd() + 5, public.today_bd() + 2, %L)$$, (select id from wk), '00000000-0000-0000-0000-00000000000a'), 'BAD_RANGE', 'range must end after it starts');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000c');
select pg_temp.fails(format($$select public.assign_duty_range(%L, public.today_bd(), public.today_bd() + 2, %L)$$, (select id from wk), '00000000-0000-0000-0000-00000000000c'), 'NOT_MANAGER', 'member cannot assign a range');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000d');
select pg_temp.fails(format($$select public.extend_duty_rosters(%L)$$, (select mess from ctx)), 'NOT_MEMBER', 'non-member cannot extend');
-- manager picks the days by hand (manual duty: no auto fill)
select pg_temp.as_user('00000000-0000-0000-0000-00000000000a');
insert into public.duty_types (mess_id, name, frequency, rotation, start_date)
values ((select mess from ctx), 'হাতে বাজার', 'manual', array['00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-00000000000b']::uuid[], public.today_bd());
create temp table man as select id from public.duty_types where name = 'হাতে বাজার';
select pg_temp.ok(public.generate_duty_roster((select id from man), public.today_bd(), public.today_bd() + 30) = 0, 'manual duty is not auto-filled');
select pg_temp.ok(public.extend_duty_rosters((select mess from ctx)) = 0 and not exists (select 1 from public.duty_roster where duty_type_id = (select id from man)), 'extend skips manual duty');
select public.set_duty_day((select id from man), public.today_bd() + 4, '00000000-0000-0000-0000-00000000000b');
select public.set_duty_day((select id from man), public.today_bd() + 9, '00000000-0000-0000-0000-00000000000a');
select pg_temp.ok((select count(*) from public.duty_roster where duty_type_id = (select id from man)) = 2
  and (select user_id = '00000000-0000-0000-0000-00000000000b' from public.duty_roster where duty_type_id = (select id from man) and date = public.today_bd() + 4), 'manager sets chosen days');
select public.set_duty_day((select id from man), public.today_bd() + 4, '00000000-0000-0000-0000-00000000000a');
select pg_temp.ok((select user_id = '00000000-0000-0000-0000-00000000000a' from public.duty_roster where duty_type_id = (select id from man) and date = public.today_bd() + 4), 'a day can be given to someone else');
select public.set_duty_day((select id from man), public.today_bd() + 9, null);
select pg_temp.ok(not exists (select 1 from public.duty_roster where duty_type_id = (select id from man) and date = public.today_bd() + 9), 'a day can be cleared');
select pg_temp.fails(format($$select public.set_duty_day(%L, public.today_bd() - 1, %L)$$, (select id from man), '00000000-0000-0000-0000-00000000000a'), 'DUTY_PAST', 'past day cannot be set');
select pg_temp.fails(format($$select public.set_duty_day(%L, public.today_bd() + 200, %L)$$, (select id from man), '00000000-0000-0000-0000-00000000000a'), 'BAD_RANGE', 'too far ahead');
select pg_temp.fails(format($$select public.set_duty_day(%L, public.today_bd() + 5, %L)$$, (select id from man), '00000000-0000-0000-0000-00000000000d'), 'NOT_MEMBER', 'only members get a day');
select public.set_duty_day((select id from man), public.today_bd(), '00000000-0000-0000-0000-00000000000a');
select public.mark_duty_done((select id from public.duty_roster where duty_type_id = (select id from man) and date = public.today_bd()));
select pg_temp.fails(format($$select public.set_duty_day(%L, public.today_bd(), %L)$$, (select id from man), '00000000-0000-0000-0000-00000000000b'), 'NOT_ALLOWED', 'done day is locked');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000c');
select pg_temp.fails(format($$select public.set_duty_day(%L, public.today_bd() + 5, %L)$$, (select id from man), '00000000-0000-0000-0000-00000000000c'), 'NOT_MANAGER', 'member cannot set days');
select pg_temp.as_admin_db();
select pg_temp.ok(public.extend_all_duty_rosters() >= 0, 'nightly extend runs');

-- removing a member ---------------------------------------------------------
select pg_temp.as_user('00000000-0000-0000-0000-00000000000a');
select pg_temp.fails(format($$select public.remove_member(%L, %L)$$, (select mess from ctx), '00000000-0000-0000-0000-00000000000a'), 'USE_LEAVE', 'manager cannot remove themselves');
select public.remove_member((select mess from ctx), '00000000-0000-0000-0000-00000000000c');
select pg_temp.ok((select left_at is not null from public.mess_members where user_id = '00000000-0000-0000-0000-00000000000c'), 'removed member is inactive');
select pg_temp.ok(exists (select 1 from public.chat_messages where type = 'system' and body like '%-কে mess থেকে সরানো হয়েছে'), 'removal announced in chat');
select pg_temp.fails(format($$select public.remove_member(%L, %L)$$, (select mess from ctx), '00000000-0000-0000-0000-00000000000c'), 'NOT_FOUND', 'cannot remove twice');
select pg_temp.ok((select meal_cost > 0 from public.member_balances((select id from m1)) where user_id = '00000000-0000-0000-0000-00000000000c'), 'removed member keeps December accounts');
select pg_temp.as_admin_db();

-- account purge -------------------------------------------------------------
insert into public.deletion_requests (user_id, purge_after) values ('00000000-0000-0000-0000-00000000000c', now() - interval '1 day');
select pg_temp.ok(public.purge_due_accounts() = 1, 'purge ran');
select pg_temp.ok((select full_name = 'সাবেক সদস্য' from public.profiles where id = '00000000-0000-0000-0000-00000000000c'), 'purged profile anonymised');
select pg_temp.ok(not exists (select 1 from auth.users where id = '00000000-0000-0000-0000-00000000000c'), 'auth user deleted');
select pg_temp.ok((select meal_cost > 0 from public.member_balances((select id from m1)) where user_id = '00000000-0000-0000-0000-00000000000c'), 'former member still in December accounts');

select pg_temp.ok((select count(*) > 0 from public.activity_log), 'activity log written');

-- deleting a whole mess (admin) cascades without tripping the activity log FK
select pg_temp.as_admin_db();
delete from public.messes where id = (select mess from ctx);
select pg_temp.ok(not exists (select 1 from public.messes where id = (select mess from ctx)), 'mess delete cascades');
select pg_temp.ok(not exists (select 1 from public.activity_log where mess_id = (select mess from ctx)), 'its activity log went with it');

\echo ALL SMOKE TESTS PASSED
rollback;
