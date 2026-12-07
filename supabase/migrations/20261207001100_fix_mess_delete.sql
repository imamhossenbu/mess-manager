-- Deleting a mess cascades to its child rows (meals, months, members...).
-- Their AFTER DELETE activity trigger then tried to insert an activity_log row
-- pointing at the mess being deleted, which violated activity_log_mess_id_fkey
-- and aborted the whole delete. That blocked admin mess deletion and account purge.
-- Skip logging a delete when its mess is already gone: the log would be removed
-- with the mess anyway.
create or replace function public.log_activity()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  v_new  jsonb := case when tg_op <> 'DELETE' then to_jsonb(new) end;
  v_old  jsonb := case when tg_op <> 'INSERT' then to_jsonb(old) end;
  v_row  jsonb := coalesce(v_new, v_old);
  v_mess uuid  := coalesce((v_row ->> 'mess_id')::uuid,
                           case when tg_table_name = 'messes' then (v_row ->> 'id')::uuid end);
begin
  if tg_op = 'UPDATE' and (v_new - 'updated_at' - 'updated_by') = (v_old - 'updated_at' - 'updated_by') then
    return null;    -- nothing meaningful changed
  end if;
  if tg_op = 'DELETE' and not exists (select 1 from public.messes where id = v_mess) then
    return null;    -- mess itself is being deleted
  end if;
  insert into public.activity_log (mess_id, actor_id, table_name, row_id, action, old_data, new_data)
  values ((v_row ->> 'mess_id')::uuid, auth.uid(), tg_table_name,
          (v_row ->> 'id')::uuid, lower(tg_op), v_old, v_new);
  return null;
end $$;
