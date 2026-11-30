-- RUN THIS ONCE in Supabase -> SQL Editor, AFTER 06 has finished (a separate Run).
-- Adds Samithi logins, the registration form, automatic codes (KNG3M2026001)
-- and creates the Samithi logins. Safe to run again.

-- =============================================================================
-- 2026-11-30: Samithi logins + participant registration
--   * samithis                   one row (and one login) per Samithi
--   * registrations              what a Samithi enters for each child, incl. prizes
--   * samithi_teams              one team entry per Samithi per team / group event
--   * participant_code_counters  running numbers for KNG3M2026001-style codes
--   * save_registration()        creates / updates the registration, the participant
--                                (with its code) and links the chosen events
--   * delete_registration(), samithi_form_data(), samithi_registrations()
--   * create_samithi() (SQL only), admin_add_samithi(), admin_set_registration_open()
--   * yearly reset also clears registrations, teams and code counters
-- Safe to run more than once.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- Tables
-- -----------------------------------------------------------------------------
create table if not exists public.samithis (
  id uuid primary key default gen_random_uuid(),
  name text not null unique check (char_length(btrim(name)) between 1 and 120),
  username text not null unique,
  profile_id uuid references public.profiles (id) on delete set null,
  display_order integer not null default 0,
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists public.participant_code_counters (
  prefix text primary key,
  last_no integer not null default 0
);

create table if not exists public.registrations (
  id uuid primary key default gen_random_uuid(),
  samithi_id uuid not null references public.samithis (id) on delete restrict,
  participant_id uuid references public.participants (id) on delete set null,
  name text not null check (char_length(btrim(name)) between 1 and 200),
  group_id uuid not null references public.groups (id) on delete restrict,
  gender text not null check (gender in ('M', 'F')),
  dob date,
  doj date,
  group2_exam boolean not null default false,
  event1_id uuid references public.events (id) on delete restrict,
  event1_prize text check (event1_prize in ('first', 'second', 'third')),
  event2_id uuid references public.events (id) on delete restrict,
  event2_prize text check (event2_prize in ('first', 'second', 'third')),
  team_event_id uuid references public.events (id) on delete restrict,
  team_prize text check (team_prize in ('first', 'second', 'third')),
  group_event_id uuid references public.events (id) on delete restrict,
  group_event_prize text check (group_event_prize in ('first', 'second', 'third')),
  created_by uuid references public.profiles (id),
  updated_by uuid references public.profiles (id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists registrations_samithi_idx on public.registrations (samithi_id);
drop trigger if exists registrations_updated_at on public.registrations;
create trigger registrations_updated_at before update on public.registrations
  for each row execute function public.set_updated_at();

create table if not exists public.samithi_teams (
  samithi_id uuid not null references public.samithis (id) on delete cascade,
  event_id uuid not null references public.events (id) on delete cascade,
  participant_id uuid not null references public.participants (id) on delete cascade,
  primary key (samithi_id, event_id)
);

alter table public.participants add column if not exists gender text;
do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'participants_gender_check') then
    alter table public.participants add constraint participants_gender_check
      check (gender is null or gender in ('M', 'F'));
  end if;
end;
$$;

-- Registration starts open; the admin closes it from the Samithis page.
insert into public.app_settings (key, value) values ('registration_open', 'true') on conflict (key) do nothing;

-- -----------------------------------------------------------------------------
-- Row level security: admins read everything, a Samithi login reads its own rows.
-- All writes go through the functions below.
-- -----------------------------------------------------------------------------
alter table public.samithis enable row level security;
alter table public.registrations enable row level security;
alter table public.samithi_teams enable row level security;
alter table public.participant_code_counters enable row level security;

drop policy if exists samithis_read on public.samithis;
create policy samithis_read on public.samithis for select to authenticated
  using ((select public.is_admin()) or profile_id = (select auth.uid()));

drop policy if exists registrations_read on public.registrations;
create policy registrations_read on public.registrations for select to authenticated
  using (
    (select public.is_admin())
    or samithi_id in (select s.id from public.samithis s where s.profile_id = (select auth.uid()))
  );

drop policy if exists samithi_teams_read on public.samithi_teams;
create policy samithi_teams_read on public.samithi_teams for select to authenticated
  using ((select public.is_admin()));

grant select on public.samithis, public.registrations, public.samithi_teams to authenticated;

-- -----------------------------------------------------------------------------
-- Helpers
-- -----------------------------------------------------------------------------
create or replace function public.registration_is_open()
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select coalesce((select (value #>> '{}')::boolean from public.app_settings where key = 'registration_open'), true);
$$;

create or replace function public.admin_set_registration_open(p_open boolean)
returns boolean
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  perform public.assert_admin();
  insert into public.app_settings (key, value, updated_by)
  values ('registration_open', to_jsonb(coalesce(p_open, false)), auth.uid())
  on conflict (key) do update set value = excluded.value, updated_by = excluded.updated_by;
  perform public.log_audit(p_action => case when p_open then 'registration.opened' else 'registration.closed' end,
                           p_entity_type => 'system');
  return coalesce(p_open, false);
end;
$$;

-- The Samithi that belongs to the signed-in login (null for everyone else).
create or replace function public.my_samithi_id()
returns uuid
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select id from public.samithis where profile_id = auth.uid() and is_active limit 1;
$$;

-- Next free code for a prefix, e.g. KNG3M2026 -> KNG3M2026001, KNG3M2026002...
create or replace function public.next_participant_code(p_prefix text)
returns text
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_no integer;
  v_code text;
begin
  loop
    insert into public.participant_code_counters (prefix, last_no) values (p_prefix, 1)
    on conflict (prefix) do update set last_no = participant_code_counters.last_no + 1
    returning last_no into v_no;
    v_code := p_prefix || lpad(v_no::text, 3, '0');
    -- Skip numbers already taken (e.g. by an Excel import).
    exit when not exists (select 1 from public.participants where code = v_code);
  end loop;
  return v_code;
end;
$$;

-- KN + G<group number> + M/F + year, e.g. KNG3M2026
create or replace function public.participant_code_prefix(p_group_id uuid, p_gender text)
returns text
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select 'KN' || 'G' || coalesce(nullif(regexp_replace(g.code, '\D', '', 'g'), ''), upper(g.code))
         || p_gender
         || coalesce((select value #>> '{}' from public.app_settings where key = 'event_year'),
                     extract(year from now())::text)
    from public.groups g where g.id = p_group_id;
$$;

-- Rebuild a Samithi's team entry for one team / group event from its registrations.
create or replace function public.refresh_samithi_team(p_samithi_id uuid, p_event_id uuid)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_members text;
  v_samithi public.samithis;
  v_event public.events;
  v_pid uuid;
begin
  select * into v_samithi from public.samithis where id = p_samithi_id;
  select * into v_event from public.events where id = p_event_id;
  if v_samithi.id is null or v_event.id is null then
    return;
  end if;

  select string_agg(r.name, ', ' order by r.name) into v_members
    from public.registrations r
   where r.samithi_id = p_samithi_id
     and p_event_id in (r.event1_id, r.event2_id, r.team_event_id, r.group_event_id);

  select t.participant_id into v_pid
    from public.samithi_teams t where t.samithi_id = p_samithi_id and t.event_id = p_event_id;

  if v_members is null then
    if v_pid is not null then
      update public.event_participants set is_active = false
       where event_id = p_event_id and participant_id = v_pid and is_active;
      update public.participants set is_active = false, members = null where id = v_pid;
    end if;
    return;
  end if;

  if v_pid is null then
    insert into public.participants (code, name, kind, group_id, affiliation, members)
    values (public.next_participant_code('KNT' || coalesce(
              (select value #>> '{}' from public.app_settings where key = 'event_year'),
              extract(year from now())::text)),
            left(v_samithi.name || ' – ' || v_event.name, 200), 'team', v_event.group_id,
            v_samithi.name, left(v_members, 1000))
    returning id into v_pid;
    insert into public.samithi_teams (samithi_id, event_id, participant_id)
    values (p_samithi_id, p_event_id, v_pid);
  else
    update public.participants
       set members = left(v_members, 1000), affiliation = v_samithi.name, is_active = true
     where id = v_pid;
  end if;

  insert into public.event_participants (event_id, participant_id, is_active)
  values (p_event_id, v_pid, true)
  on conflict (event_id, participant_id) do update set is_active = true;
end;
$$;

-- The caller's Samithi, checked: admins may act for any Samithi, a Samithi
-- login only for its own and only while registration is open.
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

-- -----------------------------------------------------------------------------
-- What the registration form needs: the Samithi, groups and their active events.
-- -----------------------------------------------------------------------------
create or replace function public.samithi_form_data(p_samithi_id uuid default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_samithi uuid := public.registration_samithi(p_samithi_id, false);
begin
  return jsonb_build_object(
    'samithi', (select jsonb_build_object('id', id, 'name', name) from public.samithis where id = v_samithi),
    'registration_open', public.registration_is_open(),
    'groups', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', g.id, 'code', g.code, 'name', g.name,
               'events', coalesce((
                 select jsonb_agg(jsonb_build_object('id', e.id, 'code', e.code, 'name', e.name,
                                                     'participation', e.participation)
                                  order by e.display_order, e.name)
                   from public.events e where e.group_id = g.id and e.is_active), '[]'::jsonb))
             order by g.display_order, g.name)
        from public.groups g where g.is_active), '[]'::jsonb)
  );
end;
$$;

-- A Samithi's registrations with event names and the child's code.
create or replace function public.samithi_registrations(p_samithi_id uuid default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_samithi uuid := public.registration_samithi(p_samithi_id, false);
begin
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', r.id, 'name', r.name, 'group_id', r.group_id, 'group', g.name, 'gender', r.gender,
             'dob', r.dob, 'doj', r.doj, 'group2_exam', r.group2_exam,
             'event1_id', r.event1_id, 'event1', e1.name, 'event1_prize', r.event1_prize,
             'event2_id', r.event2_id, 'event2', e2.name, 'event2_prize', r.event2_prize,
             'team_event_id', r.team_event_id, 'team_event', et.name, 'team_prize', r.team_prize,
             'group_event_id', r.group_event_id, 'group_event', eg.name,
             'group_event_prize', r.group_event_prize,
             'code', p.code, 'created_at', r.created_at)
           order by r.created_at desc)
      from public.registrations r
      join public.groups g on g.id = r.group_id
      left join public.participants p on p.id = r.participant_id
      left join public.events e1 on e1.id = r.event1_id
      left join public.events e2 on e2.id = r.event2_id
      left join public.events et on et.id = r.team_event_id
      left join public.events eg on eg.id = r.group_event_id
     where r.samithi_id = v_samithi), '[]'::jsonb);
end;
$$;

-- -----------------------------------------------------------------------------
-- Save a registration (p_id null = new). In one go: saves the form, creates or
-- updates the participant and its code, links individual events and rebuilds
-- the Samithi's team entries.
--   p_data: name, group_id, gender (M/F), dob, doj (YYYY-MM-DD), group2_exam,
--           event1_id, event1_prize, event2_id, event2_prize, team_event_id,
--           team_prize, group_event_id, group_event_prize
--   prizes: first | second | third | null
-- -----------------------------------------------------------------------------
create or replace function public.save_registration(p_id uuid, p_samithi_id uuid, p_data jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_samithi uuid;
  v_samithi_name text;
  v_reg public.registrations;
  v_old_events uuid[] := '{}';
  v_name text := btrim(coalesce(p_data ->> 'name', ''));
  v_group uuid := nullif(p_data ->> 'group_id', '')::uuid;
  v_gender text := upper(btrim(coalesce(p_data ->> 'gender', '')));
  v_dob date;
  v_doj date;
  v_e1 uuid := nullif(p_data ->> 'event1_id', '')::uuid;
  v_e2 uuid := nullif(p_data ->> 'event2_id', '')::uuid;
  v_et uuid := nullif(p_data ->> 'team_event_id', '')::uuid;
  v_eg uuid := nullif(p_data ->> 'group_event_id', '')::uuid;
  v_prizes text[] := array[nullif(p_data ->> 'event1_prize', ''), nullif(p_data ->> 'event2_prize', ''),
                           nullif(p_data ->> 'team_prize', ''), nullif(p_data ->> 'group_event_prize', '')];
  v_pid uuid;
  v_code text;
  v_prefix text;
  v_individual uuid[];
  v_ev record;
begin
  v_samithi := public.registration_samithi(p_samithi_id, true);
  select name into v_samithi_name from public.samithis where id = v_samithi;

  -- Validation
  if v_name = '' or char_length(v_name) > 200 then
    raise exception 'NAME_REQUIRED';
  end if;
  if v_gender not in ('M', 'F') then
    raise exception 'GENDER_REQUIRED';
  end if;
  if v_group is null or not exists (
    select 1 from public.groups where id = v_group and is_active and code ~ '\d') then
    raise exception 'GROUP_REQUIRED';
  end if;
  begin
    v_dob := nullif(p_data ->> 'dob', '')::date;
    v_doj := nullif(p_data ->> 'doj', '')::date;
  exception when others then
    raise exception 'INVALID_DOB';
  end;
  if v_dob is null then
    raise exception 'DOB_REQUIRED';
  end if;
  if coalesce(v_e1, v_e2, v_et, v_eg) is null then
    raise exception 'NO_EVENTS';
  end if;
  if v_e1 = v_e2 then
    raise exception 'SAME_EVENT';
  end if;
  if exists (select 1 from unnest(v_prizes) p where p is not null and p not in ('first', 'second', 'third')) then
    raise exception 'INVALID_REQUEST';
  end if;
  for v_ev in
    select x.slot, e.id, e.code, e.is_active, g.id as group_id, g.code as group_code
      from (values (1, v_e1), (2, v_e2), (3, v_et), (4, v_eg)) as x(slot, event_id)
      left join public.events e on e.id = x.event_id
      left join public.groups g on g.id = e.group_id
     where x.event_id is not null
  loop
    if v_ev.id is null or not v_ev.is_active then
      raise exception 'NOT_FOUND';
    end if;
    if (v_ev.slot in (1, 2) and v_ev.group_id <> v_group)
       or (v_ev.slot = 3 and v_ev.group_code <> 'team')
       or (v_ev.slot = 4 and v_ev.group_code <> 'gevent') then
      raise exception 'EVENT_NOT_ALLOWED';
    end if;
    if (v_ev.code like '%boys' and v_gender = 'F') or (v_ev.code like '%girls' and v_gender = 'M') then
      raise exception 'EVENT_GENDER';
    end if;
  end loop;

  -- The registration itself
  if p_id is null then
    insert into public.registrations (samithi_id, name, group_id, gender, dob, doj, group2_exam,
                                      event1_id, event1_prize, event2_id, event2_prize,
                                      team_event_id, team_prize, group_event_id, group_event_prize,
                                      created_by, updated_by)
    values (v_samithi, v_name, v_group, v_gender, v_dob, v_doj,
            coalesce((p_data ->> 'group2_exam')::boolean, false),
            v_e1, case when v_e1 is not null then v_prizes[1] end,
            v_e2, case when v_e2 is not null then v_prizes[2] end,
            v_et, case when v_et is not null then v_prizes[3] end,
            v_eg, case when v_eg is not null then v_prizes[4] end,
            auth.uid(), auth.uid())
    returning * into v_reg;
  else
    select * into v_reg from public.registrations where id = p_id for update;
    if v_reg.id is null then
      raise exception 'NOT_FOUND';
    end if;
    if v_reg.samithi_id <> v_samithi then
      raise exception 'FORBIDDEN';
    end if;
    v_old_events := array_remove(array[v_reg.event1_id, v_reg.event2_id, v_reg.team_event_id, v_reg.group_event_id], null);
    update public.registrations
       set name = v_name, group_id = v_group, gender = v_gender, dob = v_dob, doj = v_doj,
           group2_exam = coalesce((p_data ->> 'group2_exam')::boolean, false),
           event1_id = v_e1, event1_prize = case when v_e1 is not null then v_prizes[1] end,
           event2_id = v_e2, event2_prize = case when v_e2 is not null then v_prizes[2] end,
           team_event_id = v_et, team_prize = case when v_et is not null then v_prizes[3] end,
           group_event_id = v_eg, group_event_prize = case when v_eg is not null then v_prizes[4] end,
           updated_by = auth.uid()
     where id = v_reg.id
    returning * into v_reg;
  end if;

  -- The participant and its code (a new code only if group or gender changed)
  v_prefix := public.participant_code_prefix(v_group, v_gender);
  v_pid := v_reg.participant_id;
  if v_pid is null or not exists (select 1 from public.participants where id = v_pid) then
    v_code := public.next_participant_code(v_prefix);
    insert into public.participants (code, name, kind, group_id, affiliation, dob, gender)
    values (v_code, v_name, 'individual', v_group, v_samithi_name, v_dob, v_gender)
    returning id into v_pid;
    update public.registrations set participant_id = v_pid where id = v_reg.id;
  else
    select code into v_code from public.participants where id = v_pid;
    if left(v_code, char_length(v_prefix)) <> v_prefix then
      v_code := public.next_participant_code(v_prefix);
    end if;
    update public.participants
       set code = v_code, name = v_name, group_id = v_group, affiliation = v_samithi_name,
           dob = v_dob, gender = v_gender, is_active = true
     where id = v_pid;
  end if;

  -- Individual events go on the child; team events go on the Samithi's team entry.
  select coalesce(array_agg(e.id), '{}') into v_individual
    from public.events e
   where e.id in (v_e1, v_e2, v_et, v_eg) and e.participation = 'individual';
  update public.event_participants set is_active = false
   where participant_id = v_pid and is_active and not (event_id = any (v_individual));
  insert into public.event_participants (event_id, participant_id, is_active)
  select unnest(v_individual), v_pid, true
  on conflict (event_id, participant_id) do update set is_active = true;

  for v_ev in
    select distinct e.id from public.events e
     where e.participation = 'team'
       and e.id = any (v_old_events || array_remove(array[v_e1, v_e2, v_et, v_eg], null))
  loop
    perform public.refresh_samithi_team(v_samithi, v_ev.id);
  end loop;

  perform public.log_audit(
    p_action => case when p_id is null then 'registration.created' else 'registration.updated' end,
    p_entity_type => 'registration', p_entity_id => v_reg.id, p_participant_id => v_pid,
    p_new => jsonb_build_object('code', v_code, 'samithi', v_samithi_name, 'name', v_name));

  return jsonb_build_object('id', v_reg.id, 'participant_id', v_pid, 'code', v_code);
end;
$$;

create or replace function public.delete_registration(p_id uuid)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_reg public.registrations;
  v_samithi uuid;
  v_ev uuid;
begin
  select * into v_reg from public.registrations where id = p_id for update;
  if v_reg.id is null then
    raise exception 'NOT_FOUND';
  end if;
  v_samithi := public.registration_samithi(v_reg.samithi_id, true);

  if v_reg.participant_id is not null then
    update public.event_participants set is_active = false
     where participant_id = v_reg.participant_id and is_active;
    update public.participants set is_active = false where id = v_reg.participant_id;
  end if;
  delete from public.registrations where id = v_reg.id;

  for v_ev in
    select e.id from public.events e
     where e.participation = 'team'
       and e.id in (v_reg.event1_id, v_reg.event2_id, v_reg.team_event_id, v_reg.group_event_id)
  loop
    perform public.refresh_samithi_team(v_samithi, v_ev);
  end loop;

  perform public.log_audit(p_action => 'registration.deleted', p_entity_type => 'registration',
                           p_entity_id => v_reg.id, p_participant_id => v_reg.participant_id,
                           p_old => jsonb_build_object('name', v_reg.name));
end;
$$;

-- -----------------------------------------------------------------------------
-- Samithi accounts. Username = the name in lower case without spaces,
-- password = "pwd-" + username, e.g. brindavannagar / pwd-brindavannagar.
-- -----------------------------------------------------------------------------
create or replace function public.create_samithi(p_name text, p_order integer default null)
returns uuid
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_name text := btrim(regexp_replace(coalesce(p_name, ''), '\s+', ' ', 'g'));
  v_user text := lower(regexp_replace(coalesce(p_name, ''), '[^A-Za-z0-9]', '', 'g'));
  v_profile uuid;
  v_id uuid;
begin
  if v_name = '' or char_length(v_user) < 3 then
    raise exception 'INVALID_USERNAME' using detail = p_name;
  end if;
  select id into v_id from public.samithis where lower(name) = lower(v_name);
  if v_id is not null then
    return v_id;
  end if;
  if exists (select 1 from public.profiles where username = v_user and role <> 'samithi') then
    raise exception 'UNIQUE' using detail = v_user;
  end if;
  v_profile := public.create_account(v_user, 'pwd-' || v_user, v_name || ' Samithi', 'samithi');
  insert into public.samithis (name, username, profile_id, display_order)
  values (v_name, v_user, v_profile,
          coalesce(p_order, (select coalesce(max(display_order), 0) + 1 from public.samithis)))
  returning id into v_id;
  return v_id;
end;
$$;

create or replace function public.admin_add_samithi(p_name text)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_id uuid;
  v_s public.samithis;
begin
  perform public.assert_admin();
  if exists (select 1 from public.samithis where lower(name) = lower(btrim(p_name))) then
    raise exception 'UNIQUE';
  end if;
  v_id := public.create_samithi(p_name);
  select * into v_s from public.samithis where id = v_id;
  perform public.log_audit(p_action => 'samithi.created', p_entity_type => 'samithi', p_entity_id => v_id,
                           p_new => jsonb_build_object('name', v_s.name, 'username', v_s.username));
  return jsonb_build_object('id', v_s.id, 'name', v_s.name, 'username', v_s.username);
end;
$$;

-- -----------------------------------------------------------------------------
-- Yearly reset also clears registrations, Samithi teams and code counters
-- (Samithis and their logins are kept).
-- -----------------------------------------------------------------------------
create or replace function public.admin_reset_event_data(p_confirm text)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_counts jsonb;
begin
  perform public.assert_admin();
  if p_confirm is distinct from 'RESET' then
    raise exception 'CONFIRMATION_REQUIRED';
  end if;

  select jsonb_build_object(
    'participants', (select count(*) from public.participants),
    'registrations', (select count(*) from public.registrations),
    'marks', (select count(*) from public.criterion_scores),
    'submitted', (select count(*) from public.submissions where status in ('submitted', 'resubmitted')),
    'finalized_events', (select count(*) from public.result_finalizations where status = 'active')
  ) into v_counts;

  perform set_config('app.reset_mode', 'on', true);
  delete from public.result_finalizations where true;
  delete from public.tie_resolutions where true;
  delete from public.report_records where true;
  delete from public.correction_requests where true;
  delete from public.reopening_requests where true;
  delete from public.participant_requests where true;
  delete from public.participant_remarks where true;
  delete from public.submission_rounds where true;
  delete from public.submission_transitions where true;
  delete from public.score_history where true;
  delete from public.criterion_scores where true;
  delete from public.samithi_teams where true;
  delete from public.registrations where true;
  delete from public.participant_code_counters where true;
  delete from public.event_participants where true;
  delete from public.participants where true;
  update public.submissions
     set status = 'not_started', version = 0, round = 0,
         submitted_at = null, submitted_by = null, last_saved_at = null
   where true;
  perform set_config('app.reset_mode', '', true);

  perform public.log_audit(p_action => 'system.reset', p_entity_type => 'system', p_metadata => v_counts,
                           p_reason => 'Reset all participants and marks for a new year');
  return v_counts;
end;
$$;

-- -----------------------------------------------------------------------------
-- Privileges
-- -----------------------------------------------------------------------------
revoke execute on function
  public.registration_is_open(),
  public.admin_set_registration_open(boolean),
  public.my_samithi_id(),
  public.next_participant_code(text),
  public.participant_code_prefix(uuid, text),
  public.refresh_samithi_team(uuid, uuid),
  public.registration_samithi(uuid, boolean),
  public.samithi_form_data(uuid),
  public.samithi_registrations(uuid),
  public.save_registration(uuid, uuid, jsonb),
  public.delete_registration(uuid),
  public.create_samithi(text, integer),
  public.admin_add_samithi(text)
from public, anon;

-- Internal helpers stay private (only callable from the functions above / SQL editor).
revoke execute on function
  public.next_participant_code(text),
  public.refresh_samithi_team(uuid, uuid),
  public.create_samithi(text, integer)
from authenticated;

grant execute on function
  public.registration_is_open(),
  public.admin_set_registration_open(boolean),
  public.my_samithi_id(),
  public.participant_code_prefix(uuid, text),
  public.registration_samithi(uuid, boolean),
  public.samithi_form_data(uuid),
  public.samithi_registrations(uuid),
  public.save_registration(uuid, uuid, jsonb),
  public.delete_registration(uuid),
  public.admin_add_samithi(text),
  public.admin_reset_event_data(text)
to authenticated;

-- The 22 Samithis and their logins (username = name without spaces, password = pwd-<username>).
do $samithis$
begin
  perform public.create_samithi('Adambakkam', 1);
  perform public.create_samithi('Brindavan Nagar', 2);
  perform public.create_samithi('Chitlapakkam', 3);
  perform public.create_samithi('Chrompet', 4);
  perform public.create_samithi('Chrompet West', 5);
  perform public.create_samithi('Jayendra Nagar', 6);
  perform public.create_samithi('Kannamal Nagar', 7);
  perform public.create_samithi('Kizhkattalai', 8);
  perform public.create_samithi('Madambakkam', 9);
  perform public.create_samithi('Madipakkam', 10);
  perform public.create_samithi('Mahalakshmi Nagar', 11);
  perform public.create_samithi('Meenambakkam', 12);
  perform public.create_samithi('Moovarasampet', 13);
  perform public.create_samithi('Nanganallur Main', 14);
  perform public.create_samithi('Nanganallur South', 15);
  perform public.create_samithi('Nanmangalam', 16);
  perform public.create_samithi('Nemilichery', 17);
  perform public.create_samithi('Pallavaram', 18);
  perform public.create_samithi('Pammal', 19);
  perform public.create_samithi('Pozhichalur', 20);
  perform public.create_samithi('Ullagaram', 21);
  perform public.create_samithi('VGP Rajakilpakkam', 22);
end;
$samithis$;

-- Check: the Samithi logins
select name, username, 'pwd-' || username as password from public.samithis order by display_order;
