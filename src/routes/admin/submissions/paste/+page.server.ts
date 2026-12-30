import { fail } from '@sveltejs/kit';
import { translate } from '#lib/i18n/index.ts';
import { failWith } from '#lib/server/errors.ts';
import { isUuid, str } from '#lib/server/form.ts';
import { requireAdmin } from '#lib/server/guards.ts';
import {
	findUsername,
	normCode,
	parsePastedSheet,
	type PasteCriterion,
	type PasteParticipant,
	type PasteRow
} from '#lib/paper-paste.ts';
import type { Actions } from './$types';

interface SheetInfo {
	event: { id: string; code: string; name: string; group: string };
	judge: { id: string; username: string; name: string };
	submission: { status: string; editable: boolean };
	criteria: { id: string; name: string; max_marks: number }[];
	participants: (PasteParticipant & {
		present: boolean;
		dob_verified: boolean;
		memento_given: boolean;
		remark: string;
	})[];
}

export interface PasteSheet {
	eventId: string;
	judgeId: string;
	event: string;
	group: string;
	judge: string;
	status: string;
	editable: boolean;
	criteria: PasteCriterion[];
	rows: (PasteRow & { present: boolean; dobDone: boolean; mementoDone: boolean })[];
	missing: string[];
}

export const actions: Actions = {
	/** Paste → find judge + event → map every row. Nothing is saved yet. */
	read: async ({ request, locals }) => {
		requireAdmin(locals);
		const t = (k: string) => translate(locals.locale, k);
		const text = str(await request.formData(), 'text').slice(0, 50_000);
		if (!text.trim()) return fail(400, { text, error: t('paste.empty') });
		const db = locals.supabase;

		const { data: judges } = await db
			.from('profiles')
			.select('id, username')
			.eq('role', 'judge')
			.limit(2000);
		const username = findUsername(
			text,
			(judges ?? []).map((j) => j.username)
		);
		const judge = (judges ?? []).find((j) => j.username === username);
		if (!judge) return fail(400, { text, error: t('paste.no_judge') });

		const { data: assigns } = await db
			.from('judge_assignments')
			.select('event_id')
			.eq('judge_id', judge.id)
			.eq('is_active', true);
		if (!assigns?.length) return fail(400, { text, error: t('paste.no_event') });

		// One sheet = one event. If the judge has several, the event whose codes appear wins.
		const codes = new Set((text.match(/[A-Za-z0-9]+/g) ?? []).map(normCode));
		let best: { info: SheetInfo; hits: number } | null = null;
		for (const a of assigns) {
			const { data, error } = await db.rpc('admin_paper_sheet_info', {
				p_event_id: a.event_id,
				p_judge_id: judge.id
			});
			if (error) return failWith(locals.locale, error);
			const info = data as unknown as SheetInfo;
			const hits = info.participants.filter((p) => codes.has(normCode(p.code))).length;
			if (!best || hits > best.hits) best = { info, hits };
		}
		if (!best || best.hits === 0) return fail(400, { text, error: t('paste.no_codes') });

		const { info } = best;
		const criteria = info.criteria.map((c) => ({ ...c, max_marks: Number(c.max_marks) }));
		const { rows, missing } = parsePastedSheet(text, criteria, info.participants, {
			judge: info.judge.username,
			eventCode: info.event.code,
			footer: [info.event.name]
		});
		const sheet: PasteSheet = {
			eventId: info.event.id,
			judgeId: info.judge.id,
			event: info.event.name,
			group: info.event.group,
			judge: info.judge.username,
			status: info.submission.status,
			editable: info.submission.editable,
			criteria,
			rows: rows.map((r) => {
				const p = info.participants.find((x) => x.id === r.participant_id)!;
				return {
					...r,
					remark: r.remark || p.remark || '',
					// Already ticked earlier (website or judge app): shown ticked; ticks never turn off.
					dob: r.dob || p.dob_verified,
					memento: r.memento || p.memento_given,
					present: p.present,
					dobDone: p.dob_verified,
					mementoDone: p.memento_given
				};
			}),
			missing
		};
		return { text, sheet };
	},

	/** Saves what the admin checked: marks, ticks, remarks (all or nothing). */
	save: async ({ request, locals }) => {
		requireAdmin(locals);
		return saveSheet(locals, await request.formData());
	},

	/** Save, then final submit for the judge, in one step. */
	saveSubmit: async ({ request, locals }) => {
		requireAdmin(locals);
		const f = await request.formData();
		const saved = await saveSheet(locals, f);
		if (!('saved' in saved)) return saved;
		const { error } = await locals.supabase.rpc('admin_submit_for_judge', {
			p_event_id: str(f, 'event_id'),
			p_judge_id: str(f, 'judge_id')
		});
		if (error) return failWith(locals.locale, error, { saved: saved.saved });
		return {
			saved: saved.saved,
			submitted: true,
			success: translate(locals.locale, 'paste.submitted')
		};
	},

	/** Final submit for the judge (same checks as the judge's own submit). */
	submit: async ({ request, locals }) => {
		requireAdmin(locals);
		const f = await request.formData();
		const eventId = str(f, 'event_id');
		const judgeId = str(f, 'judge_id');
		if (!isUuid(eventId) || !isUuid(judgeId))
			return fail(400, { error: translate(locals.locale, 'error.INVALID_REQUEST') });
		const { error } = await locals.supabase.rpc('admin_submit_for_judge', {
			p_event_id: eventId,
			p_judge_id: judgeId
		});
		if (error) return failWith(locals.locale, error);
		return { submitted: true, success: translate(locals.locale, 'paste.submitted') };
	}
};

/** Shared by Save and Save & final submit. */
async function saveSheet(locals: App.Locals, f: FormData) {
	const eventId = str(f, 'event_id');
	const judgeId = str(f, 'judge_id');
	let payload: { marks: unknown[]; ticks: unknown[]; remarks: unknown[] };
	try {
		payload = JSON.parse(str(f, 'payload'));
	} catch {
		payload = { marks: [], ticks: [], remarks: [] };
	}
	if (
		!isUuid(eventId) ||
		!isUuid(judgeId) ||
		![payload.marks, payload.ticks, payload.remarks].every(Array.isArray)
	)
		return fail(400, { error: translate(locals.locale, 'error.INVALID_REQUEST') });
	const { data, error } = await locals.supabase.rpc('admin_save_paper_sheet', {
		p_event_id: eventId,
		p_judge_id: judgeId,
		p_marks: payload.marks as never,
		p_ticks: payload.ticks as never,
		p_remarks: payload.remarks as never
	});
	if (error) return failWith(locals.locale, error);
	const r = data as { saved: number; skipped: unknown[]; remarks: number; missing: number };
	return {
		saved: { missing: r.missing },
		success: translate(locals.locale, 'paste.saved')
			.replace('{marks}', String(r.saved))
			.replace('{remarks}', String(r.remarks))
			.replace('{skipped}', String(r.skipped.length))
			.replace('{missing}', String(r.missing))
	};
}
