-- COMMON: run in BOTH Supabase projects (district and state), after 10.
-- Participant code format set by the admin (Settings -> Participant codes).
-- Existing codes stay exactly the same. Safe to run again.

-- Participant code format, set by the admin (Settings -> Participant codes).
-- The default gives exactly the codes used so far: KNG3M2026001 (children), KNT2026001 (teams).
-- Tokens: {PREFIX} {GROUP} {GENDER} {YEAR} {SEQ}  ({SEQ} must be last).
-- Locked once any Samithi registration exists, so codes never change format half-way.

insert into public.app_settings (key, value) values
  ('code_format', '{"prefix":"KN","child":"{PREFIX}G{GROUP}{GENDER}{YEAR}{SEQ}","team":"{PREFIX}T{YEAR}{SEQ}","digits":3}'::jsonb)
on conflict (key) do nothing;

-- The saved format, with defaults for anything missing.
create or replace function public.code_format()
returns jsonb
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select '{"prefix":"KN","child":"{PREFIX}G{GROUP}{GENDER}{YEAR}{SEQ}","team":"{PREFIX}T{YEAR}{SEQ}","digits":3}'::jsonb
         || coalesce((select value from public.app_settings where key = 'code_format' and jsonb_typeof(value) = 'object'), '{}'::jsonb);
$$;

-- Everything before {SEQ}, with the tokens filled in, e.g. KNG3M2026.
create or replace function public.render_code_prefix(p_template text, p_group_id uuid, p_gender text)
returns text
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select replace(replace(replace(replace(replace(p_template,
           '{SEQ}', ''),
           '{PREFIX}', public.code_format() ->> 'prefix'),
           '{GROUP}', coalesce((select coalesce(nullif(regexp_replace(g.code, '\D', '', 'g'), ''), upper(g.code))
                                  from public.groups g where g.id = p_group_id), '')),
           '{GENDER}', coalesce(p_gender, '')),
           '{YEAR}', coalesce((select value #>> '{}' from public.app_settings where key = 'event_year'),
                              extract(year from now())::text));
$$;

-- Child code prefix, e.g. KNG3M2026 (same signature as before).
create or replace function public.participant_code_prefix(p_group_id uuid, p_gender text)
returns text
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select public.render_code_prefix(public.code_format() ->> 'child', p_group_id, p_gender);
$$;

-- Team code prefix, e.g. KNT2026.
create or replace function public.team_code_prefix(p_group_id uuid)
returns text
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select public.render_code_prefix(public.code_format() ->> 'team', p_group_id, null);
$$;

-- Next free code for a prefix; the number of digits comes from the format.
create or replace function public.next_participant_code(p_prefix text)
returns text
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_no integer;
  v_code text;
  v_digits integer := coalesce((public.code_format() ->> 'digits')::integer, 3);
begin
  loop
    insert into public.participant_code_counters (prefix, last_no) values (p_prefix, 1)
    on conflict (prefix) do update set last_no = participant_code_counters.last_no + 1
    returning last_no into v_no;
    v_code := p_prefix || lpad(v_no::text, greatest(v_digits, char_length(v_no::text)), '0');
    -- Skip numbers already taken (e.g. by an Excel import).
    exit when not exists (select 1 from public.participants where code = v_code);
  end loop;
  return v_code;
end;
$$;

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
    values (public.next_participant_code(public.team_code_prefix(v_event.group_id)),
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

-- For the admin Settings page: the format and whether it is locked.
create or replace function public.code_format_info()
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
begin
  perform public.assert_admin();
  return public.code_format()
         || jsonb_build_object('locked', exists (select 1 from public.registrations));
end;
$$;

create or replace function public.admin_save_code_format(p_format jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_prefix text := upper(btrim(coalesce(p_format ->> 'prefix', '')));
  v_child text := btrim(coalesce(p_format ->> 'child', ''));
  v_team text := btrim(coalesce(p_format ->> 'team', ''));
  v_digits integer;
  v_new jsonb;
  t text;
begin
  perform public.assert_admin();
  begin
    v_digits := (p_format ->> 'digits')::integer;
  exception when others then
    raise exception 'CODE_FORMAT_INVALID';
  end;
  if v_prefix !~ '^[A-Z0-9]{1,12}$' or v_digits is null or v_digits not between 2 and 6 then
    raise exception 'CODE_FORMAT_INVALID';
  end if;
  foreach t in array array[v_child, v_team] loop
    if right(t, 5) <> '{SEQ}' or (char_length(t) - char_length(replace(t, '{SEQ}', ''))) <> 5
       or replace(replace(replace(replace(replace(t, '{PREFIX}', ''), '{GROUP}', ''), '{GENDER}', ''),
                  '{YEAR}', ''), '{SEQ}', '') !~ '^[A-Z0-9-]*$' then
      raise exception 'CODE_FORMAT_INVALID';
    end if;
  end loop;

  v_new := jsonb_build_object('prefix', v_prefix, 'child', v_child, 'team', v_team, 'digits', v_digits);
  if v_new is distinct from (public.code_format() - 'locked')
     and exists (select 1 from public.registrations) then
    raise exception 'CODE_FORMAT_LOCKED';
  end if;

  insert into public.app_settings (key, value, updated_by) values ('code_format', v_new, auth.uid())
  on conflict (key) do update set value = excluded.value, updated_by = excluded.updated_by;
  perform public.log_audit(p_action => 'settings.code_format_saved', p_entity_type => 'system',
                           p_new => v_new);
  return v_new;
end;
$$;

revoke execute on function
  public.code_format(),
  public.render_code_prefix(text, uuid, text),
  public.team_code_prefix(uuid),
  public.code_format_info(),
  public.admin_save_code_format(jsonb)
from public, anon;
revoke execute on function
  public.code_format(),
  public.render_code_prefix(text, uuid, text),
  public.team_code_prefix(uuid)
from authenticated;
grant execute on function
  public.code_format_info(),
  public.admin_save_code_format(jsonb)
to authenticated;
