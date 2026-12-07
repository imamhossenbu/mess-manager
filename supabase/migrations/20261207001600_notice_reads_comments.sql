-- Notice board: who has seen a notice, and comments on notices.
--   * notice_reads: one row per (notice, member), written only by mark_notice_seen()
--   * entry_comments now also accepts entry_type 'notice' (any member may comment)
--   * notices.author_id defaults to the caller and cannot be forged

create table public.notice_reads (
  notice_id uuid not null references public.notices(id) on delete cascade,
  user_id   uuid not null references public.profiles(id) on delete cascade,
  seen_at   timestamptz not null default now(),
  primary key (notice_id, user_id)
);
create index notice_reads_user_idx on public.notice_reads(user_id);

alter table public.notice_reads enable row level security;
create policy notice_reads_select on public.notice_reads for select to authenticated
  using (exists (select 1 from public.notices n where n.id = notice_id
                 and (public.is_mess_member(n.mess_id) or public.has_permission('view_data'))));
grant select on public.notice_reads to authenticated;
grant select, insert, update, delete on public.notice_reads to service_role;

create or replace function public.mark_notice_seen(p_notice uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare v_mess uuid;
begin
  select mess_id into v_mess from public.notices where id = p_notice;
  if v_mess is null or not public.is_mess_member(v_mess) then
    raise exception 'notice not found' using hint = 'NOT_FOUND';
  end if;
  insert into public.notice_reads (notice_id, user_id) values (p_notice, auth.uid())
  on conflict do nothing;
end $$;
revoke execute on function public.mark_notice_seen(uuid) from public, anon;
grant execute on function public.mark_notice_seen(uuid) to authenticated;

-- comments on notices
alter table public.entry_comments drop constraint entry_comments_entry_type_check;
alter table public.entry_comments add constraint entry_comments_entry_type_check
  check (entry_type in ('meal', 'bazar', 'deposit', 'shared_expense', 'notice'));

-- the author of a notice is whoever posts it; editing keeps the original author
create or replace function public.notice_author()
returns trigger language plpgsql set search_path = '' as $$
begin
  if tg_op = 'INSERT' then
    new.author_id := coalesce(auth.uid(), new.author_id);
  else
    new.author_id := old.author_id;
    new.created_at := old.created_at;
  end if;
  return new;
end $$;
create trigger notices_author before insert or update on public.notices
  for each row execute function public.notice_author();

-- a notice's comments go when the notice goes
create or replace function public.notice_comments_cleanup()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  delete from public.entry_comments where entry_type = 'notice' and entry_id = old.id;
  return null;
end $$;
create trigger notices_comments_cleanup after delete on public.notices
  for each row execute function public.notice_comments_cleanup();
