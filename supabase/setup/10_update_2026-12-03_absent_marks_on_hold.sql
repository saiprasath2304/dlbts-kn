-- RUN THIS ONCE in Supabase -> SQL Editor (after 09_update_2026-12-03_attendance_rules.sql).
-- Marks for absent children are held; judges can ask the admin to confirm a child is present. Safe to run again.

-- =============================================================================
-- 2026-12-03: marks for absent children are held, and judges can ask the admin
-- to confirm a child is present
--   * save_scores() answers "absent" for marks of a child who is not marked
--     present (other marks in the same save still go through)
--   * new judge request type "confirm_present"; approving it marks the child
--     present, after which the judge's held marks save automatically
-- Safe to run more than once.
-- =============================================================================

alter table public.participant_requests drop constraint if exists participant_requests_request_type_check;
alter table public.participant_requests add constraint participant_requests_request_type_check
  check (request_type in ('add', 'change', 'remove', 'confirm_present'));

create or replace function public.save_scores(p_submission_id uuid, p_changes jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_sub public.submissions;
  v_change jsonb;
  v_results jsonb := '[]'::jsonb;
  v_changed jsonb := '[]'::jsonb;
  v_participant uuid;
  v_criterion uuid;
  v_value numeric;
  v_base integer;
  v_existing public.criterion_scores;
  v_max numeric;
  v_precision smallint;
  v_new public.criterion_scores;
begin
  if p_changes is null or jsonb_typeof(p_changes) <> 'array' or jsonb_array_length(p_changes) > 1000 then
    raise exception 'INVALID_REQUEST';
  end if;

  v_sub := public.lock_own_submission(p_submission_id);
  if not public.scoring_is_open() then
    raise exception 'SCORING_LOCKED';
  end if;
  if not public.is_editable_status(v_sub.status) then
    raise exception 'SUBMISSION_LOCKED';
  end if;

  select score_precision into v_precision from public.events where id = v_sub.event_id;
  perform set_config('app.change_source', 'judge', true);
  perform set_config('app.reason', '', true);

  for v_change in select value from jsonb_array_elements(p_changes) loop
    begin
      v_participant := (v_change ->> 'participant_id')::uuid;
      v_criterion := (v_change ->> 'criterion_id')::uuid;
      v_base := coalesce((v_change ->> 'base_version')::integer, 0);
      if jsonb_typeof(v_change -> 'value') = 'number' then
        v_value := (v_change ->> 'value')::numeric;
      elsif v_change -> 'value' is null or jsonb_typeof(v_change -> 'value') = 'null' then
        v_value := null;
      else
        raise exception 'bad value';
      end if;
    exception when others then
      v_results := v_results || jsonb_build_object(
        'participant_id', v_change ->> 'participant_id', 'criterion_id', v_change ->> 'criterion_id',
        'status', 'invalid', 'code', 'INVALID_VALUE');
      continue;
    end;

    select max_marks into v_max from public.evaluation_criteria
     where id = v_criterion and event_id = v_sub.event_id and is_active;
    if v_max is null or not exists (
      select 1 from public.event_participants ep
      join public.participants p on p.id = ep.participant_id
      where ep.event_id = v_sub.event_id and ep.participant_id = v_participant
        and ep.is_active and p.is_active
    ) then
      v_results := v_results || jsonb_build_object(
        'participant_id', v_participant, 'criterion_id', v_criterion,
        'status', 'invalid', 'code', 'NOT_IN_EVENT');
      continue;
    end if;

    -- Marks only for children marked present. Not an error: the app keeps these
    -- marks on the judge's device until the admin confirms the child is present.
    if v_value is not null and not exists (
      select 1 from public.participants p
      where p.id = v_participant and public.participant_can_be_marked(p.kind, p.attendance)
    ) then
      v_results := v_results || jsonb_build_object(
        'participant_id', v_participant, 'criterion_id', v_criterion,
        'status', 'absent', 'code', 'NOT_PRESENT');
      continue;
    end if;

    if v_value is not null and (v_value < 0 or v_value > v_max) then
      v_results := v_results || jsonb_build_object(
        'participant_id', v_participant, 'criterion_id', v_criterion,
        'status', 'invalid', 'code', 'OUT_OF_RANGE');
      continue;
    end if;
    if v_value is not null and v_value <> round(v_value, v_precision) then
      v_results := v_results || jsonb_build_object(
        'participant_id', v_participant, 'criterion_id', v_criterion,
        'status', 'invalid', 'code', 'PRECISION');
      continue;
    end if;

    select * into v_existing from public.criterion_scores
     where submission_id = v_sub.id and participant_id = v_participant and criterion_id = v_criterion
     for update;

    if not found then
      insert into public.criterion_scores (submission_id, participant_id, criterion_id, value, updated_by)
      values (v_sub.id, v_participant, v_criterion, v_value, auth.uid())
      returning * into v_new;
      v_changed := v_changed || jsonb_build_object(
        'participant_id', v_participant, 'criterion_id', v_criterion, 'old', null, 'new', v_value);
      v_results := v_results || jsonb_build_object(
        'participant_id', v_participant, 'criterion_id', v_criterion,
        'status', 'saved', 'value', v_new.value, 'version', v_new.version);
    elsif v_existing.value is not distinct from v_value then
      v_results := v_results || jsonb_build_object(
        'participant_id', v_participant, 'criterion_id', v_criterion,
        'status', 'saved', 'value', v_existing.value, 'version', v_existing.version);
    elsif v_existing.version <> v_base then
      v_results := v_results || jsonb_build_object(
        'participant_id', v_participant, 'criterion_id', v_criterion,
        'status', 'conflict',
        'server_value', v_existing.value,
        'server_version', v_existing.version,
        'server_updated_at', v_existing.updated_at);
    else
      update public.criterion_scores set value = v_value, updated_by = auth.uid()
       where id = v_existing.id
      returning * into v_new;
      v_changed := v_changed || jsonb_build_object(
        'participant_id', v_participant, 'criterion_id', v_criterion,
        'old', v_existing.value, 'new', v_value);
      v_results := v_results || jsonb_build_object(
        'participant_id', v_participant, 'criterion_id', v_criterion,
        'status', 'saved', 'value', v_new.value, 'version', v_new.version);
    end if;
  end loop;

  if jsonb_array_length(v_changed) > 0 then
    if v_sub.status = 'not_started' then
      perform public.transition_submission(v_sub.id, 'in_progress');
    end if;
    update public.submissions set version = version + 1, last_saved_at = now() where id = v_sub.id;
    perform public.log_audit(
      p_action => 'scores.saved', p_entity_type => 'submission', p_entity_id => v_sub.id,
      p_new => v_changed, p_event_id => v_sub.event_id, p_judge_id => v_sub.judge_id,
      p_submission_id => v_sub.id);
  end if;

  select * into v_sub from public.submissions where id = v_sub.id;
  return jsonb_build_object(
    'submission_id', v_sub.id, 'status', v_sub.status, 'version', v_sub.version,
    'last_saved_at', v_sub.last_saved_at, 'results', v_results);
end;
$$;

create or replace function public.request_participant_change(
  p_event_id uuid,
  p_type text,
  p_participant_id uuid,
  p_name text,
  p_details text
)
returns uuid
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_id uuid;
begin
  if not public.is_assigned(p_event_id) then
    raise exception 'NOT_FOUND';
  end if;
  if p_type not in ('add', 'change', 'remove', 'confirm_present') then
    raise exception 'INVALID_REQUEST';
  end if;
  if p_details is null or char_length(btrim(p_details)) < 3 then
    raise exception 'REASON_REQUIRED';
  end if;
  if p_type = 'add' and coalesce(btrim(p_name), '') = '' then
    raise exception 'INVALID_REQUEST';
  end if;
  if p_type <> 'add' and not exists (
    select 1 from public.event_participants where event_id = p_event_id and participant_id = p_participant_id
  ) then
    raise exception 'PARTICIPANT_NOT_IN_EVENT';
  end if;
  -- One open "confirm present" request per child is enough.
  if p_type = 'confirm_present' then
    select id into v_id from public.participant_requests
     where event_id = p_event_id and participant_id = p_participant_id
       and request_type = 'confirm_present' and status = 'pending'
     limit 1;
    if v_id is not null then
      return v_id;
    end if;
  end if;
  insert into public.participant_requests (event_id, requested_by, request_type, participant_id, name, details)
  values (p_event_id, auth.uid(), p_type, case when p_type = 'add' then null else p_participant_id end,
          nullif(btrim(p_name), ''), btrim(p_details))
  returning id into v_id;
  perform public.log_audit(
    p_action => 'participant_request.created', p_entity_type => 'participant_request', p_entity_id => v_id,
    p_new => jsonb_build_object('type', p_type, 'name', p_name), p_reason => p_details,
    p_event_id => p_event_id, p_participant_id => p_participant_id, p_judge_id => auth.uid(), p_request_id => v_id);
  return v_id;
end;
$$;

create or replace function public.resolve_participant_request(
  p_request_id uuid,
  p_approve boolean,
  p_note text,
  p_code text default null,
  p_name text default null,
  p_kind text default 'individual',
  p_affiliation text default null,
  p_members text default null
)
returns uuid
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_req public.participant_requests;
  v_group uuid;
  v_pid uuid;
  v_reason text;
begin
  perform public.assert_admin();
  select * into v_req from public.participant_requests where id = p_request_id for update;
  if not found then
    raise exception 'NOT_FOUND';
  end if;
  if v_req.status <> 'pending' then
    raise exception 'INVALID_STATE';
  end if;
  v_reason := 'Judge request: ' || v_req.details;

  if p_approve and v_req.request_type = 'add' then
    if coalesce(btrim(p_code), '') = '' or coalesce(btrim(p_name), '') = '' then
      raise exception 'INVALID_REQUEST';
    end if;
    select group_id into v_group from public.events where id = v_req.event_id;
    insert into public.participants (code, name, kind, group_id, affiliation, members)
    values (upper(btrim(p_code)), btrim(p_name),
            (case when p_kind = 'team' then 'team' else 'individual' end)::public.participant_kind,
            v_group, nullif(btrim(p_affiliation), ''), nullif(btrim(p_members), ''))
    returning id into v_pid;
    perform public.admin_set_event_participant(v_req.event_id, v_pid, true, v_reason);
  elsif p_approve and v_req.request_type = 'confirm_present' and v_req.participant_id is not null then
    update public.participants
       set attendance = 'present', attendance_at = now(), attendance_by = auth.uid()
     where id = v_req.participant_id;
  elsif p_approve and v_req.request_type = 'remove' and v_req.participant_id is not null then
    perform public.admin_set_event_participant(v_req.event_id, v_req.participant_id, false, v_reason);
  end if;

  update public.participant_requests
     set status = case when p_approve then 'approved'::public.request_status else 'rejected'::public.request_status end,
         resolved_by = auth.uid(), resolved_at = now(),
         resolution_note = nullif(btrim(p_note), ''),
         created_participant_id = v_pid
   where id = v_req.id;

  perform public.log_audit(
    p_action => case when p_approve then 'participant_request.approved' else 'participant_request.rejected' end,
    p_entity_type => 'participant_request', p_entity_id => v_req.id, p_reason => coalesce(nullif(btrim(p_note), ''), v_req.details),
    p_event_id => v_req.event_id, p_participant_id => coalesce(v_pid, v_req.participant_id),
    p_judge_id => v_req.requested_by, p_request_id => v_req.id);
  return v_pid;
end;
$$;
