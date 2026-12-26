import { fail } from '@sveltejs/kit';
import { translate } from '#lib/i18n/index.ts';
import { failWith } from './errors.ts';
import { isUuid, str } from './form.ts';
import { loadCertificateSetup } from './certificate.ts';
import { certificateEmailConfigured, sendCertificateEmails } from './certificate-email.ts';

export type EmailStatus = 'pending' | 'sending' | 'sent' | 'failed' | null;

/** Every registered child with Samithi, attendance and certificate email status. */
export async function loadCertificateDesk(locals: App.Locals) {
	const db = locals.supabase;
	const [{ data: regs }, { data: samithis }, { data: mails }, setup] = await Promise.all([
		db
			.from('registrations')
			.select('id, name, samithi_id, participant_id, email')
			.order('name')
			.limit(5000),
		db.from('samithis').select('id, name').order('display_order').order('name'),
		db.from('certificate_emails').select('registration_id, status, last_error').limit(5000),
		loadCertificateSetup(locals, false)
	]);
	const pids = (regs ?? []).map((r) => r.participant_id).filter((id): id is string => !!id);
	const people = new Map<string, { code: string; attendance: string | null }>();
	for (let i = 0; i < pids.length; i += 500) {
		const { data } = await db
			.from('participants')
			.select('id, code, attendance')
			.in('id', pids.slice(i, i + 500));
		for (const p of data ?? []) people.set(p.id, { code: p.code, attendance: p.attendance });
	}
	const samithiName = new Map((samithis ?? []).map((s) => [s.id, s.name]));
	const mail = new Map((mails ?? []).map((m) => [m.registration_id, m]));
	const children = (regs ?? []).map((r) => {
		const p = r.participant_id ? people.get(r.participant_id) : undefined;
		const m = mail.get(r.id);
		return {
			id: r.id,
			name: r.name,
			samithiId: r.samithi_id,
			samithi: samithiName.get(r.samithi_id) ?? '',
			code: p?.code ?? '',
			present: p?.attendance === 'present',
			email: r.email,
			emailStatus: (m?.status ?? null) as EmailStatus,
			emailError: m?.last_error ?? null
		};
	});
	return {
		ready: setup.ready,
		emailReady: certificateEmailConfigured(),
		samithis: samithis ?? [],
		children,
		pending: children.filter((c) => c.emailStatus === 'pending' || c.emailStatus === 'sending')
			.length,
		failed: children.filter((c) => c.emailStatus === 'failed').length
	};
}

const sentMessage = (locals: App.Locals, r: { sent: number; failed: number; skipped: boolean }) =>
	r.skipped
		? fail(400, { error: translate(locals.locale, 'certmail.not_configured') })
		: {
				success: translate(locals.locale, 'certmail.sent_summary', {
					sent: r.sent,
					failed: r.failed
				})
			};

/** Form actions shared by the admin and front desk Certificates pages. */
export const certificateDeskActions = {
	resend: async ({ request, locals }: { request: Request; locals: App.Locals }) => {
		const id = str(await request.formData(), 'registration_id');
		if (!isUuid(id)) return fail(400, { error: translate(locals.locale, 'error.INVALID_REQUEST') });
		const { error } = await locals.supabase.rpc('resend_certificate_email', {
			p_registration_id: id
		});
		if (error) return failWith(locals.locale, error);
		return sentMessage(locals, await sendCertificateEmails(locals, { limit: 10 }));
	},
	sendPending: async ({ locals }: { locals: App.Locals }) =>
		sentMessage(locals, await sendCertificateEmails(locals, { limit: 25 })),
	retryFailed: async ({ locals }: { locals: App.Locals }) => {
		const { error } = await locals.supabase.rpc('retry_failed_certificate_emails');
		if (error) return failWith(locals.locale, error);
		return sentMessage(locals, await sendCertificateEmails(locals, { limit: 25 }));
	}
};
