-- COMMON: run in BOTH Supabase projects, after 16.
-- Paper sheets: remarks are saved too. Safe to run again.

-- Paper sheets, part 2: remarks. The paper-save function now also saves each child's
-- remark (from the sheet's Remarks column), and the sheet info returns saved remarks.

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
               'remark', coalesce((select pr.remark from public.participant_remarks pr
                                    where pr.submission_id = v_sub.id and pr.participant_id = p.id), ''),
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

-- The old 4-argument version is replaced by the one with remarks.
drop function if exists public.admin_save_paper_sheet(uuid, uuid, jsonb, jsonb);

-- Saves a whole paper sheet. p_marks: [{participant_id, criterion_id, value}] (value null = blank).
-- p_ticks: [{participant_id, dob_verified, memento_given}] – a tick only ever turns ON
-- (an empty box never clears a tick made in the app).
-- All or nothing: one bad mark (out of range, wrong precision, not in this event) stops the
-- whole save. Children not marked present are skipped and listed in the result.
-- p_remarks: [{participant_id, remark}] – an empty remark never clears one saved earlier.
create or replace function public.admin_save_paper_sheet(p_event_id uuid, p_judge_id uuid,
                                                         p_marks jsonb, p_ticks jsonb default '[]'::jsonb,
                                                         p_remarks jsonb default '[]'::jsonb)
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
  v_remarks integer := 0;
  v_text text;
begin
  if p_marks is null or jsonb_typeof(p_marks) <> 'array' or jsonb_array_length(p_marks) > 2000
     or (p_ticks is not null and jsonb_typeof(p_ticks) <> 'array')
     or (p_remarks is not null and jsonb_typeof(p_remarks) <> 'array') then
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

  for v_m in select value from jsonb_array_elements(coalesce(p_remarks, '[]'::jsonb)) loop
    begin
      v_participant := (v_m ->> 'participant_id')::uuid;
    exception when others then
      raise exception 'INVALID_REQUEST';
    end;
    v_text := left(btrim(coalesce(v_m ->> 'remark', '')), 2000);
    if v_text = '' then
      continue;
    end if;
    if not exists (select 1 from public.event_participants
                    where event_id = p_event_id and participant_id = v_participant and is_active) then
      raise exception 'NOT_IN_EVENT';
    end if;
    insert into public.participant_remarks (submission_id, participant_id, remark, updated_by)
    values (v_sub.id, v_participant, v_text, auth.uid())
    on conflict (submission_id, participant_id)
    do update set remark = excluded.remark, updated_by = excluded.updated_by
     where participant_remarks.remark is distinct from excluded.remark;
    v_remarks := v_remarks + 1;
  end loop;

  perform public.log_audit(
    p_action => 'submission.paper_entered', p_entity_type => 'submission', p_entity_id => v_sub.id,
    p_new => jsonb_build_object('marks', v_saved, 'skipped', jsonb_array_length(v_skipped), 'ticks', v_ticks,
                             'remarks', v_remarks),
    p_reason => 'Entered by admin from paper sheet',
    p_event_id => p_event_id, p_judge_id => p_judge_id, p_submission_id => v_sub.id);

  return jsonb_build_object(
    'saved', v_saved, 'skipped', v_skipped, 'ticks', v_ticks, 'remarks', v_remarks,
    'version', v_sub.version, 'missing', public.submission_missing_count(v_sub.id));
end;
$$;

revoke execute on function public.admin_save_paper_sheet(uuid, uuid, jsonb, jsonb, jsonb) from public, anon;
grant execute on function public.admin_save_paper_sheet(uuid, uuid, jsonb, jsonb, jsonb) to authenticated;
