-- Polls: created in one go, closed early by creator / manager, frozen once closed.
--   create_poll()  question + options together; everyone else in the mess gets a notification
--   close_poll()   creator or manager ends it now
--   polls are no longer edited directly (question / options can't shift under people's votes)
--   once closed: no new options, no taking votes back

create or replace function public.create_poll(p_mess uuid, p_question text, p_options text[],
  p_multiple boolean default false, p_member_options boolean default true, p_closes_at timestamptz default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_me uuid := public._require_auth();
  v_id uuid;
  v_opts text[];
begin
  if not public.is_mess_member(p_mess) then
    raise exception 'not a member' using hint = 'NOT_MEMBER';
  end if;
  select array_agg(l order by ord) into v_opts from (
    select distinct on (lower(trim(o))) trim(o) as l, ord
      from unnest(p_options) with ordinality as x(o, ord)
     where length(trim(coalesce(o, ''))) > 0
     order by lower(trim(o)), ord
  ) s;
  if coalesce(array_length(v_opts, 1), 0) < 2 then
    raise exception 'need two options' using hint = 'POLL_OPTIONS';
  end if;
  if array_length(v_opts, 1) > 10 then
    raise exception 'too many options' using hint = 'POLL_OPTIONS';
  end if;
  if p_closes_at is not null and (p_closes_at <= now() or p_closes_at > now() + interval '31 days') then
    raise exception 'bad closing time' using hint = 'POLL_CLOSES';
  end if;
  insert into public.polls (mess_id, created_by, question, allow_multiple, allow_member_options, closes_at)
  values (p_mess, v_me, trim(p_question), p_multiple, p_member_options, p_closes_at)
  returning id into v_id;
  insert into public.poll_options (poll_id, label, created_by)
  select v_id, l, v_me from unnest(v_opts) as l;
  perform public.notify_mess(p_mess, v_me, 'poll', 'নতুন poll: ' || trim(p_question),
    public._name(v_me) || ' ভোট চাইছে', jsonb_build_object('poll_id', v_id));
  return v_id;
end $$;
revoke execute on function public.create_poll(uuid, text, text[], boolean, boolean, timestamptz) from public, anon;
grant execute on function public.create_poll(uuid, text, text[], boolean, boolean, timestamptz) to authenticated;

create or replace function public.close_poll(p_poll uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare p public.polls%rowtype;
begin
  select * into p from public.polls where id = p_poll;
  if p.id is null or not public.is_mess_member(p.mess_id) then
    raise exception 'not found' using hint = 'NOT_FOUND';
  end if;
  if p.created_by is distinct from auth.uid() and not public.is_mess_manager(p.mess_id) then
    raise exception 'not allowed' using hint = 'NOT_ALLOWED';
  end if;
  update public.polls set closes_at = now()
   where id = p_poll and (closes_at is null or closes_at > now());
end $$;
revoke execute on function public.close_poll(uuid) from public, anon;
grant execute on function public.close_poll(uuid) to authenticated;

revoke insert, update on public.polls from authenticated;

create or replace function public.poll_closed_guard()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_closes timestamptz; v_found boolean;
begin
  select true, closes_at into v_found, v_closes
    from public.polls where id = case when tg_op = 'DELETE' then old.poll_id else new.poll_id end;
  -- the poll itself is being deleted (cascade): let it go
  if v_found and v_closes is not null and v_closes <= now() then
    raise exception 'poll is closed' using hint = 'POLL_CLOSED';
  end if;
  return case when tg_op = 'DELETE' then old else new end;
end $$;
create trigger poll_options_closed before insert on public.poll_options
  for each row execute function public.poll_closed_guard();
create trigger poll_votes_closed_delete before delete on public.poll_votes
  for each row execute function public.poll_closed_guard();
