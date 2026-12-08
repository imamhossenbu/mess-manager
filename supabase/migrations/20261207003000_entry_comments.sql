-- =====================================================================
-- 3000 comments and objections on entries (meal, bazar, deposit, shared)
--   * a comment must point at a real entry (or notice) of its own mess;
--     author is always the caller
--   * after posting, only the body can change (by its author); only a
--     manager can mark an objection solved or reopen it
--   * deleting an entry deletes its comments
--   * notifications:
--       objection          -> managers (as before)
--       comment            -> the entry's person + earlier commenters
--       objection_resolved -> whoever objected
--     new push category 'comment' covers the last two
-- =====================================================================

-- the member an entry is "about" (null for shared costs and notices)
create or replace function public._entry_person(p_type text, p_id uuid)
returns uuid language sql stable security definer set search_path = '' as $$
  select case p_type
    when 'meal'    then (select user_id from public.meals where id = p_id)
    when 'bazar'   then (select shopper_id from public.bazar_entries where id = p_id)
    when 'deposit' then (select user_id from public.deposits where id = p_id)
  end
$$;
revoke execute on function public._entry_person(text, uuid) from public, anon, authenticated;

create or replace function public._entry_mess(p_type text, p_id uuid)
returns uuid language sql stable security definer set search_path = '' as $$
  select case p_type
    when 'meal'           then (select mess_id from public.meals where id = p_id)
    when 'bazar'          then (select mess_id from public.bazar_entries where id = p_id)
    when 'deposit'        then (select mess_id from public.deposits where id = p_id)
    when 'shared_expense' then (select mess_id from public.shared_expenses where id = p_id)
    when 'notice'         then (select mess_id from public.notices where id = p_id)
  end
$$;
revoke execute on function public._entry_mess(text, uuid) from public, anon, authenticated;

create or replace function public.entry_comment_guard()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_manager boolean;
begin
  if tg_op = 'INSERT' then
    if public._entry_mess(new.entry_type, new.entry_id) is distinct from new.mess_id then
      raise exception 'entry not found' using hint = 'NOT_FOUND';
    end if;
    new.author_id   := coalesce(auth.uid(), new.author_id);
    new.created_at  := now();
    new.resolved_at := null;
    new.resolved_by := null;
    if new.entry_type = 'notice' then
      new.is_objection := false;
    end if;
    return new;
  end if;

  -- UPDATE: where it points, who wrote it and what kind it is never change
  new.mess_id      := old.mess_id;
  new.entry_type   := old.entry_type;
  new.entry_id     := old.entry_id;
  new.author_id    := old.author_id;
  new.is_objection := old.is_objection;
  new.created_at   := old.created_at;

  if auth.uid() is null then
    return new; -- service role / admin panel
  end if;
  v_manager := public.is_mess_manager(old.mess_id);
  if new.body is distinct from old.body and old.author_id is distinct from auth.uid() then
    raise exception 'only the author can edit a comment' using hint = 'FORBIDDEN';
  end if;
  if new.resolved_at is distinct from old.resolved_at then
    if not v_manager or not old.is_objection then
      raise exception 'only a manager can settle an objection' using hint = 'FORBIDDEN';
    end if;
    new.resolved_at := case when new.resolved_at is null then null else now() end;
    new.resolved_by := case when new.resolved_at is null then null else auth.uid() end;
  else
    new.resolved_by := old.resolved_by;
  end if;
  return new;
end $$;
create trigger entry_comments_guard before insert or update on public.entry_comments
  for each row execute function public.entry_comment_guard();

-- ---------- notifications ----------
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
      public._name(new.author_id) || ' আপত্তি জানিয়েছে', left(new.body, 140), v_data, true);
    return null;
  end if;
  -- plain comment: the entry's person and everyone who commented before (active members only)
  insert into public.notifications (user_id, mess_id, type, title, body, data)
  select distinct u.id, new.mess_id, 'comment', public._name(new.author_id) || ' comment করেছে', left(new.body, 140), v_data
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
    insert into public.notifications (user_id, mess_id, type, title, body, data)
    values (new.author_id, new.mess_id, 'objection_resolved',
      'আপনার আপত্তির সমাধান হয়েছে', public._name(new.resolved_by) || ' সমাধান হয়েছে বলে চিহ্ন দিয়েছে',
      jsonb_build_object('entry_type', new.entry_type, 'entry_id', new.entry_id, 'comment_id', new.id));
  end if;
  return null;
end $$;
create trigger entry_comments_resolved after update of resolved_at on public.entry_comments
  for each row execute function public.on_comment_resolved();

alter table public.notification_prefs drop constraint notification_prefs_muted_check;
alter table public.notification_prefs add constraint notification_prefs_muted_check
  check (muted <@ array['chat', 'mention', 'notice', 'bazar', 'deposit', 'objection', 'comment', 'duty', 'poll']);

-- ---------- an entry's comments go with it ----------
create or replace function public.entry_comments_cleanup()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  delete from public.entry_comments where entry_type = tg_argv[0] and entry_id = old.id;
  return null;
end $$;
create trigger meals_comments_cleanup after delete on public.meals
  for each row execute function public.entry_comments_cleanup('meal');
create trigger bazar_comments_cleanup after delete on public.bazar_entries
  for each row execute function public.entry_comments_cleanup('bazar');
create trigger deposits_comments_cleanup after delete on public.deposits
  for each row execute function public.entry_comments_cleanup('deposit');
create trigger shared_comments_cleanup after delete on public.shared_expenses
  for each row execute function public.entry_comments_cleanup('shared_expense');

-- comments left behind by entries deleted earlier
delete from public.entry_comments c
where c.entry_type <> 'notice' and public._entry_mess(c.entry_type, c.entry_id) is null;
