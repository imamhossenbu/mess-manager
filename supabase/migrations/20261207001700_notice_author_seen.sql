-- Whoever posts a notice has obviously seen it.

create or replace function public.notice_author_seen()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.author_id is not null then
    insert into public.notice_reads (notice_id, user_id) values (new.id, new.author_id)
    on conflict do nothing;
  end if;
  return null;
end $$;
create trigger notices_author_seen after insert on public.notices
  for each row execute function public.notice_author_seen();
