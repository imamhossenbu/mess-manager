-- =====================================================================
-- 1200 bazar paid from the shopper's own pocket
--   When a bazar is marked paid_by_self, the same amount is kept as a
--   meal deposit for the shopper (one deposit per bazar, linked by
--   bazar_id). Editing the bazar updates that deposit; unmarking it or
--   deleting the bazar removes it.
-- =====================================================================

alter table public.bazar_entries
  add column paid_by_self boolean not null default false;

alter table public.deposits
  add column bazar_id uuid unique references public.bazar_entries(id) on delete cascade;

-- runs as the caller, so RLS still requires a manager
create or replace function public.sync_bazar_deposit()
returns trigger language plpgsql set search_path = '' as $$
begin
  if new.paid_by_self then
    insert into public.deposits (mess_id, user_id, ledger, amount, date, method, note, bazar_id)
    values (new.mess_id, new.shopper_id, 'meal', new.amount, new.date, 'other', 'নিজের টাকায় বাজার', new.id)
    on conflict (bazar_id) do update
      set user_id = excluded.user_id,
          amount  = excluded.amount,
          date    = excluded.date
      where (public.deposits.user_id, public.deposits.amount, public.deposits.date)
            is distinct from (excluded.user_id, excluded.amount, excluded.date);
  elsif tg_op = 'UPDATE' and old.paid_by_self then
    delete from public.deposits where bazar_id = new.id;
  end if;
  return null;
end $$;

create trigger bazar_sync_deposit
  after insert or update of paid_by_self, shopper_id, amount, date on public.bazar_entries
  for each row execute function public.sync_bazar_deposit();
