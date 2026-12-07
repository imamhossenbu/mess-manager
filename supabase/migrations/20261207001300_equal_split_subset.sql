-- =====================================================================
-- 1300 equal split among chosen members
--   Equal split used every active member. Now, when p_shares is given
--   with an equal split, only those members share the cost equally
--   ([{"user_id": "..."}, ...]; amounts are ignored). Leftover paisa go
--   to the first member listed. Without p_shares it works as before.
-- =====================================================================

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
    if p_shares is not null and jsonb_array_length(p_shares) > 0 then
      select array_agg(u order by ord) into v_users
      from (select distinct on ((s ->> 'user_id')::uuid) (s ->> 'user_id')::uuid as u, ord
              from jsonb_array_elements(p_shares) with ordinality as t(s, ord)
             order by (s ->> 'user_id')::uuid, ord) x;
      if exists (select 1 from unnest(v_users) u
                  where not exists (select 1 from public.mess_members m where m.mess_id = p_mess and m.user_id = u)) then
        raise exception 'share for a non-member' using hint = 'NOT_MEMBER';
      end if;
    else
      select array_agg(user_id order by joined_at) into v_users
      from public.mess_members where mess_id = p_mess and left_at is null;
    end if;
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
