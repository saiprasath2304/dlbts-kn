-- RUN THIS ONCE in Supabase -> SQL Editor (after 08_update_2026-12-01_certificates.sql).
-- Only children marked Present can be marked by judges and get certificates. Safe to run again.

-- =============================================================================
-- 2026-12-03: attendance decides who can be marked and who gets a certificate
--   * participant_can_be_marked()  a child: only when marked Present;
--                                  a team entry: unless marked Absent
--   * a judge's final submit no longer waits for marks of children who are not
--     present (submission_missing_count / missing_count_internal)
--   * results, ranking and the judges' leaderboard leave them out
--   * samithi_registrations() also returns attendance (certificates: present only)
-- Safe to run more than once.
-- =============================================================================

create or replace function public.participant_can_be_marked(p_kind public.participant_kind, p_attendance text)
returns boolean
language sql
immutable
set search_path = public, pg_temp
as $$
  select case when p_kind = 'team' then p_attendance is distinct from 'absent'
              else p_attendance is not distinct from 'present' end;
$$;

create or replace function public.submission_missing_count(p_submission_id uuid)
returns integer
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select count(*)::integer
  from public.submissions s
  join public.event_participants ep on ep.event_id = s.event_id and ep.is_active
  join public.participants p on p.id = ep.participant_id and p.is_active and public.participant_can_be_marked(p.kind, p.attendance)
  join public.evaluation_criteria c on c.event_id = s.event_id and c.is_active
  where s.id = p_submission_id
    and (s.judge_id = auth.uid() or public.is_admin())
    and not exists (
      select 1 from public.criterion_scores cs
      where cs.submission_id = s.id and cs.participant_id = ep.participant_id
        and cs.criterion_id = c.id and cs.value is not null
    );
$$;

create or replace function public.missing_count_internal(p_submission_id uuid)
returns integer
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select count(*)::integer
  from public.submissions s
  join public.event_participants ep on ep.event_id = s.event_id and ep.is_active
  join public.participants p on p.id = ep.participant_id and p.is_active and public.participant_can_be_marked(p.kind, p.attendance)
  join public.evaluation_criteria c on c.event_id = s.event_id and c.is_active
  where s.id = p_submission_id
    and not exists (
      select 1 from public.criterion_scores cs
      where cs.submission_id = s.id and cs.participant_id = ep.participant_id
        and cs.criterion_id = c.id and cs.value is not null
    );
$$;

create or replace function public.event_results_internal(p_event_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_required integer;
  v_submitted integer;
  v_incomplete integer;
  v_judges jsonb;
  v_criteria jsonb;
  v_max_per_judge numeric;
  v_participant_count integer;
  v_rows jsonb;
  v_ties jsonb := '[]'::jsonb;
  v_rank_map jsonb := '{}'::jsonb;
  v_unresolved integer := 0;
  v_tie record;
  v_res public.tie_resolutions;
  v_final public.result_finalizations;
  v_complete boolean;
  v_status text;
begin
  with req as (
    select a.judge_id, p.display_name, p.username, s.id as submission_id, s.status, s.submitted_at,
           case when s.status in ('submitted', 'resubmitted')
                then public.missing_count_internal(s.id) end as missing
    from public.judge_assignments a
    join public.profiles p on p.id = a.judge_id and p.is_active and p.role = 'judge'
    left join public.submissions s on s.event_id = a.event_id and s.judge_id = a.judge_id
    where a.event_id = p_event_id and a.is_active
  )
  select count(*),
         count(*) filter (where status in ('submitted', 'resubmitted')),
         count(*) filter (where status in ('submitted', 'resubmitted') and missing > 0),
         coalesce(jsonb_agg(jsonb_build_object(
           'judge_id', judge_id, 'display_name', display_name, 'username', username,
           'submission_id', submission_id, 'status', status, 'submitted_at', submitted_at,
           'missing', missing) order by username), '[]'::jsonb)
    into v_required, v_submitted, v_incomplete, v_judges
    from req;

  select coalesce(jsonb_agg(jsonb_build_object(
           'id', id, 'name', name, 'max_marks', max_marks, 'display_order', display_order)
           order by display_order, name), '[]'::jsonb),
         coalesce(sum(max_marks), 0)
    into v_criteria, v_max_per_judge
    from public.evaluation_criteria where event_id = p_event_id and is_active;

  select count(*) into v_participant_count
    from public.event_participants ep
    join public.participants p on p.id = ep.participant_id and p.is_active and public.participant_can_be_marked(p.kind, p.attendance)
   where ep.event_id = p_event_id and ep.is_active;

  select * into v_final from public.result_finalizations
   where event_id = p_event_id and status = 'active';

  v_complete := v_required > 0 and v_submitted = v_required and v_incomplete = 0
                and v_participant_count > 0 and jsonb_array_length(v_criteria) > 0;

  if not v_complete then
    return jsonb_build_object(
      'event_id', p_event_id, 'status', 'judging_in_progress', 'complete', false,
      'required_judges', v_required, 'submitted_judges', v_submitted,
      'incomplete_submissions', v_incomplete, 'judges', v_judges, 'criteria', v_criteria,
      'max_per_judge', v_max_per_judge, 'participant_count', v_participant_count,
      'participants', null, 'ties', '[]'::jsonb, 'unresolved_ties', 0,
      'finalization', null);
  end if;

  with req as (
    select s.id as submission_id, s.judge_id
    from public.judge_assignments a
    join public.profiles p on p.id = a.judge_id and p.is_active and p.role = 'judge'
    join public.submissions s on s.event_id = a.event_id and s.judge_id = a.judge_id
    where a.event_id = p_event_id and a.is_active
  ),
  ep as (
    select p.id as participant_id, p.code, p.name, p.affiliation, p.kind
    from public.event_participants e
    join public.participants p on p.id = e.participant_id and p.is_active and public.participant_can_be_marked(p.kind, p.attendance)
    where e.event_id = p_event_id and e.is_active
  ),
  totals as (
    select r.judge_id, cs.participant_id, sum(cs.value) as total
    from public.criterion_scores cs
    join req r on r.submission_id = cs.submission_id
    join public.evaluation_criteria c on c.id = cs.criterion_id and c.is_active
    group by r.judge_id, cs.participant_id
  ),
  agg as (
    select ep.participant_id, ep.code, ep.name, ep.affiliation, ep.kind,
           coalesce(sum(t.total), 0) as aggregate,
           coalesce(jsonb_object_agg(t.judge_id, t.total) filter (where t.judge_id is not null), '{}'::jsonb) as judge_totals
    from ep left join totals t on t.participant_id = ep.participant_id
    group by ep.participant_id, ep.code, ep.name, ep.affiliation, ep.kind
  ),
  ranked as (
    select agg.*,
           rank() over (order by aggregate desc)::integer as calc_rank,
           count(*) over (partition by aggregate)::integer as tie_size
    from agg
  )
  select jsonb_agg(jsonb_build_object(
           'participant_id', participant_id, 'code', code, 'name', name,
           'affiliation', affiliation, 'kind', kind, 'aggregate', aggregate,
           'judge_totals', judge_totals, 'calc_rank', calc_rank, 'tie_size', tie_size)
           order by aggregate desc, code)
    into v_rows
    from ranked;

  for v_tie in
    select (x ->> 'aggregate')::numeric as aggregate,
           array_agg((x ->> 'participant_id')::uuid order by (x ->> 'participant_id')::uuid) as ids,
           min((x ->> 'calc_rank')::integer) as start_rank
    from jsonb_array_elements(v_rows) x
    where (x ->> 'tie_size')::integer > 1
    group by (x ->> 'aggregate')::numeric
    order by 1 desc
  loop
    v_res := null;
    select * into v_res from public.tie_resolutions
     where event_id = p_event_id and is_active
       and aggregate = v_tie.aggregate and participant_ids = v_tie.ids
     order by resolved_at desc limit 1;
    v_ties := v_ties || jsonb_build_object(
      'aggregate', v_tie.aggregate, 'participant_ids', to_jsonb(v_tie.ids),
      'start_rank', v_tie.start_rank, 'resolved', v_res.id is not null,
      'resolution_id', v_res.id, 'ranks', v_res.ranks, 'reason', v_res.reason,
      'resolved_at', v_res.resolved_at);
    if v_res.id is null then
      v_unresolved := v_unresolved + 1;
    else
      v_rank_map := v_rank_map || v_res.ranks;
    end if;
  end loop;

  select jsonb_agg(y.row order by coalesce((y.row ->> 'final_rank')::integer, (y.row ->> 'calc_rank')::integer),
                   (y.row ->> 'aggregate')::numeric desc, y.row ->> 'code')
    into v_rows
    from (
      select x || jsonb_build_object(
               'tied', (x ->> 'tie_size')::integer > 1,
               'final_rank', case when (x ->> 'tie_size')::integer = 1 then (x ->> 'calc_rank')::integer
                                  else (v_rank_map ->> (x ->> 'participant_id'))::integer end) as row
      from jsonb_array_elements(v_rows) x
    ) y;

  v_status := case
    when v_final.id is not null then 'finalized'
    when v_unresolved > 0 then 'awaiting_tie_resolution'
    else 'ready_for_finalization' end;

  return jsonb_build_object(
    'event_id', p_event_id, 'status', v_status, 'complete', true,
    'required_judges', v_required, 'submitted_judges', v_submitted,
    'incomplete_submissions', v_incomplete, 'judges', v_judges, 'criteria', v_criteria,
    'max_per_judge', v_max_per_judge, 'participant_count', v_participant_count,
    'participants', v_rows, 'ties', v_ties, 'unresolved_ties', v_unresolved,
    'finalization', case when v_final.id is null then null else jsonb_build_object(
      'id', v_final.id, 'finalized_at', v_final.finalized_at, 'finalized_by', v_final.finalized_by) end);
end;
$$;

create or replace function public.event_leaderboard(p_event_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_result jsonb;
begin
  if not (public.is_admin() or public.is_assigned(p_event_id)) then
    raise exception 'FORBIDDEN';
  end if;

  with judges as (
    select a.judge_id, s.id as submission_id, s.status,
           row_number() over (order by pr.username) as n
    from public.judge_assignments a
    join public.profiles pr on pr.id = a.judge_id and pr.is_active and pr.role = 'judge'
    left join public.submissions s on s.event_id = a.event_id and s.judge_id = a.judge_id
    where a.event_id = p_event_id and a.is_active
  ),
  crit as (
    select id, max_marks from public.evaluation_criteria where event_id = p_event_id and is_active
  ),
  ep as (
    select p.id, p.code, coalesce(nullif(p.registration_no, ''), p.code) as label,
           case when public.is_admin() then p.name end as name
    from public.event_participants e
    join public.participants p on p.id = e.participant_id and p.is_active and public.participant_can_be_marked(p.kind, p.attendance)
    where e.event_id = p_event_id and e.is_active
  ),
  per as (
    select ep.id as participant_id, j.n, sum(cs.value) as total, count(cs.value) as filled
    from ep
    cross join judges j
    left join public.criterion_scores cs
      on cs.submission_id = j.submission_id and cs.participant_id = ep.id
     and cs.criterion_id in (select id from crit)
    group by ep.id, j.n
  ),
  agg as (
    select ep.id, ep.code, ep.label, ep.name,
           coalesce(jsonb_agg(jsonb_build_object('n', per.n, 'total', per.total, 'filled', per.filled)
                              order by per.n) filter (where per.n is not null), '[]'::jsonb) as judges,
           sum(per.total) as total,
           coalesce(sum(per.filled), 0) as filled
    from ep
    left join per on per.participant_id = ep.id
    group by ep.id, ep.code, ep.label, ep.name
  ),
  ranked as (
    select agg.*,
           case when total is null then null else rank() over (order by total desc nulls last) end as rnk,
           case when total is null then 1 else count(*) over (partition by total) end as same
    from agg
  )
  select jsonb_build_object(
    'judges', coalesce((select jsonb_agg(jsonb_build_object(
                          'n', n, 'is_me', judge_id = auth.uid(), 'status', coalesce(status::text, 'not_started'))
                        order by n) from judges), '[]'::jsonb),
    'criteria', (select count(*) from crit),
    'max', coalesce((select sum(max_marks) from crit), 0),
    'rows', coalesce((select jsonb_agg(jsonb_build_object(
                        'participant_id', id, 'code', code, 'label', label, 'name', name,
                        'judges', judges, 'total', total, 'filled', filled,
                        'rank', rnk, 'tied', same > 1)
                      order by rnk nulls last, code) from ranked), '[]'::jsonb)
  ) into v_result;
  return v_result;
end;
$$;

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
             'code', p.code, 'attendance', p.attendance, 'created_at', r.created_at)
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

revoke execute on function public.participant_can_be_marked(public.participant_kind, text) from public, anon;
grant execute on function public.participant_can_be_marked(public.participant_kind, text) to authenticated;
