import { isUuid } from '#lib/server/form.ts';
import { loadGroupsWithEvents, loadJudges, realtimeToken } from '#lib/server/admin.ts';
import type { SubmissionStatus } from '#lib/types.ts';
import type { PageServerLoad } from './$types';

export const load: PageServerLoad = async ({ locals, url }) => {
	const db = locals.supabase;
	const f = {
		group: url.searchParams.get('group') ?? '',
		event: url.searchParams.get('event') ?? '',
		judge: url.searchParams.get('judge') ?? '',
		status: url.searchParams.get('status') ?? ''
	};
	let q = db
		.from('submissions')
		.select(
			'id, status, round, submitted_at, last_saved_at, event_id, judge_id, events(name, group_id, groups(name)), profiles!submissions_judge_id_fkey(display_name, username)'
		)
		.order('event_id');
	if (isUuid(f.event)) q = q.eq('event_id', f.event);
	if (isUuid(f.judge)) q = q.eq('judge_id', f.judge);
	if (f.status) q = q.eq('status', f.status as SubmissionStatus);
	const [{ data }, groups, judges, { data: active }, { data: progress }] = await Promise.all([
		q,
		loadGroupsWithEvents(db),
		loadJudges(db),
		db.from('judge_assignments').select('event_id, judge_id').eq('is_active', true),
		db.rpc('admin_event_progress')
	]);
	const required = new Set((active ?? []).map((a) => `${a.event_id}|${a.judge_id}`));

	// Events in the order the admin needs them: waiting for you (all judges submitted),
	// then still judging, then finalized at the bottom.
	const stageOf = new Map(
		(progress ?? []).map((e) => [
			e.event_id,
			{
				tier: e.finalized ? 2 : e.required_judges > 0 && e.submitted >= e.required_judges ? 0 : 1,
				submitted: e.submitted,
				required: e.required_judges,
				groupOrder: e.group_order,
				eventOrder: e.event_order
			}
		])
	);
	const fallback = { tier: 1, submitted: 0, required: 0, groupOrder: 0, eventOrder: 0 };
	const done = (status: string) => status === 'submitted' || status === 'resubmitted';
	const rows = (data ?? [])
		.filter((s) => !isUuid(f.group) || s.events?.group_id === f.group)
		.map((s) => ({
			...s,
			required: required.has(`${s.event_id}|${s.judge_id}`),
			stage: stageOf.get(s.event_id) ?? fallback
		}))
		.sort(
			(a, b) =>
				a.stage.tier - b.stage.tier ||
				a.stage.groupOrder - b.stage.groupOrder ||
				a.stage.eventOrder - b.stage.eventOrder ||
				(a.events?.name ?? '').localeCompare(b.events?.name ?? '') ||
				a.event_id.localeCompare(b.event_id) ||
				Number(done(b.status)) - Number(done(a.status)) ||
				(b.submitted_at ?? '').localeCompare(a.submitted_at ?? '') ||
				(a.profiles?.username ?? '').localeCompare(b.profiles?.username ?? '')
		)
		.map((s, i, all) => ({ ...s, firstOfEvent: i === 0 || all[i - 1].event_id !== s.event_id }));
	return { rows, groups, judges, filters: f, token: await realtimeToken(db) };
};
