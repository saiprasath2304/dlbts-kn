import QRCode from 'qrcode';
import type { Locale } from '#lib/types.ts';
import { renderMarkingSheets, type MarkingSheet } from './reports/pdf.ts';
import { getSettings } from './settings.ts';

/**
 * Every active judge assignment as a printable sheet (or only one event's).
 * Participants are in code order – the same order as admin_paper_sheet_info,
 * which the scanning app reads back.
 */
export async function loadMarkingSheets(
	locals: App.Locals,
	eventId?: string
): Promise<MarkingSheet[]> {
	const db = locals.supabase;
	let eq = db
		.from('events')
		.select('id, code, name, display_order, groups(name, display_order)')
		.eq('is_active', true);
	if (eventId) eq = eq.eq('id', eventId);
	const { data: events } = await eq;
	const ids = (events ?? []).map((e) => e.id);
	if (!ids.length) return [];
	const [{ data: assigns }, { data: crit }, { data: links }] = await Promise.all([
		db
			.from('judge_assignments')
			.select(
				'event_id, judge_id, profiles!judge_assignments_judge_id_fkey(username, display_name, is_active)'
			)
			.in('event_id', ids)
			.eq('is_active', true),
		db
			.from('evaluation_criteria')
			.select('event_id, name, max_marks, display_order')
			.in('event_id', ids)
			.eq('is_active', true)
			.order('display_order')
			.order('name'),
		db
			.from('event_participants')
			.select('event_id, participants(code, name, is_active)')
			.in('event_id', ids)
			.eq('is_active', true)
			.limit(20000)
	]);
	const sorted = [...(events ?? [])].sort(
		(a, b) =>
			(a.groups?.display_order ?? 0) - (b.groups?.display_order ?? 0) ||
			a.display_order - b.display_order ||
			a.name.localeCompare(b.name)
	);
	const sheets: MarkingSheet[] = [];
	for (const e of sorted) {
		const participants = (links ?? [])
			.filter((l) => l.event_id === e.id && l.participants?.is_active)
			.map((l) => ({ code: l.participants!.code, name: l.participants!.name }))
			.sort((a, b) => (a.code < b.code ? -1 : a.code > b.code ? 1 : 0));
		const criteria = (crit ?? [])
			.filter((c) => c.event_id === e.id)
			.map((c) => ({ name: c.name, max: Number(c.max_marks) }));
		const judges = (assigns ?? [])
			.filter((a) => a.event_id === e.id && a.profiles?.is_active)
			.sort((a, b) => (a.profiles!.username ?? '').localeCompare(b.profiles!.username ?? ''));
		for (const a of judges)
			sheets.push({
				event: { id: e.id, code: e.code, name: e.name, group: e.groups?.name ?? '' },
				judge: { id: a.judge_id, username: a.profiles!.username, name: a.profiles!.display_name },
				criteria,
				participants
			});
	}
	return sheets;
}

export async function markingSheetsPdf(locals: App.Locals, locale: Locale, eventId?: string) {
	const [sheets, settings] = await Promise.all([loadMarkingSheets(locals, eventId), getSettings()]);
	return renderMarkingSheets({
		title: settings.app_title,
		locale,
		sheets,
		qr: (text) => QRCode.toBuffer(text, { errorCorrectionLevel: 'M', margin: 1, width: 300 })
	});
}
