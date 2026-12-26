-- COMMON: run in BOTH Supabase projects, after 15.
-- Paper marking sheets: admin enters a judge's paper sheet and can final-submit for the judge. Safe to run again.

-- Paper marking sheets (emergency fallback when a judge cannot use the app).
-- The admin enters a judge's paper sheet (typed or scanned by the mobile app) and can
-- final-submit it for the judge. Everything is admin only and written to the audit log.
--
--   admin_paper_sheet_info(event, judge)   what is printed on the sheet / what the app checks against
--   admin_save_paper_sheet(event, judge, marks, ticks)   saves the whole sheet in one go
--   admin_submit_for_judge(event, judge)   final submit on the judge's behalf

-- The judge's submission for an event (locked for update). Admin only.
create or replace function public.paper_submission(p_event_id uuid, p_judge_id uuid)
returns public.submissions
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_sub public.submissions;
begin
  if not public.is_admin() then
    raise exception 'FORBIDDEN';
  end if;
  if not exists (select 1 from public.judge_assignments
                  where event_id = p_event_id and judge_id = p_judge_id and is_active) then
    raise exception 'NOT_ASSIGNED';
  end if;
  select * into v_sub from public.submissions
   where event_id = p_event_id and judge_id = p_judge_id
   for update;
  if not found then
    raise exception 'NOT_FOUND';
  end if;
  return v_sub;
end;
$$;

-- Everything on one sheet: event, judge, criteria (with max marks), participants in
-- code order with attendance and ticks, and the current marks and status.
create or replace function public.admin_paper_sheet_info(p_event_id uuid, p_judge_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_sub public.submissions;
begin
  if not public.is_admin() then
    raise exception 'FORBIDDEN';
  end if;
  select * into v_sub from public.submissions where event_id = p_event_id and judge_id = p_judge_id;
  if not found or not exists (select 1 from public.judge_assignments
                               where event_id = p_event_id and judge_id = p_judge_id and is_active) then
    raise exception 'NOT_ASSIGNED';
  end if;
  return jsonb_build_object(
    'event', (select jsonb_build_object('id', e.id, 'code', e.code, 'name', e.name,
                                        'group', g.name, 'score_precision', e.score_precision)
                from public.events e join public.groups g on g.id = e.group_id where e.id = p_event_id),
    'judge', (select jsonb_build_object('id', p.id, 'username', p.username, 'name', p.display_name)
                from public.profiles p where p.id = p_judge_id),
    'submission', jsonb_build_object('id', v_sub.id, 'status', v_sub.status, 'version', v_sub.version,
                                     'editable', public.is_editable_status(v_sub.status)),
    'criteria', coalesce((
      select jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'max_marks', c.max_marks)
                       order by c.display_order, c.name)
        from public.evaluation_criteria c where c.event_id = p_event_id and c.is_active), '[]'::jsonb),
    'participants', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', p.id, 'code', p.code, 'name', p.name, 'kind', p.kind,
               'present', public.participant_can_be_marked(p.kind, p.attendance),
               'dob_verified', p.dob_verified, 'memento_given', p.memento_given,
               'marks', coalesce((
                 select jsonb_object_agg(cs.criterion_id, cs.value)
                   from public.criterion_scores cs
                  where cs.submission_id = v_sub.id and cs.participant_id = p.id), '{}'::jsonb))
             order by p.code)
        from public.event_participants ep
        join public.participants p on p.id = ep.participant_id and p.is_active
       where ep.event_id = p_event_id and ep.is_active), '[]'::jsonb));
end;
$$;

-- Saves a whole paper sheet. p_marks: [{participant_id, criterion_id, value}] (value null = blank).
-- p_ticks: [{participant_id, dob_verified, memento_given}] – a tick only ever turns ON
-- (an empty box never clears a tick made in the app).
-- All or nothing: one bad mark (out of range, wrong precision, not in this event) stops the
-- whole save. Children not marked present are skipped and listed in the result.
create or replace function public.admin_save_paper_sheet(p_event_id uuid, p_judge_id uuid,
                                                         p_marks jsonb, p_ticks jsonb default '[]'::jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_sub public.submissions;
  v_m jsonb;
  v_participant uuid;
  v_criterion uuid;
  v_value numeric;
  v_max numeric;
  v_precision smallint;
  v_saved integer := 0;
  v_skipped jsonb := '[]'::jsonb;
  v_ticks integer := 0;
begin
  if p_marks is null or jsonb_typeof(p_marks) <> 'array' or jsonb_array_length(p_marks) > 2000
     or (p_ticks is not null and jsonb_typeof(p_ticks) <> 'array') then
    raise exception 'INVALID_REQUEST';
  end if;
  v_sub := public.paper_submission(p_event_id, p_judge_id);
  if not public.is_editable_status(v_sub.status) then
    -- Already submitted: reopen it first (Admin → Submissions), then enter the sheet.
    raise exception 'SUBMISSION_LOCKED';
  end if;
  select score_precision into v_precision from public.events where id = p_event_id;

  perform set_config('app.admin_override', 'on', true);
  perform set_config('app.change_source', 'admin', true);
  perform set_config('app.reason', 'Paper sheet', true);

  for v_m in select value from jsonb_array_elements(p_marks) loop
    begin
      v_participant := (v_m ->> 'participant_id')::uuid;
      v_criterion := (v_m ->> 'criterion_id')::uuid;
      v_value := case when jsonb_typeof(v_m -> 'value') = 'number' then (v_m ->> 'value')::numeric end;
      if jsonb_typeof(v_m -> 'value') not in ('number', 'null') and v_m ? 'value' then
        raise exception 'bad';
      end if;
    exception when others then
      raise exception 'INVALID_VALUE';
    end;

    select max_marks into v_max from public.evaluation_criteria
     where id = v_criterion and event_id = p_event_id and is_active;
    if v_max is null or not exists (
      select 1 from public.event_participants ep
        join public.participants p on p.id = ep.participant_id
       where ep.event_id = p_event_id and ep.participant_id = v_participant and ep.is_active and p.is_active) then
      raise exception 'NOT_IN_EVENT';
    end if;
    if v_value is not null and (v_value < 0 or v_value > v_max) then
      raise exception 'OUT_OF_RANGE';
    end if;
    if v_value is not null and v_value <> round(v_value, v_precision) then
      raise exception 'PRECISION';
    end if;
    if v_value is not null and not exists (
      select 1 from public.participants p
       where p.id = v_participant and public.participant_can_be_marked(p.kind, p.attendance)) then
      v_skipped := v_skipped || jsonb_build_object(
        'participant_id', v_participant, 'criterion_id', v_criterion, 'code', 'NOT_PRESENT');
      continue;
    end if;

    insert into public.criterion_scores (submission_id, participant_id, criterion_id, value, updated_by)
    values (v_sub.id, v_participant, v_criterion, v_value, auth.uid())
    on conflict (submission_id, participant_id, criterion_id)
    do update set value = excluded.value, updated_by = excluded.updated_by
     where criterion_scores.value is distinct from excluded.value;
    v_saved := v_saved + 1;
  end loop;

  update public.submissions set version = version + 1, last_saved_at = now() where id = v_sub.id
  returning * into v_sub;
  perform set_config('app.admin_override', '', true);

  for v_m in select value from jsonb_array_elements(coalesce(p_ticks, '[]'::jsonb)) loop
    begin
      v_participant := (v_m ->> 'participant_id')::uuid;
    exception when others then
      raise exception 'INVALID_REQUEST';
    end;
    if not exists (select 1 from public.event_participants
                    where event_id = p_event_id and participant_id = v_participant and is_active) then
      raise exception 'NOT_IN_EVENT';
    end if;
    if coalesce((v_m ->> 'dob_verified')::boolean, false) then
      update public.participants
         set dob_verified = true, dob_verified_at = now(), dob_verified_by = auth.uid()
       where id = v_participant and not dob_verified;
      v_ticks := v_ticks + 1;
    end if;
    if coalesce((v_m ->> 'memento_given')::boolean, false) then
      update public.participants
         set memento_given = true, memento_given_at = now(), memento_given_by = auth.uid()
       where id = v_participant and not memento_given;
      v_ticks := v_ticks + 1;
    end if;
  end loop;

  perform public.log_audit(
    p_action => 'submission.paper_entered', p_entity_type => 'submission', p_entity_id => v_sub.id,
    p_new => jsonb_build_object('marks', v_saved, 'skipped', jsonb_array_length(v_skipped), 'ticks', v_ticks),
    p_reason => 'Entered by admin from paper sheet',
    p_event_id => p_event_id, p_judge_id => p_judge_id, p_submission_id => v_sub.id);

  return jsonb_build_object(
    'saved', v_saved, 'skipped', v_skipped, 'ticks', v_ticks,
    'version', v_sub.version, 'missing', public.submission_missing_count(v_sub.id));
end;
$$;

-- Final submit on the judge's behalf. Same checks as the judge's own submit
-- (every required mark filled); recorded with the admin as the submitter.
create or replace function public.admin_submit_for_judge(p_event_id uuid, p_judge_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_sub public.submissions;
  v_missing integer;
  v_participants integer;
  v_criteria integer;
  v_to public.submission_status;
  v_scores jsonb;
  v_totals jsonb;
begin
  v_sub := public.paper_submission(p_event_id, p_judge_id);
  if not public.is_editable_status(v_sub.status) then
    raise exception 'SUBMISSION_LOCKED';
  end if;

  select count(*) into v_participants
    from public.event_participants ep
    join public.participants p on p.id = ep.participant_id
   where ep.event_id = v_sub.event_id and ep.is_active and p.is_active;
  select count(*) into v_criteria
    from public.evaluation_criteria where event_id = v_sub.event_id and is_active;
  if v_participants = 0 or v_criteria = 0 then
    raise exception 'NOTHING_TO_SUBMIT';
  end if;

  v_missing := public.submission_missing_count(v_sub.id);
  if v_missing > 0 then
    raise exception 'INCOMPLETE' using detail = v_missing::text;
  end if;

  select coalesce(jsonb_agg(jsonb_build_object(
           'participant_id', cs.participant_id, 'criterion_id', cs.criterion_id,
           'value', cs.value, 'version', cs.version) order by cs.participant_id, cs.criterion_id), '[]'::jsonb)
    into v_scores
    from public.criterion_scores cs
    join public.evaluation_criteria c on c.id = cs.criterion_id and c.is_active
   where cs.submission_id = v_sub.id;

  select coalesce(jsonb_object_agg(t.participant_id, t.total), '{}'::jsonb)
    into v_totals
    from (
      select cs.participant_id, sum(cs.value) as total
      from public.criterion_scores cs
      join public.evaluation_criteria c on c.id = cs.criterion_id and c.is_active
      join public.event_participants ep on ep.event_id = v_sub.event_id
           and ep.participant_id = cs.participant_id and ep.is_active
      where cs.submission_id = v_sub.id
      group by cs.participant_id
    ) t;

  v_to := case when v_sub.round = 0 then 'submitted'::public.submission_status
               else 'resubmitted'::public.submission_status end;

  insert into public.submission_rounds (submission_id, round, status, submitted_by, scores, totals)
  values (v_sub.id, v_sub.round + 1, v_to, auth.uid(), v_scores, v_totals);

  perform public.transition_submission(v_sub.id, v_to, 'Submitted by admin from paper sheet');
  update public.submissions
     set round = round + 1, submitted_at = now(), submitted_by = auth.uid()
   where id = v_sub.id
  returning * into v_sub;

  update public.correction_requests
     set status = 'responded', responded_at = coalesce(responded_at, now())
   where submission_id = v_sub.id and status = 'open';

  perform public.log_audit(
    p_action => 'submission.' || v_to::text, p_entity_type => 'submission', p_entity_id => v_sub.id,
    p_new => jsonb_build_object('round', v_sub.round, 'totals', v_totals, 'by_admin', true),
    p_reason => 'Submitted by admin from paper sheet',
    p_event_id => v_sub.event_id, p_judge_id => v_sub.judge_id, p_submission_id => v_sub.id);

  return jsonb_build_object(
    'submission_id', v_sub.id, 'status', v_sub.status, 'round', v_sub.round,
    'submitted_at', v_sub.submitted_at, 'participant_count', v_participants,
    'criteria_count', v_criteria);
end;
$$;

revoke execute on function
  public.paper_submission(uuid, uuid),
  public.admin_paper_sheet_info(uuid, uuid),
  public.admin_save_paper_sheet(uuid, uuid, jsonb, jsonb),
  public.admin_submit_for_judge(uuid, uuid)
from public, anon;
revoke execute on function public.paper_submission(uuid, uuid) from authenticated;
grant execute on function
  public.admin_paper_sheet_info(uuid, uuid),
  public.admin_save_paper_sheet(uuid, uuid, jsonb, jsonb),
  public.admin_submit_for_judge(uuid, uuid)
to authenticated;
