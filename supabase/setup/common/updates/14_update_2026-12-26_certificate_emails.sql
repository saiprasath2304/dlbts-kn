-- COMMON: run in BOTH Supabase projects, after 13.
-- Optional email on registrations; certificates are emailed when a child is marked Present. Safe to run again.

-- Certificates by email: an optional email on each registration; when the child is
-- marked Present, their certificate is queued and the app sends it through Resend.

alter table public.registrations add column if not exists email text;
alter table public.registrations drop constraint if exists registrations_email_check;
alter table public.registrations add constraint registrations_email_check
  check (email is null or (char_length(email) <= 200 and email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$'));

-- One row per child: pending -> sending -> sent / failed.
create table if not exists public.certificate_emails (
  registration_id uuid primary key references public.registrations (id) on delete cascade,
  email text not null,
  status text not null default 'pending' check (status in ('pending', 'sending', 'sent', 'failed')),
  attempts integer not null default 0,
  last_error text,
  resend_id text,
  sent_at timestamptz,
  updated_at timestamptz not null default now()
);
create index if not exists certificate_emails_status_idx on public.certificate_emails (status);

alter table public.certificate_emails enable row level security;
drop policy if exists certificate_emails_read on public.certificate_emails;
create policy certificate_emails_read on public.certificate_emails for select to authenticated
  using ((select public.is_admin()) or (select public.is_frontdesk()));
grant select on public.certificate_emails to authenticated;

-- Queue (or re-queue) one child. A certificate already sent to the same address is not sent again.
create or replace function public.queue_certificate_email(p_registration_id uuid)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_email text;
begin
  select r.email into v_email
    from public.registrations r
    join public.participants p on p.id = r.participant_id
   where r.id = p_registration_id and p.attendance = 'present';
  if v_email is null then
    return;
  end if;
  insert into public.certificate_emails (registration_id, email, status, updated_at)
  values (p_registration_id, v_email, 'pending', now())
  on conflict (registration_id) do update
    set email = excluded.email, status = 'pending', last_error = null, updated_at = now()
    where certificate_emails.status <> 'sent' or certificate_emails.email <> excluded.email;
end;
$$;

-- Marked Present (attendance page, front desk or an approved "confirm present" request).
create or replace function public.queue_certificate_on_present()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_id uuid;
begin
  if new.attendance = 'present' and old.attendance is distinct from 'present' then
    for v_id in select id from public.registrations where participant_id = new.id loop
      perform public.queue_certificate_email(v_id);
    end loop;
  end if;
  return new;
end;
$$;
drop trigger if exists participants_certificate_email on public.participants;
create trigger participants_certificate_email after update of attendance on public.participants
  for each row execute function public.queue_certificate_on_present();

-- Email added or changed later for a child who is already present.
create or replace function public.queue_certificate_on_email()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if new.email is not null and new.email is distinct from old.email then
    perform public.queue_certificate_email(new.id);
  end if;
  return new;
end;
$$;
drop trigger if exists registrations_certificate_email on public.registrations;
create trigger registrations_certificate_email after update of email on public.registrations
  for each row execute function public.queue_certificate_on_email();

-- For the app's sender (admin or front desk): take up to p_limit pending emails
-- (optionally only those of one participant). Rows stuck in "sending" for 10 minutes are retried.
create or replace function public.claim_certificate_emails(p_participant_id uuid default null, p_limit integer default 10)
returns table (registration_id uuid, samithi_id uuid, email text)
language plpgsql
security definer
set search_path = public, pg_temp
as $$
#variable_conflict use_column
begin
  if not (public.is_admin() or public.is_frontdesk()) then
    raise exception 'FORBIDDEN';
  end if;
  return query
  with picked as (
    select ce.registration_id
      from public.certificate_emails ce
      join public.registrations r on r.id = ce.registration_id
     where (ce.status = 'pending' or (ce.status = 'sending' and ce.updated_at < now() - interval '10 minutes'))
       and (p_participant_id is null or r.participant_id = p_participant_id)
     order by ce.updated_at
     limit greatest(1, least(coalesce(p_limit, 10), 50))
     for update of ce skip locked
  )
  update public.certificate_emails ce
     set status = 'sending', attempts = ce.attempts + 1, updated_at = now()
    from picked, public.registrations r
   where ce.registration_id = picked.registration_id and r.id = ce.registration_id
  returning ce.registration_id, r.samithi_id, ce.email;
end;
$$;

create or replace function public.finish_certificate_email(p_registration_id uuid, p_ok boolean,
                                                           p_error text default null, p_resend_id text default null)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if not (public.is_admin() or public.is_frontdesk()) then
    raise exception 'FORBIDDEN';
  end if;
  update public.certificate_emails
     set status = case when p_ok then 'sent' else 'failed' end,
         last_error = case when p_ok then null else left(p_error, 300) end,
         resend_id = coalesce(p_resend_id, resend_id),
         sent_at = case when p_ok then now() else sent_at end,
         updated_at = now()
   where registration_id = p_registration_id and status = 'sending';
end;
$$;

-- "Resend" button: queue again even if it was sent before.
create or replace function public.resend_certificate_email(p_registration_id uuid)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if not (public.is_admin() or public.is_frontdesk()) then
    raise exception 'FORBIDDEN';
  end if;
  update public.certificate_emails set status = 'pending', last_error = null, updated_at = now()
   where registration_id = p_registration_id and status <> 'sending';
  if not found then
    perform public.queue_certificate_email(p_registration_id);
  end if;
end;
$$;

-- "Send failed again" button: every failed email back to pending.
create or replace function public.retry_failed_certificate_emails()
returns integer
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_n integer;
begin
  if not (public.is_admin() or public.is_frontdesk()) then
    raise exception 'FORBIDDEN';
  end if;
  update public.certificate_emails set status = 'pending', last_error = null, updated_at = now()
   where status = 'failed';
  get diagnostics v_n = row_count;
  return v_n;
end;
$$;

-- Registration form: saves the optional email too.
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
  v_email text := nullif(lower(btrim(coalesce(p_data ->> 'email', ''))), '');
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
  if v_email is not null and (char_length(v_email) > 200
     or v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$') then
    raise exception 'INVALID_EMAIL';
  end if;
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
                                      email, created_by, updated_by)
    values (v_samithi, v_name, v_group, v_gender, v_dob, v_doj,
            coalesce((p_data ->> 'group2_exam')::boolean, false),
            v_e1, case when v_e1 is not null then v_prizes[1] end,
            v_e2, case when v_e2 is not null then v_prizes[2] end,
            v_et, case when v_et is not null then v_prizes[3] end,
            v_eg, case when v_eg is not null then v_prizes[4] end,
            v_email, auth.uid(), auth.uid())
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
           email = v_email, updated_by = auth.uid()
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

-- Samithi list: includes the email and its certificate email status.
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
             'code', p.code, 'attendance', p.attendance, 'created_at', r.created_at,
             'email', r.email, 'email_status', ce.status)
           order by r.created_at desc)
      from public.registrations r
      join public.groups g on g.id = r.group_id
      left join public.participants p on p.id = r.participant_id
      left join public.certificate_emails ce on ce.registration_id = r.id
      left join public.events e1 on e1.id = r.event1_id
      left join public.events e2 on e2.id = r.event2_id
      left join public.events et on et.id = r.team_event_id
      left join public.events eg on eg.id = r.group_event_id
     where r.samithi_id = v_samithi), '[]'::jsonb);
end;
$$;

revoke execute on function
  public.queue_certificate_email(uuid),
  public.queue_certificate_on_present(),
  public.queue_certificate_on_email(),
  public.claim_certificate_emails(uuid, integer),
  public.finish_certificate_email(uuid, boolean, text, text),
  public.resend_certificate_email(uuid),
  public.retry_failed_certificate_emails()
from public, anon;
revoke execute on function
  public.queue_certificate_email(uuid),
  public.queue_certificate_on_present(),
  public.queue_certificate_on_email()
from authenticated;
grant execute on function
  public.claim_certificate_emails(uuid, integer),
  public.finish_certificate_email(uuid, boolean, text, text),
  public.resend_certificate_email(uuid),
  public.retry_failed_certificate_emails()
to authenticated;
