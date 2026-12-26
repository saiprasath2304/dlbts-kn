-- COMMON: run in BOTH Supabase projects, AFTER 12 has finished (a separate Run).
-- Front desk logins: attendance and certificates only. Safe to run again.

-- Front desk logins: mark attendance and download certificates. Nothing else
-- (no settings, events, judges, results, reset). Run after the frontdesk role file.

create or replace function public.is_frontdesk()
returns boolean
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
begin
  -- plpgsql + text compare: safe even when the role was added in the same run (01_schema.sql).
  return exists (
    select 1 from public.profiles
    where id = auth.uid() and role::text = 'frontdesk' and is_active
  );
end;
$$;

-- Read-only access to what the desk pages show (added next to the existing policies).
drop policy if exists groups_desk_read on public.groups;
create policy groups_desk_read on public.groups for select to authenticated
  using ((select public.is_frontdesk()));
drop policy if exists events_desk_read on public.events;
create policy events_desk_read on public.events for select to authenticated
  using ((select public.is_frontdesk()));
drop policy if exists participants_desk_read on public.participants;
create policy participants_desk_read on public.participants for select to authenticated
  using ((select public.is_frontdesk()));
drop policy if exists event_participants_desk_read on public.event_participants;
create policy event_participants_desk_read on public.event_participants for select to authenticated
  using ((select public.is_frontdesk()));
drop policy if exists samithis_desk_read on public.samithis;
create policy samithis_desk_read on public.samithis for select to authenticated
  using ((select public.is_frontdesk()));
drop policy if exists registrations_desk_read on public.registrations;
create policy registrations_desk_read on public.registrations for select to authenticated
  using ((select public.is_frontdesk()));

-- Attendance: admin or front desk.
create or replace function public.admin_set_attendance(p_participant_id uuid, p_status text)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_p public.participants;
begin
  if not (public.is_admin() or public.is_frontdesk()) then
    raise exception 'FORBIDDEN';
  end if;
  if p_status is not null and p_status not in ('present', 'absent') then
    raise exception 'INVALID_REQUEST';
  end if;
  update public.participants
     set attendance = p_status,
         attendance_at = case when p_status is null then null else now() end,
         attendance_by = case when p_status is null then null else auth.uid() end
   where id = p_participant_id
  returning * into v_p;
  if not found then
    raise exception 'NOT_FOUND';
  end if;
  return jsonb_build_object('attendance', v_p.attendance, 'at', v_p.attendance_at);
end;
$$;

-- Registrations: the front desk may read any Samithi's list (for certificates).
create or replace function public.registration_samithi(p_samithi_id uuid, p_write boolean)
returns uuid
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_own uuid;
begin
  if public.is_admin() then
    if p_samithi_id is null or not exists (select 1 from public.samithis where id = p_samithi_id) then
      raise exception 'NOT_FOUND';
    end if;
    return p_samithi_id;
  end if;
  -- Front desk: read any Samithi (for certificates), never write.
  if public.is_frontdesk() then
    if p_write then
      raise exception 'FORBIDDEN';
    end if;
    if p_samithi_id is null or not exists (select 1 from public.samithis where id = p_samithi_id) then
      raise exception 'NOT_FOUND';
    end if;
    return p_samithi_id;
  end if;
  v_own := public.my_samithi_id();
  if v_own is null or (p_samithi_id is not null and p_samithi_id <> v_own) then
    raise exception 'FORBIDDEN';
  end if;
  if p_write and not public.registration_is_open() then
    raise exception 'REGISTRATION_CLOSED';
  end if;
  return v_own;
end;
$$;

-- Certificate template and layout: also for the front desk.
create or replace function public.certificate_config(p_with_data boolean default true)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
begin
  if not (public.is_admin() or public.is_frontdesk() or public.my_samithi_id() is not null) then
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

revoke execute on function public.is_frontdesk() from public, anon;
grant execute on function public.is_frontdesk() to authenticated;
