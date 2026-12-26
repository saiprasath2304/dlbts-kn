import { fail } from '@sveltejs/kit';
import { EMAIL_FROM, RESEND_API_KEY } from '$app/env/private';
import { translate } from '#lib/i18n/index.ts';
import type { Locale } from '#lib/types.ts';
import { sendEmail, type Attachment } from './email.ts';
import { isUuid, str } from './form.ts';
import { requireAdmin } from './guards.ts';
import { loadFinalReportData } from './reports/data.ts';
import { loadFeedback } from './reports/feedback.ts';
import { renderFeedback, renderReport, type FinalEventEntry } from './reports/pdf.ts';
import { getSettings } from './settings.ts';

/** Samithi emails need only the Resend key and a verified sender (EMAIL_FROM). */
export const samithiEmailConfigured = () => !!(RESEND_API_KEY && EMAIL_FROM);

export interface SamithiRow {
	id: string;
	name: string;
	email: string | null;
	entries: number;
	status: 'sending' | 'sent' | 'failed' | null;
	sentAt: string | null;
	error: string | null;
}

/** Only this Samithi's children/teams, and only events where they took part. */
export function filterForSamithi(events: FinalEventEntry[], name: string): FinalEventEntry[] {
	return events
		.filter((e) => e.snapshot?.participants?.some((p) => p.affiliation === name))
		.map((e) => ({
			...e,
			snapshot: {
				...e.snapshot!,
				participants: e.snapshot!.participants!.filter((p) => p.affiliation === name)
			}
		}));
}

const slug = (s: string) => s.replace(/[^A-Za-z0-9._-]+/g, '_').replace(/^_|_$/g, '') || 'samithi';

/** Results PDF (always) + feedback PDF (when there is feedback) for one Samithi. */
export async function buildSamithiPdfs(
	locals: App.Locals,
	name: string,
	locale: Locale,
	events?: FinalEventEntry[]
): Promise<Attachment[]> {
	const t = (k: string, p?: Record<string, string>) => translate(locale, k, p);
	const settings = await getSettings();
	const generatedAt = new Date();
	const all = events ?? (await loadFinalReportData(locals.supabase));
	const { pdf } = await renderReport({
		kind: 'final',
		title: settings.app_title,
		locale,
		generatedAt,
		breakdown: false,
		events: filterForSamithi(all, name),
		subtitle: t('samres.pdf_for', { name })
	});
	const files: Attachment[] = [{ filename: `results-${slug(name)}.pdf`, content: pdf }];
	const people = await loadFeedback(locals.supabase, { samithi: name });
	if (people.length) {
		const feedback = await renderFeedback({
			title: settings.app_title,
			locale,
			generatedAt,
			includeMarks: false,
			participants: people
		});
		files.push({ filename: `feedback-${slug(name)}.pdf`, content: feedback });
	}
	return files;
}

export async function loadSamithiResults(locals: App.Locals) {
	const db = locals.supabase;
	const [{ data: samithis }, { data: statuses }, events] = await Promise.all([
		db
			.from('samithis')
			.select('id, name, email')
			.eq('is_active', true)
			.order('display_order')
			.order('name'),
		db.from('samithi_result_emails').select('samithi_id, status, sent_at, last_error'),
		loadFinalReportData(db)
	]);
	const rows: SamithiRow[] = (samithis ?? []).map((s) => {
		const st = (statuses ?? []).find((x) => x.samithi_id === s.id);
		return {
			id: s.id,
			name: s.name,
			email: s.email,
			entries: filterForSamithi(events, s.name).reduce(
				(n, e) => n + (e.snapshot?.participants?.length ?? 0),
				0
			),
			status: (st?.status as SamithiRow['status']) ?? null,
			sentAt: st?.sent_at ?? null,
			error: st?.last_error ?? null
		};
	});
	return {
		rows,
		pendingEvents: events.filter((e) => !e.snapshot).length,
		allFinal: events.length > 0 && events.every((e) => e.snapshot),
		emailReady: samithiEmailConfigured()
	};
}

async function sendOne(
	locals: App.Locals,
	s: { id: string; name: string; email: string },
	events: FinalEventEntry[],
	locale: Locale,
	title: string
): Promise<boolean> {
	const db = locals.supabase;
	const t = (k: string, p?: Record<string, string>) => translate(locale, k, p);
	const { data: prev } = await db
		.from('samithi_result_emails')
		.select('attempts')
		.eq('samithi_id', s.id)
		.maybeSingle();
	const attempts = (prev?.attempts ?? 0) + 1;
	await db.from('samithi_result_emails').upsert({
		samithi_id: s.id,
		email: s.email,
		status: 'sending',
		attempts,
		last_error: null,
		updated_at: new Date().toISOString()
	});
	let result: Awaited<ReturnType<typeof sendEmail>>;
	try {
		const files = await buildSamithiPdfs(locals, s.name, locale, events);
		result = await sendEmail(
			{ apiKey: RESEND_API_KEY, from: EMAIL_FROM, to: s.email },
			{
				subject: t('samres.mail_subject', { title, name: s.name }),
				text: t('samres.mail_body', { title, name: s.name }),
				attachments: files,
				// A double click (same Samithi, same try) never sends twice.
				idempotencyKey: `samithi-${s.id}-${attempts}`
			}
		);
	} catch (e) {
		result = { ok: false, error: e instanceof Error ? e.message : 'error' };
	}
	await db
		.from('samithi_result_emails')
		.update(
			result.ok
				? {
						status: 'sent',
						sent_at: new Date().toISOString(),
						resend_id: result.id,
						updated_at: new Date().toISOString()
					}
				: {
						status: 'failed',
						last_error: result.error.slice(0, 300),
						updated_at: new Date().toISOString()
					}
		)
		.eq('samithi_id', s.id);
	return result.ok;
}

/** Sends to one Samithi (`id`) or to every Samithi not yet sent (`all`). Admin only. */
async function send(locals: App.Locals, onlyId: string | null) {
	requireAdmin(locals);
	const settings = await getSettings();
	const locale = settings.default_locale;
	const t = (k: string, p?: Record<string, string>) => translate(locals.locale, k, p);
	if (!samithiEmailConfigured()) return fail(400, { error: t('samres.not_configured') });

	const data = await loadSamithiResults(locals);
	if (!data.allFinal) return fail(400, { error: t('samres.not_final') });
	const targets = data.rows.filter(
		(r): r is SamithiRow & { email: string } =>
			!!r.email && (onlyId ? r.id === onlyId : r.status !== 'sent')
	);
	if (targets.length === 0) return fail(400, { error: t('samres.nothing') });

	const events = await loadFinalReportData(locals.supabase);
	const started = Date.now();
	let sent = 0;
	let failed = 0;
	let left = 0;
	for (const s of targets) {
		// Stay well inside the server time limit; pressing again continues with the rest.
		if (Date.now() - started > 40_000) {
			left++;
			continue;
		}
		if (await sendOne(locals, s, events, locale, settings.app_title)) sent++;
		else failed++;
	}
	return {
		success: t('samres.sent_summary', {
			sent: String(sent),
			failed: String(failed),
			left: String(left)
		})
	};
}

export const samithiResultActions = {
	send: async ({ request, locals }: { request: Request; locals: App.Locals }) => {
		const id = str(await request.formData(), 'id');
		if (!isUuid(id)) return fail(400, { error: translate(locals.locale, 'error.INVALID_REQUEST') });
		return send(locals, id);
	},
	sendAll: async ({ locals }: { locals: App.Locals }) => send(locals, null)
};
