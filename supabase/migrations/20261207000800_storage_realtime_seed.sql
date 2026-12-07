-- =====================================================================
-- 0800 storage buckets, realtime publication, seed data
--   Path conventions:
--     avatars/{user_id}/...            public read, owner write
--     receipts/{mess_id}/...           mess members read, managers write
--     notice-images/{mess_id}/...      mess members read, managers write
--     chat-media/{mess_id}/...         mess members read + write
--     support/{user_id}/...            owner + admins (tickets / manager_messages)
-- =====================================================================

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types) values
  ('avatars',       'avatars',       true,  2097152,  array['image/jpeg','image/png','image/webp']),
  ('receipts',      'receipts',      false, 5242880,  array['image/jpeg','image/png','image/webp']),
  ('notice-images', 'notice-images', false, 5242880,  array['image/jpeg','image/png','image/webp']),
  ('chat-media',    'chat-media',    false, 15728640, array['image/jpeg','image/png','image/webp','audio/mp4','audio/aac','audio/mpeg','audio/ogg','audio/m4a']),
  ('support',       'support',       false, 5242880,  array['image/jpeg','image/png','image/webp'])
on conflict (id) do nothing;

-- first path segment as uuid (null if it isn't one)
create or replace function public.path_uuid(p_name text)
returns uuid language plpgsql immutable set search_path = '' as $$
declare seg text := split_part(p_name, '/', 1);
begin
  if seg ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
    return seg::uuid;
  end if;
  return null;
end $$;
grant execute on function public.path_uuid(text) to authenticated;

-- avatars
create policy "avatars read"   on storage.objects for select using (bucket_id = 'avatars');
create policy "avatars insert" on storage.objects for insert to authenticated
  with check (bucket_id = 'avatars' and public.path_uuid(name) = (select auth.uid()));
create policy "avatars update" on storage.objects for update to authenticated
  using (bucket_id = 'avatars' and public.path_uuid(name) = (select auth.uid()));
create policy "avatars delete" on storage.objects for delete to authenticated
  using (bucket_id = 'avatars' and public.path_uuid(name) = (select auth.uid()));

-- receipts & notice images: members read, managers write
create policy "mess files read" on storage.objects for select to authenticated
  using (bucket_id in ('receipts', 'notice-images', 'chat-media')
         and (public.is_mess_member(public.path_uuid(name)) or public.has_permission('view_data')));
create policy "manager files insert" on storage.objects for insert to authenticated
  with check (bucket_id in ('receipts', 'notice-images') and public.is_mess_manager(public.path_uuid(name)));
create policy "manager files delete" on storage.objects for delete to authenticated
  using (bucket_id in ('receipts', 'notice-images') and public.is_mess_manager(public.path_uuid(name)));

-- chat media: any member writes
create policy "chat media insert" on storage.objects for insert to authenticated
  with check (bucket_id = 'chat-media' and public.is_mess_member(public.path_uuid(name)));

-- support attachments
create policy "support read" on storage.objects for select to authenticated
  using (bucket_id = 'support' and (public.path_uuid(name) = (select auth.uid())
         or public.has_permission('tickets') or public.has_permission('manager_messages')));
create policy "support insert" on storage.objects for insert to authenticated
  with check (bucket_id = 'support' and (public.path_uuid(name) = (select auth.uid()) or public.is_admin()));

-- ---------- realtime ----------
do $$
declare t text;
begin
  if not exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    create publication supabase_realtime;
  end if;
  foreach t in array array['chat_messages', 'chat_reactions', 'chat_read_state', 'meals', 'bazar_entries',
                           'deposits', 'shared_expenses', 'notices', 'notifications', 'poll_options',
                           'poll_votes', 'duty_roster', 'duty_swaps', 'entry_comments',
                           'ticket_messages', 'support_tickets', 'admin_messages', 'admin_conversations',
                           'app_config'] loop
    execute format('alter publication supabase_realtime add table public.%I', t);
  end loop;
end $$;

-- ---------- seed ----------
insert into public.admin_roles (name, description, is_locked, permissions) values
  ('Super Admin', 'সব কিছু করতে পারে', true, public.admin_permission_keys()),
  ('Support',     'Ticket, report আর manager message সামলায়', false,
     array['view_data', 'tickets', 'reports', 'manager_messages']),
  ('Moderator',   'Report দেখে, দরকারে block করে', false,
     array['view_data', 'reports', 'suspend'])
on conflict (name) do nothing;

insert into public.app_config (id, latest_version, min_version, feature_flags, support_email)
values (1, '1.0.0', '1.0.0',
        '{"chat": true, "poll": true, "duty": true, "weekly_menu": true, "pdf": true, "dark_mode": false, "push": true}',
        null)
on conflict (id) do nothing;
