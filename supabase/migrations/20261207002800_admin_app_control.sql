-- =====================================================================
-- 2800 admin panel, part 6: app control
--   * one validated update for app_config (versions, maintenance, switches, links)
--   * maintenance with an end time switches itself off (cron, every 5 minutes)
-- =====================================================================

create or replace function public._valid_version(v text)
returns boolean language sql immutable set search_path = '' as $$
  select v ~ '^\d{1,3}\.\d{1,3}\.\d{1,3}$'
$$;

-- compares x.y.z numerically: -1, 0, 1
create or replace function public._cmp_version(a text, b text)
returns int language sql immutable set search_path = '' as $$
  select case when x < y then -1 when x > y then 1 else 0 end
  from (select string_to_array(a, '.')::int[] as x, string_to_array(b, '.')::int[] as y) t
$$;

create or replace function public.admin_update_app_config(
  p_latest_version text, p_min_version text, p_soft_update boolean,
  p_maintenance boolean, p_maintenance_message text, p_maintenance_until timestamptz,
  p_feature_flags jsonb, p_privacy_url text, p_terms_url text, p_support_email text)
returns void language plpgsql security definer set search_path = '' as $$
declare old public.app_config%rowtype; v_changes jsonb := '{}'; k text;
begin
  perform public._require_permission('app_control');
  if not public._valid_version(p_latest_version) or not public._valid_version(p_min_version) then
    raise exception 'bad version' using hint = 'BAD_VERSION';
  end if;
  if public._cmp_version(p_min_version, p_latest_version) > 0 then
    raise exception 'min above latest' using hint = 'MIN_ABOVE_LATEST';
  end if;
  if p_maintenance and p_maintenance_until is not null and p_maintenance_until <= now() then
    raise exception 'end time in the past' using hint = 'UNTIL_PAST';
  end if;
  if coalesce(jsonb_typeof(p_feature_flags), '') <> 'object'
     or exists (select 1 from jsonb_each(p_feature_flags) e where jsonb_typeof(e.value) <> 'boolean') then
    raise exception 'flags must be true/false' using hint = 'BAD_FLAGS';
  end if;
  if (nullif(trim(p_privacy_url), '') is not null and trim(p_privacy_url) !~ '^https://')
     or (nullif(trim(p_terms_url), '') is not null and trim(p_terms_url) !~ '^https://') then
    raise exception 'links must be https' using hint = 'BAD_URL';
  end if;
  if nullif(trim(p_support_email), '') is not null and trim(p_support_email) !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then
    raise exception 'bad email' using hint = 'BAD_EMAIL';
  end if;

  select * into old from public.app_config where id = 1 for update;
  update public.app_config set
    latest_version = p_latest_version,
    min_version = p_min_version,
    soft_update = p_soft_update,
    maintenance = p_maintenance,
    maintenance_message = nullif(trim(p_maintenance_message), ''),
    maintenance_until = case when p_maintenance then p_maintenance_until end,
    feature_flags = old.feature_flags || p_feature_flags,
    privacy_url = nullif(trim(p_privacy_url), ''),
    terms_url = nullif(trim(p_terms_url), ''),
    support_email = nullif(trim(p_support_email), ''),
    updated_by = auth.uid()
  where id = 1;

  -- record only what changed, as {field: [from, to]}
  if old.latest_version is distinct from p_latest_version then
    v_changes := v_changes || jsonb_build_object('latest_version', jsonb_build_array(old.latest_version, p_latest_version)); end if;
  if old.min_version is distinct from p_min_version then
    v_changes := v_changes || jsonb_build_object('min_version', jsonb_build_array(old.min_version, p_min_version)); end if;
  if old.soft_update is distinct from p_soft_update then
    v_changes := v_changes || jsonb_build_object('soft_update', jsonb_build_array(old.soft_update, p_soft_update)); end if;
  if old.maintenance is distinct from p_maintenance then
    v_changes := v_changes || jsonb_build_object('maintenance', jsonb_build_array(old.maintenance, p_maintenance)); end if;
  for k in select jsonb_object_keys(p_feature_flags) loop
    if (old.feature_flags->k) is distinct from (p_feature_flags->k) then
      v_changes := v_changes || jsonb_build_object('flag:' || k, jsonb_build_array(old.feature_flags->k, p_feature_flags->k));
    end if;
  end loop;
  if old.privacy_url is distinct from nullif(trim(p_privacy_url), '') or old.terms_url is distinct from nullif(trim(p_terms_url), '')
     or old.support_email is distinct from nullif(trim(p_support_email), '') then
    v_changes := v_changes || '{"links": true}';
  end if;
  if old.maintenance_message is distinct from nullif(trim(p_maintenance_message), '')
     or old.maintenance_until is distinct from (case when p_maintenance then p_maintenance_until end) then
    v_changes := v_changes || '{"maintenance_text": true}';
  end if;
  if v_changes <> '{}' then
    perform public._audit(case
        when old.maintenance is distinct from p_maintenance then
          case when p_maintenance then 'app.maintenance_on' else 'app.maintenance_off' end
        else 'app.config' end,
      'app', '1', v_changes);
  end if;
end $$;
revoke execute on function public.admin_update_app_config(text, text, boolean, boolean, text, timestamptz, jsonb, text, text, text)
  from public, anon;
grant execute on function public.admin_update_app_config(text, text, boolean, boolean, text, timestamptz, jsonb, text, text, text)
  to authenticated;

-- direct table updates would skip validation and the audit log
drop policy if exists app_config_update on public.app_config;
revoke update on public.app_config from authenticated;

create or replace function public.end_due_maintenance()
returns void language sql security definer set search_path = '' as $$
  update public.app_config set maintenance = false, maintenance_until = null
  where maintenance and maintenance_until is not null and maintenance_until <= now()
$$;
revoke execute on function public.end_due_maintenance() from public, anon, authenticated;
select cron.schedule('end-maintenance', '*/5 * * * *', $$select public.end_due_maintenance()$$);

-- who changed the config last (shown in the panel)
create or replace function public.admin_app_config()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform public._require_permission('app_control');
  return (select to_jsonb(c) || jsonb_build_object('updated_by_name', p.full_name)
          from public.app_config c left join public.profiles p on p.id = c.updated_by where c.id = 1);
end $$;
revoke execute on function public.admin_app_config() from public, anon;
grant execute on function public.admin_app_config() to authenticated;
