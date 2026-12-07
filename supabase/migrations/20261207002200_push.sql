-- =====================================================================
-- 2200 push notifications
--   * notification_prefs: which push categories a user has muted
--   * register_device / unregister_device: FCM tokens (one owner per token)
--   * new notifications rows and chat messages call the `send-push` Edge Function
--     through pg_net. The URL and shared secret live in Vault:
--       select vault.create_secret('https://<ref>.supabase.co/functions/v1/send-push', 'push_url');
--       select vault.create_secret('<random>', 'push_secret');
--     Until both exist nothing is sent and nothing fails.
--   * daily duty reminder at 07:30 Bangladesh time
-- =====================================================================
create extension if not exists pg_net;

-- ---------- per-user push preferences ----------
create table public.notification_prefs (
  user_id    uuid primary key references public.profiles(id) on delete cascade,
  muted      text[] not null default '{}'
             check (muted <@ array['chat', 'mention', 'notice', 'bazar', 'deposit', 'objection', 'duty', 'poll']),
  updated_at timestamptz not null default now()
);
create trigger notification_prefs_updated_at before update on public.notification_prefs
  for each row execute function public.set_updated_at();
alter table public.notification_prefs enable row level security;
create policy notification_prefs_own on public.notification_prefs for all to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
grant select, insert, update on public.notification_prefs to authenticated;
grant all on public.notification_prefs to service_role;

-- ---------- device tokens ----------
-- A token belongs to whoever signed in on that phone last.
create or replace function public.register_device(p_token text, p_platform text, p_app_version text default null)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null then
    raise exception 'not signed in' using errcode = '42501';
  end if;
  if p_token is null or length(p_token) not between 20 and 4096 then
    raise exception 'bad token' using errcode = '22023';
  end if;
  insert into public.device_tokens (user_id, token, platform, app_version)
  values (auth.uid(), p_token, p_platform, p_app_version)
  on conflict (token) do update
    set user_id = excluded.user_id, platform = excluded.platform,
        app_version = excluded.app_version, updated_at = now();
end $$;
revoke execute on function public.register_device(text, text, text) from public, anon;
grant execute on function public.register_device(text, text, text) to authenticated;

create or replace function public.unregister_device(p_token text)
returns void language sql security definer set search_path = '' as $$
  delete from public.device_tokens where token = p_token and user_id = auth.uid()
$$;
revoke execute on function public.unregister_device(text) from public, anon;
grant execute on function public.unregister_device(text) to authenticated;

-- ---------- call the Edge Function ----------
create or replace function public._push(p_payload jsonb)
returns void language plpgsql security definer set search_path = '' as $$
declare v_url text; v_secret text;
begin
  select decrypted_secret into v_url from vault.decrypted_secrets where name = 'push_url';
  select decrypted_secret into v_secret from vault.decrypted_secrets where name = 'push_secret';
  if v_url is null or v_secret is null then
    return;
  end if;
  perform net.http_post(
    url := v_url,
    body := p_payload,
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-push-secret', v_secret),
    timeout_milliseconds := 10000
  );
exception when others then
  -- push is best effort: never block the write that caused it
  raise warning 'push enqueue failed: %', sqlerrm;
end $$;
revoke execute on function public._push(jsonb) from public, anon, authenticated;

-- one call per statement (notify_mess inserts a row per member)
create or replace function public.on_notifications_push()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_ids uuid[];
begin
  select array_agg(id) into v_ids from new_rows;
  if v_ids is not null then
    perform public._push(jsonb_build_object('kind', 'notifications', 'ids', to_jsonb(v_ids)));
  end if;
  return null;
end $$;
create trigger notifications_push after insert on public.notifications
  referencing new table as new_rows
  for each statement execute function public.on_notifications_push();

create or replace function public.on_chat_push()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.type <> 'system' and not new.mention_all then
    perform public._push(jsonb_build_object('kind', 'chat', 'id', new.id));
  end if;
  return null;
end $$;
create trigger chat_messages_push after insert on public.chat_messages
  for each row execute function public.on_chat_push();

-- ---------- daily duty reminder ----------
create or replace function public.send_duty_reminders()
returns void language sql security definer set search_path = '' as $$
  insert into public.notifications (user_id, mess_id, type, title, body, data)
  select r.user_id, r.mess_id, 'duty',
         'আজ আপনার পালা: ' || string_agg(t.name, ', ' order by t.name),
         'কাজ শেষ হলে Duty Roster-এ "হয়ে গেছে" দিন',
         jsonb_build_object('date', public.today_bd())
  from public.duty_roster r
  join public.duty_types t on t.id = r.duty_type_id and t.is_active
  join public.mess_members m on m.mess_id = r.mess_id and m.user_id = r.user_id and m.left_at is null
  where r.date = public.today_bd() and r.done_at is null
  group by r.user_id, r.mess_id
$$;
revoke execute on function public.send_duty_reminders() from public, anon, authenticated;

select cron.schedule('duty-reminders', '30 1 * * *', $$select public.send_duty_reminders()$$);
