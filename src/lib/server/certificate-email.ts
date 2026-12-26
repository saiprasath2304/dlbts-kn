import { EMAIL_FROM, RESEND_API_KEY } from '$app/env/private';
import { translate } from '#lib/i18n/index.ts';
import { sendEmail } from './email.ts';
import { loadCertificateSetup } from './certificate.ts';
import { buildCertificatePdf } from './registrations.ts';
import { getSettings } from './settings.ts';

/** Certificate emails need only the Resend key and a verified sender (EMAIL_FROM). */
export const certificateEmailConfigured = () => !!(RESEND_API_KEY && EMAIL_FROM);

export interface SendSummary {
	sent: number;
	failed: number;
	skipped: boolean;
}

/**
 * Sends queued certificate emails (the database queues one when a child is marked Present).
 * Pass a participant to send only theirs (right after the Present tick). Callers must be an
 * admin or front desk login; the database checks this again.
 */
export async function sendCertificateEmails(
	locals: App.Locals,
	opts: { participantId?: string; limit?: number } = {}
): Promise<SendSummary> {
	const summary: SendSummary = { sent: 0, failed: 0, skipped: false };
	if (!certificateEmailConfigured()) return { ...summary, skipped: true };

	const { data: claimed, error } = await locals.supabase.rpc('claim_certificate_emails', {
		p_participant_id: opts.participantId ?? null,
		p_limit: opts.limit ?? 10
	});
	if (error) {
		console.error('certificate email: claim failed', error.message);
		return summary;
	}
	const rows = (claimed ?? []) as { registration_id: string; samithi_id: string; email: string }[];
	if (rows.length === 0) return summary;

	const [setup, settings] = await Promise.all([loadCertificateSetup(locals), getSettings()]);
	const t = (k: string, p?: Record<string, string>) => translate(settings.default_locale, k, p);

	for (const row of rows) {
		let ok = false;
		let err: string | null = null;
		let resendId: string | null = null;
		try {
			const built = await buildCertificatePdf(locals, row.samithi_id, row.registration_id, setup);
			if (typeof built === 'string') {
				err = built;
			} else {
				const result = await sendEmail(
					{ apiKey: RESEND_API_KEY, from: EMAIL_FROM, to: row.email },
					{
						subject: t('certmail.subject', { title: settings.app_title }),
						text: t('certmail.body', { title: settings.app_title }),
						attachments: [{ filename: built.filename, content: built.pdf }],
						// Same child within 10 minutes = same email, so a retry never sends twice.
						idempotencyKey: `cert-${row.registration_id}-${Math.floor(Date.now() / 600_000)}`
					}
				);
				ok = result.ok;
				if (result.ok) resendId = result.id;
				else err = result.error;
			}
		} catch (e) {
			err = e instanceof Error ? e.message : 'error';
		}
		if (ok) summary.sent++;
		else summary.failed++;
		const { error: finishError } = await locals.supabase.rpc('finish_certificate_email', {
			p_registration_id: row.registration_id,
			p_ok: ok,
			p_error: err ?? undefined,
			p_resend_id: resendId ?? undefined
		});
		if (finishError) console.error('certificate email: finish failed', finishError.message);
	}
	return summary;
}
