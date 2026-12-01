-- RUN THIS ONCE in Supabase -> SQL Editor (after 07_update_2026-11-30_samithi_registrations.sql).
-- Adds participation certificates: template + signature images and the layout. Safe to run again.

-- =============================================================================
-- 2026-12-01: participation certificates
--   * certificate_assets        template + DP / DEC signatures as base64 images
--                               (there is no file storage; images are resized in
--                               the browser before upload, so they stay small)
--   * app_settings 'certificate'  layout of the name / ticks / event / date /
--                               signatures, and the "held on" date
--   * certificate_config()      admins and Samithi logins (to download)
--   * admin_save_certificate_asset(), admin_save_certificate_config()
-- Safe to run more than once.
-- =============================================================================

create table if not exists public.certificate_assets (
  key text primary key check (key in ('template', 'sign_dp', 'sign_dec')),
  mime text not null check (mime in ('image/png', 'image/jpeg')),
  data text not null check (char_length(data) <= 4000000),
  updated_by uuid references public.profiles (id),
  updated_at timestamptz not null default now()
);
alter table public.certificate_assets enable row level security;
-- No policies: read and written only through the functions below.

insert into public.app_settings (key, value) values ('certificate', 'null') on conflict (key) do nothing;

-- p_with_data = false returns only which images exist (cheap, for showing buttons).
create or replace function public.certificate_config(p_with_data boolean default true)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
begin
  if not (public.is_admin() or public.my_samithi_id() is not null) then
    raise exception 'FORBIDDEN';
  end if;
  return jsonb_build_object(
    'config', (select value from public.app_settings where key = 'certificate'),
    'assets', coalesce((
      select jsonb_object_agg(a.key, jsonb_build_object(
               'mime', a.mime,
               'data', case when p_with_data then a.data end,
               'updated_at', a.updated_at))
        from public.certificate_assets a), '{}'::jsonb)
  );
end;
$$;

-- p_data null removes the image.
create or replace function public.admin_save_certificate_asset(p_key text, p_mime text, p_data text)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  perform public.assert_admin();
  if p_key not in ('template', 'sign_dp', 'sign_dec') then
    raise exception 'INVALID_REQUEST';
  end if;
  if p_data is null then
    delete from public.certificate_assets where key = p_key;
  else
    insert into public.certificate_assets (key, mime, data, updated_by, updated_at)
    values (p_key, p_mime, p_data, auth.uid(), now())
    on conflict (key) do update
      set mime = excluded.mime, data = excluded.data, updated_by = excluded.updated_by, updated_at = now();
  end if;
  perform public.log_audit(p_action => 'certificate.image_saved', p_entity_type => 'system',
                           p_new => jsonb_build_object('key', p_key, 'removed', p_data is null));
end;
$$;

create or replace function public.admin_save_certificate_config(p_config jsonb)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  perform public.assert_admin();
  if jsonb_typeof(p_config) is distinct from 'object' then
    raise exception 'INVALID_REQUEST';
  end if;
  insert into public.app_settings (key, value, updated_by) values ('certificate', p_config, auth.uid())
  on conflict (key) do update set value = excluded.value, updated_by = excluded.updated_by;
  perform public.log_audit(p_action => 'certificate.layout_saved', p_entity_type => 'system');
end;
$$;

revoke execute on function
  public.certificate_config(boolean),
  public.admin_save_certificate_asset(text, text, text),
  public.admin_save_certificate_config(jsonb)
from public, anon;

grant execute on function
  public.certificate_config(boolean),
  public.admin_save_certificate_asset(text, text, text),
  public.admin_save_certificate_config(jsonb)
to authenticated;
